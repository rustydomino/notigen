import Foundation

public enum BatchGrouping: String, Codable, Sendable {
    case unique
    case shared
    case none
}

public struct BatchOptions: Codable, Sendable {
    public let count: Int
    public let intervalMilliseconds: Int
    public let sender: String
    public let senders: [String]?
    public let grouping: BatchGrouping
    public let prefix: String
    public let thread: String?
    public let force: Bool
    public let templates: NotificationTemplates?

    public init(
        count: Int = 10,
        intervalMilliseconds: Int = 100,
        sender: String = "default",
        senders: [String]? = nil,
        grouping: BatchGrouping = .unique,
        prefix: String = "Dismissal test",
        thread: String? = nil,
        force: Bool = false,
        templates: NotificationTemplates? = nil
    ) {
        self.count = count
        self.intervalMilliseconds = intervalMilliseconds
        self.sender = sender
        self.senders = senders
        self.grouping = grouping
        self.prefix = NotificationTextPolicy.sanitize(prefix)
        self.thread = thread
        self.force = force
        self.templates = templates
    }

    public func validate() throws {
        guard count > 0 else { throw CLIError(ExitCode.invalidUsage, "--count must be greater than zero") }
        guard intervalMilliseconds >= 0 else {
            throw CLIError(ExitCode.invalidUsage, "--interval-ms must be zero or greater")
        }
        guard intervalMilliseconds <= 86_400_000 else {
            throw CLIError(ExitCode.invalidUsage, "--interval-ms cannot exceed 86400000 (24 hours)")
        }
        guard count <= 1000 else {
            throw CLIError(ExitCode.invalidUsage, "--count cannot exceed the hard limit of 1000")
        }
        guard count <= 100 || force else {
            throw CLIError(ExitCode.invalidUsage, "--count above 100 requires --force (hard limit: 1000)")
        }
        if senders != nil && sender != "default" {
            throw CLIError(ExitCode.invalidUsage, "use either --sender or --senders, not both")
        }
        let selectedSenders = senders ?? [sender]
        guard !selectedSenders.isEmpty else { throw CLIError(ExitCode.invalidUsage, "--senders must contain at least one sender") }
        for key in selectedSenders { _ = try SenderRegistry.definition(for: key) }
        guard Set(selectedSenders).count == selectedSenders.count else {
            throw CLIError(ExitCode.invalidUsage, "--senders must not contain duplicates")
        }
        guard !prefix.isEmpty else { throw CLIError(ExitCode.invalidUsage, "--prefix must not be empty") }
        guard prefix.count <= NotificationTextPolicy.batchPrefixLimit else {
            throw CLIError(ExitCode.invalidUsage, "--prefix exceeds the \(NotificationTextPolicy.batchPrefixLimit)-character limit")
        }
        guard !prefix.unicodeScalars.contains(where: { $0.value == 0 }) else {
            throw CLIError(ExitCode.invalidUsage, "--prefix must not contain a NUL character")
        }
        if grouping == .shared, let thread, thread.isEmpty {
            throw CLIError(ExitCode.invalidUsage, "--thread must not be empty")
        }
        if let thread {
            guard thread.count <= 256, !thread.unicodeScalars.contains(where: { $0.value == 0 }) else {
                throw CLIError(ExitCode.invalidUsage, "--thread must be at most 256 characters and contain no NUL")
            }
        }
        if grouping != .shared, thread != nil {
            throw CLIError(ExitCode.invalidUsage, "--thread is only valid with --grouping shared")
        }
    }
}

public struct PlannedBatchItem: Codable, Sendable {
    public let sequence: Int
    public let title: String
    public let payload: NotificationPayload
    public let sender: String
    public let senderBundleIdentifier: String

    public init(sequence: Int, title: String, payload: NotificationPayload, sender: String, senderBundleIdentifier: String) {
        self.sequence = sequence
        self.title = title
        self.payload = payload
        self.sender = sender
        self.senderBundleIdentifier = senderBundleIdentifier
    }
}

public struct BatchPlan: Codable, Sendable {
    public let runID: String
    public let scenarioName: String?
    public let options: BatchOptions
    public let items: [PlannedBatchItem]

