import SwiftUI
import AppKit
import EventKit
import HueCore

// The widgets that ship with Hue. Each one is a small, self-contained HueWidget; copy one as a starting point.

// MARK: - Clock

public struct ClockWidget: HueWidget {
    public init() {}
    public let id = "clock"
    public var name: String { L("Clock") }
    public var summary: String { L("Time and date, digital or analog, in any time zone.") }
    public let symbol = "clock"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    public var fields: [WidgetField] {
        [WidgetField("face", L("Face"), .choice([.init("digital", L("Digital")), .init("analog", L("Analog"))]), default: "digital"),
         WidgetField("24h", L("24-hour time"), .toggle, default: "true"),
         WidgetField("timezone", L("Time zone"), .text(placeholder: L("e.g. Europe/London (empty = this Mac)")),
                     help: L("An IANA name such as Asia/Tokyo or America/New_York.")),
         WidgetField("label", L("Label"), .text(placeholder: L("e.g. London")))]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 1 }
    public func load(_ ctx: WidgetContext) async throws -> Date { Date() }
    public func sample(_ ctx: WidgetContext) -> Date? {
        Calendar(identifier: .gregorian).date(from: DateComponents(timeZone: zone(ctx), year: 2026, month: 12, day: 1, hour: 10, minute: 9, second: 30))
    }

    func zone(_ ctx: WidgetContext) -> TimeZone { TimeZone(identifier: ctx.string("timezone")) ?? .current }

    public func body(_ value: Date?, ctx: WidgetContext) -> some View {
        let date = value ?? Date()
        let tz = zone(ctx)
        let theme = ctx.theme
        let time = format(date, tz, ctx.bool("24h") ? "HH:mm" : "h:mm")
        let label = ctx.string("label").isEmpty ? (ctx.string("timezone").isEmpty ? format(date, tz, "EEEE") : tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "") : ctx.string("label")
        let analog = ctx.string("face") == "analog"
        return Group {
            switch ctx.size {
            case .small:
                if analog {
                    AnalogClock(date: date, zone: tz, theme: theme).padding(14)
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.secondaryColor)
                        Spacer(minLength: 0)
                        Text(time).font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                            .minimumScaleFactor(0.6).lineLimit(1)
                        Text(format(date, tz, "MMM d")).font(.system(size: 13, weight: .medium)).foregroundStyle(theme.secondaryColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
            case .medium:
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.secondaryColor)
                        Text(time).font(.system(size: 50, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
                            .minimumScaleFactor(0.6)
                        HStack(spacing: 6) {
                            GlassPill(format(date, tz, "EEE d MMM"))
                            if !ctx.bool("24h") { GlassPill(format(date, tz, "a"), selected: true) }
                        }
                    }
                    Spacer(minLength: 0)
                    AnalogClock(date: date, zone: tz, theme: theme).frame(width: 112, height: 112)
                }
                .padding(18)
            case .large:
                VStack(spacing: 12) {
                    AnalogClock(date: date, zone: tz, theme: theme).padding(.horizontal, 28).padding(.top, 10)
                    Text(time).font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text(label + " · " + format(date, tz, "MMMM d")).font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.secondaryColor)
                }
                .padding(18)
            }
        }
    }

    /// Times use fixed patterns; dates follow the user's language and region ("EEE d MMM" is a template).
    func format(_ d: Date, _ tz: TimeZone, _ f: String) -> String {
        let df = DateFormatter(); df.timeZone = tz; df.locale = .current
        if ["HH:mm", "h:mm", "a"].contains(f) { df.dateFormat = f } else { df.setLocalizedDateFormatFromTemplate(f) }
        return df.string(from: d)
    }
}

