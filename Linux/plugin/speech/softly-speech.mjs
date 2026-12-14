#!/usr/bin/env node
// Softly's own speech engine for Omarchy: NVIDIA Parakeet (gguf) through
// transcribe.cpp, streamed while you talk, with Silero VAD dropping silence.
// The recognition pipeline follows T3 Code's native speech worker (MIT; see
// THIRD_PARTY_NOTICES.md). Softly's paste, fixes and submit word are reused
// as they are: the transcript goes through ~/.local/bin/softly-fix, then
// softly-paste save, the clipboard, softly-paste paste, the same order Voxtype
// used. It replaces Voxtype only while the "Instant" model is picked.
//
//   softly-speech serve                     run the daemon (softly-speech.service)
//   softly-speech record start|stop|cancel|toggle
//   softly-speech levels                    JSON {"rms": x} lines while recording
//   softly-speech status                    JSON snapshot
//   softly-speech transcribe <file.f32>     one-off, 16 kHz mono float32 (tests)
//
// State goes to $XDG_RUNTIME_DIR/softly-speech/state (idle, recording,
// transcribing), which the plugin watches the same way it watched Voxtype's.
// Nothing is written to disk but that state file: no audio, no transcripts.

import * as fs from "node:fs";
import * as net from "node:net";
import * as os from "node:os";
import * as path from "node:path";
import { spawn } from "node:child_process";
import { createSpeechAudio } from "./speechAudio.mjs";

const RATE = 16000;
const FRAME = 512; // Silero's frame
const runtimeDir = path.join(process.env.XDG_RUNTIME_DIR || os.tmpdir(), "softly-speech");
const SOCKET = path.join(runtimeDir, "sock");
const STATE = path.join(runtimeDir, "state");
const home = os.homedir();
const dataHome = process.env.XDG_DATA_HOME?.startsWith("/") ? process.env.XDG_DATA_HOME : path.join(home, ".local/share");
const configHome = process.env.XDG_CONFIG_HOME?.startsWith("/") ? process.env.XDG_CONFIG_HOME : path.join(home, ".config");
export const MODELS_DIR = process.env.SOFTLY_SPEECH_MODELS || path.join(dataHome, "softly", "models");
export const MODEL_FILE = "parakeet-unified-en-0.6b-Q8_0.gguf";
export const VAD_FILE = "silero-vad-v6.2-F32.gguf";
// The cleanup model (control.py installs it next to the speech models).
export const CLEANUP_DIR = path.join(MODELS_DIR, "cleanup-tagger-3");
const SETTINGS = path.join(configHome, "omarchy", "softly.json");
const VOXTYPE_CONFIG = path.join(configHome, "voxtype", "config.toml");
const MAX_SECONDS = 900; // Voxtype's max_duration_secs in Softly's setup
const localBin = path.join(home, ".local/bin");
// Tests only: a stand-in for pw-record (JSON argv writing f32 to stdout) and a
// command that receives the final text on stdin instead of the clipboard and paste.
const RECORDER = process.env.SOFTLY_SPEECH_RECORDER ? JSON.parse(process.env.SOFTLY_SPEECH_RECORDER) : undefined;
const OUTPUT = process.env.SOFTLY_SPEECH_OUTPUT;

const log = (...a) => console.error("softly-speech:", ...a);

// ---------- settings ----------

function readSettings() {
  try { return JSON.parse(fs.readFileSync(SETTINGS, "utf8")); } catch { return {}; }
}

/** Softly's vocabulary still lives in Voxtype's initial prompt ("A, B, C."). */
export function vocabulary(text = (() => { try { return fs.readFileSync(VOXTYPE_CONFIG, "utf8"); } catch { return ""; } })()) {
  const m = /^\s*initial_prompt\s*=\s*"((?:[^"\\]|\\.)*)"/m.exec(text);
  if (!m) return [];
  return m[1].replace(/\\(.)/g, "$1").trim().replace(/\.$/, "").split(",").map((w) => w.trim()).filter(Boolean);
}

// ---------- engine ----------

let speech, model, vad, threads;

