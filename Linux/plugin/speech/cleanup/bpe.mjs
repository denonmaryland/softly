// Ported from T3 Code (MIT), apps/server/src/speech/cleanup/bpe.ts at 4686cc9c:
// types stripped, logic unchanged unless marked SOFTLY.

import { utf8Length } from "./text.mjs";

// GPT-2's pre-tokenizer without its whitespace branches; a word never holds whitespace.
const PIECES =
  /'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\p{White_Space}\p{L}\p{N}]+|\p{White_Space}+/gu;

                      
                         
                       
                                           
                                                            
                                        
  

                   
                                            
                                                           
                         
                                 
                      
                                  
                    
                
  

function byteChars()           {
  const out           = [];
  let next = 256;
  for (let byte = 0; byte < 256; byte += 1) {
    const printable =
      (byte >= 0x21 && byte <= 0x7e) || (byte >= 0xa1 && byte <= 0xac) || byte >= 0xae;
    out.push(String.fromCodePoint(printable ? byte : next++));
  }
  return out;
}

// SOFTLY: plain checks in place of effect/Schema, the same shapes.
const tokenizerError = (what) => { throw new Error(`cleanup tokenizer.json: invalid ${what}`); };
const isRecord = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const optionalString = (v, what) => (v === undefined || typeof v === "string" ? v : tokenizerError(what));
const optionalBoolean = (v, what) => (v === undefined || typeof v === "boolean" ? v : tokenizerError(what));
const decodeTokenizerFile = (json) => {
  let file;
  try { file = JSON.parse(json); } catch { tokenizerError("JSON"); }
  if (!isRecord(file)) tokenizerError("file");
  const out = {};
  if (file.added_tokens !== undefined) {
    if (!Array.isArray(file.added_tokens)) tokenizerError("added_tokens");
    out.added_tokens = file.added_tokens.map((t) =>
      isRecord(t) && Number.isInteger(t.id) && typeof t.content === "string" ? { id: t.id, content: t.content } : tokenizerError("added_tokens"));
  }
  for (const key of ["normalizer", "pre_tokenizer"]) {
    const v = file[key];
    if (v === undefined || v === null) { out[key] = v; continue; }
    if (!isRecord(v)) tokenizerError(key);
    out[key] = { type: optionalString(v.type, key + ".type") };
    if (key === "pre_tokenizer") {
      out[key].add_prefix_space = optionalBoolean(v.add_prefix_space, key + ".add_prefix_space");
      out[key].use_regex = optionalBoolean(v.use_regex, key + ".use_regex");
    }
  }
  if (file.model !== undefined) {
    const m = file.model;
    if (!isRecord(m)) tokenizerError("model");
    const model = { type: optionalString(m.type, "model.type") };
    if (m.vocab !== undefined) {
      if (!isRecord(m.vocab) || !Object.values(m.vocab).every(Number.isInteger)) tokenizerError("model.vocab");
      model.vocab = m.vocab;
    }
    if (m.merges !== undefined) {
      if (!Array.isArray(m.merges) || !m.merges.every((x) => typeof x === "string" ||
        (Array.isArray(x) && x.length === 2 && typeof x[0] === "string" && typeof x[1] === "string"))) tokenizerError("model.merges");
      model.merges = m.merges;
    }
    out.model = model;
  }
  return out;
};

const pairKey = (left        , right        ) => left * 0x100000 + right;

/**
 * Hugging Face byte-level BPE read from `tokenizer.json`. Each word is encoded alone (the model
 * was trained with `is_split_into_words`): NFC, added tokens cut out, GPT-2 pieces, then ranked
 * merges. Throws on a tokenizer the model was not trained with.
 */