struct AnalogClock: View {
    let date: Date, zone: TimeZone, theme: WidgetTheme
    var body: some View {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        let s = Double(c.second ?? 0), m = Double(c.minute ?? 0) + s / 60, h = Double((c.hour ?? 0) % 12) + m / 60
        return GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            ZStack {
                Circle().fill(.white.opacity(0.08))
                Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1)
                ForEach(0..<12, id: \.self) { i in
                    Capsule().fill(.white.opacity(i % 3 == 0 ? 0.9 : 0.45))
                        .frame(width: i % 3 == 0 ? 2.5 : 1.5, height: r * (i % 3 == 0 ? 0.14 : 0.08))
                        .offset(y: -r * 0.84).rotationEffect(.degrees(Double(i) * 30))
                }
                hand(width: r * 0.07, length: r * 0.5, angle: h * 30, color: .white)
                hand(width: r * 0.05, length: r * 0.74, angle: m * 6, color: .white)
                hand(width: r * 0.025, length: r * 0.8, angle: s * 6, color: theme.accent.color)
                Circle().fill(theme.accent.color).frame(width: r * 0.09, height: r * 0.09)
            }
            .frame(width: r * 2, height: r * 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
    }
    func hand(width: CGFloat, length: CGFloat, angle: Double, color: Color) -> some View {
        Capsule().fill(color).frame(width: width, height: length)
            .offset(y: -length / 2).rotationEffect(.degrees(angle))
            .shadow(color: .black.opacity(0.2), radius: 1, y: 1)
    }
}

// MARK: - Calendar (EventKit; asks for access only when the widget is added)

public struct CalendarEvent: Hashable, Sendable, Codable {
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var color: RGBA
}

public struct CalendarWidget: HueWidget {
    public init() {}
    public let id = "calendar"
    public var name: String { L("Calendar") }
    public var summary: String { L("Today's date and your next events (asks for Calendar access when added).") }
    public let symbol = "calendar"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    public var fields: [WidgetField] {
        [WidgetField("days", L("Look ahead (days)"), .number(min: 1, max: 14, step: 1), default: "3"),
         WidgetField("allday", L("Show all-day events"), .toggle, default: "true")]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 300 }

    static let store = EKEventStore()

    public func prepare(_ ctx: WidgetContext) async -> String? {
        do {
            let ok = try await Self.store.requestFullAccessToEvents()
            return ok ? nil : L("Calendar access was not allowed. Turn it on in System Settings › Privacy & Security › Calendars.")
        } catch {
            return error.localizedDescription
        }
    }

