import AppKit
import Foundation
import Darwin
import NotiGenCore

private let version = "0.1.0"
private struct OutputError: Encodable {
    let success = false
    let code: Int32
    let error: String
}

private struct SenderStatusEntry: Encodable {
    let key: String
    let displayName: String
    let bundleIdentifier: String
    let authorizationStatus: String
    let alertSetting: String?
    let alertStyle: String?
    let notificationCenterSetting: String?
    let error: String?
}

private struct OwnedNotification: Encodable {
    let sender: String
    let senderDisplayName: String
    let bundleIdentifier: String
    let identifier: String
    let state: String
    let title: String
    let subtitle: String
    let body: String
    let threadIdentifier: String
}

private struct NotificationCounts: Encodable {
    let total: Int
    let delivered: Int
    let pending: Int
    let other: Int
}

private struct NotificationListSummary: Encodable {
    let total: Int
    let delivered: Int
    let pending: Int
    let other: Int
    let bySender: [String: NotificationCounts]
}

private struct OperationFailure: Encodable {
    let sender: String
    let error: String
}

private struct NotificationListReport: Encodable {
    let runID: String?
    let summary: NotificationListSummary
    let items: [OwnedNotification]
    let failures: [OperationFailure]
}

private struct CleanupSenderResult: Encodable {
    let sender: String
    let requestedRemovalCount: Int?
}

private struct CleanupReport: Encodable {
    let scope: String
    let senders: [CleanupSenderResult]
    let failures: [OperationFailure]
}

private func usage() -> String {
    """
    NotiGen \(version)

    Usage:
      notigen status [--json]
      notigen send [--sender SENDER] [--title TEXT] [--subtitle TEXT] [--body TEXT]
                   [--id ID] [--thread ID] [--sound none|default] [--json]
      notigen batch [--count N] [--interval-ms N] [--sender SENDER | --senders SENDER,SENDER,...]
                    [--grouping unique|shared|none] [--prefix TEXT] [--thread ID]
                    [--output PATH] [--force] [--json]
      notigen templates
        Write commented sample scenario configurations to SCENARIO.json.templates.
      notigen run SCENARIO.json [--output PATH] [--force] [--json]
      notigen list (--sender SENDER | --run RUN_ID) [--json]
      notigen clear --run RUN_ID [--json]
      notigen clear --sender SENDER --all [--json]
      notigen --help
      notigen --version

    A successful send means macOS accepted the request. It does not guarantee
    that a banner appeared or that the notification remains in Notification Center.
    For instance, a notification might be accepted but notifications from that app
    may be muted by the user.
    SENDER is one of fakeapp, fakemail, or fakechat. These are NotiGen test apps,
    not real desktop, mail, or chat apps.
    Status is read-only. A sender's first send requests notification permission
    if macOS reports that authorization has not yet been determined. Status exits
    with code 4 if a sender cannot be queried; denied permission is reported normally.
    Sender operations time out after 60 seconds; sends time out after 120 seconds
    to allow time for a first-run permission prompt. Press Ctrl+C to interrupt an
    active operation. An interrupted batch writes its partial manifest and exits 5.
    Notification text removes terminal and direction-changing controls. Titles
    and subtitles are limited to 128 characters; bodies to 1024 characters.
    Custom IDs cannot contain terminal or direction-changing controls. Values
    echoed in terminal output show those controls as visible escape sequences.
    Scenario JSON files are limited to 1 MiB.
    """
}

private let scenarioTemplates = #"""
// THIS IS NOT VALID JSON.
// Choose JUST ONE configuration below, copy it into your own file,
// and edit out all comments and the other configurations.


// CONFIG 1: Send five notifications from NotiGen FakeMail, one after another.
// Each notification gets its own grouping ID.
{
  "schema_version": 1,
  "name": "Mail separate notifications",
  "count": 5,
  "interval_ms": 500,
  "senders": ["fakemail"],
  "grouping": "unique",
  "title_template": "Mail test {index:03}/{count:03}",
  "subtitle_template": "NotiGen {sender}",
  "body_template": "Notification {index} of {count}. Run {run_id}."
}


// CONFIG 2: Send twelve notifications, rotating through all three NotiGen test apps.
// They share a grouping ID so macOS can group related notifications.
{
  "schema_version": 1,
  "name": "Mixed sender group",
  "count": 12,
  "interval_ms": 500,
  "senders": ["fakeapp", "fakemail", "fakechat"],
  "grouping": "shared",
  "title_template": "Mixed test {index:03}/{count:03}",
  "subtitle_template": "From NotiGen {sender}",
  "body_template": "Notification {index} of {count}. Run {run_id}."
}


