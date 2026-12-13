// The Mac's way into T3 Code's cleanup pass: the same modules the Linux engine
// runs (Linux/plugin/speech/cleanup, ported from T3 Code, MIT), bundled into one
// script for JavaScriptCore by scripts/bundle-cleanup.sh. Swift runs the model
// on Core ML and hands each window's five heads back through `score`.
//
// This is runtime.mjs's tagger made synchronous, with the model call injected:
// the same prefixes, windows of at most 256 tokens overlapping by 16 atoms,
// central-emission stitching, head checks and budget (350 ms, 250 ms per further
// window, at most a second).
import { atomize, modelWords } from "../../Linux/plugin/speech/cleanup/atoms.mjs";
import { loadBpe } from "../../Linux/plugin/speech/cleanup/bpe.mjs";
import { parseConfig, WIDTHS } from "../../Linux/plugin/speech/cleanup/config.mjs";
import { decodeLine } from "../../Linux/plugin/speech/cleanup/decode.mjs";
import { ProtectedTerms } from "../../Linux/plugin/speech/cleanup/safety.mjs";
import { splitWhitespace } from "../../Linux/plugin/speech/cleanup/text.mjs";

const MAX_TOKENS = 256;
const OVERLAP_ATOMS = 16;
const WARM_MS = 350;
const PER_WINDOW_MS = 250;
const MAX_WAIT_MS = 1000;

const warmBudgetMs = (windows) => Math.min(WARM_MS + PER_WINDOW_MS * Math.max(windows - 1, 0), MAX_WAIT_MS);

/**
 * score(ids: number[]) -> [Float32Array x5] (action, left, right, case, span),
 * each ids.length * width long; throws on failure.
 */
export function create(tokenizerJson, runtimeJson, score) {
  const config = parseConfig(runtimeJson);
  const bpe = loadBpe(tokenizerJson);
  const prefixIds = new Map();
  if (config.prefixTokens)
    for (const token of ["<asr:qwen3>", "<asr:parakeet>", "<asr:apple>", "<style:prose>", "<style:casual>"]) {
      const id = bpe.prefixId(token);
      if (id === undefined) throw new Error(`cleanup tokenizer lacks ${token}`);
      prefixIds.set(token, id);
    }
  const prefixFor = (asr) =>
    config.prefixTokens ? [prefixIds.get(`<asr:${asr}>`), prefixIds.get("<style:prose>")] : [];
  const encodeLine = (words, prefix) => bpe.overlapping(words, Math.min(config.maxSeqLen, MAX_TOKENS), prefix, OVERLAP_ATOMS);

  const scoreLine = (windows, deadline) => {
    const length = windows.at(-1)?.end ?? 0;
    const logits = Array.from({ length });
    const margins = Array.from({ length }, () => 0);
    for (const window of windows) {
      if (Date.now() >= deadline) throw new Error("cleanup deadline expired");
      const heads = score(Array.from(window.inputIds));
      const windowLength = window.inputIds.length;
      if (!Array.isArray(heads) || heads.length !== 5 ||
          heads.some((head, h) => !(head instanceof Float32Array) || head.length !== windowLength * WIDTHS[h] || !head.every(Number.isFinite)))
        throw new Error("cleanup head dimensions or values are invalid");
      const row = (h, at) => heads[h].subarray(at * WIDTHS[h], (at + 1) * WIDTHS[h]);
      window.first.forEach((at, local) => {
        const i = window.start + local;
        const margin = Math.min(local, window.first.length - 1 - local) + 1;
        if (margin <= margins[i]) return;
        margins[i] = margin;
        logits[i] = { action: row(0, at), left: row(1, at), right: row(2, at), case: row(3, at), span: row(4, at) };
      });
    }
    if (margins.includes(0)) throw new Error("cleanup atom without scores");
    return logits;
  };

  // A first run warms the graph so the first dictation meets its deadline.
  scoreLine(encodeLine(modelWords(atomize("Warm up the cleanup model.")), prefixFor("qwen3")), Date.now() + 30000);

  /** Cleaned text, or undefined when any line fails or the budget passes. */
  const clean = (text, asr, terms) => {
    const started = Date.now();
    const lines = text.split("\n");
    if (lines.every((line) => splitWhitespace(line).length === 0)) return text;
    const prefix = prefixFor(asr);
    const atomsByLine = lines.map(atomize);
    try {
      const windows = atomsByLine.map((atoms) => encodeLine(modelWords(atoms), prefix));
      const count = windows.reduce((total, line) => total + line.length, 0);
      const until = started + warmBudgetMs(count);
      const protectedTerms = new ProtectedTerms(terms);
      const cleaned = [];
      for (const [index, atoms] of atomsByLine.entries()) {
        if (atoms.items.length === 0) { cleaned.push(lines[index]); continue; }
        cleaned.push(decodeLine(atoms, scoreLine(windows[index], until), config, asr, protectedTerms).text);
      }
      return Date.now() < until ? cleaned.join("\n") : undefined;
    } catch {
      return undefined;
    }
  };
  return { clean };
}
