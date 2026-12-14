// JavaScriptCore has no Node Buffer. T3's cleanup code uses two calls of it,
// Buffer.from(text, "utf8") (to iterate bytes) and Buffer.byteLength(text, "utf8");
// esbuild injects this stand-in for the Mac bundle. UTF-8 as Node writes it,
// a lone surrogate as U+FFFD.
function encode(text) {
  const out = [];
  for (let i = 0; i < text.length; i++) {
    let c = text.charCodeAt(i);
    if (c >= 0xd800 && c <= 0xdbff && i + 1 < text.length) {
      const d = text.charCodeAt(i + 1);
      if (d >= 0xdc00 && d <= 0xdfff) { c = 0x10000 + ((c - 0xd800) << 10) + (d - 0xdc00); i++; }
      else c = 0xfffd;
    } else if (c >= 0xd800 && c <= 0xdfff) c = 0xfffd;
    if (c < 0x80) out.push(c);
    else if (c < 0x800) out.push(0xc0 | (c >> 6), 0x80 | (c & 63));
    else if (c < 0x10000) out.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
    else out.push(0xf0 | (c >> 18), 0x80 | ((c >> 12) & 63), 0x80 | ((c >> 6) & 63), 0x80 | (c & 63));
  }
  return Uint8Array.from(out);
}

export const Buffer = {
  from(text, encoding) {
    if (encoding !== "utf8") throw new Error("only utf8 is supported");
    return encode(String(text));
  },
  byteLength(text, encoding) {
    if (encoding !== "utf8") throw new Error("only utf8 is supported");
    return encode(String(text)).length;
  },
};
