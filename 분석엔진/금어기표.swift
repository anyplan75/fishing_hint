import Foundation

/// 어종별 법정 금어기(포획·채취 금지 기간)입니다.
/// 수산자원관리법 시행령 별표 1·내수면어업법 시행령 별표 1에 적힌 기간만 둡니다.
/// 표에 없는 어종은 만들지 않습니다. 지역 고시·금지체장은 이 표에 넣지 않습니다.
enum ClosedSeasonBook {
    struct Rule {
        /// 앱에서 쓰는 어종 이름입니다.
        var name: String
        /// 같은 고기를 가리키는 다른 적기입니다.
        var aliases: [String]
        /// 한 해 안의 금지 구간입니다. 연말을 넘기면 end가 start보다 앞입니다.
        var windows: [Window]
        /// 화면에 짧게 적을 기간입니다. 예: 5.1–5.31
        var rangeText: String
        /// 지역·댐처럼 기간이 갈리면 짧게 적습니다. 없으면 비웁니다.
        var caveat: String
        /// 근거를 사람이 읽을 때 쓰는 짧은 출처입니다.
        var source: String
    }

    struct Window {
        var startMonth: Int
        var startDay: Int
        var endMonth: Int
        var endDay: Int
    }

    /// 앱 어종 가운데, 전국 법령 별표에 금지 기간이 있는 것만 둡니다.
    static let rules: [Rule] = [
        Rule(
            name: "감성돔",
            aliases: [],
            windows: [Window(startMonth: 5, startDay: 1, endMonth: 5, endDay: 31)],
            rangeText: "5.1–5.31",
            caveat: "",
            source: "수산자원관리법 시행령 별표 1"
        ),
        Rule(
            name: "주꾸미",
            aliases: ["쭈꾸미"],
            windows: [Window(startMonth: 5, startDay: 11, endMonth: 8, endDay: 31)],
            rangeText: "5.11–8.31",
            caveat: "",
            source: "수산자원관리법 시행령 별표 1"
        ),
        Rule(
            name: "쏘가리",
            aliases: [],
            // 내수면어업법 시행령 별표 1의 지역·댐·호소 구간을 모두 넣습니다.
            // 자리 좌표로 어느 구간인지 가르지 못하므로, 기간 안이면 경고로만 강조합니다.
            windows: [
                Window(startMonth: 4, startDay: 20, endMonth: 5, endDay: 30),
                Window(startMonth: 5, startDay: 10, endMonth: 6, endDay: 20),
                Window(startMonth: 5, startDay: 1, endMonth: 6, endDay: 10),
                Window(startMonth: 5, startDay: 20, endMonth: 6, endDay: 30),
            ],
            rangeText: "4.20–6.30",
            caveat: "지역·댐별",
            source: "내수면어업법 시행령 별표 1"
        ),
    ]

    /// 어종 이름에 맞는 규칙이 있으면 돌려줍니다. 없으면 nil입니다.
    static func rule(for name: String) -> Rule? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != TackleBook.missingSpecies else { return nil }
        if let exact = rules.first(where: { $0.name == trimmed }) { return exact }
        if let alias = rules.first(where: { $0.aliases.contains(trimmed) }) { return alias }
        if let contained = rules.first(where: { trimmed.contains($0.name) }) { return contained }
        return rules.first { rule in
            rule.aliases.contains { trimmed.contains($0) }
        }
    }

    /// 오늘(또는 지정일)이 그 어종의 금지 기간 안인지 봅니다.
    static func isClosed(_ name: String, on date: Date = Date()) -> Bool {
        guard let rule = rule(for: name) else { return false }
        return rule.windows.contains { contains(date, window: $0) }
    }

    /// 화면에 붙일 짧은 문장입니다. 예: `금어기 5.1–5.31`, 지금은 `지금 금어기 5.1–5.31`.
    /// 표에 없으면 nil입니다.
    static func caption(for name: String, on date: Date = Date()) -> String? {
        guard let rule = rule(for: name) else { return nil }
        let head = isClosed(name, on: date) ? "지금 금어기" : "금어기"
        if rule.caveat.isEmpty {
            return "\(head) \(rule.rangeText)"
        }
        return "\(head) \(rule.rangeText)(\(rule.caveat))"
    }

    /// 한 글에 어종이 여러 개일 때, 표에 있는 것만 짧은 문장으로 모읍니다.
    static func captions(forSpeciesText text: String, on date: Date = Date()) -> [String] {
        let names = matchedNames(in: text)
        if names.isEmpty { return [] }
        // 어종 칸이 이름 하나일 때는 이름 반복 없이 기간만 적습니다.
        if names.count == 1, let short = caption(for: names[0], on: date) {
            return [short]
        }
        return names.compactMap { name in
            guard let short = caption(for: name, on: date) else { return nil }
            return "\(name) \(short)"
        }
    }

    /// 글 안에서 금어기 표에 있는 어종 이름만 골라냅니다.
    private static func matchedNames(in text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != TackleBook.missingSpecies else { return [] }
        var seen = Set<String>()
        var names: [String] = []
        func append(_ name: String) {
            guard !seen.contains(name) else { return }
            seen.insert(name)
            names.append(name)
        }
        for known in TackleBook.names(in: trimmed) {
            if let rule = rule(for: known) { append(rule.name) }
        }
        for piece in trimmed.components(separatedBy: CharacterSet(charactersIn: ",/·|，、")) {
            let token = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if let rule = rule(for: token) { append(rule.name) }
        }
        for rule in rules {
            if trimmed == rule.name || rule.aliases.contains(trimmed) {
                append(rule.name)
                continue
            }
            if trimmed.contains(rule.name) { append(rule.name) }
            for alias in rule.aliases where trimmed.contains(alias) {
                append(rule.name)
            }
        }
        return names
    }

    /// 추천·지도 카드처럼 어종 이름 옆에 붙일 한 줄입니다. 없으면 빈 문자열입니다.
    static func sideNote(forSpeciesText text: String, on date: Date = Date()) -> String {
        captions(forSpeciesText: text, on: date).joined(separator: " · ")
    }

    private static func contains(_ date: Date, window: Window) -> Bool {
        let calendar = Calendar(identifier: .gregorian)
        let year = calendar.component(.year, from: date)
        guard
            let start = calendar.date(from: DateComponents(year: year, month: window.startMonth, day: window.startDay)),
            var end = calendar.date(from: DateComponents(year: year, month: window.endMonth, day: window.endDay))
        else { return false }
        // 그날 끝까지 넣습니다.
        end = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: end) ?? end
        if window.endMonth < window.startMonth
            || (window.endMonth == window.startMonth && window.endDay < window.startDay) {
            // 연말을 넘는 구간입니다. 예: 11.1–다음 해 1.31
            if date >= start { return true }
            guard
                let prevStart = calendar.date(from: DateComponents(year: year - 1, month: window.startMonth, day: window.startDay))
            else { return false }
            return date >= prevStart && date <= end
        }
        return date >= start && date <= end
    }
}