// CONFIG 3: Send three quick notifications from NotiGen FakeChat.
// No grouping ID is set; macOS may still group them by app.
{
  "schema_version": 1,
  "name": "Quick Chat test",
  "count": 3,
  "interval_ms": 0,
  "senders": ["fakechat"],
  "grouping": "none",
  "title_template": "Chat test {index:03}/{count:03}",
  "subtitle_template": "NotiGen {sender}",
  "body_template": "Notification {index} of {count}. Run {run_id}."
}
"""#

private func writeScenarioTemplates() throws -> Int32 {
    let outputURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
        .appendingPathComponent("SCENARIO.json.templates")
    guard !FileManager.default.fileExists(atPath: outputURL.path) else {
        throw CLIError(ExitCode.invalidUsage, "scenario template already exists at \(outputURL.path); move or rename it before running 'notigen templates'")
    }
    do {
        try Data(scenarioTemplates.utf8).write(to: outputURL, options: .atomic)
    } catch {
        throw CLIError(ExitCode.internalError, "could not write scenario template at \(outputURL.path): \(error.localizedDescription)")
    }
    print("Scenario template written to \(terminalSafe(outputURL.path))")
    return ExitCode.success
}

private func batchUsage() -> String {
    """
    Usage:
      notigen batch [--count N] [--interval-ms N] [--sender SENDER | --senders SENDER,SENDER,...]
                    [--grouping unique|shared|none] [--prefix TEXT] [--thread ID]
                    [--output PATH] [--force] [--json]

    SENDER is fakeapp, fakemail, or fakechat. Defaults: count 10, interval 100 ms,
    sender fakeapp, grouping unique.
    Counts above 100 require --force. The hard limit is 1000.
    A manifest is written to notigen-run-<run-id>.json unless --output is set.
    """
}

private func scenarioUsage() -> String {
    """
    Usage:
      notigen run SCENARIO.json [--output PATH] [--force] [--json]

    Scenario schema version 1 accepts only the documented fields. Its senders
    must be fakeapp, fakemail, or fakechat. The manifest is written to
    notigen-run-<run-id>.json unless --output is set.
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

private let commandCancellation = BatchCancellation()
private let workerTimeoutSeconds = 60
private let sendTimeoutSeconds = 120

private func emitError(_ error: CLIError, json: Bool) {
    if json, let data = try? JSONEncoder().encode(OutputError(code: error.exitCode, error: error.message)) {
        writeJSONData(data)
    } else {
        FileHandle.standardError.write(Data("notigen: \(terminalSafe(error.message))\n".utf8))
    }
}

private func hasTerminalControl(_ scalar: Unicode.Scalar) -> Bool {
    let value = scalar.value
    return CharacterSet.controlCharacters.contains(scalar) || value == 0x2028 || value == 0x2029 ||
        NotificationTextPolicy.sanitize(String(scalar)) != String(scalar)
}

private func terminalSafe(_ text: String) -> String {
    var result = String.UnicodeScalarView()
    for scalar in text.unicodeScalars {
        switch scalar.value {
        case 0x09: result.append(contentsOf: "\\t".unicodeScalars)
        case 0x0A: result.append(contentsOf: "\\n".unicodeScalars)
        case 0x0D: result.append(contentsOf: "\\r".unicodeScalars)
        default:
            if hasTerminalControl(scalar) {
                result.append(contentsOf: String(format: "\\u{%04X}", scalar.value).unicodeScalars)
            } else {
                result.append(scalar)
            }
        }
    }
    return String(result)
}

private func writeJSONData(_ data: Data) {
    let jsonText = String(decoding: data, as: UTF8.self)
    var safeJSON = String.UnicodeScalarView()
    for scalar in jsonText.unicodeScalars {
        if hasTerminalControl(scalar) {
            safeJSON.append(contentsOf: String(format: "\\u%04X", scalar.value).unicodeScalars)
        } else {
            safeJSON.append(scalar)
        }
    }
    FileHandle.standardOutput.write(Data((String(safeJSON) + "\n").utf8))
}

private func emitResponse(_ response: WorkerResponse, json: Bool) {
    if json {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(response) {
            writeJSONData(data)
        }
        return
    }
    print("Sender: \(terminalSafe(response.appName)) (\(terminalSafe(response.bundleIdentifier)))")
    print("App: \(terminalSafe(response.appPath))")
    print("macOS: \(terminalSafe(response.macOSVersion))")
    print("Notification authorization: \(terminalSafe(response.authorizationStatus))")
    print(terminalSafe(response.message))
    if let id = response.requestIdentifier {
        print("Request ID: \(terminalSafe(id))")
    }
}

