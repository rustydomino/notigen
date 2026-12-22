import Foundation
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
      notigen --help
      notigen --version

    A successful send means macOS accepted the request. It does not guarantee
    that a banner appeared or that the notification remains in Notification Center.
    """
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
