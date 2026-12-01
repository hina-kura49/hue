import Foundation
import Security
import IOKit.ps
import Darwin

// Data for the built-in widgets. Parsing is pure so it can be tested without the network.

// MARK: - Weather (Open-Meteo, no API key)

public enum OpenMeteo {
    public struct Place: Codable, Hashable, Sendable {
        public var name: String
        public var country: String?
        public var latitude: Double
        public var longitude: Double
        public init(name: String, country: String?, latitude: Double, longitude: Double) {
            self.name = name; self.country = country; self.latitude = latitude; self.longitude = longitude
        }
    }

    public struct Forecast: Codable, Hashable, Sendable {
        public var temperature: Double
        public var code: Int
        public var isDay: Bool
        public var high: Double?
        public var low: Double?
        /// Next hours' temperatures (up to 12).
        public var hourly: [Double]
        /// Next days: (high, low, code), up to 5.
        public var daily: [Day]
        public struct Day: Codable, Hashable, Sendable {
            public var date: String
            public var high: Double
            public var low: Double
            public var code: Int
            public init(date: String, high: Double, low: Double, code: Int) {
                self.date = date; self.high = high; self.low = low; self.code = code
            }
        }
        public init(temperature: Double, code: Int, isDay: Bool, high: Double?, low: Double?, hourly: [Double], daily: [Day]) {
            self.temperature = temperature; self.code = code; self.isDay = isDay; self.high = high; self.low = low
            self.hourly = hourly; self.daily = daily
        }
    }