private func workerAppURL(sender key: String) throws -> URL {
    let sender = try SenderRegistry.definition(for: key)
    let executableURLs = [URL(fileURLWithPath: CommandLine.arguments[0]), Bundle.main.executableURL]
        .compactMap { $0 }
        .flatMap { [$0.standardizedFileURL, $0.standardizedFileURL.resolvingSymlinksInPath()] }
    var candidates: [URL] = []
    for executable in executableURLs {
        let executableDirectory = executable.deletingLastPathComponent()
        candidates.append(executableDirectory.appendingPathComponent(sender.appBundleName, isDirectory: true))
        candidates.append(executableDirectory.appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent(sender.appBundleName, isDirectory: true))
        candidates.append(executableDirectory.deletingLastPathComponent()
            .appendingPathComponent("Helpers", isDirectory: true)
            .appendingPathComponent(sender.appBundleName, isDirectory: true))
        candidates.append(executableDirectory.appendingPathComponent(".notigen/senders", isDirectory: true)
            .appendingPathComponent(sender.appBundleName, isDirectory: true))
    }
    candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        .appendingPathComponent(sender.appBundleName, isDirectory: true))
    if let app = candidates.first(where: {
        FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Info.plist").path)
    }) {
        return app
    }
    throw CLIError(ExitCode.unavailable, "sender app not found beside notigen, in Contents/Helpers, or in .notigen/senders; rebuild with Tools/notigen/build.sh")
}

private func runningSenderApps(bundleIdentifier: String, excluding processIDs: Set<pid_t>) -> [NSRunningApplication] {
    NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        .filter { !processIDs.contains($0.processIdentifier) }
}

private func stopWorker(_ process: Process, sender: SenderDefinition, previousProcessIDs: Set<pid_t>) -> Bool {
    for app in runningSenderApps(bundleIdentifier: sender.bundleIdentifier, excluding: previousProcessIDs) {
        _ = app.forceTerminate()
    }
    if process.isRunning { process.terminate() }

    let deadline = DispatchTime.now().uptimeNanoseconds + 2_000_000_000
    while DispatchTime.now().uptimeNanoseconds < deadline {
        let senderIsRunning = !runningSenderApps(bundleIdentifier: sender.bundleIdentifier, excluding: previousProcessIDs).isEmpty
        if !senderIsRunning && !process.isRunning { return true }
        Thread.sleep(forTimeInterval: 0.05)
    }
    if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
    let senderIsRunning = !runningSenderApps(bundleIdentifier: sender.bundleIdentifier, excluding: previousProcessIDs).isEmpty
    return !senderIsRunning && !process.isRunning
}

