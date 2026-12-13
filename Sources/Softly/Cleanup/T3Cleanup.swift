import CoreML
import Foundation
import JavaScriptCore

/// Instant's cleanup pass: T3 Code's cleanup code, the same modules the Linux
/// engine runs (Resources/Cleanup/cleanup.js, bundled from
/// Linux/plugin/speech/cleanup by scripts/bundle-cleanup.sh), in
/// JavaScriptCore, with Hex's cleanup tagger 3 running on Core ML.
///
/// Hex's Mac bundle is fetched and compiled by its own model store
/// (CleanupV3ModelStore, vendored). The model runs on the CPU only: Hex found
/// the GPU and Neural Engine disagree with the reference on most fixtures.
/// One serial queue owns the JS context and the model. When the model is not
/// installed or loaded yet, `clean` answers nil at once and the load starts,
/// so a dictation never waits on it (T3 keeps the transcript then too).
final class T3Cleanup: @unchecked Sendable {
    static let shared = T3Cleanup()

    private let queue = DispatchQueue(label: "softly.cleanup", qos: .userInitiated)
    private var context: JSContext?
    private var cleaner: JSValue?
    private var model: MLModel?
    private var loading = false

    var isLoaded: Bool { queue.sync { cleaner != nil } }

    /// Installs the model if it is missing (once, in the background), then loads and warms it.
    func prepare() {
        queue.async { [self] in
            guard cleaner == nil, !loading else { return }
            guard CleanupV3ModelStore.isInstalled() else {
                CleanupV3ModelStore.startInstall { [weak self] in self?.prepare() }
                return
            }
            loading = true
            defer { loading = false }
            do { try load() } catch { NSLog("Softly cleanup: not loaded, keeping transcripts as heard: \(error)") }
        }
    }

    func unload() {
        queue.async { [self] in
            cleaner = nil
            context = nil
            model = nil
        }
    }

    /// The cleaned text, or nil when the model is not ready, fails or misses its budget.
    func clean(_ text: String, terms: [String]) async -> String? {
        await withCheckedContinuation { done in
            queue.async { [self] in
                guard let cleaner else {
                    done.resume(returning: nil)
                    prepare()
                    return
                }
                let result = cleaner.invokeMethod("clean", withArguments: [text, "parakeet", terms])
                done.resume(returning: result.flatMap { $0.isString ? $0.toString() : nil })
            }
        }
    }

    // MARK: Loading, on `queue`

    private func load() throws {
        let folder = CleanupV3ModelStore.defaultDirectory
        guard let script = Bundle.main.url(forResource: "cleanup", withExtension: "js"),
              let source = try? String(contentsOf: script, encoding: .utf8) else {
            throw CleanupError("cleanup.js is missing from the app")
        }
        let tokenizer = try String(contentsOf: folder.appendingPathComponent(CleanupV3ModelStore.tokenizerName), encoding: .utf8)
        let runtime = try String(contentsOf: folder.appendingPathComponent(CleanupV3ModelStore.runtimeName), encoding: .utf8)

        let compiled = try CleanupV3ModelStore.resolveCompiledModelURL(in: folder)
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        let model = try MLModel(contentsOf: compiled, configuration: configuration)

        guard let context = JSContext() else { throw CleanupError("no JavaScript context") }
        var thrown: String?
        context.exceptionHandler = { _, exception in thrown = exception?.toString() }
        context.evaluateScript(source)
        if let thrown { throw CleanupError("cleanup.js: \(thrown)") }

        // score(ids) -> five Float32Arrays, one per head, for the JS tagger.
        let score: @convention(block) (JSValue) -> JSValue = { ids in
            let ctx = JSContext.current()!
            do {
                let tokens = (ids.toArray() ?? []).compactMap { ($0 as? NSNumber)?.int32Value }
                let heads = try Self.run(model: model, inputIDs: tokens)
                let arrays: [Any] = heads.map { Self.float32Array($0, in: ctx) }
                return JSValue(object: arrays, in: ctx)
            } catch {
                ctx.exception = JSValue(newErrorFromMessage: "\(error)", in: ctx)
                return JSValue(undefinedIn: ctx)
            }
        }
        let create = context.objectForKeyedSubscript("SoftlyCleanup")?.objectForKeyedSubscript("create")
        let cleaner = create?.call(withArguments: [tokenizer, runtime, unsafeBitCast(score, to: AnyObject.self)])
        if let thrown { throw CleanupError("cleanup setup: \(thrown)") }
        guard let cleaner, cleaner.isObject else { throw CleanupError("cleanup setup returned nothing") }
        self.context = context
        self.model = model
        self.cleaner = cleaner
    }

    private static func float32Array(_ values: [Float], in context: JSContext) -> JSValue {
        let ref = JSObjectMakeTypedArray(context.jsGlobalContextRef, kJSTypedArrayTypeFloat32Array, values.count, nil)!
        if let bytes = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, ref, nil) {
            values.withUnsafeBytes { bytes.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
        }
        return JSValue(jsValueRef: ref, in: context)
    }

    // Hex's CleanupV3Engine.runCoreML and readHeadFlat (MIT), unchanged: one
    // window in, five flat heads out in CleanupV3Config.outputs order.
    private static func run(model: MLModel, inputIDs: [Int32]) throws -> [[Float]] {
        let count = inputIDs.count
        guard count > 0 else { throw CleanupError("empty window") }
        let ids = try MLMultiArray(shape: [1, NSNumber(value: count)], dataType: .int32)
        let mask = try MLMultiArray(shape: [1, NSNumber(value: count)], dataType: .int32)
        ids.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, strides in
            let step = strides[1]
            for position in 0..<count { buffer[position * step] = inputIDs[position] }
        }
        mask.withUnsafeMutableBufferPointer(ofType: Int32.self) { buffer, strides in
            let step = strides[1]
            for position in 0..<count { buffer[position * step] = 1 }
        }
        let input = try MLDictionaryFeatureProvider(dictionary: [
            "input_ids": MLFeatureValue(multiArray: ids),
            "attention_mask": MLFeatureValue(multiArray: mask),
        ])
        let output = try model.prediction(from: input)
        return try zip(CleanupV3Config.outputs, CleanupV3Config.widths).map { name, width in
            try readHeadFlat(output, name: name, length: count, classes: width)
        }
    }

    private static func readHeadFlat(_ output: MLFeatureProvider, name: String, length: Int, classes: Int) throws -> [Float] {
        guard let scores = output.featureValue(for: name)?.multiArrayValue,
              scores.shape.count == 3,
              scores.shape[0].intValue == 1,
              scores.shape[1].intValue == length,
              scores.shape[2].intValue == classes else {
            throw CleanupError("bad output shape for \(name)")
        }
        let rowStride = scores.strides[1].intValue
        let classStride = scores.strides[2].intValue
        var flat = [Float](repeating: 0, count: length * classes)
        if scores.dataType == .float32 {
            scores.withUnsafeBufferPointer(ofType: Float.self) { buffer in
                for row in 0..<length {
                    for col in 0..<classes { flat[row * classes + col] = buffer[row * rowStride + col * classStride] }
                }
            }
        } else {
            for row in 0..<length {
                for col in 0..<classes {
                    flat[row * classes + col] = scores[[0, NSNumber(value: row), NSNumber(value: col)]].floatValue
                }
            }
        }
        return flat
    }
}

private struct CleanupError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
