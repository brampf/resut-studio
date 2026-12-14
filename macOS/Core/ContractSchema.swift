import Foundation

/// JSON values and the Draft 2020-12 keywords used by the pinned Engine schemas.
enum ContractJSON: Codable, Equatable, Sendable {
    case object([String: Self])
    case array([Self])
    case string(String)
    case boolean(Bool)
    case number(Double)
    case null

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() { self = .null }
        else if let object = try? value.decode([String: Self].self) { self = .object(object) }
        else if let array = try? value.decode([Self].self) { self = .array(array) }
        else if let string = try? value.decode(String.self) { self = .string(string) }
        else if let boolean = try? value.decode(Bool.self) { self = .boolean(boolean) }
        else { self = .number(try value.decode(Double.self)) }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .object(let object): try value.encode(object)
        case .array(let array): try value.encode(array)
        case .string(let string): try value.encode(string)
        case .boolean(let boolean): try value.encode(boolean)
        case .number(let number): try value.encode(number)
        case .null: try value.encodeNil()
        }
    }

    var members: [String: Self]? { if case .object(let value) = self { value } else { nil } }
    var elements: [Self]? { if case .array(let value) = self { value } else { nil } }
    var text: String? { if case .string(let value) = self { value } else { nil } }
    var number: Double? { if case .number(let value) = self { value } else { nil } }

    subscript(key: String) -> Self? { members?[key] }

    private func isType(_ type: String?) -> Bool {
        switch (type, self) {
        case ("object", .object), ("array", .array), ("string", .string),
             ("boolean", .boolean), ("number", .number), ("null", .null): true
        case ("integer", .number(let value)): value.rounded(.towardZero) == value
        default: false
        }
    }

    func conforms(to schema: Self, definitions: [String: Self]) -> Bool {
        if case .boolean(let allowed) = schema { return allowed }
        guard let rules = schema.members else { return false }
        if let reference = rules["$ref"]?.text {
            let prefix = "#/$defs/"
            guard reference.hasPrefix(prefix), let target = definitions[String(reference.dropFirst(prefix.count))],
                  conforms(to: target, definitions: definitions) else { return false }
        }
        if let type = rules["type"] {
            let types = type.elements ?? [type]
            guard types.contains(where: { isType($0.text) }) else { return false }
        }
        if let expected = rules["const"], self != expected { return false }
        if let values = rules["enum"]?.elements, !values.contains(self) { return false }
        if let variants = rules["anyOf"]?.elements,
           !variants.contains(where: { conforms(to: $0, definitions: definitions) }) { return false }
        if let variants = rules["oneOf"]?.elements,
           variants.filter({ conforms(to: $0, definitions: definitions) }).count != 1 { return false }

        switch self {
        case .object(let object):
            let properties = rules["properties"]?.members ?? [:]
            for required in rules["required"]?.elements ?? [] {
                guard let name = required.text, object[name] != nil else { return false }
            }
            for (name, value) in object {
                if let names = rules["propertyNames"],
                   !Self.string(name).conforms(to: names, definitions: definitions) { return false }
                if let child = properties[name] ?? rules["additionalProperties"],
                   !value.conforms(to: child, definitions: definitions) { return false }
            }
        case .array(let array):
            if let minimum = rules["minItems"]?.number, Double(array.count) < minimum { return false }
            if let maximum = rules["maxItems"]?.number, Double(array.count) > maximum { return false }
            if let items = rules["items"],
               !array.allSatisfy({ $0.conforms(to: items, definitions: definitions) }) { return false }
        case .string(let string):
            let count = Double(string.unicodeScalars.count)
            if let minimum = rules["minLength"]?.number, count < minimum { return false }
            if let maximum = rules["maxLength"]?.number, count > maximum { return false }
            if let pattern = rules["pattern"]?.text {
                // In the pinned schemas a final anchor means the exact end of the string.
                let anchored = pattern.hasSuffix("$") ? String(pattern.dropLast()) + #"\z"# : pattern
                guard Wire.matches(string, anchored) else { return false }
            }
        case .number(let number):
            if let minimum = rules["minimum"]?.number, number < minimum { return false }
            if let maximum = rules["maximum"]?.number, number > maximum { return false }
        case .boolean, .null: break
        }
        return true
    }
}

enum ContractSchema {
    private final class ResourceAnchor {}

    private static let schemas: [String: ContractJSON] = {
        guard let directory = Bundle(for: ResourceAnchor.self).resourceURL?.appending(path: "schemas"),
              let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        else { return [:] }
        let decoder = JSONDecoder()
        var schemas: [String: ContractJSON] = [:]
        for file in files where file.lastPathComponent.hasSuffix(".schema.json") {
            if let data = try? Data(contentsOf: file), let value = try? decoder.decode(ContractJSON.self, from: data) {
                schemas[String(file.lastPathComponent.dropLast(".schema.json".count))] = value
            }
        }
        return schemas
    }()