    public func load(_ ctx: WidgetContext) async throws -> [CalendarEvent] {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw WidgetError.message(L("Allow Calendar access for Hue in System Settings › Privacy & Security › Calendars."))
        }
        let days = Int(ctx.double("days") ?? 3)
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: max(1, days), to: start)!
        let pred = Self.store.predicateForEvents(withStart: Date(), end: end, calendars: nil)
        let showAllDay = ctx.bool("allday")
        return Self.store.events(matching: pred)
            .filter { showAllDay || !$0.isAllDay }
            .sorted { $0.startDate < $1.startDate }
            .prefix(12)
            .map { e in
                let c = e.calendar.map { NSColor(cgColor: $0.cgColor)?.usingColorSpace(.sRGB) } ?? nil
                return CalendarEvent(title: e.title ?? L("Event"), start: e.startDate, end: e.endDate, allDay: e.isAllDay,
                                     color: c.map { RGBA(Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)) } ?? RGBA(hex: "#6fd6c4"))
            }
    }

    /// Fictional events for screenshots.
    public func sample(_ ctx: WidgetContext) -> [CalendarEvent]? {
        let cal = Calendar(identifier: .gregorian)
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: m))! }
        return [
            CalendarEvent(title: L("Design review"), start: at(1, 11), end: at(1, 12), allDay: false, color: RGBA(hex: "#7ee0d2")),
            CalendarEvent(title: L("Lunch with Aki"), start: at(1, 12, 30), end: at(1, 13, 30), allDay: false, color: RGBA(hex: "#ffb340")),
            CalendarEvent(title: L("Ship Hue 1.1"), start: at(1, 16), end: at(1, 17), allDay: false, color: RGBA(hex: "#f7a8c8")),
            CalendarEvent(title: L("Chess club"), start: at(2, 19), end: at(2, 21), allDay: false, color: RGBA(hex: "#a4b8ff")),
            CalendarEvent(title: L("Book: chapter 4"), start: at(3, 9), end: at(3, 10), allDay: false, color: RGBA(hex: "#9fe6a0")),
        ]
    }

    /// "HH:mm" and "d" are fixed patterns; anything else is a template localized for the user's language.
    static func time(_ d: Date, _ f: String = "HH:mm") -> String {
        let df = DateFormatter(); df.locale = .current
        if ["HH:mm", "d"].contains(f) { df.dateFormat = f } else { df.setLocalizedDateFormatFromTemplate(f) }
        return df.string(from: d)
    }

    public func body(_ value: [CalendarEvent]?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let events = value ?? []
        let today = ctx.isSample ? (events.first?.start ?? Date()) : Date()
        return Group {
            switch ctx.size {
            case .small:
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.time(today, "EEEE").uppercased()).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.dark ? theme.accent.color : theme.textColor.opacity(0.9))
                    Text(Self.time(today, "d")).font(.system(size: 40, weight: .semibold, design: .rounded))
                    Spacer(minLength: 0)
                    if let e = events.first {
                        EventRow(event: e, theme: theme, compact: true)
                    } else {
                        Text(value == nil ? " " : L("No more events")).font(.system(size: 11)).foregroundStyle(theme.secondaryColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            case .medium, .large:
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.time(today, "EEEE").uppercased()).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.dark ? theme.accent.color : theme.textColor.opacity(0.9))
                        Text(Self.time(today, "d")).font(.system(size: 44, weight: .semibold, design: .rounded))
                        Text(Self.time(today, "MMMM")).font(.system(size: 12, weight: .medium)).foregroundStyle(theme.secondaryColor)
                        if ctx.size == .large {
                            MonthGrid(date: today, theme: theme).padding(.top, 10)
                        }
                    }
                    .frame(width: ctx.size == .large ? 150 : 84, alignment: .leading)
                    VStack(alignment: .leading, spacing: 7) {
                        if events.isEmpty {
                            Text(value == nil ? L("Loading…") : L("Nothing scheduled")).font(.system(size: 12)).foregroundStyle(theme.secondaryColor)
                        }
                        ForEach(Array(events.prefix(ctx.size == .large ? 8 : 3).enumerated()), id: \.offset) { _, e in
                            EventRow(event: e, theme: theme, compact: false)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(16)
            }
        }
    }
}

struct EventRow: View {
    let event: CalendarEvent, theme: WidgetTheme, compact: Bool
    var body: some View {
        HStack(spacing: 7) {
            Capsule().fill(event.color.color).frame(width: 3.5)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title).font(.system(size: compact ? 11 : 12, weight: .semibold)).lineLimit(1)
                Text(event.allDay ? L("All day") : CalendarWidget.time(event.start) + "–" + CalendarWidget.time(event.end))
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.secondaryColor).monospacedDigit()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct MonthGrid: View {
    let date: Date, theme: WidgetTheme
    /// Monday-first one-letter weekday names in the user's language.
    static var weekdayLetters: [String] {
        var cal = Calendar(identifier: .gregorian); cal.locale = .current
        let s = cal.veryShortStandaloneWeekdaySymbols
        return Array(s[1...]) + [s[0]]
    }
    var body: some View {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        let first = cal.date(from: DateComponents(year: comps.year, month: comps.month, day: 1))!
        let offset = (cal.component(.weekday, from: first) + 5) % 7  // Monday first
        let days = cal.range(of: .day, in: .month, for: date)!.count
        let cells = Array(repeating: 0, count: offset) + Array(1...days)
        return VStack(spacing: 3) {
            HStack(spacing: 0) {
                ForEach(Self.weekdayLetters.indices, id: \.self) { i in
                    Text(Self.weekdayLetters[i]).font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.secondaryColor).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 3) {
                ForEach(cells.indices, id: \.self) { i in
                    let d = cells[i]
                    Text(verbatim: d == 0 ? "" : "\(d)").font(.system(size: 9, weight: d == comps.day ? .bold : .medium)).monospacedDigit()
                        .frame(width: 17, height: 15)
                        .background(Circle().fill(d == comps.day ? theme.accent.color.opacity(0.9) : .clear))
                        .foregroundStyle(d == comps.day ? Color.black.opacity(0.8) : theme.textColor)
                }
            }
        }
    }
}

// MARK: - Weather (Open-Meteo, no key; the city is typed by the user, no location access)

public struct WeatherData: Hashable, Sendable, Codable {
    public var place: String
    public var forecast: OpenMeteo.Forecast
}

public enum WidgetError: LocalizedError {
    case message(String)
    public var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}

public struct WeatherWidget: HueWidget {
    public init() {}
    public let id = "weather"
    public var name: String { L("Weather") }
    public var summary: String { L("Current weather and forecast for a city you type (Open-Meteo, no account).") }
    public let symbol = "cloud.sun"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    public var fields: [WidgetField] {
        [WidgetField("city", L("City"), .text(placeholder: L("e.g. Tokyo")), default: "Tokyo",
                     help: L("Hue looks the city up with Open-Meteo. It never uses your Mac's location.")),
         WidgetField("units", L("Units"), .choice([.init("c", "°C"), .init("f", "°F")]), default: "c")]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 20 * 60 }