    public init(options: BatchOptions, runID: String = UUID().uuidString.lowercased(), scenarioName: String? = nil) throws {
        try options.validate()
        self.runID = runID
        self.scenarioName = scenarioName
        self.options = options
        self.items = try (1...options.count).map { index in
            let itemIndex = String(format: "%03d", index)
            let total = String(format: "%03d", options.count)
            let identifier = "notigen.\(runID).\(index)"
            let threadIdentifier: String
            switch options.grouping {
            case .unique:
                threadIdentifier = "notigen.\(runID).thread.\(index)"
            case .shared:
                threadIdentifier = options.thread ?? "notigen.\(runID).shared"
            case .none:
                threadIdentifier = ""
            }
            let selectedSenders = options.senders ?? [options.sender]
            let selectedSender = selectedSenders[(index - 1) % selectedSenders.count]
            let sender = try SenderRegistry.definition(for: selectedSender)
            let title: String
            let subtitle: String
            let body: String
            if let templates = options.templates {
                title = try TemplateExpander.expand(templates.title, index: index, count: options.count, runID: runID, sender: selectedSender)
                subtitle = try TemplateExpander.expand(templates.subtitle, index: index, count: options.count, runID: runID, sender: selectedSender)
                body = try TemplateExpander.expand(templates.body, index: index, count: options.count, runID: runID, sender: selectedSender)
            } else {
                title = "\(options.prefix) \(itemIndex)/\(total)"
                subtitle = options.senders == nil ? "" : sender.displayName
                body = "Run \(runID), item \(index)"
            }
            let safeTitle = NotificationTextPolicy.sanitize(title)
            let safeSubtitle = NotificationTextPolicy.sanitize(subtitle)
            let safeBody = NotificationTextPolicy.sanitize(body)
            guard safeTitle.count <= NotificationTextPolicy.titleLimit,
                  safeSubtitle.count <= NotificationTextPolicy.subtitleLimit,
                  safeBody.count <= NotificationTextPolicy.bodyLimit else {
                throw CLIError(ExitCode.invalidUsage, "expanded scenario content exceeds notification field limits at item \(index)")
            }
            guard ![safeTitle, safeSubtitle, safeBody].allSatisfy(\.isEmpty) else {
                throw CLIError(ExitCode.invalidUsage, "scenario item \(index) has no visible notification content")
            }
            let payload = NotificationPayload(
                title: safeTitle,
                subtitle: safeSubtitle,
                body: safeBody,
                identifier: identifier,
                threadIdentifier: threadIdentifier,
                sound: "none"
            )
            return PlannedBatchItem(sequence: index, title: safeTitle, payload: payload, sender: selectedSender,
                                    senderBundleIdentifier: sender.bundleIdentifier)
        }
    }
}

public enum BatchRunStatus: String, Codable, Sendable {
    case completed
    case partial
    case interrupted
}

public struct BatchItemResult: Codable, Sendable {
    public let sequence: Int
    public let requestIdentifier: String
    public let threadIdentifier: String
    public let title: String
    public let sender: String
    public let senderBundleIdentifier: String
    public let submittedAtUTC: String
    public let elapsedFromStartMilliseconds: Int64
    public let requestDurationMilliseconds: Int64
    public let apiAccepted: Bool
    public let message: String

    public init(
        sequence: Int,
        requestIdentifier: String,
        threadIdentifier: String,
        title: String,
        sender: String,
        senderBundleIdentifier: String,
        submittedAtUTC: String,
        elapsedFromStartMilliseconds: Int64,
        requestDurationMilliseconds: Int64,
        apiAccepted: Bool,
        message: String
    ) {
        self.sequence = sequence
        self.requestIdentifier = requestIdentifier
        self.threadIdentifier = threadIdentifier
        self.title = title
        self.sender = sender
        self.senderBundleIdentifier = senderBundleIdentifier
        self.submittedAtUTC = submittedAtUTC
        self.elapsedFromStartMilliseconds = elapsedFromStartMilliseconds
        self.requestDurationMilliseconds = requestDurationMilliseconds
        self.apiAccepted = apiAccepted
        self.message = message
    }
}

public struct BatchSubmission: Sendable {
    public let apiAccepted: Bool
    public let message: String
    public let apiSubmittedAtUTC: String?
    public let apiSubmittedMonotonicNanoseconds: UInt64?
    public let requestCallbackDurationMilliseconds: Int64?

    public init(
        apiAccepted: Bool,
        message: String,
        apiSubmittedAtUTC: String? = nil,
        apiSubmittedMonotonicNanoseconds: UInt64? = nil,
        requestCallbackDurationMilliseconds: Int64? = nil
    ) {
        self.apiAccepted = apiAccepted
        self.message = message
        self.apiSubmittedAtUTC = apiSubmittedAtUTC
        self.apiSubmittedMonotonicNanoseconds = apiSubmittedMonotonicNanoseconds
        self.requestCallbackDurationMilliseconds = requestCallbackDurationMilliseconds
    }
}

public struct BatchManifest: Codable, Sendable {
    public let schemaVersion: Int
    public let runID: String
    public let scenarioName: String?
    public let sender: String
    public let senderBundleIdentifier: String
    public let senders: [String]
    public let grouping: BatchGrouping
    public let prefix: String
    public let requestedCount: Int
    public let intervalMilliseconds: Int
    public let startedAtUTC: String
    public let finishedAtUTC: String
    public let durationMilliseconds: Int64
    public let status: BatchRunStatus
    public let acceptedCount: Int
    public let errorCount: Int
    public let items: [BatchItemResult]

