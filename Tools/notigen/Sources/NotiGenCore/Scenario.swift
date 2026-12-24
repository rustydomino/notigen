import Foundation

public struct NotificationTemplates: Codable, Sendable, Equatable {
    public let title: String
    public let subtitle: String
    public let body: String

    public init(title: String, subtitle: String, body: String) {
        self.title = NotificationTextPolicy.sanitize(title)
        self.subtitle = NotificationTextPolicy.sanitize(subtitle)
        self.body = NotificationTextPolicy.sanitize(body)
    }
}

public struct ScenarioDefinition: Codable, Sendable, Equatable {
    public static let maximumFileSizeBytes = 1_048_576

    public let schemaVersion: Int
    public let name: String
    public let count: Int
    public let intervalMilliseconds: Int
    public let senders: [String]
    public let grouping: BatchGrouping
    public let templates: NotificationTemplates

    private enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case name, count, senders, grouping
        case intervalMilliseconds = "interval_ms"
        case titleTemplate = "title_template"
        case subtitleTemplate = "subtitle_template"
        case bodyTemplate = "body_template"
    }

    public init(
        schemaVersion: Int = 1,
        name: String,
        count: Int,
        intervalMilliseconds: Int,
        senders: [String],
        grouping: BatchGrouping,
        titleTemplate: String,
        subtitleTemplate: String,
        bodyTemplate: String
    ) throws {
        self.schemaVersion = schemaVersion
        self.name = NotificationTextPolicy.sanitize(name)
        self.count = count
        self.intervalMilliseconds = intervalMilliseconds
        self.senders = senders
        self.grouping = grouping
        self.templates = NotificationTemplates(title: titleTemplate, subtitle: subtitleTemplate, body: bodyTemplate)
        try validate()
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        name = NotificationTextPolicy.sanitize(try container.decode(String.self, forKey: .name))
        count = try container.decode(Int.self, forKey: .count)
        intervalMilliseconds = try container.decode(Int.self, forKey: .intervalMilliseconds)
        senders = try container.decode([String].self, forKey: .senders)
        grouping = try container.decode(BatchGrouping.self, forKey: .grouping)
        templates = NotificationTemplates(
            title: try container.decode(String.self, forKey: .titleTemplate),
            subtitle: try container.decode(String.self, forKey: .subtitleTemplate),
            body: try container.decode(String.self, forKey: .bodyTemplate)
        )
        try validate()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(name, forKey: .name)
        try container.encode(count, forKey: .count)
        try container.encode(intervalMilliseconds, forKey: .intervalMilliseconds)
        try container.encode(senders, forKey: .senders)
        try container.encode(grouping, forKey: .grouping)
        try container.encode(templates.title, forKey: .titleTemplate)
        try container.encode(templates.subtitle, forKey: .subtitleTemplate)
        try container.encode(templates.body, forKey: .bodyTemplate)
    }

    public static func parse(_ data: Data) throws -> ScenarioDefinition {
        guard data.count <= maximumFileSizeBytes else {
            throw CLIError(ExitCode.invalidUsage, "scenario file exceeds the 1 MiB size limit")
        }
        let expected: Set<String> = [
            "schema_version", "name", "count", "interval_ms", "senders", "grouping",
            "title_template", "subtitle_template", "body_template"
        ]
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any] else {
            throw CLIError(ExitCode.invalidUsage, "scenario must be a JSON object")
        }
        let keys = Set(dictionary.keys)
        if let unknown = keys.subtracting(expected).sorted().first {
            throw CLIError(ExitCode.invalidUsage, "unknown scenario field '\(unknown)'")
        }
        if let missing = expected.subtracting(keys).sorted().first {
            throw CLIError(ExitCode.invalidUsage, "missing scenario field '\(missing)'")
        }
        do {
            let scenario = try JSONDecoder().decode(ScenarioDefinition.self, from: data)
            guard scenario.schemaVersion == 1 else {
                throw CLIError(ExitCode.invalidUsage, "unsupported scenario schema_version \(scenario.schemaVersion); supported version is 1")
            }
            return scenario
        } catch let error as CLIError {
            throw error
        } catch {
            throw CLIError(ExitCode.invalidUsage, "invalid scenario JSON: \(error.localizedDescription)")
        }
    }

    public func batchOptions(force: Bool) throws -> BatchOptions {
        BatchOptions(count: count, intervalMilliseconds: intervalMilliseconds, senders: senders,
                     grouping: grouping, prefix: name, force: force, templates: templates)
    }

    private func validate() throws {
        guard schemaVersion == 1 else {
            throw CLIError(ExitCode.invalidUsage, "unsupported scenario schema_version \(schemaVersion); supported version is 1")
        }
        guard !name.isEmpty, name.count <= 100, !name.unicodeScalars.contains(where: { $0.value == 0 }) else {
            throw CLIError(ExitCode.invalidUsage, "scenario name must be 1–100 characters and contain no NUL")
        }
        _ = try BatchPlan(options: BatchOptions(count: count, intervalMilliseconds: intervalMilliseconds,
                                                senders: senders, grouping: grouping, prefix: name, force: true),
                          runID: "validation")
        guard ![templates.title, templates.subtitle, templates.body].allSatisfy(\.isEmpty) else {
            throw CLIError(ExitCode.invalidUsage, "scenario must provide at least one non-empty notification template")
        }
        for (field, template, maximum) in [
            ("title_template", templates.title, NotificationTextPolicy.titleLimit),
            ("subtitle_template", templates.subtitle, NotificationTextPolicy.subtitleLimit),
            ("body_template", templates.body, NotificationTextPolicy.bodyLimit)
        ] {
            guard template.count <= maximum, !template.unicodeScalars.contains(where: { $0.value == 0 }) else {
                throw CLIError(ExitCode.invalidUsage, "scenario \(field) exceeds its \(maximum)-character limit or contains NUL")
            }
            try TemplateExpander.validate(template)
        }
    }
}

public enum TemplateExpander {
    public static let supportedPlaceholders: Set<String> = ["index", "count", "run_id", "sender", "index:03", "count:03"]

    public static func validate(_ template: String) throws {
        _ = try expand(template, index: 1, count: 1, runID: "validation", sender: "default")
    }

    public static func expand(_ template: String, index: Int, count: Int, runID: String, sender: String) throws -> String {
        let values = [
            "index": String(index), "count": String(count), "run_id": runID, "sender": sender,
            "index:03": String(format: "%03d", index), "count:03": String(format: "%03d", count)
        ]
        var result = ""
        var cursor = template.startIndex
        while cursor < template.endIndex {
            let character = template[cursor]
            if character == "}" { throw CLIError(ExitCode.invalidUsage, "template contains an unmatched '}'") }
            guard character == "{" else {
                result.append(character)
                cursor = template.index(after: cursor)
                continue
            }
            guard let closing = template[cursor...].firstIndex(of: "}") else {
                throw CLIError(ExitCode.invalidUsage, "template contains an unmatched '{'")
            }
            let tokenStart = template.index(after: cursor)
            let token = String(template[tokenStart..<closing])
            guard let value = values[token] else {
                throw CLIError(ExitCode.invalidUsage, "unsupported template placeholder '{\(token)}'")
            }
            result += value
            cursor = template.index(after: closing)
        }
        return result
    }
}
