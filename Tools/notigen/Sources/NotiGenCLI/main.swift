import Foundation
import Darwin
import NotiGenCore

private let version = "0.1.0"
private let senderName = "NotiGen Default"
private let senderBundleID = "dev.notigen.sender.default"

private struct OutputError: Encodable {
    let success = false
    let code: Int32
    let error: String
}

private func usage() -> String {
    """
    NotiGen \(version)

    Usage:
      notigen doctor [--json]
      notigen sender authorize --sender default [--json]
      notigen send [--sender default] [--title TEXT] [--subtitle TEXT] [--body TEXT]
                   [--id ID] [--thread ID] [--sound none|default] [--json]
      notigen batch [--count N] [--interval-ms N] [--sender default]
                    [--grouping unique|shared|none] [--prefix TEXT] [--thread ID]
                    [--output PATH] [--force] [--json]
      notigen --help
      notigen --version

    A successful send means macOS accepted the request. It does not guarantee
    that a banner appeared or that the notification remains in Notification Center.
    """
}

private func batchUsage() -> String {
    """
    Usage:
      notigen batch [--count N] [--interval-ms N] [--sender default]
                    [--grouping unique|shared|none] [--prefix TEXT] [--thread ID]
                    [--output PATH] [--force] [--json]

    Defaults: count 10, interval 100 ms, sender default, grouping unique.
    Counts above 100 require --force. The hard limit is 1000.
    A manifest is written to notigen-run-<run-id>.json unless --output is set.
    """
}

private final class BatchCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var signalSource: DispatchSourceSignal?

    func install() {
        _ = signal(SIGINT, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        source.setEventHandler { [weak self] in self?.setCancelled() }
        signalSource = source
        source.resume()
    }

    func isCancelled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    private func setCancelled() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

private func emitError(_ error: CLIError, json: Bool) {
    if json, let data = try? JSONEncoder().encode(OutputError(code: error.exitCode, error: error.message)),
       let text = String(data: data, encoding: .utf8) {
        FileHandle.standardOutput.write(Data((text + "\n").utf8))
    } else {
        FileHandle.standardError.write(Data("notigen: \(error.message)\n".utf8))
    }
}

private func emitResponse(_ response: WorkerResponse, json: Bool) {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(response) {
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        return
    }
    print("Sender: \(response.appName) (\(response.bundleIdentifier))")
    print("App: \(response.appPath)")
    print("macOS: \(response.macOSVersion)")
    print("Notification authorization: \(response.authorizationStatus)")
    print(response.message)
    if let id = response.requestIdentifier {
        print("Request ID: \(id)")
    }
}

private func workerAppURL() throws -> URL {
    let executable = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    let app = executable.deletingLastPathComponent().appendingPathComponent("NotiGen Default.app", isDirectory: true)
    guard FileManager.default.fileExists(atPath: app.appendingPathComponent("Contents/Info.plist").path) else {
        throw CLIError(ExitCode.unavailable, "sender app not found at \(app.path); rebuild with Tools/notigen/build.sh")
    }
    return app
}

private func callWorker(_ request: WorkerRequest) throws -> WorkerResponse {
    let app = try workerAppURL()
    let exchange = FileManager.default.temporaryDirectory
        .appendingPathComponent("notigen-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: exchange, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: exchange) }

    let requestURL = exchange.appendingPathComponent("request.json")
    let responseURL = exchange.appendingPathComponent("response.json")
    let encoder = JSONEncoder()
    try encoder.encode(request).write(to: requestURL, options: .atomic)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-n", "-W", app.path, "--args", requestURL.path, responseURL.path]
    do {
        try process.run()
        process.waitUntilExit()
    } catch {
        throw CLIError(ExitCode.unavailable, "could not launch sender app: \(error.localizedDescription)")
    }

    guard process.terminationStatus == 0 else {
        throw CLIError(ExitCode.unavailable, "sender app launch failed (open exited \(process.terminationStatus))")
    }
    guard let data = try? Data(contentsOf: responseURL) else {
        throw CLIError(ExitCode.internalError, "sender app exited without returning a result")
    }
    do {
        return try JSONDecoder().decode(WorkerResponse.self, from: data)
    } catch {
        throw CLIError(ExitCode.internalError, "sender app returned an invalid result: \(error.localizedDescription)")
    }
}

private func timestampUTC() -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: Date())
}