private func callWorker(_ request: WorkerRequest, sender: String = "default") throws -> WorkerResponse {
    let definition = try SenderRegistry.definition(for: sender)
    let app = try workerAppURL(sender: sender)
    let exchange = FileManager.default.temporaryDirectory
        .appendingPathComponent("notigen-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: exchange, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    var cleanExchange = true
    defer { if cleanExchange { try? FileManager.default.removeItem(at: exchange) } }

    let requestURL = exchange.appendingPathComponent("request.json")
    let responseURL = exchange.appendingPathComponent("response.json")
    let encoder = JSONEncoder()
    try encoder.encode(request).write(to: requestURL, options: .atomic)

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    process.arguments = ["-n", "-W", app.path, "--args", requestURL.path, responseURL.path]
    let previousProcessIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: definition.bundleIdentifier)
        .map(\.processIdentifier))
    let processExited = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in processExited.signal() }
    do {
        try process.run()
    } catch {
        throw CLIError(ExitCode.unavailable, "could not launch sender app: \(error.localizedDescription)")
    }

    let timeoutSeconds = request.operation == .send ? sendTimeoutSeconds : workerTimeoutSeconds
    let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(timeoutSeconds) * 1_000_000_000
    while process.isRunning {
        if commandCancellation.isCancelled() {
            cleanExchange = stopWorker(process, sender: definition, previousProcessIDs: previousProcessIDs)
            let cleanupNote = cleanExchange ? "" : "; temporary exchange retained at \(exchange.path) because the helper did not stop"
            throw CLIError(ExitCode.cancelled, "cancelled waiting for sender \(definition.displayName)\(cleanupNote)")
        }
        if DispatchTime.now().uptimeNanoseconds >= deadline {
            cleanExchange = stopWorker(process, sender: definition, previousProcessIDs: previousProcessIDs)
            let cleanupNote = cleanExchange ? "" : "; temporary exchange retained at \(exchange.path) because the helper did not stop"
            throw CLIError(ExitCode.unavailable, "sender \(definition.displayName) did not respond within \(timeoutSeconds) seconds\(cleanupNote)")
        }
        _ = processExited.wait(timeout: .now() + .milliseconds(100))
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

private final class ManifestOutputLock {
    let url: URL
    private var descriptor: Int32

    init(url: URL) throws {
        self.url = url
        var pathHash: UInt64 = 14_695_981_039_346_656_037
        for byte in url.path.utf8 {
            pathHash ^= UInt64(byte)
            pathHash = pathHash &* 1_099_511_628_211
        }
        let lockURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("notigen-manifest-\(String(pathHash, radix: 16)).lock")
        let descriptor = open(lockURL.path, O_RDWR | O_CREAT | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else {
            throw CLIError(ExitCode.invalidUsage, "could not lock manifest output at \(url.path): \(String(cString: strerror(errno)))")
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            let lockError = errno
            _ = close(descriptor)
            if lockError == EWOULDBLOCK || lockError == EAGAIN {
                throw CLIError(ExitCode.invalidUsage, "another batch is already using this manifest output path: \(url.path)")
            }
            throw CLIError(ExitCode.invalidUsage, "could not lock manifest output at \(url.path): \(String(cString: strerror(lockError)))")
        }
        do {
            try ensureManifestOutputIsAbsent(url)
        } catch {
            _ = flock(descriptor, LOCK_UN)
            _ = close(descriptor)
            throw error
        }
        self.descriptor = descriptor
    }

    func publish(_ data: Data) throws {
        let temporaryURL = url.deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        let descriptor = open(temporaryURL.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
        guard descriptor >= 0 else {
            throw CLIError(ExitCode.internalError, "could not create temporary manifest: \(String(cString: strerror(errno)))")
        }
        defer {
            _ = close(descriptor)
            _ = unlink(temporaryURL.path)
        }

        do {
            let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
            try handle.write(contentsOf: data)
            try handle.synchronize()
        } catch {
            throw CLIError(ExitCode.internalError, "could not write temporary manifest: \(error.localizedDescription)")
        }

        guard link(temporaryURL.path, url.path) == 0 else {
            if errno == EEXIST {
                throw CLIError(ExitCode.internalError, "manifest output appeared during the batch; refusing to overwrite it: \(url.path)")
            }
            throw CLIError(ExitCode.internalError, "could not publish manifest without replacing an existing file: \(String(cString: strerror(errno)))")
        }
    }

    func release() {
        guard descriptor >= 0 else { return }
        _ = flock(descriptor, LOCK_UN)
        _ = close(descriptor)
        descriptor = -1
    }

    deinit { release() }
}

private func batchOutputURL(path: String?, runID: String) throws -> URL {
    let requestedPath = path ?? "notigen-run-\(runID).json"
    let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let url = URL(fileURLWithPath: requestedPath, relativeTo: currentDirectory).standardizedFileURL
    try ensureManifestOutputIsAbsent(url)
    var isDirectory: ObjCBool = false
    let parent = url.deletingLastPathComponent()
    guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory),
          isDirectory.boolValue,
          FileManager.default.isWritableFile(atPath: parent.path) else {
        throw CLIError(ExitCode.invalidUsage, "manifest output directory does not exist or is not writable: \(parent.path)")
    }
    return url
}

private func ensureManifestOutputIsAbsent(_ url: URL) throws {
    var information = stat()
    if lstat(url.path, &information) == 0 {
        throw CLIError(ExitCode.invalidUsage, "manifest output already exists: \(url.path)")
    }
    guard errno == ENOENT else {
        throw CLIError(ExitCode.invalidUsage, "could not inspect manifest output at \(url.path): \(String(cString: strerror(errno)))")
    }
}

private func encodeManifest(_ manifest: BatchManifest) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(manifest)
}

private func executeBatch(plan: BatchPlan, outputPath: String?, json: Bool) throws -> Int32 {
    let outputURL = try batchOutputURL(path: outputPath, runID: plan.runID)
    let outputLock = try ManifestOutputLock(url: outputURL)
    defer { outputLock.release() }
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: timestampUTC,
        monotonicNow: { DispatchTime.now().uptimeNanoseconds },
        wait: { interval in
            let deadline = DispatchTime.now().uptimeNanoseconds + UInt64(interval) * 1_000_000
            while DispatchTime.now().uptimeNanoseconds < deadline && !commandCancellation.isCancelled() {
                Thread.sleep(forTimeInterval: 0.01)
            }
        },
        isCancelled: commandCancellation.isCancelled,
        submit: { item in
            do {
                let result = try callWorker(WorkerRequest(operation: .send, payload: item.payload), sender: item.sender)
                return BatchSubmission(apiAccepted: result.apiAccepted ?? result.success, message: result.message,
                                       apiSubmittedAtUTC: result.apiSubmittedAtUTC,
                                       apiSubmittedMonotonicNanoseconds: result.apiSubmittedMonotonicNanoseconds,
                                       requestCallbackDurationMilliseconds: result.requestCallbackDurationMilliseconds)
            } catch let error as CLIError {
                return BatchSubmission(apiAccepted: false, message: error.message)
            } catch {
                return BatchSubmission(apiAccepted: false, message: error.localizedDescription)
            }
        }
    )

    let manifestData = try encodeManifest(manifest)
    do {
        try outputLock.publish(manifestData)
    } catch {
        if json {
            writeJSONData(manifestData)
        }
        FileHandle.standardError.write(Data("notigen: could not write run manifest at \(terminalSafe(outputURL.path)): \(terminalSafe(error.localizedDescription))\n".utf8))
        return ExitCode.internalError
    }
    if json {
        writeJSONData(manifestData)
    } else {
        print("Run ID: \(manifest.runID)")
        if let scenarioName = manifest.scenarioName { print("Scenario: \(scenarioName)") }
        print("Senders: \(manifest.senders.joined(separator: ", "))")
        print("Grouping: \(manifest.grouping.rawValue); interval: \(manifest.intervalMilliseconds) ms")
        print("Status: \(manifest.status.rawValue)")
        print("API accepted: \(manifest.acceptedCount)/\(manifest.requestedCount)")
        print("Item errors: \(manifest.errorCount)")
        print("Duration: \(manifest.durationMilliseconds) ms")
        print("Manifest: \(terminalSafe(outputURL.path))")
        for item in manifest.items where !item.apiAccepted {
            FileHandle.standardError.write(Data("item \(item.sequence) (\(terminalSafe(item.requestIdentifier))): \(terminalSafe(item.message))\n".utf8))
        }
    }
    return manifest.status == .completed ? ExitCode.success : ExitCode.partialBatch
}

