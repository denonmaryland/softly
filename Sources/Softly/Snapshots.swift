import AppKit
import AVFoundation
import DictationCore
import SwiftUI

/// `Softly --snapshot <folder>` draws every window screen to a PNG and quits,
/// so the layout can be checked without a screen (over SSH, in CI). Live
/// AppKit controls such as menus and text editors may draw empty here.
@MainActor
enum Snapshots {
    static func runIfAsked(state: AppState) -> Bool {
        let args = CommandLine.arguments
        guard let flag = args.firstIndex(of: "--snapshot"), flag + 1 < args.count else { return false }
        let folder = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let settingUp = state.settingUp
        for appearance in ["light", "dark"] {
            state.settingUp = false
            for section in WindowSection.allCases {
                state.section = section
                let view = MainView(state: state, scrolls: false)
                    .frame(width: 1040, height: 720)
                    .environment(\.colorScheme, appearance == "dark" ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: folder.appendingPathComponent("\(appearance)-\(section.rawValue.lowercased()).png"))
            }
            // Setup, one image per step. Its saved step is put back afterwards.
            let wasStep = state.setupStep
            state.settingUp = true
            for step in OnboardingStep.allCases {
                state.setupStep = step
                let view = MainView(state: state, scrolls: false)
                    .frame(width: 1040, height: 720)
                    .environment(\.colorScheme, appearance == "dark" ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: folder.appendingPathComponent("\(appearance)-setup-\(step.rawValue + 1).png"))
            }
            state.setupStep = wasStep
        }
        state.settingUp = settingUp
        return true
    }
}

/// `Softly --transcribe <file>` runs an audio file through Parakeet and
/// prints the transcript before and after vocabulary boosting, then quits.
@MainActor
enum TranscribeCheck {
    static func runIfAsked() -> Bool {
        let args = CommandLine.arguments
        // `Softly --cleanup <file>`: each line through the cleanup pass, one JSON string per line.
        if let flag = args.firstIndex(of: "--cleanup"), flag + 1 < args.count {
            let lines = ((try? String(contentsOfFile: args[flag + 1], encoding: .utf8)) ?? "")
                .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            Task {
                T3Cleanup.shared.prepare()
                for _ in 0..<600 where !T3Cleanup.shared.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
                for line in lines {
                    let cleaned = await T3Cleanup.shared.clean(line, terms: [])
                    let data = try? JSONSerialization.data(withJSONObject: [cleaned.map { $0 as Any } ?? NSNull()], options: [.fragmentsAllowed])
                    print(String(decoding: data ?? Data(), as: UTF8.self).dropFirst().dropLast())
                }
                exit(0)
            }
            return true
        }
        // `Softly --glow-sheet <folder> [look ...]`: every glow look (or those named)
        // drawn offscreen at the 1.2 s mark of a dictation, particles included, as PNGs.
        if let flag = args.firstIndex(of: "--glow-sheet"), flag + 1 < args.count {
            let folder = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
            let named = Array(args[(flag + 2)...])
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            GlowRenderer.shared.prepare()
            Task {
                for _ in 0..<300 where GlowRenderer.shared.pipeline == nil { try? await Task.sleep(for: .milliseconds(50)) }
                guard GlowRenderer.shared.pipeline != nil else { print("glow: shader did not compile"); exit(1) }
                let size = CGSize(width: 640, height: 400)
                let window = CGRect(x: 40, y: 30, width: 560, height: 340)
                for id in named.isEmpty ? GlowLooks.shared.ids : named {
                    guard let look = GlowLooks.shared.look(id) else { print("\(id): unknown"); continue }
                    let started = ProcessInfo.processInfo.systemUptime
                    let frame = GlowFrame(look: look, rects: [window], time: 1.2, level: 0.7, radius: 12)
                    guard let glow = GlowRenderer.shared.image(frame, size: size) else { print("\(id): no image"); continue }
                    let ms = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
                    let rep = NSBitmapImageRep(cgImage: glow)
                    if look.particles != "off" {
                        // Run the particles for 1.2 s, then lay the last frame over the glow.
                        let view = GlowParticlesView(frame: CGRect(origin: .zero, size: size))
                        view.look = look
                        view.rects = [CGRect(x: window.minX, y: size.height - window.maxY, width: window.width, height: window.height)]
                        view.level = 0.7
                        view.emitting = true
                        let layer = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                        for i in 0..<36 {
                            view.time = Double(i) / 30
                            view.advance(1.0 / 30)
                            view.cacheDisplay(in: view.bounds, to: layer)
                        }
                        let canvas = NSImage(size: size)
                        canvas.lockFocus()
                        rep.draw(in: CGRect(origin: .zero, size: size))
                        layer.draw(in: CGRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                        canvas.unlockFocus()
                        if let tiff = canvas.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                            try? png.write(to: folder.appendingPathComponent("\(id).png"))
                        }
                        print("\(id): \(ms) ms, \(view.count) particles")
                    } else {
                        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(id).png"))
                        print("\(id): \(ms) ms")
                    }
                }
                exit(0)
            }
            return true
        }
        if args.contains("--glow-live") {
            GlowOverlay.shared.liveCheck()
            return true
        }
        if args.contains("--media-check") {
            MediaPauser.shared.check()
            return true
        }
        guard let flag = args.firstIndex(of: "--transcribe"), flag + 1 < args.count else { return false }
        let url = URL(fileURLWithPath: args[flag + 1])
        if args.contains("--instant") { return instant(url) }
        if args.contains("--whisper") { return whisper(url) }
        Task {
            let started = Date()
            let parakeet = ParakeetTranscriber()
            let status = await withCheckedContinuation { done in
                parakeet.load(from: url) { done.resume(returning: $0) }
            }
            guard status == .ready, let samples = readAudio(url) else {
                print("not ready: \(status)")
                exit(1)
            }
            let loaded = Date()
            if let result = await parakeet.compare(samples) {
                print("RAW:     \(result.raw)")
                print("BOOSTED: \(result.boosted ?? "(no vocabulary)")")
            }
            print(String(format: "load %.2f s, %.1f s of audio transcribed in %.2f s", loaded.timeIntervalSince(started),
                         Double(samples.count) / 16_000, Date().timeIntervalSince(loaded)))
            exit(0)
        }
        return true
    }

