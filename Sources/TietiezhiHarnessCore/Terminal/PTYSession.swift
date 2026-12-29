import Darwin
import Foundation
import SwiftUI

public enum PTYSessionError: Error, LocalizedError, Sendable {
    case openPTYFailed(errnoValue: Int32)
    case spawnFailed(errnoValue: Int32)
    case alreadyStarted

    public var errorDescription: String? {
        switch self {
        case .openPTYFailed(let err):
            return "Failed to open pseudo-terminal (errno=\(err))."
        case .spawnFailed(let err):
            return "Failed to spawn PTY shell process (errno=\(err))."
        case .alreadyStarted:
            return "PTY session has already started."
        }
    }
}

public struct PTYSnapshot: Sendable {
    public var plainText: String
    public var plainLines: [String]
    public var attributedText: AttributedString
    public var isRunning: Bool
    public var exitCode: Int32?

    public init(
        plainText: String,
        plainLines: [String],
        attributedText: AttributedString,
        isRunning: Bool,
        exitCode: Int32?
    ) {
        self.plainText = plainText
        self.plainLines = plainLines
        self.attributedText = attributedText
        self.isRunning = isRunning
        self.exitCode = exitCode
    }
}

public enum PTYSessionEvent: Sendable {
    case output(chunk: String, snapshot: PTYSnapshot)
    case exited(exitCode: Int32, snapshot: PTYSnapshot)
}

