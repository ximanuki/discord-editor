import Foundation
import Testing
@testable import DiscordEditorCore

@Suite("Timestamp picker: tag generation, insertion and formatting")
struct TimestampPickerTests {
    let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    /// 2026-12-07 21:00 JST (Monday)
    let unix: Int64 = 1_796_644_800

    @Test("Picker offers all 7 official styles, relative first")
    func pickerOrder() {
        #expect(TimestampStyle.pickerOrder.map(\.rawValue) == ["R", "f", "F", "d", "D", "t", "T"])
        #expect(Set(TimestampStyle.pickerOrder) == Set(TimestampStyle.allCases))
        #expect(TimestampStyle.relative.japaneseLabel == "相対時間・定番")
    }

    @Test("Generates <t:UNIX:style> and parses it back for every style", arguments: TimestampStyle.allCases)
    func roundTrip(style: TimestampStyle) {
        let tag = TimestampTag.make(unix: unix, style: style)
        #expect(tag == "<t:1796644800:\(style.rawValue)>")
        #expect(MarkdownParser.parseInline(tag) == [.timestamp(unix: unix, style: style)])
        #expect(TimestampTag.make(date: Date(timeIntervalSince1970: 1_796_644_800.9), style: style) == tag)
    }

    @Test("Formats every style in Japanese", arguments: [
        (TimestampStyle.relative, "2時間後"),
        (.shortDateTime, "2026年12月7日 21:00"),
        (.longDateTime, "2026年12月7日月曜日 21:00"),
        (.shortDate, "2026/12/07"),
        (.longDate, "2026年12月7日"),
        (.shortTime, "21:00"),
        (.longTime, "21:00:00"),
    ])
    func formats(style: TimestampStyle, expected: String) {
        let now = Date(timeIntervalSince1970: TimeInterval(unix) - 2 * 3600)
        #expect(DiscordTimestampFormatter.format(unix: unix, style: style, now: now, timeZone: tokyo) == expected)
    }

    @Test("Tooltip shows the full Japanese date with weekday")
    func tooltip() {
        #expect(DiscordTimestampFormatter.tooltip(unix: unix, timeZone: tokyo) == "2026年12月7日 月曜日 21:00")
    }

    @Test("Inserts at the caret and places the caret after the tag")
    func insertsAtCaret() {
        let m = Marked("開始：|")
        let edit = TimestampTag.insert(unix: unix, style: .relative, in: m.text, selection: m.selection)
        #expect(Marked(edit: edit).description == "開始：<t:1796644800:R>|")
    }

    @Test("Replaces the current selection")
    func replacesSelection() {
        #expect(command(.timestamp(unix: unix, style: .shortDateTime), "at [noon] ok") == "at <t:1796644800:f>| ok")
    }

    @Test("Replaces the tag under the caret instead of nesting a new one")
    func replacesExistingTag() {
        let text = "x <t:1:R> y"
        let edit = TimestampTag.insert(unix: unix, style: .longDate, in: text, selection: .caret(5))
        #expect(edit.text == "x <t:1796644800:D> y")
    }

    @Test("Presets: now, +1h, +3h, tomorrow 21:00")
    func presets() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tokyo
        let now = Date(timeIntervalSince1970: 1_796_612_400) // 2026-12-07 12:00 JST
        #expect(TimestampPreset.now.date(from: now, calendar: calendar) == now)
        #expect(TimestampPreset.plusOneHour.date(from: now, calendar: calendar) == now.addingTimeInterval(3600))
        #expect(TimestampPreset.plusThreeHours.date(from: now, calendar: calendar) == now.addingTimeInterval(10800))
        let tomorrow = TimestampPreset.tomorrowEvening.date(from: now, calendar: calendar)
        #expect(tomorrow.timeIntervalSince1970 == 1_796_731_200) // 2026-12-08 21:00 JST
        #expect(TimestampPreset.allCases.map(\.label) == ["今", "+1時間", "+3時間", "明日 21:00"])
    }
}
