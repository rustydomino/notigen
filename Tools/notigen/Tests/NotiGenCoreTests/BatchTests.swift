import Foundation
import Testing
@testable import NotiGenCore

private final class TestClock {
    var ticks: UInt64 = 0
}

@Test func uniqueBatchPlanHasOrderedIDsAndThreads() throws {
    let plan = try BatchPlan(
        options: BatchOptions(count: 3, intervalMilliseconds: 0, grouping: .unique, prefix: "Dismissal test"),
        runID: "run-123"
    )

    #expect(plan.items.map(\.sequence) == [1, 2, 3])
    #expect(plan.items.map(\.title) == [
        "Dismissal test 001/003", "Dismissal test 002/003", "Dismissal test 003/003"
    ])
    #expect(plan.items.map(\.payload.identifier) == [
        "notigen.run-123.1", "notigen.run-123.2", "notigen.run-123.3"
    ])
    #expect(Set(plan.items.map(\.payload.threadIdentifier)).count == 3)
}

@Test func sharedAndNoThreadGroupingAreDeterministic() throws {
    let shared = try BatchPlan(
        options: BatchOptions(count: 2, grouping: .shared, thread: "m2-stack"), runID: "run-shared"
    )
    #expect(shared.items.map(\.payload.threadIdentifier) == ["m2-stack", "m2-stack"])

    let none = try BatchPlan(
        options: BatchOptions(count: 2, grouping: .none), runID: "run-none"
    )
    #expect(none.items.allSatisfy { $0.payload.threadIdentifier.isEmpty })
}

@Test func batchLimitsRequireForceAndEnforceHardMaximum() throws {
    #expect(throws: CLIError.self) {
        try BatchPlan(options: BatchOptions(count: 101), runID: "over-cap")
    }
    let forced = try BatchPlan(options: BatchOptions(count: 101, force: true), runID: "forced")
    #expect(forced.items.count == 101)
    #expect(throws: CLIError.self) {
        try BatchPlan(options: BatchOptions(count: 1001, force: true), runID: "over-hard-cap")
    }
}

@Test func executionRecordsPartialFailuresAndMonotonicSpacing() throws {
    let plan = try BatchPlan(
        options: BatchOptions(count: 3, intervalMilliseconds: 100, prefix: "M2"), runID: "run-partial"
    )
    let clock = TestClock()
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00Z" },
        monotonicNow: { clock.ticks },
        wait: { milliseconds in clock.ticks += UInt64(milliseconds) * 1_000_000 },
        isCancelled: { false },
        submit: { item in
            clock.ticks += 5_000_000
            return BatchSubmission(apiAccepted: item.sequence != 2, message: item.sequence == 2 ? "denied" : "accepted")
        }
    )

    #expect(manifest.status == .partial)
    #expect(manifest.requestedCount == 3)
    #expect(manifest.acceptedCount == 2)
    #expect(manifest.errorCount == 1)
    #expect(manifest.items.map(\.elapsedFromStartMilliseconds) == [0, 100, 200])
    #expect(manifest.items[1].message == "denied")
}

@Test func zeroIntervalSubmitsSequentiallyWithoutWaiting() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 3, intervalMilliseconds: 0), runID: "run-fast")
    let clock = TestClock()
    var waitCount = 0
    var submittedSequences: [Int] = []
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00.000Z" },
        monotonicNow: { clock.ticks },
        wait: { _ in waitCount += 1 },
        isCancelled: { false },
        submit: { item in
            submittedSequences.append(item.sequence)
            clock.ticks += 1_000_000
            return BatchSubmission(apiAccepted: true, message: "accepted")
        }
    )
    #expect(submittedSequences == [1, 2, 3])
    #expect(waitCount == 0)
    #expect(manifest.status == .completed)
}