    public static func geocodeURL(city: String) -> URL? {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: city), .init(name: "count", value: "1"),
                        .init(name: "language", value: "en"), .init(name: "format", value: "json")]
        return c.url
    }

    public static func forecastURL(_ p: Place, fahrenheit: Bool = false) -> URL? {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(format: "%.4f", p.latitude)),
            .init(name: "longitude", value: String(format: "%.4f", p.longitude)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "hourly", value: "temperature_2m"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min,weather_code"),
            .init(name: "forecast_days", value: "5"),
            .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        return c.url
    }

    public static func parsePlace(_ data: Data) -> Place? {
        struct R: Decodable {
            struct P: Decodable { var name: String; var country: String?; var latitude: Double; var longitude: Double }
            var results: [P]?
        }
        guard let p = (try? JSONDecoder().decode(R.self, from: data))?.results?.first else { return nil }
        return Place(name: p.name, country: p.country, latitude: p.latitude, longitude: p.longitude)
    }

    public static func parseForecast(_ data: Data, now: Date = Date()) -> Forecast? {
        struct R: Decodable {
            struct Cur: Decodable { var temperature_2m: Double; var weather_code: Int; var is_day: Int? }
            struct Hourly: Decodable { var time: [String]; var temperature_2m: [Double?] }
            struct Daily: Decodable { var time: [String]; var temperature_2m_max: [Double?]; var temperature_2m_min: [Double?]; var weather_code: [Int?] }
            var current: Cur
            var hourly: Hourly?
            var daily: Daily?
            var utc_offset_seconds: Int?
        }
        guard let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        var hourly: [Double] = []
        if let h = r.hourly {
            // Times are local ("2026-12-01T13:00"); start at the current hour.
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            f.timeZone = TimeZone(secondsFromGMT: r.utc_offset_seconds ?? 0)
            let start = h.time.firstIndex { (f.date(from: $0) ?? .distantPast) > now.addingTimeInterval(-3600) } ?? 0
            hourly = h.temperature_2m[start...].prefix(12).compactMap { $0 }
        }
        var days: [Forecast.Day] = []
        if let d = r.daily {
            for i in d.time.indices.prefix(5) {
                guard let hi = d.temperature_2m_max[safe: i] ?? nil, let lo = d.temperature_2m_min[safe: i] ?? nil else { continue }
                days.append(.init(date: d.time[i], high: hi, low: lo, code: (d.weather_code[safe: i] ?? nil) ?? 0))
            }
        }
        return Forecast(temperature: r.current.temperature_2m, code: r.current.weather_code,
                        isDay: (r.current.is_day ?? 1) != 0, high: days.first?.high, low: days.first?.low,
                        hourly: hourly, daily: days)
    }

    /// WMO weather code → (SF Symbol, short description).
    public static func describe(_ code: Int, isDay: Bool = true) -> (symbol: String, text: String) {
        switch code {
        case 0: return (isDay ? "sun.max.fill" : "moon.stars.fill", L(key: "weather.clear", "Clear"))
        case 1, 2: return (isDay ? "cloud.sun.fill" : "cloud.moon.fill", L("Partly cloudy"))
        case 3: return ("cloud.fill", L("Cloudy"))
        case 45, 48: return ("cloud.fog.fill", L("Fog"))
        case 51, 53, 55, 56, 57: return ("cloud.drizzle.fill", L("Drizzle"))
        case 61, 63, 65, 66, 67, 80, 81, 82: return ("cloud.rain.fill", L("Rain"))
        case 71, 73, 75, 77, 85, 86: return ("cloud.snow.fill", L("Snow"))
        case 95, 96, 99: return ("cloud.bolt.rain.fill", L("Thunderstorm"))
        default: return ("cloud.fill", "—")
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - GitHub stars (public API, optional token)

public enum GitHubStars {
    public struct Repo: Codable, Hashable, Sendable {
        public var fullName: String
        public var stars: Int
        public var fetchedAt: Date
        public init(fullName: String, stars: Int, fetchedAt: Date) { self.fullName = fullName; self.stars = stars; self.fetchedAt = fetchedAt }
    }

    /// Accepts "owner/name", "https://github.com/owner/name" or "github.com/owner/name/".
    public static func normalize(_ s: String) -> String? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://", "github.com/", "www.github.com/"] where t.lowercased().hasPrefix(prefix) {
            t = String(t.dropFirst(prefix.count))
        }
        if t.lowercased().hasPrefix("github.com/") { t = String(t.dropFirst("github.com/".count)) }
        if t.hasSuffix(".git") { t = String(t.dropLast(4)) }
        let parts = t.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }
        let ok = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        guard parts[0].unicodeScalars.allSatisfy(ok.contains), parts[1].unicodeScalars.allSatisfy(ok.contains) else { return nil }
        return parts[0] + "/" + parts[1]
    }

    public static func repos(from list: String) -> [String] {
        var seen = Set<String>()
        return list.split(whereSeparator: { $0 == "," || $0 == "\n" || $0 == " " }).compactMap { normalize(String($0)) }
            .filter { seen.insert($0.lowercased()).inserted }
    }

    public static func apiURL(_ repo: String) -> URL? { URL(string: "https://api.github.com/repos/\(repo)") }

    public static func parse(_ data: Data, now: Date = Date()) -> Repo? {
        struct R: Decodable { var full_name: String; var stargazers_count: Int }
        guard let r = try? JSONDecoder().decode(R.self, from: data) else { return nil }
        return Repo(fullName: r.full_name, stars: r.stargazers_count, fetchedAt: now)
    }

    /// Small on-disk cache so restarts don't spend the 60 requests/hour unauthenticated limit.
    public final class Cache: @unchecked Sendable {
        public let url: URL
        private let lock = NSLock()
        public init(url: URL = IconStore.defaultDirectory.appendingPathComponent("cache/github-stars.json")) { self.url = url }

        public func load() -> [String: Repo] {
            lock.lock(); defer { lock.unlock() }
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            return (try? Data(contentsOf: url)).flatMap { try? dec.decode([String: Repo].self, from: $0) } ?? [:]
        }

        public func store(_ repo: Repo) {
            var all = load()
            lock.lock(); defer { lock.unlock() }
            all[repo.fullName.lowercased()] = repo
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? enc.encode(all).write(to: url, options: .atomic)
        }

        /// A cached value younger than `maxAge`.
        public func fresh(_ repo: String, maxAge: TimeInterval, now: Date = Date()) -> Repo? {
            guard let r = load()[repo.lowercased()], now.timeIntervalSince(r.fetchedAt) < maxAge else { return nil }
            return r
        }
    }

    /// Fetches stars for each repo, using the cache when fresh and falling back to stale cache on errors
    /// (rate limit, offline).
    public static func fetch(_ repos: [String], cache: Cache, token: String?, maxAge: TimeInterval = 30 * 60,
                             session: URLSession = .shared) async -> [Repo] {
        var out: [Repo] = []
        for repo in repos {
            if let r = cache.fresh(repo, maxAge: maxAge) { out.append(r); continue }
            guard let url = apiURL(repo) else { continue }
            var req = URLRequest(url: url, timeoutInterval: 15)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("Hue-desktop-widget", forHTTPHeaderField: "User-Agent")
            if let token, !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
            if let (data, resp) = try? await session.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
               let r = parse(data) {
                cache.store(r); out.append(r)
            } else if let stale = cache.load()[repo.lowercased()] {
                out.append(stale)
            }
        }
        return out
    }
}

/// Keychain storage for optional secrets (the GitHub token). Never written to Hue's JSON files.
public enum Keychain {
    public static let service = "io.github.hina-kura49.hue"