public final class PTYSession: @unchecked Sendable {
    public let workspacePath: String
    public let shellPath: String
    public let shellArguments: [String]

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "com.tietiezhi.harness.pty.\(UUID().uuidString)")
    private var masterFD: Int32 = -1
    private var childPID: pid_t = 0
    private var readSource: DispatchSourceRead?
    private var procSource: DispatchSourceProcess?
    private var parser = ANSITextParser(maxLines: 4_000, maxCharacters: 50_000)
    private var pendingUTF8: [UInt8] = []
    private var _isRunning = false
    private var _exitCode: Int32?
    private var _hasStarted = false
    private var continuations: [UUID: AsyncStream<PTYSessionEvent>.Continuation] = [:]

    public init(
        workspacePath: String,
        shellPath: String = "/bin/zsh",
        shellArguments: [String] = ["-l"]
    ) {
        self.workspacePath = workspacePath
        self.shellPath = shellPath
        self.shellArguments = shellArguments
    }

    deinit {
        cleanupOnDeinit()
    }

    public var isRunning: Bool {
        lock.withLock { _isRunning }
    }

    public func snapshot() -> PTYSnapshot {
        lock.withLock {
            PTYSnapshot(
                plainText: parser.plainText,
                plainLines: parser.plainLines,
                attributedText: parser.makeAttributedString(),
                isRunning: _isRunning,
                exitCode: _exitCode
            )
        }
    }

    public func events() -> AsyncStream<PTYSessionEvent> {
        let id = UUID()
        return AsyncStream { continuation in
            lock.withLock {
                continuations[id] = continuation
            }
            continuation.onTermination = { [weak self] _ in
                self?.removeContinuation(id: id)
            }
        }
    }

    private func removeContinuation(id: UUID) {
        lock.withLock {
            _ = continuations.removeValue(forKey: id)
        }
    }

    public func start(cols: Int = 100, rows: Int = 30) throws {
        try lock.withLock {
            if _hasStarted { throw PTYSessionError.alreadyStarted }
            _hasStarted = true
        }

        var master: Int32 = -1
        var slave: Int32 = -1
        var winSize = winsize(
            ws_row: UInt16(max(4, rows)),
            ws_col: UInt16(max(20, cols)),
            ws_xpixel: 0,
            ws_ypixel: 0
        )

        guard Darwin.openpty(&master, &slave, nil, nil, &winSize) == 0 else {
            throw PTYSessionError.openPTYFailed(errnoValue: errno)
        }

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_adddup2(&fileActions, slave, STDIN_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, slave, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, slave, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, master)
        posix_spawn_file_actions_addclose(&fileActions, slave)

        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: workspacePath, isDirectory: &isDir), isDir.boolValue {
            posix_spawn_file_actions_addchdir_np(&fileActions, workspacePath)
        }

        var spawnAttrs: posix_spawnattr_t?
        posix_spawnattr_init(&spawnAttrs)
        defer { posix_spawnattr_destroy(&spawnAttrs) }
        posix_spawnattr_setflags(&spawnAttrs, Int16(POSIX_SPAWN_SETSID))

        let argvStrings = [shellPath] + shellArguments
        let cArgs = argvStrings.map { strdup($0) } + [nil]
        defer { for ptr in cArgs { if let ptr { free(ptr) } } }

        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        let envStrings = env.map { "\($0.key)=\($0.value)" }
        let cEnvs = envStrings.map { strdup($0) } + [nil]
        defer { for ptr in cEnvs { if let ptr { free(ptr) } } }

        var pid: pid_t = 0
        let status = posix_spawn(&pid, shellPath, &fileActions, &spawnAttrs, cArgs, cEnvs)
        // Immediately close slaveFD in parent so masterFD receives EOF when child exits!
        Darwin.close(slave)

        guard status == 0, pid > 0 else {
            Darwin.close(master)
            throw PTYSessionError.spawnFailed(errnoValue: status)
        }

        let flags = fcntl(master, F_GETFL)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)

        let readSrc = DispatchSource.makeReadSource(fileDescriptor: master, queue: queue)
        let procSrc = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)

        lock.withLock {
            masterFD = master
            childPID = pid
            _isRunning = true
            readSource = readSrc
            procSource = procSrc
        }

        readSrc.setEventHandler { [weak self] in
            guard let self else { return }
            var buffer = [UInt8](repeating: 0, count: 8192)
            while true {
                let n = Darwin.read(master, &buffer, buffer.count)
                if n > 0 {
                    let text = self.decodeChunkWithPendingUTF8(buffer[0..<n])
                    if !text.isEmpty {
                        self.handleOutputChunk(text)
                    }
                } else if n == 0 {
                    let tail = self.flushPendingUTF8()
                    if !tail.isEmpty {
                        self.handleOutputChunk(tail)
                    }
                    readSrc.cancel()
                    break
                } else {
                    if errno == EAGAIN || errno == EWOULDBLOCK { break }
                    let tail = self.flushPendingUTF8()
                    if !tail.isEmpty {
                        self.handleOutputChunk(tail)
                    }
                    readSrc.cancel()
                    break
                }
            }
        }
        readSrc.setCancelHandler { [weak self] in
            Darwin.close(master)
            self?.clearMasterFD()
        }
        readSrc.resume()

        procSrc.setEventHandler { [weak self] in
            var waitStatus: Int32 = 0
            _ = Darwin.waitpid(pid, &waitStatus, 0)
            let code: Int32
            if (waitStatus & 0x7f) == 0 {
                code = (waitStatus >> 8) & 0xff
            } else {
                code = 128 + (waitStatus & 0x7f)
            }
            procSrc.cancel()
            self?.handleProcessExit(code: code)
        }
        procSrc.resume()
    }

    public func sendInput(_ text: String) {
        guard let data = text.data(using: .utf8), !data.isEmpty else { return }
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            var pollRetries = 0
            while totalWritten < data.count {
                let fd = lock.withLock { _isRunning ? masterFD : -1 }
                guard fd >= 0 else { break }
                let written = Darwin.write(fd, base.advanced(by: totalWritten), data.count - totalWritten)
                if written > 0 {
                    totalWritten += written
                    pollRetries = 0
                } else if errno == EINTR {
                    continue
                } else if errno == EAGAIN || errno == EWOULDBLOCK {
                    pollRetries += 1
                    guard pollRetries <= 20 else { break }
                    var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    let ready = Darwin.poll(&pfd, 1, 50)
                    if ready < 0 && errno != EINTR { break }
                } else {
                    break
                }
            }
        }
    }

    public func resize(cols: Int, rows: Int) {
        let fd = lock.withLock { _isRunning ? masterFD : -1 }
        guard fd >= 0 else { return }
        var winSize = winsize(
            ws_row: UInt16(max(4, rows)),
            ws_col: UInt16(max(20, cols)),
            ws_xpixel: 0,
            ws_ypixel: 0
        )
        _ = Darwin.ioctl(fd, TIOCSWINSZ, &winSize)
    }

    public func clearScrollback() {
        let snap: PTYSnapshot = lock.withLock {
            parser.reset()
            return PTYSnapshot(
                plainText: parser.plainText,
                plainLines: parser.plainLines,
                attributedText: parser.makeAttributedString(),
                isRunning: _isRunning,
                exitCode: _exitCode
            )
        }
        broadcast(.output(chunk: "", snapshot: snap))
    }

    public func terminate() {
        let pid = lock.withLock { () -> pid_t in
            _isRunning = false
            return childPID
        }

        if pid > 0 {
            _ = Darwin.kill(-pid, SIGHUP)
            _ = Darwin.kill(pid, SIGTERM)
        }
    }

    private func cleanupOnDeinit() {
        let (pid, rSrc, pSrc) = lock.withLock { () -> (pid_t, DispatchSourceRead?, DispatchSourceProcess?) in
            let currentPID = childPID
            let r = readSource
            let p = procSource
            readSource = nil
            procSource = nil
            childPID = 0
            _isRunning = false
            return (currentPID, r, p)
        }

        if pid > 0 {
            _ = Darwin.kill(-pid, SIGHUP)
            _ = Darwin.kill(pid, SIGKILL)
            var status: Int32 = 0
            _ = Darwin.waitpid(pid, &status, WNOHANG)
        }
        rSrc?.cancel()
        pSrc?.cancel()
    }

    private func decodeChunkWithPendingUTF8(_ newBytes: ArraySlice<UInt8>) -> String {
        lock.withLock {
            var combined = pendingUTF8
            combined.append(contentsOf: newBytes)
            pendingUTF8.removeAll(keepingCapacity: true)
            guard !combined.isEmpty else { return "" }

            let searchStart = max(0, combined.count - 3)
            var splitIndex = combined.count
            var idx = combined.count - 1
            while idx >= searchStart {
                let byte = combined[idx]
                if (byte & 0xC0) != 0x80 {
                    let expectedLen: Int
                    if (byte & 0x80) == 0 {
                        expectedLen = 1
                    } else if (byte & 0xE0) == 0xC0 {
                        expectedLen = 2
                    } else if (byte & 0xF0) == 0xE0 {
                        expectedLen = 3
                    } else if (byte & 0xF8) == 0xF0 {
                        expectedLen = 4
                    } else {
                        expectedLen = 1
                    }
                    if combined.count - idx < expectedLen {
                        splitIndex = idx
                    }
                    break
                }
                if idx == 0 { break }
                idx -= 1
            }

            if splitIndex < combined.count {
                pendingUTF8 = Array(combined[splitIndex...])
            }
            return String(decoding: combined[0..<splitIndex], as: UTF8.self)
        }
    }

    private func flushPendingUTF8() -> String {
        lock.withLock {
            guard !pendingUTF8.isEmpty else { return "" }
            let text = String(decoding: pendingUTF8, as: UTF8.self)
            pendingUTF8.removeAll()
            return text
        }
    }

    private func handleOutputChunk(_ chunk: String) {
        let snap: PTYSnapshot = lock.withLock {
            parser.append(chunk)
            return PTYSnapshot(
                plainText: parser.plainText,
                plainLines: parser.plainLines,
                attributedText: parser.makeAttributedString(),
                isRunning: _isRunning,
                exitCode: _exitCode
            )
        }
        broadcast(.output(chunk: chunk, snapshot: snap))
    }

    private func handleProcessExit(code: Int32) {
        let snap: PTYSnapshot = lock.withLock {
            _isRunning = false
            _exitCode = code
            childPID = 0
            return PTYSnapshot(
                plainText: parser.plainText,
                plainLines: parser.plainLines,
                attributedText: parser.makeAttributedString(),
                isRunning: false,
                exitCode: code
            )
        }
        broadcast(.exited(exitCode: code, snapshot: snap))
        let activeContinuations = lock.withLock { () -> [AsyncStream<PTYSessionEvent>.Continuation] in
            let all = Array(continuations.values)
            continuations.removeAll()
            return all
        }
        for cont in activeContinuations {
            cont.finish()
        }
    }

    private func clearMasterFD() {
        lock.withLock {
            masterFD = -1
        }
    }

    private func broadcast(_ event: PTYSessionEvent) {
        let targets = lock.withLock { Array(continuations.values) }
        for cont in targets {
            cont.yield(event)
        }
    }
}
