import Foundation
import NPCore

/// Builds a JSON object from pairs, dropping nil values.
func obj(_ pairs: KeyValuePairs<String, JSONValue?>) -> JSONValue {
    var d: [String: JSONValue] = [:]
    for (k, v) in pairs { if let v { d[k] = v } }
    return .object(d)
}

func arr(_ items: [JSONValue]) -> JSONValue { .array(items) }
func strs(_ items: [String]) -> JSONValue { .array(items.map { .string($0) }) }

extension JSONValue {
    static func from(_ s: String?) -> JSONValue? { s.map { .string($0) } }
    static func from(_ u: URL?) -> JSONValue? { u.map { .string($0.absoluteString) } }

    func encoded() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? enc.encode(self)) ?? Data("null".utf8)
    }

    var compactString: String { String(decoding: encoded(), as: UTF8.self) }

    static func decode(_ data: Data) -> JSONValue? { try? JSONDecoder().decode(JSONValue.self, from: data) }
}

/// JSON-RPC 2.0 and MCP error codes.
enum RPCCode {
    static let parseError = -32700
    static let invalidRequest = -32600
    static let methodNotFound = -32601
    static let invalidParams = -32602
    static let internalError = -32603
    static let headerMismatch = -32020
    static let missingClientCapability = -32021
    static let unsupportedProtocolVersion = -32022
}

enum RPC {
    static func result(id: JSONValue, _ result: JSONValue) -> JSONValue {
        obj(["jsonrpc": "2.0", "id": id, "result": result])
    }

    static func error(id: JSONValue?, code: Int, message: String, data: JSONValue? = nil) -> JSONValue {
        obj(["jsonrpc": "2.0", "id": id ?? .null,
             "error": obj(["code": .number(Double(code)), "message": .string(message), "data": data])])
    }
}
