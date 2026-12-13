// SOFTLY: the two Hex app types the cleanup engine names (Hex's
// ios/HEXShared/HexDictationEngine.swift and its dictation style), reduced to
// what the engine reads: Softly passes .parakeetV2 for Instant and .polished.
// Hex calls the first DictationEngine; renamed HexDictationEngine here (and
// where CleanupV3Config and CleanupV3Engine name it), since Softly has its own.
import Foundation

nonisolated enum HexDictationEngine: Equatable, Sendable {
    case undecided
    case appleSpeech
    case onDeviceRecognizer
    case parakeetV2
    case parakeetUltra
    case cohereNano
}

nonisolated enum DictationStyle: Equatable, Sendable {
    case polished
    case casual
}
