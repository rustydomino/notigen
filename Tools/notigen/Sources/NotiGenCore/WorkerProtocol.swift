import Foundation

public enum WorkerOperation: String, Codable, Sendable {
    case status
    case send
    case list
    case clear
}

public struct NotificationRecord: Codable, Sendable, Equatable {
    public let identifier: String
    public let state: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let threadIdentifier: String

    public init(identifier: String, state: String, title: String, subtitle: String, body: String, threadIdentifier: String) {
        self.identifier = identifier
        self.state = state
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.threadIdentifier = threadIdentifier
    }
}

public struct NotificationPayload: Codable, Sendable {
    public var title: String
    public var subtitle: String
    public var body: String
    public var identifier: String
    public var threadIdentifier: String
    public var sound: String

    public init(
        title: String,
        subtitle: String,
        body: String,
        identifier: String,
        threadIdentifier: String,
        sound: String
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.identifier = identifier
        self.threadIdentifier = threadIdentifier
        self.sound = sound
    }
}

public struct WorkerRequest: Codable, Sendable {
    public var operation: WorkerOperation
    public var payload: NotificationPayload?
    public var notificationIdentifiers: [String]
    public var clearAll: Bool

    public init(operation: WorkerOperation, payload: NotificationPayload? = nil,
                notificationIdentifiers: [String] = [], clearAll: Bool = false) {
        self.operation = operation
        self.payload = payload
        self.notificationIdentifiers = notificationIdentifiers
        self.clearAll = clearAll
    }
}

public struct WorkerResponse: Codable, Sendable {
    public var success: Bool
    public var message: String
    public var bundleIdentifier: String
    public var appName: String
    public var appPath: String
    public var macOSVersion: String
    public var authorizationStatus: String
    public var alertSetting: String?
    public var alertStyle: String?
    public var notificationCenterSetting: String?
    public var requestIdentifier: String?
    public var apiAccepted: Bool?
    public var apiSubmittedAtUTC: String?
    public var apiSubmittedMonotonicNanoseconds: UInt64?
    public var requestCallbackDurationMilliseconds: Int64?
    public var failureExitCode: Int32?
    public var notifications: [NotificationRecord]?
    public var removedCount: Int?

    public init(
        success: Bool,
        message: String,
        bundleIdentifier: String,
        appName: String,
        appPath: String,
        macOSVersion: String,
        authorizationStatus: String,
        alertSetting: String? = nil,
        alertStyle: String? = nil,
        notificationCenterSetting: String? = nil,
        requestIdentifier: String? = nil,
        apiAccepted: Bool? = nil,
        apiSubmittedAtUTC: String? = nil,
        apiSubmittedMonotonicNanoseconds: UInt64? = nil,
        requestCallbackDurationMilliseconds: Int64? = nil,
        failureExitCode: Int32? = nil,
        notifications: [NotificationRecord]? = nil,
        removedCount: Int? = nil
    ) {
        self.success = success
        self.message = message
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.appPath = appPath
        self.macOSVersion = macOSVersion
        self.authorizationStatus = authorizationStatus
        self.alertSetting = alertSetting
        self.alertStyle = alertStyle
        self.notificationCenterSetting = notificationCenterSetting
        self.requestIdentifier = requestIdentifier
        self.apiAccepted = apiAccepted
        self.apiSubmittedAtUTC = apiSubmittedAtUTC
        self.apiSubmittedMonotonicNanoseconds = apiSubmittedMonotonicNanoseconds
        self.requestCallbackDurationMilliseconds = requestCallbackDurationMilliseconds
        self.failureExitCode = failureExitCode
        self.notifications = notifications
        self.removedCount = removedCount
    }
}

public struct CLIError: Error, Sendable {
    public let exitCode: Int32
    public let message: String

    public init(_ exitCode: Int32, _ message: String) {
        self.exitCode = exitCode
        self.message = message
    }
}

public enum ExitCode {
    public static let success: Int32 = 0
    public static let invalidUsage: Int32 = 2
    public static let permissionDenied: Int32 = 3
    public static let unavailable: Int32 = 4
    public static let partialBatch: Int32 = 5
    public static let internalError: Int32 = 6
    public static let cancelled: Int32 = 130
}