    public init(
        schemaVersion: Int = 3,
        runID: String,
        scenarioName: String? = nil,
        sender: String,
        senderBundleIdentifier: String,
        senders: [String] = ["default"],
        grouping: BatchGrouping,
        prefix: String,
        requestedCount: Int,
        intervalMilliseconds: Int,
        startedAtUTC: String,
        finishedAtUTC: String,
        durationMilliseconds: Int64,
        status: BatchRunStatus,
        acceptedCount: Int,
        errorCount: Int,
        items: [BatchItemResult]
    ) {
        self.schemaVersion = schemaVersion
        self.runID = runID
        self.scenarioName = scenarioName
        self.sender = sender
        self.senderBundleIdentifier = senderBundleIdentifier
        self.senders = senders
        self.grouping = grouping
        self.prefix = prefix
        self.requestedCount = requestedCount
        self.intervalMilliseconds = intervalMilliseconds
        self.startedAtUTC = startedAtUTC
        self.finishedAtUTC = finishedAtUTC
        self.durationMilliseconds = durationMilliseconds
        self.status = status
        self.acceptedCount = acceptedCount
        self.errorCount = errorCount
        self.items = items
    }
}

public enum BatchExecutor {
    public static func execute(
        plan: BatchPlan,
        utcNow: () -> String,
        monotonicNow: () -> UInt64,
        wait: (Int) -> Void,
        isCancelled: () -> Bool,
        submit: (PlannedBatchItem) -> BatchSubmission
    ) -> BatchManifest {
        let startUTC = utcNow()
        let startTicks = monotonicNow()
        var results: [BatchItemResult] = []
        var interrupted = false

        for (position, item) in plan.items.enumerated() {
            if isCancelled() {
                interrupted = true
                break
            }
            let submittedAt = utcNow()
            let itemStart = monotonicNow()
            let response = submit(item)
            let itemEnd = monotonicNow()
            let apiSubmittedAt = response.apiSubmittedAtUTC ?? submittedAt
            let apiSubmittedTicks = response.apiSubmittedMonotonicNanoseconds ?? itemStart
            results.append(BatchItemResult(
                sequence: item.sequence,
                requestIdentifier: item.payload.identifier,
                threadIdentifier: item.payload.threadIdentifier,
                title: item.title,
                sender: item.sender,
                senderBundleIdentifier: item.senderBundleIdentifier,
                submittedAtUTC: apiSubmittedAt,
                elapsedFromStartMilliseconds: milliseconds(apiSubmittedTicks &- startTicks),
                requestDurationMilliseconds: response.requestCallbackDurationMilliseconds ?? milliseconds(itemEnd &- itemStart),
                apiAccepted: response.apiAccepted,
                message: response.message
            ))
            if isCancelled() {
                interrupted = true
                break
            }
            if position < plan.items.count - 1, plan.options.intervalMilliseconds > 0 {
                let intervalNanoseconds = UInt64(plan.options.intervalMilliseconds) * 1_000_000
                let targetTicks = apiSubmittedTicks &+ intervalNanoseconds
                let nowTicks = monotonicNow()
                if targetTicks > nowTicks {
                    let remaining = targetTicks - nowTicks
                    let remainingMilliseconds = (remaining + 999_999) / 1_000_000
                    wait(Int(remainingMilliseconds))
                }
            }
        }

        if isCancelled() { interrupted = true }
        let endTicks = monotonicNow()
        let accepted = results.filter(\.apiAccepted).count
        let errors = results.count - accepted
        let status: BatchRunStatus = interrupted ? .interrupted : (errors == 0 ? .completed : .partial)
        return BatchManifest(
            runID: plan.runID,
            scenarioName: plan.scenarioName,
            sender: (plan.options.senders ?? [plan.options.sender]).first ?? plan.options.sender,
            senderBundleIdentifier: plan.items.first?.senderBundleIdentifier ?? "",
            senders: plan.options.senders ?? [plan.options.sender],
            grouping: plan.options.grouping,
            prefix: plan.options.prefix,
            requestedCount: plan.options.count,
            intervalMilliseconds: plan.options.intervalMilliseconds,
            startedAtUTC: startUTC,
            finishedAtUTC: utcNow(),
            durationMilliseconds: milliseconds(endTicks &- startTicks),
            status: status,
            acceptedCount: accepted,
            errorCount: errors,
            items: results
        )
    }

    private static func milliseconds(_ nanoseconds: UInt64) -> Int64 {
        Int64(nanoseconds / 1_000_000)
    }
}
