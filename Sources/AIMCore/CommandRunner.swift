import Foundation
import Darwin

public struct CommandResult: Equatable, Sendable {
    public var exitCode: Int32
    public var stdout: String
    public var stderr: String
    public var timedOut: Bool
    public var launchError: String?

    public init(exitCode: Int32, stdout: String, stderr: String, timedOut: Bool = false, launchError: String? = nil) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
        self.launchError = launchError
    }

    public var succeeded: Bool {
        launchError == nil && !timedOut && exitCode == 0
    }
}

public protocol CommandRunning: Sendable {
    func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        currentDirectory: String?,
        environment: [String: String]
    ) async -> CommandResult

    func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult
}

public extension CommandRunning {
    func run(executable: String, arguments: [String], timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
        await run(executable: executable, arguments: arguments, timeout: timeout, currentDirectory: currentDirectory, environment: [:])
    }
}

private final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T

    init(_ value: T) {
        self.value = value
    }

    func get() -> T {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func set(_ next: T) {
        lock.lock(); defer { lock.unlock() }
        value = next
    }
}

public final class ProcessCommandRunner: CommandRunning, @unchecked Sendable {
    public init() {}

    public func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        currentDirectory: String?,
        environment: [String: String] = [:]
    ) async -> CommandResult {
        guard let resolved = resolve(executable) else {
            return CommandResult(exitCode: 127, stdout: "", stderr: "", launchError: "\(executable) introuvable")
        }
        return await launch(
            executable: resolved,
            arguments: arguments,
            timeout: timeout,
            currentDirectory: currentDirectory,
            extraEnvironment: environment
        )
    }

    public func runShell(_ command: String, timeout: TimeInterval, currentDirectory: String?) async -> CommandResult {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CommandResult(exitCode: 64, stdout: "", stderr: "commande vide", launchError: "commande vide")
        }
        return await launch(
            executable: "/bin/zsh",
            arguments: ["-lc", trimmed],
            timeout: timeout,
            currentDirectory: currentDirectory,
            extraEnvironment: [:]
        )
    }

    private func launch(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        currentDirectory: String?,
        extraEnvironment: [String: String]
    ) async -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let currentDirectory {
            process.currentDirectoryURL = URL(fileURLWithPath: currentDirectory)
        }
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let defaultPath = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existing = env["PATH"], !existing.isEmpty {
            env["PATH"] = "\(home)/.local/bin:" + existing + ":" + defaultPath
        } else {
            env["PATH"] = defaultPath
        }
        for (k, v) in extraEnvironment {
            env[k] = v
        }
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice

        let outBox = LockedBox(Data())
        let errBox = LockedBox(Data())
        let timedOutBox = LockedBox(false)
        let readGroup = DispatchGroup()

        let didExit: Bool = await withCheckedContinuation { continuation in
            let resumed = LockedBox(false)
            let resumeOnce: @Sendable (Bool) -> Void = { value in
                if !resumed.get() {
                    resumed.set(true)
                    continuation.resume(returning: value)
                }
            }

            process.terminationHandler = { _ in
                resumeOnce(true)
            }

            do {
                try process.run()
            } catch {
                errBox.set(Data(error.localizedDescription.utf8))
                resumeOnce(false)
                return
            }

            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                outBox.set(stdoutPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }
            readGroup.enter()
            DispatchQueue.global(qos: .utility).async {
                errBox.set(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                readGroup.leave()
            }

            let limitNs = UInt64(max(0.2, timeout) * 1_000_000_000)
            Task.detached {
                try? await Task.sleep(nanoseconds: limitNs)
                guard process.isRunning else { return }
                timedOutBox.set(true)
                process.terminate()
                try? await Task.sleep(nanoseconds: 250_000_000)
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
                resumeOnce(true)
            }
        }

        if !didExit {
            let errText = String(decoding: errBox.get(), as: UTF8.self)
            return CommandResult(exitCode: 127, stdout: "", stderr: "", launchError: errText)
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let done = LockedBox(false)
            readGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
                if !done.get() {
                    done.set(true)
                    cont.resume()
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
                if !done.get() {
                    done.set(true)
                    cont.resume()
                }
            }
        }

        let out = String(decoding: outBox.get().prefix(2_000_000), as: UTF8.self)
        let err = String(decoding: errBox.get().prefix(200_000), as: UTF8.self)
        let exitStatus: Int32 = process.isRunning ? -1 : process.terminationStatus
        return CommandResult(
            exitCode: exitStatus,
            stdout: out,
            stderr: err,
            timedOut: timedOutBox.get(),
            launchError: nil
        )
    }

    private func resolve(_ name: String) -> String? {
        if name.contains("/") {
            return FileManager.default.isExecutableFile(atPath: name) ? name : nil
        }
        let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/local/bin"
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var directories = ["\(home)/.local/bin"]
        directories.append(contentsOf: path.split(separator: ":").map(String.init))
        directories.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.npm-global/bin",
            "\(home)/bin"
        ])
        var seen = Set<String>()
        for directory in directories where seen.insert(directory).inserted {
            let candidate = (directory as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}

public struct HTTPResponse: Equatable, Sendable {
    public var status: Int
    public var body: Data
    public var error: String?
    public var headers: [String: String]

    public init(status: Int, body: Data, error: String? = nil, headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.error = error
        self.headers = headers
    }

    public func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

public protocol HTTPFetching: Sendable {
    func get(url: URL, headers: [String: String], timeout: TimeInterval) async -> HTTPResponse
    func post(url: URL, headers: [String: String], body: Data, timeout: TimeInterval) async -> HTTPResponse
}

public extension HTTPFetching {
    func post(url: URL, headers: [String: String], body: Data, timeout: TimeInterval) async -> HTTPResponse {
        HTTPResponse(status: 0, body: Data(), error: "POST non pris en charge")
    }
}

public final class URLSessionHTTP: HTTPFetching, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func get(url: URL, headers: [String: String], timeout: TimeInterval) async -> HTTPResponse {
        await send(method: "GET", url: url, headers: headers, body: nil, timeout: timeout)
    }

    public func post(url: URL, headers: [String: String], body: Data, timeout: TimeInterval) async -> HTTPResponse {
        await send(method: "POST", url: url, headers: headers, body: body, timeout: timeout)
    }

    private func send(method: String, url: URL, headers: [String: String], body: Data?, timeout: TimeInterval) async -> HTTPResponse {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.httpBody = body
        request.cachePolicy = .reloadIgnoringLocalCacheData
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        do {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            var responseHeaders: [String: String] = [:]
            if let all = http?.allHeaderFields {
                for (k, v) in all {
                    responseHeaders[String(describing: k)] = String(describing: v)
                }
            }
            return HTTPResponse(status: http?.statusCode ?? 0, body: data, error: nil, headers: responseHeaders)
        } catch {
            return HTTPResponse(status: 0, body: Data(), error: error.localizedDescription)
        }
    }
}