async function loadEngine() {
  speech = await import("transcribe-cpp");
  const want = readSettings().speechAcceleration || "auto";
  const gpu = want === "cpu" ? undefined : speech.getAvailableBackends().find((d) => d.deviceType === "gpu" || d.deviceType === "igpu");
  const modelPath = path.join(MODELS_DIR, MODEL_FILE);
  try {
    model = await speech.TranscribeModel.load(modelPath, gpu ? { device: gpu } : { backend: "cpu" });
  } catch (error) {
    if (!gpu) throw error;
    log("GPU load failed, using the CPU:", error.message);
    model = await speech.TranscribeModel.load(modelPath, { backend: "cpu" });
  }
  const n = os.availableParallelism();
  threads = { nThreads: Math.min(n, Math.max(2, Math.floor(n / 2))) };
  try {
    const vadModel = await speech.TranscribeModel.load(path.join(MODELS_DIR, VAD_FILE), { backend: "cpu" });
    if (vadModel.vadInfo.sampleRate !== RATE || vadModel.vadInfo.frameSamples !== FRAME) throw new Error("unsupported Silero frames");
    vad = vadModel.createVadSession({ nThreads: 1 });
  } catch (error) {
    log("Silero unavailable; keeping silence:", error.message);
    vad = undefined;
  }
  // The first pass on a GPU compiles its kernels (~6 s here); pay that now, not on the first dictation.
  const warm = model.createSession(threads);
  try { await warm.run(new Float32Array(RATE)); } finally { warm.dispose(); }
  await loadCleanup();
  log(`ready: ${model.backend}, streaming ${model.capabilities.supportsStreaming}, silero ${Boolean(vad)}, cleanup ${Boolean(cleanup)}`);
}

// ---------- cleanup: T3 Code's pass after transcription ----------

let cleanup, cleanupLoading;

/** Loads Hex's cleanup tagger on its own thread; undefined when it is not installed or fails. */
function loadCleanup() {
  if (cleanup || cleanupLoading) return cleanupLoading;
  if (!fs.existsSync(path.join(CLEANUP_DIR, "runtime.json"))) return undefined;
  cleanupLoading = import("./cleanup/runtime.mjs")
    .then(({ loadCleanupTagger }) => loadCleanupTagger(CLEANUP_DIR, import.meta.url, {
      // A worker that dies is dropped; the next dictation loads a fresh one.
      onExit: () => { cleanup = undefined; },
    }))
    .then((tagger) => { cleanup = tagger; })
    .catch((error) => { log("cleanup unavailable; fillers come off by word list:", error.message); })
    .finally(() => { cleanupLoading = undefined; });
  return cleanupLoading;
}

// ---------- "scratch that" ----------