private func batchOutputURL(path: String?, runID: String) throws -> URL {
    let requestedPath = path ?? "notigen-run-\(runID).json"
    let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let url = URL(fileURLWithPath: requestedPath, relativeTo: currentDirectory).standardizedFileURL
    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) {
        throw CLIError(ExitCode.invalidUsage, "manifest output already exists: \(url.path)")
    }
    let parent = url.deletingLastPathComponent()
    guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory),
          isDirectory.boolValue,
          FileManager.default.isWritableFile(atPath: parent.path) else {
        throw CLIError(ExitCode.invalidUsage, "manifest output directory does not exist or is not writable: \(parent.path)")
    }
    return url
}

private func encodeManifest(_ manifest: BatchManifest) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(manifest)
}

private func runBatch(_ args: [String], json: Bool) throws -> Int32 {
    let forceFlags = args.filter { $0 == "--force" }.count
    guard forceFlags <= 1 else { throw CLIError(ExitCode.invalidUsage, "--force may only be used once") }
    let values = args.filter { $0 != "--force" }
    let options = try parseOptions(values, allowed: [
        "--count", "--interval-ms", "--sender", "--grouping", "--prefix", "--thread", "--output"
    ])
    func integer(_ key: String, default defaultValue: Int) throws -> Int {
        guard let value = options[key] else { return defaultValue }
        guard let number = Int(value) else {
            throw CLIError(ExitCode.invalidUsage, "\(key) must be a whole number")
        }
        return number
    }
    let grouping: BatchGrouping
    switch options["--grouping"] ?? "unique" {
    case "unique": grouping = .unique
    case "shared": grouping = .shared
    case "none": grouping = .none
    default: throw CLIError(ExitCode.invalidUsage, "--grouping must be unique, shared, or none")
    }
    let batchOptions = BatchOptions(
        count: try integer("--count", default: 10),
        intervalMilliseconds: try integer("--interval-ms", default: 100),
        sender: options["--sender"] ?? "default",
        grouping: grouping,
        prefix: options["--prefix"] ?? "Dismissal test",
        thread: options["--thread"],
        force: forceFlags == 1
    )
    let plan = try BatchPlan(options: batchOptions)
    let outputURL = try batchOutputURL(path: options["--output"], runID: plan.runID)
    let cancellation = BatchCancellation()
    cancellation.install()

    let manifest = BatchExecutor.execute(
        plan: plan,
        senderBundleIdentifier: senderBundleID,
        utcNow: timestampUTC,
        monotonicNow: { DispatchTime.now().uptimeNanoseconds },
        wait: { interval in
            let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(interval) * 1_000_000
            while DispatchTime.now().uptimeNanoseconds < deadline && !cancellation.isCancelled() {
                Thread.sleep(forTimeInterval: 0.01)
            }
        },
        isCancelled: cancellation.isCancelled,
        submit: { item in
            do {
                let result = try callWorker(WorkerRequest(operation: .send, payload: item.payload))
                return BatchSubmission(
                    apiAccepted: result.apiAccepted ?? result.success,
                    message: result.message,
                    apiSubmittedAtUTC: result.apiSubmittedAtUTC,
                    apiSubmittedMonotonicNanoseconds: result.apiSubmittedMonotonicNanoseconds,
                    requestCallbackDurationMilliseconds: result.requestCallbackDurationMilliseconds
                )
            } catch let error as CLIError {
                return BatchSubmission(apiAccepted: false, message: error.message)
            } catch {
                return BatchSubmission(apiAccepted: false, message: error.localizedDescription)
            }
        }
    )

    let manifestData = try encodeManifest(manifest)
    do {
        try manifestData.write(to: outputURL, options: .atomic)
    } catch {
        if json {
            FileHandle.standardOutput.write(manifestData)
            FileHandle.standardOutput.write(Data("\n".utf8))
        }
        FileHandle.standardError.write(Data("notigen: could not write run manifest at \(outputURL.path): \(error.localizedDescription)\n".utf8))
        return ExitCode.internalError
    }

    if json {
        FileHandle.standardOutput.write(manifestData)
        FileHandle.standardOutput.write(Data("\n".utf8))
    } else {
        print("Run ID: \(manifest.runID)")
        print("Status: \(manifest.status.rawValue)")
        print("API accepted: \(manifest.acceptedCount)/\(manifest.requestedCount)")
        print("Item errors: \(manifest.errorCount)")
        print("Manifest: \(outputURL.path)")
        for item in manifest.items where !item.apiAccepted {
            FileHandle.standardError.write(Data("item \(item.sequence) (\(item.requestIdentifier)): \(item.message)\n".utf8))
        }
    }
    return manifest.status == .completed ? ExitCode.success : ExitCode.partialBatch
}

