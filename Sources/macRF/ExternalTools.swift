import Foundation

/// Where the optional helper decoders live. These tools own the radio while
/// they run; macRF stops its own stream before starting one, and nothing is
/// shown from them unless the child process actually prints it.
///
/// The subprocess itself is `ExternalDecoderSession` in SDRKit, which the test
/// suite drives with stub executables.
struct ExternalToolSettings: Codable {
    var rtl433Path: String = "/opt/homebrew/bin/rtl_433"
    var aisCatcherPath: String = "/opt/homebrew/bin/AIS-catcher"

    private static let defaultsKey = "macrf.external-tools"

    static let rtl433Install = "brew install rtl_433"
    static let aisCatcherInstall = "brew install aiscatcher"

    static func load() -> ExternalToolSettings {
        var settings: ExternalToolSettings
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let stored = try? JSONDecoder().decode(ExternalToolSettings.self, from: data) {
            settings = stored
        } else {
            settings = ExternalToolSettings()
        }
        // Do not assume a Homebrew prefix: look on PATH and the usual prefixes
        // when the configured path is not executable.
        if !settings.isInstalled(settings.rtl433Path),
           let found = discover("rtl_433") {
            settings.rtl433Path = found
        }
        if !settings.isInstalled(settings.aisCatcherPath),
           let found = discover("AIS-catcher") {
            settings.aisCatcherPath = found
        }
        return settings
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    func isInstalled(_ path: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: path)
    }

    /// Finds an executable by name in PATH and the common package-manager
    /// prefixes, so an Intel Mac or a custom prefix works without settings.
    static func discover(_ name: String) -> String? {
        let manager = FileManager.default
        var candidates: [String] = []
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates += path.split(separator: ":").map { "\($0)/\(name)" }
        }
        candidates += ["/opt/homebrew/bin/\(name)",
                       "/usr/local/bin/\(name)",
                       "/opt/local/bin/\(name)",
                       "/usr/bin/\(name)"]
        return candidates.first { manager.isExecutableFile(atPath: $0) }
    }

    /// The banner line listing the inputs this binary was compiled with:
    /// "rtl_433 version … inputs file rtl_tcp RTL-SDR with TLS".
    static func banner(at path: String) -> String {
        guard let output = capturedOutput(path: path, arguments: ["-h"]) else { return "" }
        return output
            .split(separator: "\n")
            .map(String.init)
            .first { $0.contains("inputs") } ?? ""
    }

    private static func capturedOutput(path: String, arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return nil
        }
        // The parent must release its own write end, otherwise the read below
        // never sees EOF and blocks the calling thread forever.
        pipe.fileHandleForWriting.closeFile()
        // A helper on a sleeping or slow volume can stall before main(), so a
        // banner read never waits forever for the child to exit.
        let deadline = Date().addingTimeInterval(3)
        while process.isRunning && Date() < deadline { usleep(10_000) }
        if process.isRunning {
            process.terminate()
            usleep(200_000)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        // Read after the child is gone, so the write ends are closed.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// AIS-catcher's SoapySDR input opens the first Soapy device it can claim.
    func aisCatcherArguments(frequency: Double) -> [String] {
        ["-d", "soapysdr",
         "-a", String(format: "%.0f", frequency),
         "-n", "0",
         "-q"]
    }
}
