import Foundation

public struct SenderDefinition: Codable, Sendable, Equatable {
    public let key: String
    public let displayName: String
    public let bundleIdentifier: String
    public let appBundleName: String

    public init(key: String, displayName: String, bundleIdentifier: String, appBundleName: String) {
        self.key = key
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.appBundleName = appBundleName
    }
}

public enum SenderRegistry {
    public static let all: [SenderDefinition] = [
        SenderDefinition(key: "default", displayName: "NotiGen Default", bundleIdentifier: "dev.notigen.sender.default", appBundleName: "NotiGen Default.app"),
        SenderDefinition(key: "mail", displayName: "NotiGen Mail", bundleIdentifier: "dev.notigen.sender.mail", appBundleName: "NotiGen Mail.app"),
        SenderDefinition(key: "chat", displayName: "NotiGen Chat", bundleIdentifier: "dev.notigen.sender.chat", appBundleName: "NotiGen Chat.app")
    ]

    public static func definition(for key: String) throws -> SenderDefinition {
        guard let sender = all.first(where: { $0.key == key }) else {
            throw CLIError(ExitCode.invalidUsage, "unknown sender '\(key)'; available senders: \(all.map(\.key).joined(separator: ", "))")
        }
        return sender
    }
}