    public func load(_ ctx: WidgetContext) async throws -> WeatherData {
        let city = ctx.string("city").trimmingCharacters(in: .whitespaces)
        guard !city.isEmpty, let gurl = OpenMeteo.geocodeURL(city: city) else { throw WidgetError.message(L("Type a city in the widget's settings.")) }
        let (gdata, _) = try await URLSession.shared.data(from: gurl)
        guard let place = OpenMeteo.parsePlace(gdata) else { throw WidgetError.message(L("Couldn't find “\(city)”.")) }
        guard let furl = OpenMeteo.forecastURL(place, fahrenheit: ctx.string("units") == "f") else { throw WidgetError.message(L("Bad location")) }
        let (fdata, _) = try await URLSession.shared.data(from: furl)
        guard let f = OpenMeteo.parseForecast(fdata) else { throw WidgetError.message(L("Weather service returned no data.")) }
        return WeatherData(place: place.name, forecast: f)
    }

    public func sample(_ ctx: WidgetContext) -> WeatherData? {
        WeatherData(place: ctx.string("city").isEmpty ? "Tokyo" : ctx.string("city"),
                    forecast: .init(temperature: 12, code: 1, isDay: true, high: 14, low: 6,
                                    hourly: [10, 11, 12, 13, 14, 14, 13, 12, 10, 9, 8, 8],
                                    daily: [.init(date: "2026-12-01", high: 14, low: 6, code: 1),
                                            .init(date: "2026-12-02", high: 12, low: 5, code: 3),
                                            .init(date: "2026-12-03", high: 9, low: 4, code: 61),
                                            .init(date: "2026-12-04", high: 13, low: 5, code: 0),
                                            .init(date: "2026-12-05", high: 15, low: 7, code: 2)]))
    }

