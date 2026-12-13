// Ported from T3 Code (MIT), apps/server/src/speech/cleanup/config.ts at 4686cc9c:
// types stripped, logic unchanged unless marked SOFTLY.

                                    

                                                 

                      
                            
                               
                                    
                                           
                                   
                                  
                           
  

                      
                             
                                         
                          
                       
                                                                                                     
                                                          
                                         
    
                                 
                                        
  

export const OUTPUTS = [
  "action_logits",
  "left_punct_proj",
  "right_punct_proj",
  "case_logits",
  "span_logits",
]         ;
export const WIDTHS = [15, 64, 64, 4, 11]         ;

// SOFTLY: plain checks in place of effect/Schema, the same rules: every weight
// finite, every dimension exact, every label in order, probabilities in [0, 1].
const fail = (what) => { throw new Error(`cleanup runtime.json: invalid ${what}`); };
const isObject = (v) => v !== null && typeof v === "object" && !Array.isArray(v);
const finite = (v, what) => (typeof v === "number" && Number.isFinite(v) ? v : fail(what));
const weights = (v, length, what) =>
  Array.isArray(v) && v.length === length ? v.map((x) => finite(x, what)) : fail(what);
const matrix = (v, rows, cols, what) =>
  Array.isArray(v) && v.length === rows ? v.map((row) => weights(row, cols, what)) : fail(what);
const labels = (v, expected, what) =>
  Array.isArray(v) && v.length === expected.length && v.every((x, i) => x === expected[i]) ? v : fail(what);
const optional = (v, check) => (v === undefined ? undefined : check(v));
const probability = (what) => (v) => (finite(v, what) >= 0 && v <= 1 ? v : fail(what));
const boolean = (what) => (v) => (typeof v === "boolean" ? v : fail(what));
const int = (v, min, max, what) => (Number.isInteger(v) && v >= min && v <= max ? v : fail(what));

const decodeFile = (v, what) => {
  if (!isObject(v)) fail(what);
  return {
    keep_bias: optional(v.keep_bias, (x) => finite(x, what + ".keep_bias")),
    min_span_prob: optional(v.min_span_prob, probability(what + ".min_span_prob")),
    min_punct_edit_prob: optional(v.min_punct_edit_prob, probability(what + ".min_punct_edit_prob")),
    min_nonseam_punct_edit_prob: optional(v.min_nonseam_punct_edit_prob, probability(what + ".min_nonseam_punct_edit_prob")),
    min_case_edit_prob: optional(v.min_case_edit_prob, probability(what + ".min_case_edit_prob")),
    delete_openers: optional(v.delete_openers, boolean(what + ".delete_openers")),
    use_itn: optional(v.use_itn, boolean(what + ".use_itn")),
  };
};

const ACTION = ["KEEP", "B_OPENER", "I_OPENER", "S_FILLER", "B_FILLER", "I_FILLER", "E_FILLER", "S_RESTART",
  "B_RESTART", "I_RESTART", "E_RESTART", "B_REPARANDUM", "I_REPARANDUM", "B_CUE", "I_CUE"];
const PUNCT_EDIT = ["KEEP_RAW", "STRIP_PUNCT", "SET_COMMA", "SET_PERIOD", "SET_QUESTION", "SET_EXCLAMATION",
  "SET_COLON", "SET_NEWLINE", "SET_BULLET"];
const CASE_EDIT = ["KEEP_RAW", "CAP_FIRST", "LOWER_FIRST", "ALL_CAPS"];
const SPAN = ["O", "B_NUMBER", "I_NUMBER", "B_EMAIL", "I_EMAIL", "B_URL", "I_URL", "B_CODE", "I_CODE", "B_UNIT", "I_UNIT"];

const decodeRuntimeFile = (json) => {
  let file;
  try { file = JSON.parse(json); } catch { fail("JSON"); }
  if (!isObject(file)) fail("file");
  if (file.schema_version !== 3) fail("schema_version");
  const crf = isObject(file.action_crf) ? file.action_crf : fail("action_crf");
  const pair = isObject(file.punct_pair) ? file.punct_pair : fail("punct_pair");
  const heads = isObject(file.schema) && isObject(file.schema.heads) ? file.schema.heads : fail("schema.heads");
  labels(heads.action, ACTION, "schema.heads.action");
  labels(heads.punct_edit, PUNCT_EDIT, "schema.heads.punct_edit");
  labels(heads.case_edit, CASE_EDIT, "schema.heads.case_edit");
  labels(heads.span, SPAN, "schema.heads.span");
  const byAsr = optional(file.decode_by_asr, (v) => {
    if (!isObject(v)) fail("decode_by_asr");
    return Object.fromEntries(Object.entries(v).map(([name, entry]) => [name, decodeFile(entry, "decode_by_asr." + name)]));
  });
  return {
    schema_version: 3,
    max_seq_len: int(file.max_seq_len, 5, 512, "max_seq_len"),
    expected_folded_matmuls: int(file.expected_folded_matmuls, 0, Number.MAX_SAFE_INTEGER, "expected_folded_matmuls"),
    action_crf: { start: weights(crf.start, 15, "action_crf.start"), end: weights(crf.end, 15, "action_crf.end"),
      trans: matrix(crf.trans, 15, 15, "action_crf.trans") },
    punct_pair: { weight: matrix(pair.weight, 9, 131, "punct_pair.weight"), bias: weights(pair.bias, 9, "punct_pair.bias") },
    decode: optional(file.decode, (v) => decodeFile(v, "decode")),
    decode_by_asr: byAsr,
    prefix_tokens: optional(file.prefix_tokens, boolean("prefix_tokens")),
  };
};

const f32 = (value        , what        ) => {
  const rounded = Math.fround(value);
  if (!Number.isFinite(rounded)) throw new Error(`cleanup runtime.json: invalid ${what}`);
  return rounded;
};

const toDecode = (file                         = {})         => ({
  keepBias: file.keep_bias ?? 0.2,
  minSpanProb: file.min_span_prob ?? 0.5,
  minPunctEditProb: file.min_punct_edit_prob ?? 0.95,
  // The reference stores this one threshold as f32.
  minNonseamPunctEditProb: Math.fround(file.min_nonseam_punct_edit_prob ?? 0.85),
  minCaseEditProb: file.min_case_edit_prob ?? 0.95,
  deleteOpeners: file.delete_openers ?? false,
  useItn: file.use_itn ?? true,
});

/** Validates a schema-3 `runtime.json`; every weight finite and every dimension exact. */
export function parseConfig(json        )         {
  const file = decodeRuntimeFile(json);
  const base = toDecode(file.decode);
  const byAsr = new Map(
    Object.entries(file.decode_by_asr ?? {}).map(([name, entry]) => [name, toDecode(entry)]),
  );
  return {
    maxSeqLen: file.max_seq_len,
    expectedFoldedMatmuls: file.expected_folded_matmuls,
    actionCrf: file.action_crf,
    // The pair readout runs in f32 in the reference.
    punctPair: {
      weight: file.punct_pair.weight.map((row) => row.map((entry) => f32(entry, "weight"))),
      bias: file.punct_pair.bias.map((entry) => f32(entry, "bias")),
    },
    prefixTokens: file.prefix_tokens ?? false,
    decode: (asr) => byAsr.get(asr) ?? base,
  };
}
