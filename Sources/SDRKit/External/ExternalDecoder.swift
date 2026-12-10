import Foundation

/// The outcome of one helper-decoder run. `errorMessage` is the exact text the
/// app shows the operator, so tests can assert what the UI exposes.
public struct ExternalDecoderResult: Equatable {
    public var toolName: String
    public var wasLaunched: Bool
    public var exitStatus: Int32
    public var messages: [DecodedMessage]
    public var stdoutLines: [String]
    public var stderrLines: [String]
    public var errorMessage: String?
    public var wasStoppedByUser: Bool
}

/// Runs an external decoder as a real child process, parses its stdout into the
/// unified feed, and reports its stderr and exit status verbatim. Nothing is
/// synthesized: a missing tool or a failing child yields an error message and
/// zero messages.
///
/// The app and its tests use this same type, so the tested behaviour is the
/// shipped behaviour.
public final class ExternalDecoderSession {
    public struct Configuration {
        public var toolName: String
        public var path: String
        public var arguments: [String]
        public var installCommand: String
        /// Returns a message for a stdout line, or nil when the line is just
        /// tool chatter (version banners, progress lines).
        public var parse: (String) -> DecodedMessage?

        public init(toolName: String,
                    path: String,
                    arguments: [String],
                    installCommand: String,
                    parse: @escaping (String) -> DecodedMessage?) {
            self.toolName = toolName
            self.path = path
            self.arguments = arguments
            self.installCommand = installCommand
            self.parse = parse
        }
    }

    public var onMessage: ((DecodedMessage) -> Void)?
    /// Every stdout line the child prints, before parsing. Callers that need
    /// more than the unified feed (the ISM device table) parse it themselves.
    public var onLine: ((String) -> Void)?
    public var onStdout: ((String) -> Void)?
    public var onStderr: ((String) -> Void)?
    public var onFinish: ((ExternalDecoderResult) -> Void)?

    private let configuration: Configuration
    /// `nil` delivers callbacks inline on the pipe/termination threads, which is
    /// what tests want; the app passes `.main`.
    private let callbackQueue: DispatchQueue?

    private struct LineBuffer {
        private var bytes: [UInt8] = []

        mutating func append(_ chunk: Data) -> [String] {
            bytes.append(contentsOf: chunk)
            var lines: [String] = []
            while let index = bytes.firstIndex(of: 0x0A) {
                let slice = Array(bytes[..<index])
                bytes.removeFirst(index + 1)
                var line = String(decoding: slice, as: UTF8.self)
                if line.hasSuffix("\r") { line.removeLast() }
                lines.append(line)
            }
            return lines
        }

        mutating func flush() -> String? {
            let tail = String(decoding: bytes, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            bytes.removeAll(keepingCapacity: false)
            return tail.isEmpty ? nil : tail
        }
    }

    private let lock = NSLock()
    private var process: Process?
    private var openStreams = 0
    private var terminationStatus: Int32?
    private var messages: [DecodedMessage] = []
    private var stdoutLines: [String] = []
    private var stderrLines: [String] = []
    private var finished = false
    private var requestedStop = false

    public init(configuration: Configuration, callbackQueue: DispatchQueue? = .main) {
        self.configuration = configuration
        self.callbackQueue = callbackQueue
    }

    public var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return process?.isRunning ?? false
    }

    /// Returns false when the tool could not be launched; `onFinish` is still
    /// called with the user-facing explanation.
    @discardableResult
    public func start() -> Bool {
        let executable = FileManager.default.isExecutableFile(atPath: configuration.path)
        guard executable else {
            complete(wasLaunched: false,
                     status: -1,
                     error: missingToolMessage())
            return false
        }

        let child = Process()
        child.executableURL = URL(fileURLWithPath: configuration.path)
        child.arguments = configuration.arguments
        let outPipe = Pipe()
        let errPipe = Pipe()
        child.standardOutput = outPipe
        child.standardError = errPipe
        child.standardInput = FileHandle.nullDevice

        // Drain both pipes on their own queues. A readability handler can lose
        // output when a short-lived child exits before the handler runs, which
        // is exactly the case where a one-line decoder result would vanish.
        pump(outPipe.fileHandleForReading, isStderr: false)
        pump(errPipe.fileHandleForReading, isStderr: true)

        child.terminationHandler = { [weak self] finishedProcess in
            guard let self else { return }
            self.lock.lock()
            self.terminationStatus = finishedProcess.terminationStatus
            self.lock.unlock()
            self.maybeComplete()
        }

        do {
            try child.run()
        } catch {
            complete(wasLaunched: false,
                     status: -1,
                     error: "\(configuration.toolName) could not start: \(error.localizedDescription)")
            return false
        }

        lock.lock()
        process = child
        lock.unlock()
        return true
    }