private func runScenario(_ args: [String], json: Bool) throws -> Int32 {
    if args == ["--help"] { print(scenarioUsage()); return ExitCode.success }
    guard let path = args.first, !path.hasPrefix("--") else {
        throw CLIError(ExitCode.invalidUsage, "run requires a scenario JSON path; use 'notigen run --help'")
    }
    let forceCount = args.dropFirst().filter { $0 == "--force" }.count
    guard forceCount <= 1 else { throw CLIError(ExitCode.invalidUsage, "--force may only be used once") }
    let optionArgs = Array(args.dropFirst().filter { $0 != "--force" })
    let options = try parseOptions(optionArgs, allowed: ["--output"])
    let scenarioData: Data
    do { scenarioData = try readScenarioData(at: URL(fileURLWithPath: path)) }
    catch let error as CLIError { throw error }
    catch { throw CLIError(ExitCode.invalidUsage, "could not read scenario at \(path): \(error.localizedDescription)") }
    let scenario = try ScenarioDefinition.parse(scenarioData)
    for sender in scenario.senders { _ = try cliSenderDefinition(sender) }
    let batchOptions = try scenario.batchOptions(force: forceCount == 1)
    let plan = try BatchPlan(options: batchOptions, scenarioName: scenario.name)
    return try executeBatch(plan: plan, outputPath: options["--output"], json: json)
}

private func readScenarioData(at url: URL) throws -> Data {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }

    let maximumBytes = ScenarioDefinition.maximumFileSizeBytes
    var data = Data()
    while data.count <= maximumBytes {
        let remainingIncludingOverflowByte = maximumBytes + 1 - data.count
        let readCount = min(64 * 1024, remainingIncludingOverflowByte)
        guard let chunk = try handle.read(upToCount: readCount), !chunk.isEmpty else { break }
        data.append(chunk)
    }
    guard data.count <= maximumBytes else {
        throw CLIError(ExitCode.invalidUsage, "scenario file exceeds the 1 MiB size limit")
    }
    return data
}

private func validateRunID(_ value: String) throws -> String {
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
    guard !value.isEmpty, value.count <= 128, value.unicodeScalars.allSatisfy(allowed.contains) else {
        throw CLIError(ExitCode.invalidUsage, "run ID must contain only letters, digits, and hyphens")
    }
    return value
}

private func writeJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(value)
    writeJSONData(data)
}

