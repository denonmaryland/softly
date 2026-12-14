import Foundation

/// "Send it Tuesday. Scratch that. Send it Wednesday." A spoken "scratch that"
/// throws away what came before it: after a full stop, the sentence just said;
/// mid-sentence (with `midSentence`), the sentence so far. The cue counts only
/// when punctuation or the text's edge sets it off, so "the scratch that cat
/// made" stays. Mirrors scratchThat in Linux/plugin/speech/softly-speech.mjs
/// and Linux/plugin/bin/softly-fix (shared cases: Linux/tests/scratch_that_cases.json).
public enum ScratchThat {
    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }
    private static let fillers = "(?:actually|no|oh|okay|ok|wait|sorry|um|uh)"
    private static let cue = regex(#"\bscratch that\b"#)
    private static let leadIn = regex(#"(?:^|[\s,])"# + fillers + #"[,.]?\s*$"#)
    private static let terminator = regex(#"[.!?…]["'”’)]*$"#)
    private static let setOffBefore = regex(#"(^|[.!?…,;:]["'”’)]*)\s*("# + fillers + #"[,.]?\s*)*$"#)
    private static let setOffAfter = regex(#"^\s*([.!?,;:…]|$)"#)
    private static let trailingJoin = regex(#"[\s,;:]+$"#)
    private static let leadingJoin = regex(#"^[\s.!?,;:…]+"#)
    private static let closers = regex(#"^["'”’)]*"#)

    private static func found(_ re: NSRegularExpression, _ s: String) -> NSRange? {
        let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
        return m?.range
    }
    private static func removing(_ re: NSRegularExpression, _ s: String) -> String {
        re.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
    }

    public static func apply(_ text: String, midSentence: Bool = true) -> String {
        var out = text as NSString
        var from = 0
        while true {
            guard let m = cue.firstMatch(in: out as String, range: NSRange(location: from, length: out.length - from))?.range
            else { return out as String }
            var before = out.substring(to: m.location)
            var after = out.substring(from: m.location + m.length)
            guard found(setOffBefore, before) != nil, found(setOffAfter, after) != nil else {
                from = m.location + m.length
                continue
            }
            // Lead-ins ("Actually, scratch that") go with the cue.
            before = removing(trailingJoin, before)
            while found(leadIn, before) != nil { before = removing(trailingJoin, removing(leadIn, before)) }
            let atSentenceStart = before.isEmpty || found(terminator, before) != nil
            if !atSentenceStart && !midSentence {
                from = m.location + m.length
                continue
            }
            // Drop the last sentence (complete or not) before the cue.
            let body = (atSentenceStart ? removing(terminator, before) : before) as NSString
            let cut = ["." , "!", "?", "\u{2026}"].map { body.range(of: $0, options: .backwards).location }
                .filter { $0 != NSNotFound }.max()
            var kept = ""
            if let cut {
                // A closing quote or bracket after that stop stays with the kept text.
                let rest = body.substring(from: cut + 1)
                let closer = found(closers, rest).map { (rest as NSString).substring(with: $0) } ?? ""
                kept = (body.substring(to: cut + 1) + closer).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            after = removing(leadingJoin, after)
            if let first = after.first { after = first.uppercased() + after.dropFirst() }
            out = (!kept.isEmpty && !after.isEmpty ? kept + " " + after : kept.isEmpty ? after : kept) as NSString
            from = (kept as NSString).length
        }
    }
}
