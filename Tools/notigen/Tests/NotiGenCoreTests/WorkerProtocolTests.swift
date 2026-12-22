import Foundation
import Testing
@testable import NotiGenCore

@Test func workerRequestRoundTripsUnicodeContent() throws {
    let payload = NotificationPayload(
        title: "こんにちは 🌱",
        subtitle: "NotiGen",
        body: "Quoted text: \"hello\"",
        identifier: "notigen.test.001",
        threadIdentifier: "test-thread",
        sound: "none"
    )
    let original = WorkerRequest(operation: .send, payload: payload)
    let decoded = try JSONDecoder().decode(WorkerRequest.self, from: JSONEncoder().encode(original))
    #expect(decoded.operation == .send)
    #expect(decoded.payload?.title == payload.title)
    #expect(decoded.payload?.body == payload.body)
    #expect(decoded.payload?.identifier == payload.identifier)
}

@Test func responseRoundTripsErrorDetails() throws {
    let original = WorkerResponse(
        success: false,
        message: "permission denied",
        bundleIdentifier: "dev.notigen.sender.default",
        appName: "NotiGen Default",
        appPath: "/Applications/NotiGen Default.app",
        macOSVersion: "macOS 27.3",
        authorizationStatus: "denied",
        failureExitCode: ExitCode.permissionDenied
    )
    let decoded = try JSONDecoder().decode(WorkerResponse.self, from: JSONEncoder().encode(original))
    #expect(decoded.failureExitCode == ExitCode.permissionDenied)
    #expect(decoded.authorizationStatus == "denied")
}