@Test func slowWorkerDoesNotAddIntervalAfterItsOwnStartupTime() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 2, intervalMilliseconds: 100), runID: "run-slow")
    let clock = TestClock()
    var waitCount = 0
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00.000Z" },
        monotonicNow: { clock.ticks },
        wait: { milliseconds in
            waitCount += 1
            clock.ticks += UInt64(milliseconds) * 1_000_000
        },
        isCancelled: { false },
        submit: { _ in
            let submittedAt = clock.ticks
            clock.ticks += 150_000_000
            return BatchSubmission(
                apiAccepted: true,
                message: "accepted",
                apiSubmittedMonotonicNanoseconds: submittedAt
            )
        }
    )
    #expect(waitCount == 0)
    #expect(manifest.items.map(\.elapsedFromStartMilliseconds) == [0, 150])
}

@Test func interruptionPreservesCompletedItemsInManifest() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 4, intervalMilliseconds: 0), runID: "run-stop")
    var cancelled = false
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00Z" },
        monotonicNow: { 0 },
        wait: { _ in },
        isCancelled: { cancelled },
        submit: { item in
            if item.sequence == 2 { cancelled = true }
            return BatchSubmission(apiAccepted: true, message: "accepted")
        }
    )
    #expect(manifest.status == .interrupted)
    #expect(manifest.items.count == 2)
    #expect(manifest.acceptedCount == 2)
}

@Test func manifestRoundTripsAsVersionedJSON() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 1), runID: "run-json")
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00Z" },
        monotonicNow: { 1_000_000 },
        wait: { _ in },
        isCancelled: { false },
        submit: { _ in BatchSubmission(apiAccepted: true, message: "accepted") }
    )
    let decoded = try JSONDecoder().decode(BatchManifest.self, from: JSONEncoder().encode(manifest))
    #expect(decoded.schemaVersion == 2)
    #expect(decoded.runID == "run-json")
    #expect(decoded.items.count == 1)
    #expect(decoded.status == .completed)
}

@Test func mixedSendersRouteRoundRobinWithoutIdentifierCollisions() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 6, senders: ["mail", "chat", "default"]), runID: "run-mixed")
    #expect(plan.items.map(\.sender) == ["mail", "chat", "default", "mail", "chat", "default"])
    #expect(plan.items.map { $0.payload.subtitle } == [
        "NotiGen Mail", "NotiGen Chat", "NotiGen Default", "NotiGen Mail", "NotiGen Chat", "NotiGen Default"
    ])
    #expect(plan.items.map(\.senderBundleIdentifier) == [
        "dev.notigen.sender.mail", "dev.notigen.sender.chat", "dev.notigen.sender.default",
        "dev.notigen.sender.mail", "dev.notigen.sender.chat", "dev.notigen.sender.default"
    ])
    #expect(Set(plan.items.map { $0.payload.identifier }).count == 6)
}

@Test func unknownAndDuplicateSendersAreRejected() throws {
    #expect(throws: CLIError.self) { try BatchPlan(options: BatchOptions(senders: ["other"])) }
    #expect(throws: CLIError.self) { try BatchPlan(options: BatchOptions(senders: ["mail", "mail"])) }
}

@Test func mixedSenderResultsRetainEachRouteAndPartialFailures() throws {
    let plan = try BatchPlan(options: BatchOptions(count: 3, senders: ["default", "mail", "chat"]), runID: "run-results")
    let manifest = BatchExecutor.execute(
        plan: plan,
        utcNow: { "2026-12-22T12:00:00Z" },
        monotonicNow: { 0 },
        wait: { _ in },
        isCancelled: { false },
        submit: { item in
            BatchSubmission(apiAccepted: item.sender != "mail", message: item.sender == "mail" ? "denied" : "accepted")
        }
    )
    #expect(manifest.status == .partial)
    #expect(manifest.acceptedCount == 2)
    #expect(manifest.errorCount == 1)
    #expect(manifest.items.map(\.sender) == ["default", "mail", "chat"])
    #expect(manifest.items.map(\.senderBundleIdentifier) == [
        "dev.notigen.sender.default", "dev.notigen.sender.mail", "dev.notigen.sender.chat"
    ])
    #expect(manifest.items[1].message == "denied")
}

@Test func senderRegistryHasDistinctBundleIdentifiers() {
    #expect(SenderRegistry.all.map(\.key) == ["default", "mail", "chat"])
    #expect(Set(SenderRegistry.all.map(\.bundleIdentifier)).count == SenderRegistry.all.count)
}