    public func body(_ value: WeatherData?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        return Group {
            if let w = value {
                let d = OpenMeteo.describe(w.forecast.code, isDay: w.forecast.isDay)
                switch ctx.size {
                case .small:
                    VStack(alignment: .leading, spacing: 2) {
                        Text(w.place).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(verbatim: "\(Int(w.forecast.temperature.rounded()))°").font(.system(size: 42, weight: .medium, design: .rounded))
                        Spacer(minLength: 0)
                        Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: 18))
                        Text(d.text).font(.system(size: 11, weight: .semibold))
                        Text(hiLo(w.forecast)).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondaryColor)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                case .medium, .large:
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(w.place).font(.system(size: 13, weight: .semibold))
                                Text(verbatim: "\(Int(w.forecast.temperature.rounded()))°").font(.system(size: 40, weight: .medium, design: .rounded))
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Image(systemName: d.symbol).symbolRenderingMode(.multicolor).font(.system(size: 22))
                                Text(d.text).font(.system(size: 11, weight: .semibold))
                                Text(hiLo(w.forecast)).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondaryColor)
                            }
                        }
                        GlassBars(values: w.forecast.hourly, labels: w.forecast.hourly.indices.map { $0 % 3 == 0 ? ($0 == 0 ? L("Now") : L("+\($0)h")) : "" },
                                  theme: theme, highlightLast: false)
                            .frame(height: ctx.size == .large ? 70 : 46)
                        if ctx.size == .large {
                            VStack(spacing: 6) {
                                ForEach(w.forecast.daily, id: \.date) { day in
                                    HStack {
                                        Text(weekday(day.date)).font(.system(size: 12, weight: .semibold)).frame(width: 40, alignment: .leading)
                                        Image(systemName: OpenMeteo.describe(day.code).symbol).symbolRenderingMode(.multicolor).frame(width: 24)
                                        Spacer()
                                        Text(verbatim: "\(Int(day.low.rounded()))°").foregroundStyle(theme.secondaryColor)
                                        Capsule().fill(theme.accentGradient).frame(width: 60, height: 4)
                                        Text(verbatim: "\(Int(day.high.rounded()))°")
                                    }
                                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            } else {
                WidgetMessage(symbol: "cloud", text: L("Loading weather…"), theme: theme)
            }
        }
    }

    func hiLo(_ f: OpenMeteo.Forecast) -> String {
        guard let h = f.high, let l = f.low else { return "" }
        return L("H:\(Int(h.rounded()))°  L:\(Int(l.rounded()))°")
    }
    func weekday(_ iso: String) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        guard let d = f.date(from: iso) else { return "" }
        f.locale = .current; f.setLocalizedDateFormatFromTemplate("EEE"); return f.string(from: d)
    }
}

// MARK: - System

public struct SystemWidget: HueWidget {
    public init() {}
    public let id = "system"
    public var name: String { L("System") }
    public var summary: String { L("CPU, memory and battery gauges.") }
    public let symbol = "gauge.with.dots.needle.50percent"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    static let stats = SystemStats()
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 3 }
    public func load(_ ctx: WidgetContext) async throws -> SystemStats.Snapshot { Self.stats.sample() }
    public func sample(_ ctx: WidgetContext) -> SystemStats.Snapshot? {
        .init(cpu: 0.34, memory: 0.62, memoryUsedGB: 9.9, memoryTotalGB: 16, battery: 0.86, charging: false,
              cpuHistory: [0.22, 0.31, 0.28, 0.45, 0.38, 0.52, 0.41, 0.36, 0.3, 0.48, 0.4, 0.34])
    }

    public func body(_ value: SystemStats.Snapshot?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let s = value
        let cpu = GlassGauge(value: s?.cpu ?? 0, label: pct(s?.cpu), caption: L("CPU"), theme: theme,
                             colors: [Color(red: 0.43, green: 0.84, blue: 0.77), Color(red: 0.62, green: 0.9, blue: 0.63)])
        let mem = GlassGauge(value: s?.memory ?? 0, label: pct(s?.memory), caption: L("Memory"), theme: theme,
                             colors: [Color(red: 0.64, green: 0.72, blue: 1), Color(red: 0.86, green: 0.66, blue: 1)])
        let bat = GlassGauge(value: s?.battery ?? 0, label: s?.battery == nil ? "—" : pct(s?.battery),
                             caption: s?.charging == true ? L("Charging") : L("Battery"), theme: theme,
                             colors: [Color(red: 0.95, green: 0.45, blue: 0.5), Color(red: 1, green: 0.72, blue: 0.45)])
        return Group {
            switch ctx.size {
            case .small:
                VStack(spacing: 6) {
                    HStack(spacing: 6) { cpu; mem }
                    if let s { Text(L("\(String(format: "%.1f", locale: .current, s.memoryUsedGB)) / \(String(format: "%.0f", locale: .current, s.memoryTotalGB)) GB")).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(theme.secondaryColor).monospacedDigit() }
                }
                .padding(12)
            case .medium:
                HStack(spacing: 10) { cpu; mem; bat }.padding(16)
            case .large:
                VStack(spacing: 14) {
                    HStack(spacing: 10) { cpu; mem; bat }.frame(height: 110)
                    WidgetHeader(L("CPU, last minute"), symbol: "waveform.path.ecg", theme: theme)
                    GlassBars(values: s?.cpuHistory ?? [], theme: theme, highlightLast: true)
                    if let s { HStack { GlassPill(L("\(String(format: "%.1f", locale: .current, s.memoryUsedGB)) GB used"), symbol: "memorychip")
                        Spacer(); GlassPill(s.charging ? L("On power") : L("On battery"), symbol: s.charging ? "bolt.fill" : "battery.75", selected: true) } }
                }
                .padding(16)
            }
        }
    }
    func pct(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded()))%" } ?? "—" }
}