export function loadBpe(json        )      {
  const file = decodeTokenizerFile(json);
  const model = file.model;
  if (model?.type !== "BPE" || !model.vocab || !model.merges)
    throw new Error("unsupported cleanup tokenizer model");
  if (file.normalizer && file.normalizer.type !== "NFC")
    throw new Error("unsupported cleanup tokenizer normalizer");
  const pre = file.pre_tokenizer;
  if (pre?.type !== "ByteLevel" || pre.add_prefix_space === true || pre.use_regex === false)
    throw new Error("unsupported cleanup tokenizer pre-tokenizer");
  const vocab = new Map(Object.entries(model.vocab));
  const bytes = byteChars().map((ch) => vocab.get(ch));
  if (bytes.slice(0, 0x80).some((id) => id === undefined))
    throw new Error("cleanup tokenizer is missing a byte");
  const merges = new Map                                          ();
  model.merges.forEach((merge, rank) => {
    let left        ;
    let right        ;
    if (typeof merge === "string") {
      const space = merge.indexOf(" ");
      if (space < 0) return;
      left = merge.slice(0, space);
      right = merge.slice(space + 1);
    } else {
      [left, right] = merge;
    }
    const l = vocab.get(left);
    const r = vocab.get(right);
    const merged = vocab.get(left + right);
    if (l === undefined || r === undefined || merged === undefined) return;
    const key = pairKey(l, r);
    if (!merges.has(key)) merges.set(key, { rank, merged });
  });
  const addedTokens = file.added_tokens ?? [];
  const special = (name        ) => {
    const found = addedTokens.find((token) => token.content === name);
    if (!found) throw new Error(`cleanup tokenizer has no ${name}`);
    return found.id;
  };
  const cls = special("[CLS]");
  const sep = special("[SEP]");
  // Stable sort, longest UTF-8 first, as the reference orders them.
  const added = addedTokens
    .filter((token) => token.content.trim().length > 0)
    .map((token) => ({ content: token.content, id: token.id, bytes: utf8Length(token.content) }))
    .sort((a, b) => b.bytes - a.bytes);

  const piece = (text        , ids          ) => {
    const symbols           = [];
    for (const byte of Buffer.from(text, "utf8")) {
      const id = bytes[byte];
      if (id !== undefined) symbols.push(id);
    }
    for (;;) {
      let best                                                          ;
      for (let at = 0; at + 1 < symbols.length; at += 1) {
        const found = merges.get(pairKey(symbols[at] , symbols[at + 1] ));
        if (found && (!best || found.rank < best.rank)) best = { ...found, at };
      }
      if (!best) break;
      symbols.splice(best.at, 2, best.merged);
    }
    ids.push(...symbols);
  };

  const plain = (text        , ids          ) => {
    for (const match of text.matchAll(PIECES)) piece(match[0], ids);
  };

  const word = (raw        ) => {
    const ids           = [];
    let rest = raw.normalize("NFC");
    while (rest.length > 0) {
      let found                                                                        ;
      for (const token of added) {
        const at = rest.indexOf(token.content);
        if (at >= 0 && (!found || at < found.at || (at === found.at && token.bytes > found.bytes)))
          found = { at, ...token };
      }
      if (!found) {
        plain(rest, ids);
        break;
      }
      plain(rest.slice(0, found.at), ids);
      ids.push(found.id);
      rest = rest.slice(found.at + found.content.length);
    }
    return ids;
  };

  return {
    word,
    prefixId: (token) => added.find((entry) => entry.content === token)?.id,
    overlapping: (words, maxTokens, prefix, overlap) => {
      const room = Math.max(maxTokens - 2 - prefix.length, 1);
      const encoded = words.map((w) => {
        // Bound the quadratic merge pass without scoring a truncated atom.
        if (w.length > room * 8) throw new Error("cleanup atom exceeds input limit");
        const ids = word(w);
        if (ids.length > room) throw new Error("cleanup atom exceeds token window");
        return ids;
      });
      const windows           = [];
      let start = 0;
      while (start < words.length) {
        const inputIds = [cls, ...prefix];
        const first           = [];
        let end = start;
        let used = 0;
        while (end < words.length && used + encoded[end] .length <= room) {
          first.push(inputIds.length);
          inputIds.push(...encoded[end] );
          used += encoded[end] .length;
          end += 1;
        }
        inputIds.push(sep);
        windows.push({ start, end, inputIds, first });
        if (end === words.length) break;
        start = Math.max(end - Math.min(overlap, Math.max(end - start - 1, 0)), start + 1);
      }
      return windows;
    },
  };
}
