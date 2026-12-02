import Foundation
import Testing
@testable import LPClock

struct DigitalClockTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(second: Int = 9) -> Date {
        calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 23, hour: 14, minute: 58, second: second
        ))!
    }

    private func rows(_ frame: ClockFrame) -> [String] {
        (0..<5).map { row in
            (0..<8).map { column in
                frame.colors[(7 - row) * 8 + column] == 0 ? "." : "#"
            }.joined()
        }
    }

    @Test func defaultsAndLayout() {
        let clock = DigitalClock()
        let frame = clock.frame(date: date(), calendar: calendar)
        #expect(clock.field == .second)
        #expect(clock.color == DigitalClock.spectrum.last)
        #expect(rows(frame) == [".....###", ".....#.#", ".....###", ".......#", ".....###"])
        #expect(Array(frame.colors[16..<24]) == Array(repeating: 0, count: 8))
        #expect(Array(frame.colors[8..<16]) == [0, 0, 0, 9, 13, 21, 45, 49])
        #expect(Array(frame.colors[0..<8]) == DigitalClock.spectrum)
        #expect(frame.colors[24..<64].allSatisfy { $0 == 0 || $0 == clock.color })
    }

    @Test func fixedDigitPositions() {
        let clock = DigitalClock()
        let single = clock.frame(date: date(second: 2), calendar: calendar)
        let double = clock.frame(date: date(second: 12), calendar: calendar)
        #expect(rows(single) == [".....###", ".......#", ".....###", ".....#..", ".....###"])
        #expect(rows(double) == ["..#..###", ".##....#", "..#..###", "..#..#..", ".###.###"])
        for row in 3..<8 {
            #expect(Array(single.colors[(row * 8 + 5)..<(row * 8 + 8)])
                == Array(double.colors[(row * 8 + 5)..<(row * 8 + 8)]))
        }
        #expect(rows(clock.frame(date: date(second: 0), calendar: calendar))
            == [".....###", ".....#.#", ".....#.#", ".....#.#", ".....###"])
    }

    @Test func fieldSelection() {
        var clock = DigitalClock()
        let values = [12, 23, 14, 58, 9]
        for (index, field) in DigitalClock.Field.allCases.enumerated() {
            clock.press(UInt8(24 + index))
            #expect(clock.field == field)
            #expect(clock.color == DigitalClock.fieldColors[index])
            let expected = DigitalClock().frame(date: date(second: values[index]), calendar: calendar)
            #expect(rows(clock.frame(date: date(), calendar: calendar)) == rows(expected))
        }
    }

    @Test func colorSelection() {
        var clock = DigitalClock()
        for (index, color) in DigitalClock.spectrum.enumerated() {
            clock.press(UInt8(11 + index))
            #expect(clock.color == color)
            let frame = clock.frame(date: date(), calendar: calendar)
            #expect(frame.colors[24..<64].allSatisfy { $0 == 0 || $0 == color })
            #expect(Array(frame.colors.prefix(8)) == DigitalClock.spectrum)
        }
        clock.press(88)
        clock.press(23)
        #expect(clock.field == .second)
        #expect(clock.color == DigitalClock.spectrum.last)
    }

    @Test func fieldResetsColor() {
        var clock = DigitalClock()
        for pad: UInt8 in 24...28 {
            clock.press(11)
            #expect(clock.color == DigitalClock.spectrum.first)
            clock.press(pad)
            #expect(clock.color == DigitalClock.fieldColors[Int(pad - 24)])

            // A palette override survives clock updates, not selector presses.
            clock.press(18)
            let frame = clock.frame(date: date(), calendar: calendar)
            #expect(frame.colors[24..<64].allSatisfy { $0 == 0 || $0 == 49 })
            clock.press(pad)
            #expect(clock.color == DigitalClock.fieldColors[Int(pad - 24)])
        }
    }

    @Test func paletteProtocol() {
        let frame = DigitalClock().frame(date: date(), calendar: calendar)
        #expect(frame.message.count == 193)
        for (index, pad) in ClockFrame.pads.enumerated() {
            let offset = 1 + index * 3
            #expect(Array(frame.message[offset..<(offset + 3)]) == [0, pad, frame.colors[index]])
        }
        #expect(frame.message.first == 3)
        #expect(frame.message.allSatisfy { $0 < 128 })
    }

    @Test func midiPresses() {
        var input = PadInput()
        #expect(input.presses([0x90, 24, 127, 0x80, 24, 64, 0x90, 25, 0]) == [24])
        #expect(input.presses([26, 100, 27]) == [26])
        #expect(input.presses([0xF8, 127, 0x91, 28, 127]) == [27, 28])
        #expect(input.presses([0xB0, 11, 127, 0xC0, 12, 13]) == [])
        #expect(input.presses([0xF0, 0, 32, 41, 0xF7, 11, 127]) == [])
        #expect(input.presses([0x90, 11, 1]) == [11])
    }
}
