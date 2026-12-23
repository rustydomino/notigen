import Foundation
import Testing
@testable import NotiGenCore

private func scenarioJSON(_ replacements: [String: String] = [:]) -> Data {
    var object: [String: Any] = [
        "schema_version": 1, "name": "m4-shared", "count": 3, "interval_ms": 0,
        "senders": ["default", "mail", "chat"], "grouping": "shared",
        "title_template": "M4 {index:03}/{count:03}",
        "subtitle_template": "NotiGen {sender}",
        "body_template": "Run {run_id}, item {index}"
    ]
    for (key, value) in replacements {
        if let data = value.data(using: .utf8),
           let decoded = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            object[key] = decoded
        } else {
            object[key] = value
        }
    }
    return try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}

@Test func scenarioTemplatesMapToRoundRobinRunPlan() throws {
    let scenario = try ScenarioDefinition.parse(scenarioJSON())
    let options = try scenario.batchOptions(force: false)
    let plan = try BatchPlan(options: options, runID: "run-scenario", scenarioName: scenario.name)

    #expect(plan.scenarioName == "m4-shared")
    #expect(plan.items.map(\.sender) == ["default", "mail", "chat"])
    #expect(plan.items.map(\.title) == ["M4 001/003", "M4 002/003", "M4 003/003"])
    #expect(plan.items.map { $0.payload.subtitle } == ["NotiGen default", "NotiGen mail", "NotiGen chat"])
    #expect(plan.items.map { $0.payload.body } == [
        "Run run-scenario, item 1", "Run run-scenario, item 2", "Run run-scenario, item 3"
    ])
    #expect(Set(plan.items.map { $0.payload.threadIdentifier }).count == 1)
}

@Test func scenarioRejectsUnknownFieldsAndVersions() throws {
    #expect(throws: CLIError.self) { try ScenarioDefinition.parse(scenarioJSON(["extra": "true"])) }
    #expect(throws: CLIError.self) { try ScenarioDefinition.parse(scenarioJSON(["schema_version": "2"])) }
}

@Test func scenarioRejectsUnknownPlaceholdersAndMalformedJSON() throws {
    #expect(throws: CLIError.self) { try ScenarioDefinition.parse(scenarioJSON(["title_template": "\"{unknown}\""])) }
    #expect(throws: CLIError.self) { try ScenarioDefinition.parse(Data("[]".utf8)) }
    #expect(throws: CLIError.self) { try ScenarioDefinition.parse(Data("{not json}".utf8)) }
}

@Test func templateExpansionSupportsOnlyDocumentedTokens() throws {
    #expect(try TemplateExpander.expand("{index}/{count} {run_id} {sender}", index: 2, count: 12,
                                         runID: "run-1", sender: "mail") == "2/12 run-1 mail")
    #expect(throws: CLIError.self) {
        try TemplateExpander.expand("{index:04}", index: 1, count: 1, runID: "run", sender: "default")
    }
}