    /// Stops the child on the operator's request; a deliberate stop is not
    /// reported as a tool failure.
    public func stop() {
        lock.lock()
        requestedStop = true
        let running = process
        lock.unlock()
        running?.terminate()
    }

    // MARK: - Drain and completion barrier

    private func pump(_ handle: FileHandle, isStderr: Bool) {
        lock.lock()
        openStreams += 1
        lock.unlock()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var buffer = LineBuffer()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                for line in buffer.append(chunk) {
                    if isStderr { self?.ingestStderr(line) } else { self?.ingestStdout(line) }
                }
            }
            if let tail = buffer.flush() {
                if isStderr { self?.ingestStderr(tail) } else { self?.ingestStdout(tail) }
            }
            self?.streamClosed()
        }
    }

    private func streamClosed() {
        lock.lock()
        openStreams -= 1
        lock.unlock()
        maybeComplete()
    }

    /// Completes only after the child has exited and both pipes have reached
    /// EOF, so the reported feed includes every line the child printed.
    private func maybeComplete() {
        lock.lock()
        let status = terminationStatus
        let ready = status != nil && openStreams == 0
        let stopped = requestedStop
        lock.unlock()

        guard let status, ready else { return }
        complete(wasLaunched: true,
                 status: status,
                 error: stopped || status == 0 ? nil : failureMessage(status: status))
    }

    // MARK: - Ingestion

    private func ingestStdout(_ line: String) {
        guard !line.isEmpty else { return }
        let message = configuration.parse(line)
        lock.lock()
        if let message {
            messages.append(message)
        } else {
            stdoutLines.append(line)
        }
        lock.unlock()

        deliver {
            self.onLine?(line)
            if let message { self.onMessage?(message) } else { self.onStdout?(line) }
        }
    }

    private func ingestStderr(_ line: String) {
        guard !line.isEmpty else { return }
        lock.lock()
        stderrLines.append(line)
        lock.unlock()
        deliver { self.onStderr?(line) }
    }

    // MARK: - Completion

    private func complete(wasLaunched: Bool, status: Int32, error: String?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let collectedMessages = messages
        let collectedStdout = stdoutLines
        let collectedStderr = stderrLines
        let stopped = requestedStop
        process = nil
        lock.unlock()

        let result = ExternalDecoderResult(toolName: configuration.toolName,
                                           wasLaunched: wasLaunched,
                                           exitStatus: status,
                                           messages: collectedMessages,
                                           stdoutLines: collectedStdout,
                                           stderrLines: collectedStderr,
                                           errorMessage: error,
                                           wasStoppedByUser: stopped)
        deliver { self.onFinish?(result) }
    }

    private func missingToolMessage() -> String {
        "\(configuration.toolName) was not found at \(configuration.path).\nInstall it with: \(configuration.installCommand)"
    }

    private func failureMessage(status: Int32) -> String {
        let detail: String
        let stderr = lock.withLock { stderrLines }
        if stderr.isEmpty {
            detail = "It printed nothing on stderr."
        } else {
            detail = stderr.joined(separator: "\n")
        }
        return "\(configuration.toolName) exited with status \(status).\n\(detail)"
    }

    private func deliver(_ block: @escaping () -> Void) {
        if let queue = callbackQueue {
            queue.async(execute: block)
        } else {
            block()
        }
    }
}

private extension NSLock {
    func withLock<T>(_ body: () -> T) -> T {
        lock()
        defer { unlock() }
        return body()
    }
}


