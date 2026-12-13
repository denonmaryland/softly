// Ported from T3 Code (MIT), apps/server/src/speech/cleanup/text.ts at 4686cc9c:
// types stripped, logic unchanged unless marked SOFTLY.
// Rust's char classes, which the reference decoder was written against. JS `\s` and
// `String.trim` differ from Rust (U+0085, U+FEFF), so whitespace is spelled out.
const WHITESPACE = /^\p{White_Space}$/u;
const ALPHABETIC = /^\p{Alphabetic}$/u;
const NUMERIC = /^\p{N}$/u;
const UPPERCASE = /^\p{Uppercase}$/u;
const LOWERCASE = /^\p{Lowercase}$/u;

export const isWhitespace = (ch        ) => WHITESPACE.test(ch);
export const isAlphabetic = (ch        ) => ALPHABETIC.test(ch);
export const isNumeric = (ch        ) => NUMERIC.test(ch);
export const isAlphanumeric = (ch        ) => isAlphabetic(ch) || isNumeric(ch);
export const isUppercase = (ch        ) => UPPERCASE.test(ch);
export const isLowercase = (ch        ) => LOWERCASE.test(ch);
export const isAsciiDigit = (ch        ) => ch >= "0" && ch <= "9";

export const chars = (text        )           => Array.from(text);
export const firstChar = (text        )                     =>
  text.length === 0 ? undefined : String.fromCodePoint(text.codePointAt(0) );
export const lastChar = (text        )                     => chars(text).at(-1);

export const utf8Length = (text        ) => Buffer.byteLength(text, "utf8");

                                                   
const matcher = (set          ) =>
  typeof set === "string" ? (ch        ) => set.includes(ch) : set;

export function trimStartChars(text        , set          )         {
  const test = matcher(set);
  let at = 0;
  for (const ch of text) {
    if (!test(ch)) break;
    at += ch.length;
  }
  return text.slice(at);
}

export function trimEndChars(text        , set          )         {
  const test = matcher(set);
  const list = chars(text);
  let end = list.length;
  while (end > 0 && test(list[end - 1] )) end -= 1;
  return list.slice(0, end).join("");
}

export const trimChars = (text        , set          ) =>
  trimEndChars(trimStartChars(text, set), set);

export const trimEndWhitespace = (text        ) => trimEndChars(text, isWhitespace);

export const endsWithAny = (text        , set        ) => {
  const last = lastChar(text);
  return last !== undefined && set.includes(last);
};

export const startsWithAny = (text        , set        ) => {
  const first = firstChar(text);
  return first !== undefined && set.includes(first);
};

export const containsAny = (text        , set        ) =>
  chars(set).some((ch) => text.includes(ch));

/** Rust's `split_whitespace`, with each word's UTF-16 offset. */
export function whitespaceWords(
  text        ,
)                                                           {
  const words                                         = [];
  let start = -1;
  let at = 0;
  for (const ch of text) {
    if (isWhitespace(ch)) {
      if (start >= 0) words.push({ word: text.slice(start, at), start });
      start = -1;
    } else if (start < 0) {
      start = at;
    }
    at += ch.length;
  }
  if (start >= 0) words.push({ word: text.slice(start), start });
  return words;
}

export const splitWhitespace = (text        ) => whitespaceWords(text).map(({ word }) => word);