private func runList(_ args: [String], json: Bool) throws -> Int32 {
    let options = try parseOptions(args, allowed: ["--sender", "--run"])
    guard (options["--sender"] != nil) != (options["--run"] != nil) else {
        throw CLIError(ExitCode.invalidUsage, "list requires exactly one of --sender SENDER or --run RUN_ID")
    }
    let runID = try options["--run"].map(validateRunID)
    let definitions: [SenderDefinition]
    if let key = options["--sender"] { definitions = [try cliSenderDefinition(key)] }
    else { definitions = SenderRegistry.all }
    var items: [OwnedNotification] = []
    var failures: [OperationFailure] = []
    for definition in definitions {
        do {
            let response = try callWorker(WorkerRequest(operation: .list), sender: definition.key)
            for record in response.notifications ?? [] {
                if let runID, !record.identifier.hasPrefix("notigen.\(runID).") { continue }
                items.append(OwnedNotification(sender: SenderRegistry.userFacingKey(for: definition.key), senderDisplayName: definition.displayName,
                                               bundleIdentifier: definition.bundleIdentifier,
                                               identifier: record.identifier, state: record.state,
                                               title: NotificationTextPolicy.sanitize(record.title),
                                               subtitle: NotificationTextPolicy.sanitize(record.subtitle),
                                               body: NotificationTextPolicy.sanitize(record.body),
                                               threadIdentifier: record.threadIdentifier))
            }
        } catch let error as CLIError {
            if error.exitCode == ExitCode.cancelled { throw error }
            failures.append(OperationFailure(sender: SenderRegistry.userFacingKey(for: definition.key), error: error.message))
        } catch {
            failures.append(OperationFailure(sender: SenderRegistry.userFacingKey(for: definition.key), error: error.localizedDescription))
        }
    }
    let orderedItems = items.sorted { left, right in
        let leftSenderOrder = SenderRegistry.all.firstIndex { SenderRegistry.userFacingKey(for: $0.key) == left.sender } ?? Int.max
        let rightSenderOrder = SenderRegistry.all.firstIndex { SenderRegistry.userFacingKey(for: $0.key) == right.sender } ?? Int.max
        if leftSenderOrder != rightSenderOrder { return leftSenderOrder < rightSenderOrder }
        return left.identifier.localizedStandardCompare(right.identifier) == .orderedAscending
    }
    let groupedItems = Dictionary(grouping: orderedItems, by: \.sender)
    func counts(_ values: [OwnedNotification]) -> NotificationCounts {
        let delivered = values.filter { $0.state == "delivered" }.count
        let pending = values.filter { $0.state == "pending" }.count
        return NotificationCounts(total: values.count, delivered: delivered, pending: pending,
                                  other: values.count - delivered - pending)
    }
    let senderCounts = Dictionary(uniqueKeysWithValues: definitions.map { definition in
        (SenderRegistry.userFacingKey(for: definition.key), counts(groupedItems[SenderRegistry.userFacingKey(for: definition.key)] ?? []))
    })
    let summary = NotificationListSummary(total: orderedItems.count,
                                          delivered: orderedItems.filter { $0.state == "delivered" }.count,
                                          pending: orderedItems.filter { $0.state == "pending" }.count,
                                          other: orderedItems.filter { $0.state != "delivered" && $0.state != "pending" }.count,
                                          bySender: senderCounts)
    let report = NotificationListReport(runID: runID, summary: summary, items: orderedItems, failures: failures)
    if json {
        try writeJSON(report)
    } else {
        print("Notifications: \(summary.total) total (\(summary.delivered) delivered, \(summary.pending) pending, \(summary.other) other)")
        for definition in definitions {
            let senderSummary = senderCounts[SenderRegistry.userFacingKey(for: definition.key)] ?? counts([])
            print("  \(definition.displayName): \(senderSummary.total) total (\(senderSummary.delivered) delivered, \(senderSummary.pending) pending, \(senderSummary.other) other)")
        }
        for item in orderedItems {
            let label = [item.title, item.subtitle, item.body].filter { !$0.isEmpty }.joined(separator: " — ")
            print("\(terminalSafe(item.senderDisplayName))\t\(terminalSafe(item.state))\t\(terminalSafe(item.identifier))\t\(terminalSafe(label))")
        }
        for failure in failures { FileHandle.standardError.write(Data("sender \(terminalSafe(SenderRegistry.userFacingKey(for: failure.sender))): \(terminalSafe(failure.error))\n".utf8)) }
    }
    return failures.isEmpty ? ExitCode.success : ExitCode.partialBatch
}