const CUE = /\bscratch that\b/gi;
const LEAD_IN = /(?:^|[\s,])(?:actually|no|oh|okay|ok|wait|sorry|um|uh)[,.]?\s*$/i;
const TERMINATOR = /[.!?\u2026]["'\u201d\u2019)]*$/;

/**
 * "Scratch that" throws away what came before it: after a full stop, the
 * sentence just said; mid-sentence (only with `midSentence`, when no cleanup
 * model has had its say), the sentence so far. The cue counts only when
 * punctuation or the text's edge sets it off, so "the scratch that cat made"
 * stays. Mirrors ScratchThat.swift and bin/softly-fix.
 */
export function scratchThat(text, { midSentence = true } = {}) {
  let out = text;
  for (let from = 0; ;) {
    CUE.lastIndex = from;
    const m = CUE.exec(out);
    if (!m) return out;
    let before = out.slice(0, m.index);
    let after = out.slice(m.index + m[0].length);
    const setOffBefore = /(^|[.!?\u2026,;:]["'\u201d\u2019)]*)\s*((?:actually|no|oh|okay|ok|wait|sorry|um|uh)[,.]?\s*)*$/i.test(before);
    const setOffAfter = /^\s*([.!?,;:\u2026]|$)/.test(after);
    if (!setOffBefore || !setOffAfter) { from = m.index + m[0].length; continue; }
    // Lead-ins ("Actually, scratch that") go with the cue.
    before = before.replace(/[\s,;:]+$/, "");
    while (LEAD_IN.test(before)) before = before.replace(LEAD_IN, "").replace(/[\s,;:]+$/, "");
    const atSentenceStart = before === "" || TERMINATOR.test(before);
    if (!atSentenceStart && !midSentence) { from = m.index + m[0].length; continue; }
    // Drop the last sentence (complete or not) before the cue.
    const body = atSentenceStart ? before.replace(TERMINATOR, "") : before;
    const cut = Math.max(...[".", "!", "?", "\u2026"].map((t) => body.lastIndexOf(t)));
    // A closing quote or bracket after that stop stays with the kept text.
    const closer = cut < 0 ? "" : /^["'\u201d\u2019)]*/.exec(body.slice(cut + 1))[0];
    const kept = cut < 0 ? "" : (body.slice(0, cut + 1) + closer).trim();
    after = after.replace(/^[\s.!?,;:\u2026]+/, "");
    if (after) after = after[0].toUpperCase() + after.slice(1);
    out = kept && after ? kept + " " + after : kept || after;
    from = kept.length;
  }
}

/**
 * Fillers, false starts and spoken corrections out; punctuation, casing and
 * numbers fixed; the vocabulary protected. T3 keeps the model's answer only
 * when it arrives within its deadline (350 ms, more for long text), and the
 * word-list filler removal otherwise.
 */
export async function tidy(text, words = [], tagger = cleanup) {
  const settings = readSettings();
  const scratch = settings.scratchThat !== false;
  // A "scratch that" after a full stop is settled first; one mid-sentence is
  // left to the cleanup model, which reads it in context, then backstopped.
  if (scratch) text = scratchThat(text, { midSentence: false });
  const done = (t) => finishSentence(scratch ? scratchThat(t) : t);
  if (settings.removeFillerWords === false) return done(text);
  if (!tagger) void loadCleanup();
  let cleaned;
  if (tagger && text.trim()) {
    try { cleaned = await tagger.clean(text, { asr: "parakeet", terms: words }); } catch { cleaned = undefined; }
  }
  return done(cleaned !== undefined ? cleaned : removeFillers(text));
}

/**
 * One dictation. Mirrors T3's worker: voiced audio streams into Parakeet as it
 * arrives; if Silero fails, the raw recording is replayed without it; if the
 * stream fails, the whole recording is transcribed offline once.
 */
class Utterance {
  constructor(words) {
    this.words = words;
    this.options = words.length && model.supports("vocabulary") ? { vocabulary: words } : {};
    this.streaming = model.capabilities.supportsStreaming;
    this.useVad = Boolean(vad);
    this.audio = this.newAudio(this.useVad);
    this.scored = 0;
    this.texts = [];
    this.heard = false;
    this.queue = Promise.resolve();
    this.failed = undefined;
  }
  newAudio(filterSilence) {
    return createSpeechAudio({ frameSamples: FRAME, filterSilence, nativeStreaming: this.streaming,
      longForm: model.supports("long_form"), maxAudioMs: model.capabilities.maxAudioMs });
  }
  async open() {
    if (this.useVad) await vad.streamReset();
    if (this.streaming) {
      this.session = model.createSession(threads);
      this.stream = await this.session.stream(this.options);
    }
  }
  closeAsr() {
    try { this.stream?.reset(); } catch {}
    try { this.session?.dispose(); } catch {}
    this.stream = this.session = undefined;
  }
  /** Calls run one at a time, in order. */
  push(pcm, final = false) {
    this.queue = this.queue.then(() => this.failed ? undefined : this.feed(pcm, final)).catch((e) => { this.failed = e; });
    return this.queue;
  }
  async feed(pcm, final) {
    if (pcm) this.audio.append(pcm);
    try {
      if (this.useVad) {
        if (pcm) {
          const r = await vad.streamFeed(pcm);
          this.audio.score(r.firstFrame, r.probs);
        }
        if (final) {
          const r = await vad.streamFlush();
          this.audio.score(r.firstFrame, r.probs);
        }
      } else {
        const count = final ? Math.ceil(this.audio.samples() / FRAME) : Math.floor(this.audio.samples() / FRAME);
        this.audio.score(this.scored, new Array(count - this.scored).fill(1));
        this.scored = count;
      }
    } catch (error) {
      log("Silero failed mid-recording; replaying without it:", error.message);
      const raw = this.audio.audio();
      this.useVad = false;
      this.closeAsr();
      this.texts = [];
      this.heard = false;
      this.audio = this.newAudio(false);
      this.audio.append(raw);
      this.scored = final ? Math.ceil(raw.length / FRAME) : Math.floor(raw.length / FRAME);
      this.audio.score(0, new Array(this.scored).fill(1));
      if (this.streaming) {
        this.session = model.createSession(threads);
        this.stream = await this.session.stream(this.options);
      }
    }
    for (const chunk of this.audio.take(final)) {
      if (!chunk.length) continue;
      this.heard = true;
      if (this.stream) await this.stream.feed(chunk);
      else await this.offline(chunk);
    }
  }
  async offline(pcm) {
    let result;
    const s = model.createSession(threads);
    try { result = await s.run(pcm, this.options); }
    catch (error) {
      const name = error?.constructor?.name;
      if ((name !== "OutputTruncated" && name !== "InputTooLong") || pcm.length <= 4000) throw error;
    } finally { s.dispose(); }
    if (result) { this.texts.push(result.text); return; }
    const mid = pcm.length >> 1;
    await this.offline(pcm.subarray(0, mid));
    await this.offline(pcm.subarray(mid));
  }
  async finish() {
    await this.push(undefined, true);
    let text;
    if (!this.failed) {
      try {
        if (this.stream) { if (this.heard) await this.stream.finalize(); text = this.heard ? this.stream.text.full : ""; }
        else text = this.texts.join(" ");
      } catch (error) { this.failed = error; }
    }
    const raw = this.audio.audio();
    this.closeAsr();
    if (this.failed) {
      // Last resort: the whole recording, offline, no VAD.
      log("stream failed; transcribing the recording offline:", this.failed.message);
      this.texts = [];
      if (raw.length) await this.offline(raw);
      text = this.texts.join(" ");
    }
    return text.trim();
  }
  dispose() { this.closeAsr(); }
}

/** Same filler list T3 uses (fillerWords.ts), for English and the languages Softly offers. */
const FILLERS = ["uh", "uhm", "umm", "uhh", "uhhh", "ehh", "ehm", "ahm", "hmm", "hm", "mmm", "um", "ah", "eh"];
export function removeFillers(text) {
  const words = FILLERS.map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|");
  return text
    .replace(new RegExp(`(?<![\\p{L}\\p{N}_])(?:${words})(?![\\p{L}\\p{N}_])[,.]?`, "giu"), "")
    .replace(/[^\S\r\n]{2,}/g, " ")
    .replace(/[^\S\r\n]*([\r\n])[^\S\r\n]*/g, "$1")
    .replace(/^\s*[,.]\s*/, "")
    .replace(/\s+([,.?!])/g, "$1")
    .trim()
    .replace(/^\p{Ll}/u, (c) => c.toUpperCase());
}

/** Streaming leaves the last sentence open; close it as the offline pass would. */
export function finishSentence(text) {
  return /[\p{L}\p{N}]$/u.test(text) ? text + "." : text;
}

// ---------- daemon ----------

let state = "idle";
let recorder, utterance, startedAt = 0, maxTimer;
const listeners = new Set();

function setState(next) {
  state = next;
  fs.writeFileSync(STATE + ".tmp", next + "\n");
  fs.renameSync(STATE + ".tmp", STATE);
}

// --raw matters: to a pipe, pw-record otherwise writes a Sun .snd file (a header,
// then big-endian samples), which the engine rejects as invalid input.
export const RECORDER_ARGS = ["pw-record", "--raw", "--rate", String(RATE), "--channels", "1", "--format", "f32", "--latency", "40ms", "-"];

/** The engine refuses non-finite or out-of-range samples; a glitch must not end the dictation. */
export function sanitize(pcm) {
  for (let i = 0; i < pcm.length; i++) {
    const v = pcm[i];
    if (!Number.isFinite(v)) pcm[i] = 0;
    else if (v > 1) pcm[i] = 1;
    else if (v < -1) pcm[i] = -1;
  }
  return pcm;
}

function rms(pcm) {
  let sum = 0;
  for (let i = 0; i < pcm.length; i++) sum += pcm[i] * pcm[i];
  return pcm.length ? Math.sqrt(sum / pcm.length) : 0;
}

async function start() {
  if (state !== "idle") return;
  setState("recording");
  startedAt = Date.now();
  utterance = new Utterance(vocabulary());
  const mine = utterance;
  try { await mine.open(); } catch (error) { log("could not open the stream:", error.message); mine.failed = error; }
  if (utterance !== mine || state !== "recording") return;
  const [bin, ...args] = RECORDER ?? RECORDER_ARGS;
  recorder = spawn(bin, args, { stdio: ["ignore", "pipe", "pipe"] });
  let rest = Buffer.alloc(0);
  recorder.stdout.on("data", (data) => {
    const buf = rest.length ? Buffer.concat([rest, data]) : data;
    const usable = buf.length - (buf.length % 4);
    rest = buf.subarray(usable);
    if (!usable) return;
    // Copy: the engine borrows the buffer while it runs.
    const pcm = sanitize(new Float32Array(buf.buffer.slice(buf.byteOffset, buf.byteOffset + usable)));
    const line = JSON.stringify({ rms: rms(pcm) }) + "\n";
    for (const l of listeners) l.write(line);
    mine.push(pcm);
  });
  recorder.stderr.on("data", (d) => log("pw-record:", d.toString().trim()));
  recorder.on("error", (error) => { log("pw-record failed:", error.message); cancel(); });
  maxTimer = setTimeout(() => stop(), MAX_SECONDS * 1000);
}

function stopRecorder() {
  clearTimeout(maxTimer);
  const r = recorder;
  recorder = undefined;
  if (!r || r.exitCode !== null) return Promise.resolve();
  return new Promise((resolve) => { r.once("close", resolve); r.kill("SIGINT"); setTimeout(() => r.kill("SIGKILL"), 1500); });
}

async function stop() {
  if (state !== "recording") return;
  setState("transcribing");
  const mine = utterance;
  // Whatever hangs below, the key must work again: back to idle after 30 s.
  const watchdog = setTimeout(() => {
    log("a dictation took over 30 s to finish; resetting");
    if (utterance === mine) utterance = undefined;
    if (state === "transcribing") setState("idle");
  }, 30000);
  try { await finishDictation(mine); } finally { clearTimeout(watchdog); }
}

async function finishDictation(mine) {
  await stopRecorder();
  let text = "";
  try { text = await mine.finish(); } catch (error) { log("transcription failed:", error.message); }
  finally { mine.dispose(); }
  if (utterance !== mine) return; // cancelled meanwhile
  utterance = undefined;
  text = await tidy(text, mine.words);
  try { await output(text); } catch (error) { log("output failed:", error.message); }
  if (state === "transcribing") setState("idle");
}

async function cancel() {
  const mine = utterance;
  utterance = undefined;
  await stopRecorder();
  mine?.dispose();
  if (state !== "idle") setState("idle");
}

/**
 * Runs a helper and resolves when it exits, never when its pipes close:
 * wl-copy forks a child that keeps serving the clipboard and holds inherited
 * pipes open for as long as the text stays copied. Only a helper whose output
 * is wanted (capture) gets a stdout pipe. Every helper has a deadline.
 */
export function run(cmd, args, input, { capture = false, timeoutMs = 10000 } = {}) {
  return new Promise((resolve) => {
    let out = "", exited, ended = !capture, done = false;
    const finish = (result) => { if (!done) { done = true; clearTimeout(timer); resolve(result); } };
    const p = spawn(cmd, args, { stdio: [input === undefined ? "ignore" : "pipe", capture ? "pipe" : "ignore", "ignore"] });
    const timer = setTimeout(() => { log(`${path.basename(cmd)} timed out`); p.kill("SIGKILL"); finish({ code: 124, out }); }, timeoutMs);
    if (capture) {
      p.stdout.on("data", (d) => { out += d; });
      p.stdout.on("end", () => { ended = true; if (exited !== undefined) finish({ code: exited, out }); });
    }
    p.on("error", () => finish({ code: 127, out: "" }));
    p.on("exit", (code) => { exited = code ?? 1; if (ended) finish({ code: exited, out }); });
    if (input !== undefined) { p.stdin.on("error", () => {}); p.stdin.end(input); }
  });
}

/** Voxtype's order: post-process, pre-output (save), clipboard, post-output (paste). */
async function output(text) {
  const fix = path.join(localBin, "softly-fix");
  if (text && fs.existsSync(fix)) {
    const r = await run(fix, [], text, { capture: true });
    if (r.code === 0) text = r.out.replace(/\n$/, "");
  }
  // Historical decision: an empty recording pastes nothing.
  if (!text.trim()) return;
  if (OUTPUT) { await run(OUTPUT, [], text); return; }
  const paste = path.join(localBin, "softly-paste");
  const hasPaste = fs.existsSync(paste);
  if (hasPaste) await run(paste, ["save"]);
  await run("wl-copy", ["--type", "text/plain;charset=utf-8"], text);
  if (hasPaste) await run(paste, ["paste"]);
}

async function serve() {
  fs.mkdirSync(runtimeDir, { recursive: true, mode: 0o700 });
  setState("idle");
  await loadEngine();
  try { fs.unlinkSync(SOCKET); } catch {}
  const server = net.createServer((conn) => {
    conn.setEncoding("utf8");
    let buf = "";
    conn.on("data", async (d) => {
      buf += d;
      const nl = buf.indexOf("\n");
      if (nl < 0) return;
      const cmd = buf.slice(0, nl).trim();
      buf = "";
      if (cmd === "levels") { listeners.add(conn); conn.on("close", () => listeners.delete(conn)); return; }
      if (cmd === "status") { conn.end(JSON.stringify({ state, backend: model.backend, silero: Boolean(vad), cleanup: Boolean(cleanup), words: vocabulary().length }) + "\n"); return; }
      const action = cmd === "toggle" ? (state === "idle" ? "start" : "stop") : cmd;
      conn.end("ok\n");
      if (action === "start") start().catch((e) => { log("start failed:", e.message); cancel(); });
      else if (action === "stop") stop().catch((e) => log("stop failed:", e.message));
      else if (action === "cancel") cancel();
    });
    conn.on("error", () => listeners.delete(conn));
  });
  server.listen(SOCKET, () => fs.chmodSync(SOCKET, 0o600));
  const quit = async () => { await cancel(); try { fs.unlinkSync(SOCKET); } catch {} ; process.exit(0); };
  process.on("SIGTERM", quit);
  process.on("SIGINT", quit);
}

function client(cmd, stream = false) {
  const conn = net.createConnection(SOCKET);
  conn.on("error", (e) => { console.error("softly-speech is not running:", e.message); process.exit(1); });
  conn.on("connect", () => conn.write(cmd + "\n"));
  conn.pipe(process.stdout);
  if (!stream) conn.on("end", () => process.exit(0));
}

async function transcribeFile(file) {
  await loadEngine();
  const b = fs.readFileSync(file);
  const pcm = new Float32Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength - (b.byteLength % 4)));
  const u = new Utterance(vocabulary());
  await u.open();
  const t0 = performance.now();
  const step = RATE * 0.04 | 0; // feed like pw-record would
  for (let o = 0; o < pcm.length; o += step) u.push(pcm.slice(o, o + step));
  await u.queue;
  const t1 = performance.now();
  const raw = await u.finish();
  const t2 = performance.now();
  const text = await tidy(raw, vocabulary());
  const cleanMs = Math.round(performance.now() - t2);
  console.log(JSON.stringify({ text, raw, cleanup: Boolean(cleanup), cleanMs, feedMs: Math.round(t1 - t0), afterStopMs: Math.round(performance.now() - t1), backend: model.backend }));
  u.dispose();
  process.exit(0);
}

const [cmd, arg] = process.argv.slice(2);
// Run directly, through a symlink (~/.local/bin/softly) or as softly-speech; not when imported by tests.
const invokedAs = (() => { try { return fs.realpathSync(process.argv[1] || ""); } catch { return ""; } })();
if (invokedAs === fs.realpathSync(new URL(import.meta.url).pathname) || process.argv[1]?.endsWith("softly-speech")) {
  if (cmd === "serve") serve().catch((e) => { log(e.stack || e.message); process.exit(1); });
  else if (cmd === "record" && ["start", "stop", "cancel", "toggle"].includes(arg)) client(arg);
  else if (cmd === "levels") client("levels", true);
  else if (cmd === "status") client("status");
  else if (cmd === "transcribe" && arg) transcribeFile(arg).catch((e) => { log(e.stack || e.message); process.exit(1); });
  else { console.error("usage: softly-speech serve | record start|stop|cancel|toggle | levels | status | transcribe <file.f32>"); process.exit(2); }
}
