import Foundation
import NPCore

/// A small JSON Schema checker covering the keywords NotchPress's tool schemas use:
/// `type`, `properties`, `required`, `additionalProperties`, `enum`, `items`, `minLength`, `maxLength`,
/// `maxItems`, `format: uri | date-time | uuid`.
enum SchemaValidator {
    static func validate(_ value: JSONValue, against schema: JSONValue, path: String = "") -> [String] {
        guard let schema = schema.objectValue else { return [] }
        var errors: [String] = []
        let label = path.isEmpty ? "arguments" : "\"\(path)\""

        if let type = schema["type"]?.stringValue, !matches(value, type: type) {
            return ["\(label) should be \(article(type)) \(type), not \(describe(value))."]
        }
        if let options = schema["enum"]?.arrayValue, !options.contains(value) {
            let list = options.compactMap(\.stringValue).joined(separator: ", ")
            errors.append("\(label) must be one of: \(list).")
        }
        if let s = value.stringValue {
            if let min = schema["minLength"]?.intValue, s.count < min {
                errors.append(min == 1 ? "\(label) can't be empty." : "\(label) must be at least \(min) characters.")
            }
            if let max = schema["maxLength"]?.intValue, s.count > max { errors.append("\(label) must be at most \(max) characters.") }
            switch schema["format"]?.stringValue {
            case "uri":
                if let u = URL(string: s), let scheme = u.scheme?.lowercased(), ["http", "https"].contains(scheme), u.host() != nil {} else {
                    errors.append("\(label) must be a full http or https URL.")
                }
            case "date-time":
                if MCPDates.parse(s) == nil { errors.append("\(label) must be an ISO 8601 date and time, such as 2026-12-24T09:00:00-06:00.") }
            case "uuid":
                if UUID(uuidString: s) == nil { errors.append("\(label) must be an id from list_drafts or list_sites.") }
            default: break
            }
        }
        if let arr = value.arrayValue {
            if let max = schema["maxItems"]?.intValue, arr.count > max { errors.append("\(label) can have at most \(max) items.") }
            if let items = schema["items"] {
                for (i, item) in arr.enumerated() { errors += validate(item, against: items, path: "\(path)[\(i)]") }
            }
        }
        if let obj = value.objectValue {
            let props = schema["properties"]?.objectValue ?? [:]
            for key in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where obj[key] == nil || obj[key] == .null {
                errors.append("\(join(path, key)) is required.")
            }
            let additional = schema["additionalProperties"]
            for (key, v) in obj.sorted(by: { $0.key < $1.key }) {
                if let propSchema = props[key] {
                    if v == .null { continue } // null means "leave unset"
                    errors += validate(v, against: propSchema, path: join(path, key))
                } else if additional == .bool(false) {
                    let known = props.keys.sorted().joined(separator: ", ")
                    errors.append("Unknown field \"\(join(path, key))\". Known fields: \(known).")
                } else if let additional, additional.objectValue != nil {
                    errors += validate(v, against: additional, path: join(path, key))
                }
            }
        }
        return errors
    }

    private static func join(_ path: String, _ key: String) -> String { path.isEmpty ? key : "\(path).\(key)" }

    private static func matches(_ v: JSONValue, type: String) -> Bool {
        switch (type, v) {
        case ("string", .string), ("boolean", .bool), ("array", .array), ("object", .object), ("null", .null): true
        case ("number", .number): true
        case ("integer", .number(let d)): d.rounded() == d
        default: false
        }
    }

    private static func article(_ type: String) -> String { ["array", "object", "integer"].contains(type) ? "an" : "a" }

    private static func describe(_ v: JSONValue) -> String {
        switch v {
        case .null: "null"
        case .bool: "a boolean"
        case .number: "a number"
        case .string: "a string"
        case .array: "an array"
        case .object: "an object"
        }
    }
}

enum MCPDates {
    static func parse(_ s: String) -> Date? {
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = full.date(from: s) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: s) { return d }
        // No time zone given: read it in this Mac's time zone.
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = .current
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm"] {
            local.dateFormat = format
            if let d = local.date(from: s) { return d }
        }
        return nil
    }

    static func format(_ d: Date, in tz: TimeZone = .current) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = tz
        return f.string(from: d)
    }
}
