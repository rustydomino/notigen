import Foundation

public enum WorkerOperation: String, Codable, Sendable {
    case status
    case authorize
    case send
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

    public init(operation: WorkerOperation, payload: NotificationPayload? = nil) {
        self.operation = operation
        self.payload = payload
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
    public var requestIdentifier: String?
    public var apiAccepted: Bool?
    public var apiSubmittedAtUTC: String?
    public var apiSubmittedMonotonicNanoseconds: UInt64?
    public var requestCallbackDurationMilliseconds: Int64?
    public var failureExitCode: Int32?

    public init(
        success: Bool,
        message: String,
        bundleIdentifier: String,
        appName: String,
        appPath: String,
        macOSVersion: String,
        authorizationStatus: String,
        requestIdentifier: String? = nil,
        apiAccepted: Bool? = nil,
        apiSubmittedAtUTC: String? = nil,
        apiSubmittedMonotonicNanoseconds: UInt64? = nil,
        requestCallbackDurationMilliseconds: Int64? = nil,
        failureExitCode: Int32? = nil
    ) {
        self.success = success
        self.message = message
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.appPath = appPath
        self.macOSVersion = macOSVersion
        self.authorizationStatus = authorizationStatus
        self.requestIdentifier = requestIdentifier
        self.apiAccepted = apiAccepted
        self.apiSubmittedAtUTC = apiSubmittedAtUTC
        self.apiSubmittedMonotonicNanoseconds = apiSubmittedMonotonicNanoseconds
        self.requestCallbackDurationMilliseconds = requestCallbackDurationMilliseconds
        self.failureExitCode = failureExitCode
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
}