// MARK: - Photo

public struct PhotoWidget: HueWidget {
    public init() {}
    public let id = "photo"
    public var name: String { L("Photo") }
    public var summary: String { L("A picture of yours in a glass frame.") }
    public let symbol = "photo"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    public var fields: [WidgetField] {
        [WidgetField("image", L("Picture"), .image, help: L("PNG, JPEG, HEIC, SVG… Hue keeps a copy in its own folder.")),
         WidgetField("caption", L("Caption"), .text(placeholder: L("Optional"))),
         WidgetField("frame", L("Glass frame"), .toggle, default: "true")]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 3600 }
    public func load(_ ctx: WidgetContext) async throws -> String { ctx.string("image") }
    public func sample(_ ctx: WidgetContext) -> String? { ctx.string("image") }

    public func body(_ value: String?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let img = (value ?? ctx.string("image")).isEmpty ? nil : CustomImageStore.shared.image(named: value ?? ctx.string("image"))
        let inset: CGFloat = ctx.bool("frame") ? 9 : 0
        return ZStack(alignment: .bottomLeading) {
            if let img {
                Color.clear.overlay(Image(decorative: img, scale: 1).resizable().aspectRatio(contentMode: .fill))
                    .clipShape(RoundedRectangle(cornerRadius: 26 - inset, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 26 - inset, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.8))
                    .padding(inset)
                if !ctx.string("caption").isEmpty {
                    GlassPill(ctx.string("caption"), symbol: "sparkles").padding(inset + 10)
                }
            } else {
                WidgetMessage(symbol: "photo.badge.plus", text: L("Choose a picture in Hue › Desktop Widgets."), theme: theme)
            }
        }
    }
}

// MARK: - GitHub stars

public struct GitHubStarsWidget: HueWidget {
    public init() {}
    public let id = "github-stars"
    public var name: String { L("GitHub Stars") }
    public var summary: String { L("Star counts of public repositories (no account needed).") }
    public let symbol = "star"
    public let sizes: [WidgetSize] = [.small, .medium, .large]
    public static let tokenAccount = "github-token"
    public var fields: [WidgetField] {
        [WidgetField("repos", L("Repositories"), .multiline(placeholder: L("owner/name, one per line")),
                     help: L("Public repositories. Hue asks GitHub at most every 30 minutes and caches the counts.")),
         WidgetField(Self.tokenAccount, L("Token (optional)"), .secret,
                     help: L("Only needed above 60 requests an hour. Stored in your Keychain; a read-only token without scopes is enough."))]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 30 * 60 }
    static let cache = GitHubStars.Cache()

    public func load(_ ctx: WidgetContext) async throws -> [GitHubStars.Repo] {
        let repos = GitHubStars.repos(from: ctx.string("repos"))
        guard !repos.isEmpty else { throw WidgetError.message(L("Add repositories (owner/name) in the widget's settings.")) }
        let list = await GitHubStars.fetch(repos, cache: Self.cache, token: Keychain.get(Self.tokenAccount))
        guard !list.isEmpty else { throw WidgetError.message(L("GitHub didn't answer. Hue will try again later.")) }
        return list
    }

