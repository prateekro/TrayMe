import os

/// Unified logging. User content is never logged, only counts and error descriptions.
nonisolated enum Log {
    private static let subsystem = "com.openprai.TrayMe"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let storage = Logger(subsystem: subsystem, category: "storage")
    static let clipboard = Logger(subsystem: subsystem, category: "clipboard")
    static let files = Logger(subsystem: subsystem, category: "files")
}
