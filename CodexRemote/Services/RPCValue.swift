import Foundation

indirect enum RPCValue: Sendable, Equatable {
    case object([String: RPCValue])
    case array([RPCValue])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    var objectValue: [String: RPCValue]? {
        guard case .object(let value) = self else { return nil }
        return value
    }

    var arrayValue: [RPCValue]? {
        guard case .array(let value) = self else { return nil }
        return value
    }

    var stringValue: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    var intValue: Int? {
        guard case .number(let value) = self else { return nil }
        if !value.isFinite {
            return nil
        }
        return Int(value)
    }

    var boolValue: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    subscript(_ key: String) -> RPCValue? {
        objectValue?[key]
    }

    func toJSONObject() -> Any {
        switch self {
        case .object(let dict):
            return dict.mapValues { $0.toJSONObject() }
        case .array(let array):
            return array.map { $0.toJSONObject() }
        case .string(let value):
            return value
        case .number(let value):
            return value
        case .bool(let value):
            return value
        case .null:
            return NSNull()
        }
    }

    static func fromJSONObject(_ object: Any) -> RPCValue? {
        switch object {
        case let value as [String: Any]:
            var mapped: [String: RPCValue] = [:]
            for (key, rawValue) in value {
                guard let converted = fromJSONObject(rawValue) else {
                    return nil
                }
                mapped[key] = converted
            }
            return .object(mapped)
        case let value as [Any]:
            var mapped: [RPCValue] = []
            mapped.reserveCapacity(value.count)
            for entry in value {
                guard let converted = fromJSONObject(entry) else {
                    return nil
                }
                mapped.append(converted)
            }
            return .array(mapped)
        case let value as String:
            return .string(value)
        case let value as Bool:
            return .bool(value)
        case let value as NSNumber:
            return .number(value.doubleValue)
        case _ as NSNull:
            return .null
        default:
            return nil
        }
    }
}

struct RPCNotification: Sendable {
    let method: String
    let params: RPCValue?
}