    public func body(_ value: [GitHubStars.Repo]?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let repos = (value ?? []).sorted { $0.stars > $1.stars }
        let total = repos.reduce(0) { $0 + $1.stars }
        return Group {
            if value == nil {
                WidgetMessage(symbol: "star", text: L("Loading stars…"), theme: theme)
            } else {
                switch ctx.size {
                case .small:
                    VStack(alignment: .leading, spacing: 2) {
                        WidgetHeader("GitHub", symbol: "star.fill", theme: theme)
                        Spacer(minLength: 0)
                        Text(Self.short(total)).font(.system(size: 42, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(repos.count == 1 ? repos[0].fullName.split(separator: "/").last.map(String.init) ?? "" : L("stars · \(repos.count) repos"))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(theme.secondaryColor).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                case .medium, .large:
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            WidgetHeader(L("GitHub stars"), symbol: "star.fill", theme: theme)
                            GlassPill(L("\(Self.short(total)) total"), symbol: "star.fill", selected: true)
                        }
                        let top = Array(repos.prefix(ctx.size == .large ? 8 : 3))
                        let maxStars = Double(max(top.first?.stars ?? 1, 1))
                        ForEach(top, id: \.fullName) { r in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(r.fullName.split(separator: "/").last.map(String.init) ?? r.fullName)
                                        .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                    Spacer()
                                    Text(Self.short(r.stars)).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                                }
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(.white.opacity(0.14))
                                        Capsule().fill(theme.accentGradient).frame(width: max(6, g.size.width * Double(r.stars) / maxStars))
                                    }
                                }
                                .frame(height: 5)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                }
            }
        }
    }

    static func short(_ n: Int) -> String {
        n >= 10_000 ? String(format: "%.0fk", Double(n) / 1000) : n >= 1000 ? String(format: "%.1fk", Double(n) / 1000) : "\(n)"
    }
}

// MARK: - ccbar usage (only reads the file ccbar writes)

public struct CCBarWidget: HueWidget {
    public init() {}
    public let id = "ccbar"
    public var name: String { L("Coding plan usage (ccbar)") }
    public var summary: String { L("The 7-day usage that the ccbar menu bar app records. Needs ccbar; reads its local file only.") }
    public let symbol = "chart.pie"
    public let sizes: [WidgetSize] = [.small, .medium]
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { 60 }

    public func load(_ ctx: WidgetContext) async throws -> CCBarUsage.State {
        guard let s = CCBarUsage.read() else {
            throw WidgetError.message(L("No data from ccbar yet. Install ccbar and connect it (see its README); Hue then reads ~/Library/Caches/ccbar/state.json."))
        }
        return s
    }

    public func sample(_ ctx: WidgetContext) -> CCBarUsage.State? {
        let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        return CCBarUsage.State(usedPercent: 41, resetsAt: now.addingTimeInterval(3 * 86400 + 5 * 3600), updatedAt: now)
    }