    static func decodeDocument(_ name: String, from data: Data) throws -> ContractJSON {
        let document = try JSONDecoder().decode(ContractJSON.self, from: data)
        try validate(document, as: name)
        try checkWireTokens(in: data)
        return document
    }

    /// Validate wire details lost by Foundation when decoding JSON to native values.
    static func checkWireTokens(in data: Data, exactIntegers: Bool = false) throws {
        let bytes = Array(data)
        var objects: [Set<String>] = []
        var position = 0
        while position < bytes.count {
            let byte = bytes[position]
            position += 1
            switch byte {
            case 123: objects.append([])
            case 125: _ = objects.popLast()
            case 44:
                let next = nextToken(in: bytes, after: position)
                guard next == bytes.count || (bytes[next] != 93 && bytes[next] != 125) else {
                    throw EngineFailure.protocolError("Engine JSON contains a trailing comma.")
                }
            case 34:
                let start = position - 1
                while position < bytes.count, bytes[position] != 34 {
                    if bytes[position] == 92 { position += 1 }
                    position += 1
                }
                position += 1
                let next = nextToken(in: bytes, after: position)
                if next < bytes.count, bytes[next] == 58, !objects.isEmpty {
                    let key = try JSONDecoder().decode(String.self, from: Data(bytes[start..<position]))
                    guard objects[objects.count - 1].insert(key).inserted else {
                        throw EngineFailure.protocolError("Engine JSON contains a repeated member name.")
                    }
                }
            case 45 where exactIntegers, 48...57 where exactIntegers:
                let start = position - 1
                while position < bytes.count, isNumberByte(bytes[position]) { position += 1 }
                guard isExactInteger(bytes[start..<position]) else {
                    throw EngineFailure.protocolError("Engine JSON contains a non-integer number.")
                }
            default: break
            }
        }
    }

    private static func nextToken(in bytes: [UInt8], after offset: Int) -> Int {
        var next = offset
        while next < bytes.count, [9, 10, 13, 32].contains(bytes[next]) { next += 1 }
        return next
    }

    private static func isNumberByte(_ byte: UInt8) -> Bool {
        switch byte {
        case 43, 45, 46, 48...57, 69, 101: true
        default: false
        }
    }

    private static func isExactInteger(_ token: ArraySlice<UInt8>) -> Bool {
        let exponentIndex = token.firstIndex { $0 == 69 || $0 == 101 } ?? token.endIndex
        let significand = token[..<exponentIndex]
        let digits = significand.filter { (48...57).contains($0) }
        if digits.allSatisfy({ $0 == 48 }) { return true }
        let fractionalCount = significand.firstIndex(of: 46).map { exponentIndex - $0 - 1 } ?? 0
        let trailingZeros = digits.reversed().prefix { $0 == 48 }.count
        let exponent = exponentIndex == token.endIndex
            ? 0
            : Int(String(decoding: token[(exponentIndex + 1)...], as: UTF8.self))
        return exponent.map { $0 >= fractionalCount - trailingZeros } ?? false
    }

    static func validate(_ document: ContractJSON, as name: String) throws {
        guard let schema = schemas[name] else {
            throw EngineFailure.protocolError("Missing Studio Engine schema for \(name).")
        }
        guard document.members != nil,
              document.conforms(to: schema, definitions: schema["$defs"]?.members ?? [:]) else {
            throw EngineFailure.protocolError("Engine output does not match the \(name) contract.")
        }
    }
}

protocol ContractDocument: Decodable {
    static var schemaName: String { get }
    static var exactIntegers: Bool { get }
}

extension ContractDocument { static var exactIntegers: Bool { false } }

extension BuildIdentity: ContractDocument { static let schemaName = "build-identity" }
extension Capabilities: ContractDocument { static let schemaName = "capabilities" }
extension DaemonStatus: ContractDocument { static let schemaName = "daemon-status" }
extension GenerationRequest: ContractDocument { static let schemaName = "generation-request" }
extension GenerationResult: ContractDocument { static let schemaName = "generation-result" }
extension StructuredError: ContractDocument { static let schemaName = "structured-error" }
extension JobEvent: ContractDocument { static let schemaName = "job-event" }
extension JobSnapshot: ContractDocument { static let schemaName = "job-snapshot" }
extension JobSubmission: ContractDocument { static let schemaName = "job-submission" }
extension JobEvent.Transition: ContractDocument { static let schemaName = "job-transition" }
extension IPCResponse: ContractDocument { static let schemaName = "ipc-response" }
