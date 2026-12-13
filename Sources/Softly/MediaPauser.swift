import AppKit
import Foundation

/// Pauses music and video while recording and resumes only what it paused.
///
/// Whatever is in macOS Now Playing (a video in Ardia, Chrome, Safari or Arc,
/// Music, Spotify, a podcast) goes through libSoftlyNowPlaying, which runs
/// inside /usr/bin/perl because macOS lets only Apple's programs read Now
/// Playing. Now Playing holds one app, so Music and Spotify are also asked
/// directly through AppleScript (macOS asks once per app for Automation);
/// one paused through Now Playing reports "paused" there and is left to it.
/// Everything runs on a serial queue off the main thread; a slow or stalled
/// player never delays the pill.
final class MediaPauser: @unchecked Sendable {
    static let shared = MediaPauser()

    private struct Player {
        let bundleID: String
        let name: String
    }

    private let players = [
        Player(bundleID: "com.apple.Music", name: "Music"),
        Player(bundleID: "com.spotify.client", name: "Spotify"),
    ]
    private let queue = DispatchQueue(label: "softly.media", qos: .userInitiated)
    /// Names of the players this object paused; only touched on `queue`.
    private var paused: [String] = []
    /// The Now Playing app this object paused, by pid; only touched on `queue`.
    private var pausedNowPlaying: Int32 = 0

    func pause() {
        guard Settings.pauseMedia else { return }
        // Only apps that are already running are scripted, so nothing launches.
        let running = players.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
        queue.async { [self] in
            paused = []
            pausedNowPlaying = 0
            if let (word, pid) = nowPlaying("softly_np_pause"), word == "paused" { pausedNowPlaying = pid }
            for player in running where run("tell application \"\(player.name)\" to player state as text") == "playing" {
                _ = run("tell application \"\(player.name)\" to pause")
                paused.append(player.name)
            }
        }
    }

    /// `Softly --media-check`: pause, hold two seconds, resume, then quit.
    func check() {
        pause()
        queue.async { [self] in print("paused: \(paused), now playing pid \(pausedNowPlaying)"); fflush(stdout) }
        queue.asyncAfter(deadline: .now() + 2) { [self] in
            resume()
            queue.async { print("resumed"); fflush(stdout); exit(0) }
        }
    }

    func resume() {
        queue.async { [self] in
            let names = paused
            paused = []
            for name in names { _ = run("tell application \"\(name)\" to play") }
            if pausedNowPlaying > 0 { _ = nowPlaying("softly_np_resume", pid: pausedNowPlaying) }
            pausedNowPlaying = 0
        }
    }

    /// Loads the helper into perl and calls one of its two functions; its
    /// answer is a word and the Now Playing app's pid. nil when the helper is
    /// missing or perl fails (then only Music and Spotify are paused).
    private func nowPlaying(_ function: String, pid: Int32 = 0) -> (String, Int32)? {
        guard let library = Bundle.main.url(forResource: "libSoftlyNowPlaying", withExtension: "dylib"),
              FileManager.default.fileExists(atPath: "/usr/bin/perl") else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-MDynaLoader", "-e", """
            my $l = DynaLoader::dl_load_file($ARGV[0], 0) or exit 1;
            my $f = DynaLoader::dl_find_symbol($l, $ARGV[1]) or exit 1;
            DynaLoader::dl_install_xsub("main::np", $f); np();
            """, library.path, function]
        var environment = ProcessInfo.processInfo.environment
        environment["SOFTLY_NP_PID"] = String(pid)
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // The helper gives up on Now Playing after 2 s; perl gets 4 in all.
        let deadline = DispatchTime.now() + 4
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        if finished.wait(timeout: deadline) == .timedOut { process.terminate(); return nil }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let parts = text.split(separator: " ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 2, let id = Int32(parts[1]) else { return nil }
        return (parts[0], id)
    }

    private func run(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil ? result?.stringValue : nil
    }
}
