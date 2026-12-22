import AppKit
import UserNotifications
import Foundation

private let resultURL = URL(fileURLWithPath: CommandLine.arguments.last ?? "")

private func report(_ message: String) {
    print(message)
    guard !resultURL.path.isEmpty else { return }
    do {
        let line = message + "\n"
        if FileManager.default.fileExists(atPath: resultURL.path) {
            let handle = try FileHandle(forWritingTo: resultURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
            try handle.close()
        } else {
            try line.write(to: resultURL, atomically: true, encoding: .utf8)
        }
    } catch {
        fputs("could not write probe result: \(error.localizedDescription)\n", stderr)
    }
}

final class ProbeDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        report("launched bundle=\(Bundle.main.bundleIdentifier ?? "unknown") path=\(Bundle.main.bundleURL.path)")
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            DispatchQueue.main.async {
                if let error {
                    report("authorization error: \(error.localizedDescription)")
                }
                if error == nil && !granted {
                    report("authorization denied")
                }
                if error == nil && granted {
                    report("authorization granted")
                }

                let requestID = "notigen.m0.\(UUID().uuidString.lowercased())"
                let content = UNMutableNotificationContent()
                content.title = "NotiGen Probe \(requestID.suffix(8))"
                content.body = "Unique Milestone 0 request from NotiGen Probe."
                let request = UNNotificationRequest(
                    identifier: requestID,
                    content: content,
                    trigger: nil
                )
                report("submitting request id=\(requestID)")
                center.add(request) { error in
                    DispatchQueue.main.async {
                        if let error {
                            report("request error: \(error.localizedDescription)")
                        } else {
                            report("request accepted by UserNotifications id=\(requestID)")
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            center.getDeliveredNotifications { notifications in
                                let found = notifications.contains {
                                    $0.request.identifier == requestID
                                }
                                DispatchQueue.main.async {
                                    report("delivered-list contains request id=\(requestID): \(found)")
                                    NSApp.terminate(nil)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

let app = NSApplication.shared
let delegate = ProbeDelegate()
app.delegate = delegate
app.run()
