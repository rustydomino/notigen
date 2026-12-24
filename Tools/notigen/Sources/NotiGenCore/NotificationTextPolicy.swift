import Foundation

public enum NotificationTextPolicy {
    public static let titleLimit = 128
    public static let subtitleLimit = 128
    public static let bodyLimit = 1_024
    public static let batchPrefixLimit = 118

    /// Removes terminal and line formatting controls while retaining ordinary Unicode text.
    /// Tabs and line separators become spaces so adjacent words remain readable.
    public static func sanitize(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var previousWasSeparator = false

        for scalar in text.unicodeScalars {
            let value = scalar.value
            if value == 0x09 || value == 0x0A || value == 0x0B || value == 0x0C || value == 0x0D ||
                value == 0x2028 || value == 0x2029 {
                if !previousWasSeparator { result.append(" ") }
                previousWasSeparator = true
                continue
            }

            if CharacterSet.controlCharacters.contains(scalar) || isBidirectionalFormattingControl(value) {
                continue
            }

            result.append(scalar)
            previousWasSeparator = false
        }
        return String(result)
    }

    private static func isBidirectionalFormattingControl(_ value: UInt32) -> Bool {
        value == 0x061C || value == 0x200E || value == 0x200F ||
            (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
    }
}
