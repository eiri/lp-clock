import Foundation

struct DigitalClock {
    enum Field: Int, CaseIterable {
        case month, day, hour, minute, second

        var component: Calendar.Component {
            switch self {
            case .month: .month
            case .day: .day
            case .hour: .hour
            case .minute: .minute
            case .second: .second
            }
        }
    }

    static let spectrum: [UInt8] = [5, 9, 13, 17, 21, 33, 45, 49]
    static let fieldColors: [UInt8] = [9, 13, 21, 45, 49]
    private static let digits = [
        ["111", "101", "101", "101", "111"],
        ["010", "110", "010", "010", "111"],
        ["111", "001", "111", "100", "111"],
        ["111", "001", "111", "001", "111"],
        ["101", "101", "111", "001", "001"],
        ["111", "100", "111", "001", "111"],
        ["111", "100", "111", "101", "111"],
        ["111", "001", "001", "001", "001"],
        ["111", "101", "111", "101", "111"],
        ["111", "101", "111", "001", "111"],
    ]

    var field: Field = .second
    var color: UInt8 = spectrum.last!

    mutating func press(_ pad: UInt8) {
        switch pad {
        case 24...28:
            field = Field(rawValue: Int(pad - 24))!
            color = Self.fieldColors[field.rawValue]
        case 11...18: color = Self.spectrum[Int(pad - 11)]
        default: break
        }
    }

    func frame(date: Date, calendar: Calendar = .current) -> ClockFrame {
        let value = calendar.component(field.component, from: date)
        var colors = [UInt8](repeating: 0, count: 64)

        // Keep the units at columns 6–8; omit the tens below ten.
        for (digit, column) in [(value / 10, 1), (value % 10, 5)] {
            if column == 1 && value < 10 { continue }
            for (row, pixels) in Self.digits[digit].enumerated() {
                for (offset, pixel) in pixels.enumerated() where pixel == "1" {
                    colors[(7 - row) * 8 + column + offset] = color
                }
            }
        }

        for (index, hue) in Self.spectrum.enumerated() { colors[index] = hue }
        for (index, hue) in Self.fieldColors.enumerated() { colors[11 + index] = hue }
        return ClockFrame(colors: colors)
    }
}

// Preserve running status across packets and ignore releases and system messages.
struct PadInput {
    private var status: UInt8 = 0
    private var data: [UInt8] = []

    mutating func presses(_ bytes: [UInt8]) -> [UInt8] {
        var pads: [UInt8] = []
        for byte in bytes {
            if byte >= 0xF8 { continue }
            if byte >= 0x80 {
                status = byte < 0xF0 ? byte : 0
                data.removeAll(keepingCapacity: true)
                continue
            }
            guard status != 0 else { continue }
            data.append(byte)
            let length = [0xC0, 0xD0].contains(status & 0xF0) ? 1 : 2
            if data.count == length {
                if status & 0xF0 == 0x90 && data[1] > 0 { pads.append(data[0]) }
                data.removeAll(keepingCapacity: true)
            }
        }
        return pads
    }
}
