// Datas como texto local ("2026-01-31" e "2026-01"), nunca em UTC. Comparar o texto já compara a data.
import Foundation

public func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

private func saturatingAdd(_ a: Int, _ b: Int) -> Int {
    let (res, overflow) = a.addingReportingOverflow(b)
    if overflow { return b >= 0 ? Int.max : Int.min }
    return res
}

private func saturatingSub(_ a: Int, _ b: Int) -> Int {
    let (res, overflow) = a.subtractingReportingOverflow(b)
    if overflow { return b >= 0 ? Int.min : Int.max }
    return res
}

private func saturatingMul(_ a: Int, _ b: Int) -> Int {
    let (res, overflow) = a.multipliedReportingOverflow(by: b)
    if overflow { return (a < 0) == (b < 0) ? Int.max : Int.min }
    return res
}

func floorDiv(_ a: Int, _ b: Int) -> Int {
    guard b != 0 else { return 0 }
    let (q, overflow) = a.dividedReportingOverflow(by: b)
    if overflow { return Int.max }
    let r = a.remainderReportingOverflow(dividingBy: b).partialValue
    if r != 0 && ((a < 0) != (b < 0)) {
        let (adj, subOverflow) = q.subtractingReportingOverflow(1)
        return subOverflow ? Int.min : adj
    }
    return q
}

public enum Dates {
    private static let minMonthIndex = 0                  // 0000-01
    private static let maxMonthIndex = 9999 * 12 + 11     // 9999-12
    private static let minDayNumber = -719_528            // 0000-01-01
    private static let maxDayNumber = 2_932_896           // 9999-12-31

    static func parts(_ s: String) -> (y: Int, m: Int, d: Int) {
        let p = s.split(separator: "-").map { Int($0) ?? 0 }
        return (p.first ?? 0, p.count > 1 ? p[1] : 1, p.count > 2 ? p[2] : 1)
    }

    static func year(_ y: Int) -> String {
        let clamped = min(9999, max(0, y))
        let s = String(clamped)
        return String(repeating: "0", count: max(0, 4 - s.count)) + s
    }

    public static func month(_ date: String) -> String { String(date.prefix(7)) }
    public static func day(_ date: String) -> Int { parts(date).d }
    /// 1 a 12.
    public static func monthNumber(_ m: String) -> Int { parts(m).m }
    public static func yearNumber(_ m: String) -> Int { parts(m).y }
    /// Monta "YYYY-MM" garantindo ano em 1990...2150 e mês em 1...12.
    public static func makeMonth(year: Int, month: Int) -> String {
        let y = min(2150, max(1990, year))
        let m = min(12, max(1, month))
        return "\(Self.year(y))-\(pad(m))"
    }

    public static func add(_ m: String, _ n: Int) -> String {
        let p = parts(m)
        let base = saturatingAdd(saturatingMul(p.y, 12), saturatingSub(p.m, 1))
        let raw = saturatingAdd(base, n)
        let t = min(maxMonthIndex, max(minMonthIndex, raw))
        return "\(year(t / 12))-\(pad(t % 12 + 1))"
    }

    public static func diff(_ a: String, _ b: String) -> Int {
        let x = parts(a), y = parts(b)
        let dy = saturatingMul(saturatingSub(y.y, x.y), 12)
        let dm = saturatingSub(y.m, x.m)
        return saturatingAdd(dy, dm)
    }

    public static func daysIn(_ m: String) -> Int {
        let p = parts(m)
        if p.m == 2 { return (p.y % 4 == 0 && p.y % 100 != 0) || p.y % 400 == 0 ? 29 : 28 }
        return [4, 6, 9, 11].contains(p.m) ? 30 : 31
    }

    public static func dayIn(_ m: String, _ day: Int) -> String { "\(m)-\(pad(min(max(1, day), daysIn(m))))" }