private func runClear(_ args: [String], json: Bool) throws -> Int32 {
    let allFlags = args.filter { $0 == "--all" }.count
    guard allFlags <= 1 else { throw CLIError(ExitCode.invalidUsage, "--all may only be used once") }
    let options = try parseOptions(args.filter { $0 != "--all" }, allowed: ["--sender", "--run"])
    let hasSender = options["--sender"] != nil
    let hasRun = options["--run"] != nil
    guard hasSender != hasRun else {
        throw CLIError(ExitCode.invalidUsage, "clear requires either --run RUN_ID or --sender SENDER --all")
    }
    if hasSender && allFlags != 1 {
        throw CLIError(ExitCode.invalidUsage, "sender-wide cleanup requires the explicit --all flag")
    }
    if hasRun && allFlags != 0 {
        throw CLIError(ExitCode.invalidUsage, "--all is only valid with --sender SENDER")
    }

    let runID = try options["--run"].map(validateRunID)
    let scope = runID.map { "run:\($0)" } ?? "sender:\(options["--sender"]!) --all"
    let definitions = try options["--sender"].map { [try cliSenderDefinition($0)] } ?? SenderRegistry.all
    var senderResults: [CleanupSenderResult] = []
    var failures: [OperationFailure] = []
    for definition in definitions {
        do {
            if let runID {
                let response = try callWorker(WorkerRequest(operation: .list), sender: definition.key)
                let prefix = "notigen.\(runID)."
                let identifiers = Array(Set((response.notifications ?? []).map(\.identifier).filter { $0.hasPrefix(prefix) })).sorted()
                if !identifiers.isEmpty {
                    _ = try callWorker(WorkerRequest(operation: .clear, notificationIdentifiers: identifiers), sender: definition.key)
                }
                senderResults.append(CleanupSenderResult(sender: SenderRegistry.userFacingKey(for: definition.key), requestedRemovalCount: identifiers.count))
            } else {
                _ = try callWorker(WorkerRequest(operation: .clear, clearAll: true), sender: definition.key)
                senderResults.append(CleanupSenderResult(sender: SenderRegistry.userFacingKey(for: definition.key), requestedRemovalCount: nil))
            }
        } catch let error as CLIError {
            if error.exitCode == ExitCode.cancelled { throw error }
            failures.append(OperationFailure(sender: SenderRegistry.userFacingKey(for: definition.key), error: error.message))
        } catch {
            failures.append(OperationFailure(sender: SenderRegistry.userFacingKey(for: definition.key), error: error.localizedDescription))
        }
    }
    let report = CleanupReport(scope: scope, senders: senderResults, failures: failures)
    if json {
        try writeJSON(report)
    } else {
        if let runID {
            let total = senderResults.compactMap(\.requestedRemovalCount).reduce(0, +)
            print("Run \(runID): requested removal of \(total) matching notification identifier(s).")
        } else {
            print("Requested removal of all delivered and pending notifications owned by sender \(options["--sender"]!).")
        }
        for failure in failures { FileHandle.standardError.write(Data("sender \(terminalSafe(failure.sender)): \(terminalSafe(failure.error))\n".utf8)) }
    }
    return failures.isEmpty ? ExitCode.success : ExitCode.partialBatch
}