private func parseOptions(_ args: [String], allowed: Set<String>) throws -> [String: String] {
    var options: [String: String] = [:]
    var index = 0
    while index < args.count {
        let key = args[index]
        guard allowed.contains(key) else {
            throw CLIError(ExitCode.invalidUsage, "unknown option '\(key)'")
        }
        guard options[key] == nil else {
            throw CLIError(ExitCode.invalidUsage, "option '\(key)' was provided more than once")
        }
        guard index + 1 < args.count, !args[index + 1].hasPrefix("--") else {
            throw CLIError(ExitCode.invalidUsage, "option '\(key)' requires a value")
        }
        options[key] = args[index + 1]
        index += 2
    }
    return options
}

private func validatedText(_ value: String?, name: String, maxLength: Int) throws -> String {
    let text = value ?? ""
    guard text.count <= maxLength else {
        throw CLIError(ExitCode.invalidUsage, "\(name) exceeds the \(maxLength)-character limit")
    }
    guard !text.unicodeScalars.contains(where: { $0.value == 0 }) else {
        throw CLIError(ExitCode.invalidUsage, "\(name) must not contain a NUL character")
    }
    return text
}

private func run(_ rawArgs: [String]) -> Int32 {
    var args = rawArgs
    let json = args.contains("--json")
    args.removeAll(where: { $0 == "--json" })
    if args.isEmpty || args == ["--help"] || args == ["-h"] {
        print(usage())
        return ExitCode.success
    }
    if args == ["--version"] || args == ["-V"] {
        print(version)
        return ExitCode.success
    }

    do {
        if args[0] == "batch" {
            if Array(args.dropFirst()) == ["--help"] {
                print(batchUsage())
                return ExitCode.success
            }
            return try runBatch(Array(args.dropFirst()), json: json)
        }
        let response: WorkerResponse
        switch args[0] {
        case "doctor":
            guard args.count == 1 else { throw CLIError(ExitCode.invalidUsage, "doctor does not accept positional arguments") }
            response = try callWorker(WorkerRequest(operation: .status))
        case "sender":
            guard args.count >= 2, args[1] == "authorize" else {
                throw CLIError(ExitCode.invalidUsage, "expected 'sender authorize --sender default'")
            }
            let options = try parseOptions(Array(args.dropFirst(2)), allowed: ["--sender"])
            guard options["--sender"] == "default" else {
                throw CLIError(ExitCode.invalidUsage, "--sender must be 'default'")
            }
            response = try callWorker(WorkerRequest(operation: .authorize))
        case "send":
            let options = try parseOptions(Array(args.dropFirst()), allowed: [
                "--sender", "--title", "--subtitle", "--body", "--id", "--thread", "--sound"
            ])
            if let sender = options["--sender"], sender != "default" {
                throw CLIError(ExitCode.invalidUsage, "only sender 'default' is available in Milestone 1")
            }
            let title = try validatedText(options["--title"], name: "title", maxLength: 256)
            let subtitle = try validatedText(options["--subtitle"], name: "subtitle", maxLength: 256)
            let body = try validatedText(options["--body"], name: "body", maxLength: 4096)
            guard !title.isEmpty || !subtitle.isEmpty || !body.isEmpty else {
                throw CLIError(ExitCode.invalidUsage, "provide at least one non-empty field: --title, --subtitle, or --body")
            }
            let id = try validatedText(options["--id"] ?? "notigen.\(UUID().uuidString.lowercased())", name: "id", maxLength: 256)
            guard !id.isEmpty else { throw CLIError(ExitCode.invalidUsage, "--id must not be empty") }
            let thread = try validatedText(options["--thread"], name: "thread", maxLength: 256)
            let sound = options["--sound"] ?? "none"
            guard ["none", "default"].contains(sound) else {
                throw CLIError(ExitCode.invalidUsage, "--sound must be 'none' or 'default'")
            }
            let payload = NotificationPayload(title: title, subtitle: subtitle, body: body,
                                              identifier: id, threadIdentifier: thread, sound: sound)
            response = try callWorker(WorkerRequest(operation: .send, payload: payload))
        default:
            throw CLIError(ExitCode.invalidUsage, "unknown command '\(args[0])'; use --help")
        }
        emitResponse(response, json: json)
        return response.success ? ExitCode.success : (response.failureExitCode ?? ExitCode.internalError)
    } catch let error as CLIError {
        emitError(error, json: json)
        return error.exitCode
    } catch {
        emitError(CLIError(ExitCode.internalError, error.localizedDescription), json: json)
        return ExitCode.internalError
    }
}

exit(run(Array(CommandLine.arguments.dropFirst())))