    /// Dias corridos desde 1970-01-01.
    public static func number(_ date: String) -> Int {
        let p = parts(date)
        let clampedY = min(9999, max(0, p.y))
        let clampedM = min(12, max(1, p.m))
        let clampedD = min(31, max(1, p.d))
        let y = clampedM <= 2 ? clampedY - 1 : clampedY
        let era = floorDiv(y, 400), yoe = y - era * 400
        let doy = (153 * (clampedM + (clampedM > 2 ? -3 : 9)) + 2) / 5 + clampedD - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    public static func from(number n: Int) -> String {
        let clamped = min(maxDayNumber, max(minDayNumber, n))
        let z = clamped + 719_468, era = floorDiv(z, 146_097), doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153
        let m = mp < 10 ? mp + 3 : mp - 9
        return "\(year(yoe + era * 400 + (m <= 2 ? 1 : 0)))-\(pad(m))-\(pad(doy - (153 * mp + 2) / 5 + 1))"
    }

    public static func add(days: Int, to date: String) -> String { from(number: saturatingAdd(number(date), days)) }

    /// Domingo de Páscoa (calendário gregoriano).
    private static func easter(_ y: Int) -> String {
        let y = min(9999, max(0, y))
        let a = y % 19, b = y / 100, c = y % 100, h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30
        let l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7, m = (a + 11 * h + 22 * l) / 451, n = h + l - 7 * m + 114
        return "\(year(y))-\(pad(n / 31))-\(pad(n % 31 + 1))"
    }

    /// Sem expediente bancário: fim de semana, feriado nacional, Carnaval, Sexta-feira Santa, Corpus Christi e 31/12.
    /// Feriado estadual ou municipal não entra.
    public static func isHoliday(_ date: String) -> Bool {
        let weekday = (number(date) % 7 + 11) % 7            // 0 = domingo; 1970-01-01 foi quinta
        if weekday == 0 || weekday == 6 { return true }
        let md = String(date.suffix(5))
        if ["01-01", "04-21", "05-01", "09-07", "10-12", "11-02", "11-15", "12-25", "12-31"].contains(md) { return true }
        if md == "11-20" && yearNumber(month(date)) >= 2024 { return true }
        let e = easter(yearNumber(month(date)))
        return [-48, -47, -2, 60].contains { add(days: $0, to: e) == date }
    }

    /// O próprio dia, se os bancos abrem; senão, o primeiro dia útil depois.
    public static func businessDay(_ date: String) -> String {
        var d = date
        var steps = 0
        while isHoliday(d) && steps < 14 {
            let next = add(days: 1, to: d)
            if next == d { break }
            d = next
            steps += 1
        }
        return d
    }

    /// O enésimo dia em que os bancos abrem no mês. Sábado não conta.
    public static func businessDay(_ n: Int, of m: String) -> String {
        var d = businessDay(m + "-01")
        for _ in 1..<max(1, min(n, 15)) { d = businessDay(add(days: 1, to: d)) }
        return d
    }
    /// A próxima data que é o enésimo dia útil de um mês, sempre depois de `today`.
    public static func nextBusinessDay(_ n: Int, after today: String) -> String {
        let d = businessDay(n, of: month(today))
        return d > today ? d : businessDay(n, of: add(month(today), 1))
    }

    public static func isDate(_ s: String) -> Bool {
        let u = Array(s.utf8)
        guard u.count == 10, u[4] == 45, u[7] == 45, u.enumerated().allSatisfy({ $0 == 4 || $0 == 7 || (48...57).contains($1) }) else { return false }
        let p = parts(s)
        return p.y >= 1990 && p.y <= 2200 && (1...12).contains(p.m) && p.d >= 1 && p.d <= daysIn(month(s))
    }

    public static func isMonth(_ s: String) -> Bool { s.utf8.count == 7 && isDate(s + "-01") }
    public static func isReasonableDate(_ s: String) -> Bool {
        guard isDate(s) else { return false }
        let y = yearNumber(month(s))
        return y >= 1970 && y <= 2150
    }
    public static func isReasonableMonth(_ s: String) -> Bool {
        guard isMonth(s) else { return false }
        let y = yearNumber(s)
        return y >= 1970 && y <= 2150
    }

    private static var calendar: Calendar { Calendar(identifier: .gregorian) }
    public static func from(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(year(c.year ?? 2000))-\(pad(c.month ?? 1))-\(pad(c.day ?? 1))"
    }
    /// Carimbo ISO 8601 com fuso horário explícito (ex.: "2026-12-27T11:30:05-03:00" ou "Z").
    public static func isoTimestamp(_ date: Date = .now, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let base = "\(year(c.year ?? 2000))-\(pad(c.month ?? 1))-\(pad(c.day ?? 1))T\(pad(c.hour ?? 0)):\(pad(c.minute ?? 0)):\(pad(c.second ?? 0))"
        let offset = timeZone.secondsFromGMT(for: date)
        if offset == 0 { return base + "Z" }
        let sign = offset >= 0 ? "+" : "-"
        let absMin = abs(offset) / 60
        return "\(base)\(sign)\(pad(absMin / 60)):\(pad(absMin % 60))"
    }
    /// Data e hora seguras para nome de arquivo (ex.: "2026-12-27-11h30").
    public static func exportStamp(_ date: Date = .now, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return "\(year(c.year ?? 2000))-\(pad(c.month ?? 1))-\(pad(c.day ?? 1))-\(pad(c.hour ?? 0))h\(pad(c.minute ?? 0))"
    }
    /// Meio-dia local, para o horário de verão nunca trocar o dia.
    public static func date(_ s: String) -> Date {
        let p = parts(s)
        return calendar.date(from: DateComponents(year: p.y, month: p.m, day: p.d, hour: 12)) ?? .now
    }
}
