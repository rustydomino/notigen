import AppKit
import Foundation
import NotiGenCore
@preconcurrency import UserNotifications

@MainActor
final class SenderDelegate: NSObject, NSApplicationDelegate, @unchecked Sendable {
    private var requestURL: URL?
    private var responseURL: URL?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count == 2 else {
            fputs("NotiGen sender requires request and response paths\n", stderr)
            NSApp.terminate(nil)
            return
        }
        requestURL = URL(fileURLWithPath: args[0])
        responseURL = URL(fileURLWithPath: args[1])

        do {
            let data = try Data(contentsOf: argsURL(args[0]))
            let request = try JSONDecoder().decode(WorkerRequest.self, from: data)
            handle(request)
        } catch {
            finish(success: false, message: "could not read worker request: \(error.localizedDescription)",
                   authorizationStatus: "unknown", failureExitCode: ExitCode.internalError)
        }
    }

    private func argsURL(_ path: String) -> URL { URL(fileURLWithPath: path) }

    private func handle(_ request: WorkerRequest) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                switch request.operation {
                case .status:
                    self.reportStatus(settings.authorizationStatus)
                case .authorize:
                    if settings.authorizationStatus == .notDetermined {
                        self.requestAuthorization(center)
                    } else if self.isAuthorized(settings.authorizationStatus) {
                        self.finish(success: true, message: "Notification authorization is enabled.",
                                    authorizationStatus: self.statusName(settings.authorizationStatus))
                    } else {
                        self.requestAuthorization(center)
                    }
                case .send:
                    guard let payload = request.payload else {
                        self.finish(success: false, message: "worker request is missing notification content",
                                    authorizationStatus: self.statusName(settings.authorizationStatus),
                                    failureExitCode: ExitCode.invalidUsage)
                        return
                    }
                    if settings.authorizationStatus == .notDetermined {
                        self.requestAuthorization(center) { refreshed in
                            self.send(payload, status: refreshed)
                        }
                    } else {
                        self.send(payload, status: settings.authorizationStatus)
                    }
                case .list:
                    self.listNotifications(center, status: settings.authorizationStatus)
                case .clear:
                    self.clear(request, center: center, status: settings.authorizationStatus)
                }
            }
        }
    }

    private func requestAuthorization(
        _ center: UNUserNotificationCenter,
        completion: (@MainActor @Sendable (UNAuthorizationStatus) -> Void)? = nil
    ) {
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            center.getNotificationSettings { settings in
                DispatchQueue.main.async {
                    if let completion {
                        completion(settings.authorizationStatus)
                    } else if granted && self.isAuthorized(settings.authorizationStatus) {
                        self.finish(success: true, message: "Notification authorization granted.",
                                    authorizationStatus: self.statusName(settings.authorizationStatus))
                    } else {
                        let detail = error.map { ": \($0.localizedDescription)" } ?? ""
                        self.finish(success: false,
                                    message: "Notification authorization was not granted\(detail). Enable \(self.displayName) in System Settings > Notifications.",
                                    authorizationStatus: self.statusName(settings.authorizationStatus),
                                    failureExitCode: ExitCode.permissionDenied)
                    }
                }
            }
        }
    }

    private func send(_ payload: NotificationPayload, status: UNAuthorizationStatus) {
        guard isAuthorized(status) else {
            finish(success: false,
                   message: "Notification authorization is \(statusName(status)). Enable \(displayName) in System Settings > Notifications, then retry.",
                   authorizationStatus: statusName(status), failureExitCode: ExitCode.permissionDenied)
            return
        }

        let content = UNMutableNotificationContent()
        content.title = payload.title
        content.subtitle = payload.subtitle
        content.body = payload.body
        content.threadIdentifier = payload.threadIdentifier
        if payload.sound == "default" { content.sound = .default }
        let request = UNNotificationRequest(identifier: payload.identifier, content: content, trigger: nil)
        let timestampFormatter = ISO8601DateFormatter()
        timestampFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let submittedAtUTC = timestampFormatter.string(from: Date())
        let submittedAtMonotonic = DispatchTime.now().uptimeNanoseconds
        UNUserNotificationCenter.current().add(request) { error in
            let callbackDuration = Int64((DispatchTime.now().uptimeNanoseconds &- submittedAtMonotonic) / 1_000_000)
            Task { @MainActor in
                if let error {
                    let isPermissionError = (error as NSError).domain == UNErrorDomain
                        && (error as NSError).code == 1
                    self.finish(success: false,
                                message: "macOS rejected the notification request: \(error.localizedDescription)",
                                authorizationStatus: self.statusName(status),
                                requestIdentifier: payload.identifier,
                                apiAccepted: false,
                                apiSubmittedAtUTC: submittedAtUTC,
                                apiSubmittedMonotonicNanoseconds: submittedAtMonotonic,
                                requestCallbackDurationMilliseconds: callbackDuration,
                                failureExitCode: isPermissionError ? ExitCode.permissionDenied : ExitCode.internalError)
                } else {
                    self.finish(success: true,
                                message: "Notification request accepted by macOS; visible presentation is not guaranteed.",
                                authorizationStatus: self.statusName(status),
                                requestIdentifier: payload.identifier,
                                apiAccepted: true,
                                apiSubmittedAtUTC: submittedAtUTC,
                                apiSubmittedMonotonicNanoseconds: submittedAtMonotonic,
                                requestCallbackDurationMilliseconds: callbackDuration)
                }
            }
        }
    }

    private func reportStatus(_ status: UNAuthorizationStatus) {
        let enabled = isAuthorized(status)
        let message = enabled
            ? "Sender is ready to submit notification requests."
            : "Enable \(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "NotiGen Default") in System Settings > Notifications."
        finish(success: true, message: message, authorizationStatus: statusName(status))
    }

    private func listNotifications(_ center: UNUserNotificationCenter, status: UNAuthorizationStatus) {
        center.getDeliveredNotifications { delivered in
            center.getPendingNotificationRequests { pending in
                let records = delivered.map { notification in
                    NotificationRecord(identifier: notification.request.identifier, state: "delivered",
                                       title: notification.request.content.title,
                                       subtitle: notification.request.content.subtitle,
                                       body: notification.request.content.body,
                                       threadIdentifier: notification.request.content.threadIdentifier)
                } + pending.map { request in
                    NotificationRecord(identifier: request.identifier, state: "pending",
                                       title: request.content.title, subtitle: request.content.subtitle,
                                       body: request.content.body, threadIdentifier: request.content.threadIdentifier)
                }
                let deliveredCount = delivered.count
                let pendingCount = pending.count
                DispatchQueue.main.async {
                    self.finish(success: true,
                                message: "Listed \(deliveredCount) delivered and \(pendingCount) pending notification(s) owned by this sender.",
                                authorizationStatus: self.statusName(status), notifications: records)
                }
            }
        }
    }

    private func clear(_ request: WorkerRequest, center: UNUserNotificationCenter, status: UNAuthorizationStatus) {
        if request.clearAll {
            guard request.notificationIdentifiers.isEmpty else {
                finish(success: false, message: "clearAll cannot be combined with notification identifiers",
                       authorizationStatus: statusName(status), failureExitCode: ExitCode.invalidUsage)
                return
            }
            center.removeAllDeliveredNotifications()
            center.removeAllPendingNotificationRequests()
            finish(success: true, message: "Requested removal of all delivered and pending notifications owned by this sender.",
                   authorizationStatus: statusName(status))
            return
        }
        let identifiers = Array(Set(request.notificationIdentifiers)).sorted()
        guard !identifiers.isEmpty else {
            finish(success: false, message: "clear requires notification identifiers or an explicit clearAll request",
                   authorizationStatus: statusName(status), failureExitCode: ExitCode.invalidUsage)
            return
        }
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        finish(success: true, message: "Requested removal of \(identifiers.count) delivered/pending notification identifier(s) owned by this sender.",
               authorizationStatus: statusName(status), removedCount: identifiers.count)
    }

    private func isAuthorized(_ status: UNAuthorizationStatus) -> Bool {
        status == .authorized || status == .provisional
    }

    private var displayName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "NotiGen Sender"
    }

    private func statusName(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .notDetermined: return "notDetermined"
        case .denied: return "denied"
        case .authorized: return "authorized"
        case .provisional: return "provisional"
        @unknown default: return "unknown"
        }
    }

    private func finish(
        success: Bool,
        message: String,
        authorizationStatus: String,
        requestIdentifier: String? = nil,
        apiAccepted: Bool? = nil,
        apiSubmittedAtUTC: String? = nil,
        apiSubmittedMonotonicNanoseconds: UInt64? = nil,
        requestCallbackDurationMilliseconds: Int64? = nil,
        failureExitCode: Int32? = nil,
        notifications: [NotificationRecord]? = nil,
        removedCount: Int? = nil
    ) {
        let response = WorkerResponse(
            success: success,
            message: message,
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "unknown",
            appName: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "NotiGen Default",
            appPath: Bundle.main.bundleURL.path,
            macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            authorizationStatus: authorizationStatus,
            requestIdentifier: requestIdentifier,
            apiAccepted: apiAccepted,
            apiSubmittedAtUTC: apiSubmittedAtUTC,
            apiSubmittedMonotonicNanoseconds: apiSubmittedMonotonicNanoseconds,
            requestCallbackDurationMilliseconds: requestCallbackDurationMilliseconds,
            failureExitCode: failureExitCode,
            notifications: notifications,
            removedCount: removedCount
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(response).write(to: responseURL!, options: .atomic)
        } catch {
            fputs("could not write sender response: \(error.localizedDescription)\n", stderr)
        }
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = SenderDelegate()
app.delegate = delegate
app.run()
