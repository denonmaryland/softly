// SOFTLY: the one Hex app type the vendored cleanup files name, from Hex's
// ios/HEXShared/DictationEngine.swift, reduced to its cases. Hex calls it
// DictationEngine; renamed HexDictationEngine here (and in CleanupV3Config),
// since Softly has its own DictationEngine.
import Foundation

nonisolated enum HexDictationEngine: Equatable, Sendable {
    case undecided
    case appleSpeech
    case onDeviceRecognizer
    case parakeetV2
    case parakeetUltra
    case cohereNano
}