    /// `Softly --transcribe <file> --whisper`: the Whisper model in use, five
    /// runs after a warm-up, with the time each took.
    private static func whisper(_ url: URL) -> Bool {
        Task {
            let whisper = Transcriber()
            let status = await withCheckedContinuation { done in
                whisper.load(from: Settings.modelURL) { done.resume(returning: $0) }
            }
            guard status == .ready, let samples = readAudio(url) else {
                print("not ready: \(status)")
                exit(1)
            }
            print(String(format: "%@, %.1f s of audio, audio_ctx %d", Settings.modelURL.lastPathComponent,
                         Double(samples.count) / 16_000, Transcriber.audioContext(samples: Transcript.padded(samples).count)))
            var times: [Double] = []
            for run in 0..<6 {
                let start = Date()
                let text = await withCheckedContinuation { done in
                    whisper.transcribe(samples) { done.resume(returning: $0) }
                }
                if run > 0 { times.append(Date().timeIntervalSince(start)) }
                if run == 1 { print("TEXT: \(text ?? "(nothing)")") }
            }
            print(String(format: "median %.3f s (min %.3f, max %.3f)", times.sorted()[times.count / 2],
                         times.min() ?? 0, times.max() ?? 0))
            exit(0)
        }
        return true
    }

    /// `Softly --transcribe <file> --instant`: the Instant model, offline and
    /// then streamed at microphone pace, with the time left after "stop".
    private static func instant(_ url: URL) -> Bool {
        Task {
            let started = Date()
            let instant = InstantTranscriber()
            let status = await withCheckedContinuation { done in
                instant.load(from: url) { done.resume(returning: $0) }
            }
            guard status == .ready, let samples = readAudio(url) else {
                print("not ready: \(status)")
                await instant.unloadAndWait()
                exit(1)
            }
            print(String(format: "load %.2f s on %@", Date().timeIntervalSince(started), instant.backend))
            let offlineStart = Date()
            let offline = await withCheckedContinuation { done in
                instant.transcribe(samples, context: "") { done.resume(returning: $0) }
            }
            print(String(format: "OFFLINE (%.2f s for %.1f s): %@", Date().timeIntervalSince(offlineStart),
                         Double(samples.count) / 16_000, offline ?? "(nothing)"))
            let streamed = await instant.streamTimed(samples, vocabulary: Settings.vocabulary)
            print(String(format: "HEARD (%.3f s after stop): %@", streamed.afterStop, streamed.text ?? "(nothing)"))
            if let heard = streamed.text {
                // The cleanup model loads (and downloads once) in the background; wait for it here.
                T3Cleanup.shared.prepare()
                for _ in 0..<600 where !T3Cleanup.shared.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
                let start = Date()
                let cleaned = await InstantTranscriber.cleanedUp(heard)
                print(String(format: "CLEANED (%.3f s, model %@): %@", Date().timeIntervalSince(start),
                             T3Cleanup.shared.isLoaded ? "loaded" : "missing", cleaned))
            }
            await instant.unloadAndWait()
            exit(0)
        }
        return true
    }

    private static func readAudio(_ url: URL) -> [Float]? {
        guard let file = try? AVAudioFile(forReading: url),
              let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: file.processingFormat, to: target),
              let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: input)) != nil else { return nil }
        let capacity = AVAudioFrameCount(Double(input.frameLength) * 16_000 / file.processingFormat.sampleRate) + 1024
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        var fed = false
        converter.convert(to: output, error: nil) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard let data = output.floatChannelData else { return nil }
        return Array(UnsafeBufferPointer(start: data[0], count: Int(output.frameLength)))
    }
}
