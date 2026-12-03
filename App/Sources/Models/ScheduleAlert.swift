import Foundation

/// nil인 항목은 종류별 기본값을 따른다. off는 알림을 끈 명시적 선택이다.
public enum ScheduleAlert: Hashable, Codable, Sendable {
    case off
    case minutes(Int)

    public static let presets: [Self] = [.off, .minutes(0), .minutes(5), .minutes(10), .minutes(15),
                                         .minutes(30), .minutes(60), .minutes(1440)]

    public static func choices(including selected: Self?) -> [Self] {
        guard case let .minutes(custom) = selected, !presets.contains(.minutes(custom)) else { return presets }
        var choices = presets
        let index = choices.firstIndex { if case let .minutes(value) = $0 { return value > custom }; return false }
        choices.insert(.minutes(custom), at: index ?? choices.endIndex)
        return choices
    }

    public var label: String {
        switch self {
        case .off: return "없음"
        case .minutes(0): return "정시"
        case .minutes(let minutes):
            let amount = minutes.magnitude
            let unit = amount.isMultiple(of: 1440) ? "\(amount / 1440)일"
                : amount.isMultiple(of: 60) ? "\(amount / 60)시간" : "\(amount)분"
            return unit + (minutes > 0 ? " 전" : " 후")
        }
    }

    public var relativeOffset: TimeInterval? {
        guard case let .minutes(value) = self else { return nil }
        return -TimeInterval(value) * 60
    }

    public init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let minutes = try? value.decode(Int.self) { self = .minutes(minutes) }
        else if try value.decode(String.self) == "off" { self = .off }
        else { throw DecodingError.dataCorruptedError(in: value, debugDescription: "알 수 없는 알림 값") }
    }

    public func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .off: try value.encode("off")
        case .minutes(let minutes): try value.encode(minutes)
        }
    }
}

public struct ScheduleAlertDefaults: Hashable, Sendable {
    public var event: ScheduleAlert = .minutes(15)
    public var reminder: ScheduleAlert = .minutes(0)
    public init() {}
    public subscript(kind: ScheduleItem.Kind) -> ScheduleAlert {
        kind == .event ? event : reminder
    }
}