    public func body(_ value: CCBarUsage.State?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let now = ctx.isSample ? (value?.updatedAt ?? Date()) : Date()
        return Group {
            if let s = value {
                let reset = s.isReset(now: now)
                let gauge = GlassGauge(value: reset ? 0 : s.usedPercent / 100, label: reset ? "0%" : "\(Int(s.usedPercent.rounded()))%",
                                       caption: L("7 days"), theme: theme,
                                       colors: s.usedPercent > 80 ? [Color(red: 1, green: 0.55, blue: 0.4), Color(red: 1, green: 0.35, blue: 0.45)]
                                       : [theme.accent.color, theme.accent2.color], lineWidth: 10)
                switch ctx.size {
                case .small:
                    VStack(spacing: 4) {
                        gauge
                        Text(reset ? L("Reset — fresh week") : L("resets in \(Self.until(s.resetsAt, now: now))"))
                            .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.secondaryColor)
                    }
                    .padding(12)
                default:
                    HStack(spacing: 14) {
                        gauge.frame(width: 110)
                        VStack(alignment: .leading, spacing: 6) {
                            WidgetHeader(L("Usage · ccbar"), symbol: "chart.pie.fill", theme: theme)
                            Text(reset ? L("Your limit has reset") : L("\(Int((100 - s.usedPercent).rounded()))% left this week"))
                                .font(.system(size: 15, weight: .semibold))
                            GlassPill(reset ? L("Fresh week") : L("Resets \(CalendarWidget.time(s.resetsAt, "EEE HH:mm"))"), symbol: "arrow.clockwise")
                            Text(L("in \(Self.until(s.resetsAt, now: now))")).font(.system(size: 11)).foregroundStyle(theme.secondaryColor)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(16)
                }
            } else {
                WidgetMessage(symbol: "chart.pie", text: L("Waiting for ccbar…"), theme: theme)
            }
        }
    }

    static func until(_ d: Date, now: Date) -> String {
        let s = max(0, Int(d.timeIntervalSince(now)))
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.allowedUnits = s >= 86400 ? [.day, .hour] : [.hour, .minute]
        f.maximumUnitCount = 2
        return f.string(from: TimeInterval(s - s % 60)) ?? ""
    }
}

// MARK: - Command / HTTP JSON widget

public struct CommandWidget: HueWidget {
    public init() {}
    public let id = "command"
    public var name: String { L("Custom (JSON)") }
    public var summary: String { L("Shows a number, gauge, label or bar chart from a command or URL you added.") }
    public let symbol = "terminal"
    public let sizes: [WidgetSize] = [.small, .medium]
    public var fields: [WidgetField] {
        [WidgetField("spec", L("Data source"), .commandSpec, help: L("Add and approve sources under “Custom data”."))]
    }
    public func refreshInterval(_ ctx: WidgetContext) -> TimeInterval { spec(ctx)?.effectiveInterval ?? 60 }
    func spec(_ ctx: WidgetContext) -> CommandWidgetSpec? { ctx.commands.first { $0.id == ctx.string("spec") } }

    public func load(_ ctx: WidgetContext) async throws -> WidgetValue {
        guard let spec = spec(ctx) else { throw WidgetError.message(L("Pick a data source in the widget's settings.")) }
        return try await CommandRunner.fetch(spec)
    }

    public func sample(_ ctx: WidgetContext) -> WidgetValue? {
        switch spec(ctx)?.display ?? .gauge {
        case .series: WidgetValue(label: L("Builds"), series: [3, 5, 2, 6, 4, 7, 5])
        case .label: WidgetValue(label: L("All green"))
        default: WidgetValue(number: 58, label: "Macintosh HD")
        }
    }

    public func body(_ value: WidgetValue?, ctx: WidgetContext) -> some View {
        let theme = ctx.theme
        let spec = spec(ctx)
        let name = spec?.name ?? L("Custom")
        let unit = spec?.unit ?? ""
        return VStack(alignment: .leading, spacing: 6) {
            WidgetHeader(name, symbol: "terminal", theme: theme)
            if let v = value, let spec {
                switch spec.display {
                case .number:
                    Spacer(minLength: 0)
                    Text(Self.num(v.number) + unit).font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                        .minimumScaleFactor(0.5).lineLimit(1)
                    if let l = v.label { Text(l).font(.system(size: 11)).foregroundStyle(theme.secondaryColor).lineLimit(1) }
                case .gauge:
                    GlassGauge(value: (v.number ?? 0) / (spec.max ?? 100), label: Self.num(v.number) + unit, caption: v.label, theme: theme)
                case .label:
                    Spacer(minLength: 0)
                    Text(v.label ?? "").font(.system(size: 18, weight: .semibold)).lineLimit(3).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                case .series:
                    if let l = v.label { Text(l).font(.system(size: 11)).foregroundStyle(theme.secondaryColor) }
                    GlassBars(values: v.series, theme: theme, highlightLast: true)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(14)
    }

    static func num(_ n: Double?) -> String {
        guard let n else { return "—" }
        return n.rounded() == n && abs(n) < 1e12 ? String(Int(n)) : String(format: "%.1f", n)
    }
}