    public static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    public static func set(_ value: String?, for account: String) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

// MARK: - ccbar usage (reads the file ccbar already writes; no credentials)

/// ccbar (a separate menu bar app by the same author) saves the 7-day usage it receives from its status-line
/// hook in `~/Library/Caches/ccbar/state.json`. Hue only reads that file.
public enum CCBarUsage {
    public struct State: Hashable, Sendable, Codable {
        public var usedPercent: Double
        public var resetsAt: Date
        public var updatedAt: Date
        public init(usedPercent: Double, resetsAt: Date, updatedAt: Date) {
            self.usedPercent = usedPercent; self.resetsAt = resetsAt; self.updatedAt = updatedAt
        }
        public func isReset(now: Date = Date()) -> Bool { now >= resetsAt }
    }

    public static var defaultURL: URL {
        if let d = ProcessInfo.processInfo.environment["CCBAR_DIR"] { return URL(fileURLWithPath: d).appendingPathComponent("state.json") }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/ccbar/state.json")
    }

    public static func parse(_ data: Data) -> State? {
        struct W: Decodable { var used_percentage: Double; var resets_at: Double }
        struct S: Decodable { var seven_day: W?; var updated_at: Double? }
        guard let s = try? JSONDecoder().decode(S.self, from: data), let w = s.seven_day else { return nil }
        return State(usedPercent: w.used_percentage, resetsAt: Date(timeIntervalSince1970: w.resets_at),
                     updatedAt: Date(timeIntervalSince1970: s.updated_at ?? 0))
    }

    public static func read(_ url: URL = defaultURL) -> State? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        return (try? h.read(upToCount: 256 * 1024)).flatMap { $0.flatMap(parse) }
    }
}

// MARK: - System (CPU, memory, battery)

public final class SystemStats: @unchecked Sendable {
    public struct Snapshot: Hashable, Sendable, Codable {
        public var cpu: Double          // 0...1
        public var memory: Double       // 0...1 (used / physical)
        public var memoryUsedGB: Double
        public var memoryTotalGB: Double
        public var battery: Double?     // 0...1, nil on desktops
        public var charging: Bool
        public var cpuHistory: [Double]
        public init(cpu: Double, memory: Double, memoryUsedGB: Double, memoryTotalGB: Double, battery: Double?,
                    charging: Bool, cpuHistory: [Double]) {
            self.cpu = cpu; self.memory = memory; self.memoryUsedGB = memoryUsedGB; self.memoryTotalGB = memoryTotalGB
            self.battery = battery; self.charging = charging; self.cpuHistory = cpuHistory
        }
    }

    private var previous: [UInt32]?
    private var history: [Double] = []
    private let lock = NSLock()
    public init() {}

    public func sample() -> Snapshot {
        lock.lock(); defer { lock.unlock() }
        let cpu = cpuLoad()
        history.append(cpu); if history.count > 24 { history.removeFirst(history.count - 24) }
        let (used, total) = Self.memory()
        let (battery, charging) = Self.battery()
        return Snapshot(cpu: cpu, memory: total > 0 ? used / total : 0, memoryUsedGB: used / 1_073_741_824,
                        memoryTotalGB: total / 1_073_741_824, battery: battery, charging: charging, cpuHistory: history)
    }

    /// Busy share of all cores since the previous call (the first call measures since boot).
    private func cpuLoad() -> Double {
        var count: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        var cpus: natural_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpus, &info, &count) == KERN_SUCCESS,
              let info else { return 0 }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride)) }
        let ticks = (0..<Int(count)).map { UInt32(bitPattern: info[$0]) }
        let prev = previous ?? [UInt32](repeating: 0, count: ticks.count)
        previous = ticks
        var busy: UInt64 = 0, total: UInt64 = 0
        let n = Int(CPU_STATE_MAX)
        for c in 0..<Int(cpus) {
            for s in 0..<n {
                let d = UInt64(ticks[c * n + s] &- (prev.count == ticks.count ? prev[c * n + s] : 0))
                total += d
                if s != Int(CPU_STATE_IDLE) { busy += d }
            }
        }
        return total > 0 ? Double(busy) / Double(total) : 0
    }

    static func memory() -> (used: Double, total: Double) {
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard r == KERN_SUCCESS else { return (0, total) }
        let page = Double(vm_kernel_page_size)
        // Same idea as Activity Monitor's "Memory Used": app memory + wired + compressed.
        let used = (Double(stats.internal_page_count) - Double(stats.purgeable_count) + Double(stats.wire_count)
                    + Double(stats.compressor_page_count)) * page
        return (min(max(used, 0), total), total)
    }

    static func battery() -> (Double?, Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false) }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                  let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = (d[kIOPSIsChargingKey] as? Bool) ?? false
            return (Double(cur) / Double(max), charging)
        }
        return (nil, false)
    }
}