private func runBatch(_ args: [String], json: Bool) throws -> Int32 {
    let forceFlags = args.filter { $0 == "--force" }.count
    guard forceFlags <= 1 else { throw CLIError(ExitCode.invalidUsage, "--force may only be used once") }
    let values = args.filter { $0 != "--force" }
    let options = try parseOptions(values, allowed: [
        "--count", "--interval-ms", "--sender", "--senders", "--grouping", "--prefix", "--thread", "--output"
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
    let selectedSenders = try options["--senders"].map { value -> [String] in
        let keys = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard keys.allSatisfy({ !$0.isEmpty }) else {
            throw CLIError(ExitCode.invalidUsage, "--senders must be a comma-separated list of SENDER values")
        }
        return keys
    }
    if options["--sender"] != nil && options["--senders"] != nil {
        throw CLIError(ExitCode.invalidUsage, "use either --sender or --senders, not both")
    }
    if let sender = options["--sender"] { _ = try cliSenderDefinition(sender) }
    for sender in selectedSenders ?? [] { _ = try cliSenderDefinition(sender) }
    let batchOptions = BatchOptions(
        count: try integer("--count", default: 10),
        intervalMilliseconds: try integer("--interval-ms", default: 100),
        sender: options["--sender"] ?? (selectedSenders == nil ? "fakeapp" : "default"),
        senders: selectedSenders,
        grouping: grouping,
        prefix: options["--prefix"] ?? "Dismissal test",
        thread: options["--thread"],
        force: forceFlags == 1
    )
    let plan = try BatchPlan(options: batchOptions)
    return try executeBatch(plan: plan, outputPath: options["--output"], json: json)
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

private func validatedNotificationText(_ value: String?, name: String, maxLength: Int) throws -> String {
    let text = NotificationTextPolicy.sanitize(value ?? "")
    guard text.count <= maxLength else {
        throw CLIError(ExitCode.invalidUsage, "\(name) exceeds the \(maxLength)-character limit")
    }
    return text
}

private func cliSenderDefinition(_ sender: String) throws -> SenderDefinition {
    guard ["fakeapp", "fakemail", "fakechat"].contains(sender) else {
        throw CLIError(ExitCode.invalidUsage, "unknown sender '\(sender)'; choose fakeapp, fakemail, or fakechat")
    }
    return try SenderRegistry.definition(for: sender)
}

private func runStatus(json: Bool) throws -> Int32 {
    var entries: [SenderStatusEntry] = []
    for definition in SenderRegistry.all {
        do {
            let result = try callWorker(WorkerRequest(operation: .status), sender: definition.key)
            entries.append(SenderStatusEntry(key: SenderRegistry.userFacingKey(for: definition.key), displayName: result.appName,
                                             bundleIdentifier: result.bundleIdentifier,
                                             authorizationStatus: result.authorizationStatus,
                                             alertSetting: result.alertSetting, alertStyle: result.alertStyle,
                                             notificationCenterSetting: result.notificationCenterSetting, error: nil))
        } catch let error as CLIError {
            if error.exitCode == ExitCode.cancelled { throw error }
            entries.append(SenderStatusEntry(key: SenderRegistry.userFacingKey(for: definition.key), displayName: definition.displayName,
                                             bundleIdentifier: definition.bundleIdentifier,
                                             authorizationStatus: "unavailable", alertSetting: nil,
                                             alertStyle: nil, notificationCenterSetting: nil, error: error.message))
        }
    }
    if json {
        try writeJSON(entries)
    } else {
        for entry in entries {
            print("\(terminalSafe(entry.key))\t\(terminalSafe(entry.displayName))\t\(terminalSafe(entry.authorizationStatus))\talerts=\(terminalSafe(entry.alertSetting ?? "unknown"))\tstyle=\(terminalSafe(entry.alertStyle ?? "unknown"))\tnotificationCenter=\(terminalSafe(entry.notificationCenterSetting ?? "unknown"))\t\(terminalSafe(entry.bundleIdentifier))")
            if let error = entry.error { FileHandle.standardError.write(Data("sender \(terminalSafe(entry.key)): \(terminalSafe(error))\n".utf8)) }
        }
    }
    return entries.contains(where: { $0.error != nil }) ? ExitCode.unavailable : ExitCode.success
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

    commandCancellation.install()
    do {
        if args[0] == "batch" {
            if Array(args.dropFirst()) == ["--help"] {
                print(batchUsage())
                return ExitCode.success
            }
            return try runBatch(Array(args.dropFirst()), json: json)
        }
        if args[0] == "run" {
            return try runScenario(Array(args.dropFirst()), json: json)
        }
        if args[0] == "templates" {
            guard args.count == 1 else {
                throw CLIError(ExitCode.invalidUsage, "templates does not accept arguments")
            }
            return try writeScenarioTemplates()
        }
        if args[0] == "list" {
            return try runList(Array(args.dropFirst()), json: json)
        }
        if args[0] == "clear" {
            return try runClear(Array(args.dropFirst()), json: json)
        }
        if args[0] == "status" {
            guard args.count == 1 else { throw CLIError(ExitCode.invalidUsage, "status does not accept positional arguments") }
            return try runStatus(json: json)
        }
        let response: WorkerResponse
        switch args[0] {
        case "send":
            let options = try parseOptions(Array(args.dropFirst()), allowed: [
                "--sender", "--title", "--subtitle", "--body", "--id", "--thread", "--sound"
            ])
            let sender = try cliSenderDefinition(options["--sender"] ?? "fakeapp").key
            let title = try validatedNotificationText(options["--title"], name: "title",
                                                      maxLength: NotificationTextPolicy.titleLimit)
            let subtitle = try validatedNotificationText(options["--subtitle"], name: "subtitle",
                                                         maxLength: NotificationTextPolicy.subtitleLimit)
            let body = try validatedNotificationText(options["--body"], name: "body",
                                                     maxLength: NotificationTextPolicy.bodyLimit)
            guard !title.isEmpty || !subtitle.isEmpty || !body.isEmpty else {
                throw CLIError(ExitCode.invalidUsage, "provide at least one non-empty field: --title, --subtitle, or --body")
            }
            let id = try validatedText(options["--id"] ?? "notigen.\(UUID().uuidString.lowercased())", name: "id", maxLength: 256)
            guard !id.isEmpty else { throw CLIError(ExitCode.invalidUsage, "--id must not be empty") }
            guard !id.unicodeScalars.contains(where: hasTerminalControl) else {
                throw CLIError(ExitCode.invalidUsage, "--id must not contain terminal or direction-changing controls")
            }
            let thread = try validatedText(options["--thread"], name: "thread", maxLength: 256)
            let sound = options["--sound"] ?? "none"
            guard ["none", "default"].contains(sound) else {
                throw CLIError(ExitCode.invalidUsage, "--sound must be 'none' or 'default'")
            }
            let payload = NotificationPayload(title: title, subtitle: subtitle, body: body,
                                              identifier: id, threadIdentifier: thread, sound: sound)
            response = try callWorker(WorkerRequest(operation: .send, payload: payload), sender: sender)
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
