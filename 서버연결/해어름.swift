import Foundation

// 국립해양조사원 해어름 WFS를 공개 문서에 적힌 주소로만 부릅니다.
// 마을어장(면허어장) 경계는 Mapbox 레이어용 도형으로 남깁니다.
// 응답에 없는 수심·위험·구역은 만들지 않습니다.

struct ChartFact: Identifiable {
    var id: String
    var title: String
    var lines: [String]
}

/// 해도 한 번 부르기의 글 결과입니다. 거절이면 연결됨으로 보지 않고 짧은 이유만 남깁니다.
struct ChartLoad {
    var script: String?
    var rejection: String?
    var facts: [ChartFact]
}

/// 해어름 WFS가 준 어장 폴리곤입니다. 도형이 없으면 그리지 않습니다.
struct HaereumFarmFeature: Identifiable {
    var id: String
    var title: String
    var lines: [String]
    /// GeoJSON Polygon/MultiPolygon 좌표입니다. 바깥 고리만 씁니다. [고리][점][lon,lat]
    var rings: [[[Double]]]
}

struct ChartKeyRejection: Error {
    var line: String
}

enum HaereumClient {
    /// 개방海 안내 5장에 적힌 배경 지도 스크립트입니다.
    static let basemapScriptRoot = "https://www.khoa.go.kr/oceanmap/BASEMAP/otmsBasemapApi.do"
    /// 개방海 안내 5장의 WFS 주소입니다. 마을어장 경계는 이 주소로만 부릅니다.
    private static let featureRoot = "https://www.khoa.go.kr/oceanmap/otmsWfsApi.do"

    /// 공개 문서에 이름이 있는 자료만 부릅니다.
    private static let layers: [(code: String, title: String)] = [
        ("TB_FACI_BEACH", "해수욕장"),
        ("TB_YACHT_SPOINT", "선상낚시 포인트"),
        ("TL_DIST_FSHFRM", "어장정보"),
    ]

    /// 공개 예시 표에 뜻이 적힌 항목만 한글로 바꿉니다.
    private static let knownLabels = [
        "rgn_nm": "지역",
        "farm_knd": "품종",
        "fids_se": "어업 구분",
        "fids_knd": "어업 종류",
        "fids_mthd": "어업 방법",
        "addr": "주소",
        "area": "면적",
        "lcns_no": "면허번호",
        "admdst_nm": "행정구역",
        "ctpv_nm": "시도",
        "sgg_nm": "시군구",
    ]

    /// 비밀 파일의 퍼센트 인코딩 키는 한 번만 풀어, 주소에 두 번 인코딩되지 않게 합니다.
    static func normalizedKey(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<2 {
            guard text.contains("%"),
                  let decoded = text.removingPercentEncoding,
                  decoded != text,
                  !decoded.isEmpty else { break }
            text = decoded
        }
        return text
    }

    static func basemapScript(apiKey: String) -> String? {
        let key = normalizedKey(apiKey)
        guard !key.isEmpty else { return nil }
        var parts = URLComponents(string: basemapScriptRoot)
        parts?.queryItems = [URLQueryItem(name: "ServiceKey", value: key)]
        return parts?.string
    }

    /// 지도 레이어용 마을어장(면허어장) 경계입니다. `TL_DIST_FSHFRM` 만 부릅니다.
    static func farmPolygons(
        latitude: Double,
        longitude: Double,
        radiusKm: Double,
        apiKey: String
    ) async throws -> (features: [HaereumFarmFeature], rejection: String?) {
        let key = normalizedKey(apiKey)
        guard !key.isEmpty else { return ([], nil) }
        let delta = max(0.02, radiusKm / 100.0)
        let south = latitude - delta
        let north = latitude + delta
        let west = longitude - delta
        let east = longitude + delta
        do {
            let features = try await loadFarmLayer(
                apiKey: key,
                minLon: west,
                minLat: south,
                maxLon: east,
                maxLat: north
            )
            return (features, nil)
        } catch let error as ChartKeyRejection {
            return ([], error.line)
        }
    }

    /// 해어름 키로만 부릅니다. 배경 지도가 받아지면 그림을 남기고, 지점 글만 거절되면 그 이유만 짧게 붙입니다.
    static func load(latitude: Double, longitude: Double, apiKey: String) async throws -> ChartLoad {
        let key = normalizedKey(apiKey)
        guard !key.isEmpty else { return ChartLoad(script: nil, rejection: nil, facts: []) }
        var found: [ChartFact] = []
        var factNote: String?
        do {
            found = try await facts(latitude: latitude, longitude: longitude, apiKey: key)
        } catch let error as ChartKeyRejection {
            factNote = error.line.replacingOccurrences(of: "해도 거절", with: "지점 글 거절")
        }
        do {
            let script = try await basemapBody(apiKey: key)
            return ChartLoad(script: script, rejection: factNote, facts: found)
        } catch let error as ChartKeyRejection {
            return ChartLoad(script: nil, rejection: error.line, facts: [])
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return ChartLoad(script: nil, rejection: factNote, facts: found)
        }
    }

    /// 고른 지점 동서남북 약 2km 안에서, 공개 자료가 글로 준 항목만 모읍니다.
    static func facts(latitude: Double, longitude: Double, apiKey: String) async throws -> [ChartFact] {
        let key = normalizedKey(apiKey)
        guard !key.isEmpty else { return [] }
        let south = latitude - 0.02
        let north = latitude + 0.02
        let west = longitude - 0.02
        let east = longitude + 0.02
        var found: [ChartFact] = []
        for layer in layers {
            let fact = try await oneLayer(
                code: layer.code,
                title: layer.title,
                apiKey: key,
                minLon: west,
                minLat: south,
                maxLon: east,
                maxLat: north
            )
            found.append(fact)
        }
        return found
    }

    private static func loadFarmLayer(
        apiKey: String,
        minLon: Double,
        minLat: Double,
        maxLon: Double,
        maxLat: Double
    ) async throws -> [HaereumFarmFeature] {
        var parts = URLComponents(string: featureRoot)
        parts?.queryItems = [
            URLQueryItem(name: "ServiceKey", value: apiKey),
            URLQueryItem(name: "Layer", value: "TL_DIST_FSHFRM"),
            URLQueryItem(name: "minlon", value: degreeText(minLon)),
            URLQueryItem(name: "minlat", value: degreeText(minLat)),
            URLQueryItem(name: "maxlon", value: degreeText(maxLon)),
            URLQueryItem(name: "maxlat", value: degreeText(maxLat)),
            URLQueryItem(name: "srsName", value: "EPSG:4326"),
        ]
        guard let url = parts?.url else { return [] }
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status >= 400 { return [] }
        if data.count > 3_000_000 { return [] }
        if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let result = object["result"] as? String {
            if let line = rejectionLine(result) {
                throw ChartKeyRejection(line: line)
            }
            return []
        }
        let parser = HaereumFeatureParser(keepGeometry: true)
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse() else { return [] }
        var features: [HaereumFarmFeature] = []
        for (index, row) in parser.rows.enumerated() {
            guard !row.rings.isEmpty else { continue }
            var lines: [String] = []
            for pair in row.fields {
                let label = knownLabels[pair.name] ?? pair.name
                lines.append("\(label): \(pair.value)")
            }
            let title = row.fields.first(where: { $0.name == "lcns_no" })?.value
                ?? row.fields.first(where: { $0.name == "fids_knd" })?.value
                ?? row.fields.first(where: { $0.name == "addr" })?.value
                ?? "어장 \(index + 1)"
            features.append(HaereumFarmFeature(
                id: "farm-\(index)-\(title.hashValue)",
                title: title,
                lines: lines,
                rings: row.rings
            ))
            if features.count >= 80 { break }
        }
        return features
    }

    private static func oneLayer(
        code: String,
        title: String,
        apiKey: String,
        minLon: Double,
        minLat: Double,
        maxLon: Double,
        maxLat: Double
    ) async throws -> ChartFact {
        var parts = URLComponents(string: featureRoot)
        parts?.queryItems = [
            URLQueryItem(name: "ServiceKey", value: apiKey),
            URLQueryItem(name: "Layer", value: code),
            URLQueryItem(name: "minlon", value: degreeText(minLon)),
            URLQueryItem(name: "minlat", value: degreeText(minLat)),
            URLQueryItem(name: "maxlon", value: degreeText(maxLon)),
            URLQueryItem(name: "maxlat", value: degreeText(maxLat)),
            URLQueryItem(name: "srsName", value: "EPSG:4326"),
        ]
        guard let url = parts?.url else {
            return ChartFact(id: code, title: title, lines: ["주소를 만들지 못했습니다. 없는 내용은 적지 않습니다."])
        }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status >= 400 {
                return ChartFact(id: code, title: title, lines: ["호출이 실패했습니다. 없는 내용은 적지 않습니다."])
            }
            if data.count > 1_500_000 {
                return ChartFact(id: code, title: title, lines: ["응답이 너무 커서 이 지점의 글만 골라 내지 못했습니다. 없는 내용은 적지 않습니다."])
            }
            return try read(data: data, code: code, title: title)
        } catch let error as ChartKeyRejection {
            throw error
        } catch {
            if error is CancellationError { throw error }
            return ChartFact(id: code, title: title, lines: ["자료를 가져오지 못했습니다. 없는 내용은 적지 않습니다."])
        }
    }

    private static func basemapBody(apiKey: String) async throws -> String {
        let key = normalizedKey(apiKey)
        guard !key.isEmpty else { throw ChartKeyRejection(line: "해도 거절. 인증키가 비어 있습니다.") }
        var parts = URLComponents(string: basemapScriptRoot)
        parts?.queryItems = [URLQueryItem(name: "ServiceKey", value: key)]
        guard let url = parts?.url else { throw URLError(.badURL) }
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let text = String(data: data, encoding: .utf8) ?? ""
        if let line = rejectionLine(text) {
            throw ChartKeyRejection(line: line)
        }
        guard status < 400, text.contains("OtmsLayer") else { throw URLError(.badServerResponse) }
        return rewriteEmbeddedKey(text, key: key)
    }

    private static func rejectionLine(_ raw: String) -> String? {
        let result: String
        if let data = raw.data(using: .utf8),
           let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let value = object["result"] as? String {
            result = value
        } else if raw.contains("OtmsLayer") {
            return nil
        } else if raw.count < 400 {
            result = raw
        } else {
            return nil
        }
        let text = result.lowercased()
        if text.contains("invalid servicekey") || text.contains("invalid service key") {
            return "해도 거절. 이 인증키는 마을어장(WFS)에서 받지 않았습니다. 배경 지도용과 다를 수 있습니다."
        }
        if text.contains("servicekey is null") || text.contains("service key is null") {
            return "해도 거절. 인증키가 비어 있습니다."
        }
        if text.contains("expired") || result.contains("만료") || result.contains("기한") {
            return "해도 거절. 인증키 기한이 지났습니다."
        }
        if text.contains("exceed") || result.contains("초과") || (result.contains("호출") && result.contains("제한")) {
            return "해도 거절. 오늘 호출 횟수를 넘겼습니다."
        }
        if text.contains("unauthor") || text.contains("authent") || text.contains("unregistered") || result.contains("권한") || result.contains("미등록") {
            return "해도 거절. 이 자료 권한이 없습니다."
        }
        if text.contains("servicekey") || text.contains("service key") || result.contains("서비스키") || result.contains("인증키") {
            return "해도 거절. 인증키를 확인하지 못했습니다."
        }
        return nil
    }

    private static func rewriteEmbeddedKey(_ script: String, key: String) -> String {
        let encoded = queryEscape(key)
        guard let regex = try? NSRegularExpression(pattern: "ServiceKey=[^&'\"\\s<>]*") else { return script }
        let range = NSRange(script.startIndex..., in: script)
        return regex.stringByReplacingMatches(in: script, range: range, withTemplate: "ServiceKey=\(encoded)")
    }

    private static func queryEscape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private static func degreeText(_ value: Double) -> String {
        let sign = value < 0 ? "-" : ""
        var absolute = abs(value)
        var degree = Int(absolute)
        absolute = (absolute - Double(degree)) * 60
        var minute = Int(absolute)
        var second = Int(((absolute - Double(minute)) * 60).rounded())
        if second == 60 {
            second = 0
            minute += 1
        }
        if minute == 60 {
            minute = 0
            degree += 1
        }
        return "\(sign)\(degree)^\(minute)^\(second)"
    }

    private static func read(data: Data, code: String, title: String) throws -> ChartFact {
        if let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let result = object["result"] as? String {
            if let line = rejectionLine(result) {
                throw ChartKeyRejection(line: line)
            }
            let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
            let line = trimmed.isEmpty ? "응답에 글 항목이 없습니다." : "공개 자료 응답: \(trimmed)"
            return ChartFact(id: code, title: title, lines: [line])
        }
        let parser = HaereumFeatureParser(keepGeometry: false)
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse() else {
            return ChartFact(id: code, title: title, lines: ["응답을 글로 읽지 못했습니다. 없는 내용은 적지 않습니다."])
        }
        if parser.rows.isEmpty {
            return ChartFact(id: code, title: title, lines: ["이 지점 주변에서 준 글 항목이 없습니다."])
        }
        var lines: [String] = []
        for (index, row) in parser.rows.prefix(3).enumerated() {
            if parser.rows.count > 1 {
                lines.append("\(index + 1)번째")
            }
            if row.fields.isEmpty {
                lines.append("위치만 있고 글 항목은 없습니다.")
                continue
            }
            for pair in row.fields {
                let label = Self.knownLabels[pair.name] ?? pair.name
                lines.append("\(label): \(pair.value)")
            }
        }
        if parser.rows.count > 3 {
            lines.append("같은 자료가 \(parser.rows.count)건입니다. 위 3건만 적었습니다.")
        }
        return ChartFact(id: code, title: title, lines: lines)
    }
}

private struct FeatureField {
    var name: String
    var value: String
}

private struct ParsedFeatureRow {
    var fields: [FeatureField]
    var rings: [[[Double]]]
}

fileprivate final class HaereumFeatureParser: NSObject, XMLParserDelegate {
    var rows: [ParsedFeatureRow] = []
    private let keepGeometry: Bool
    private var depth = 0
    private var wrapperDepth = 0
    private var bodyDepth = 0
    private var currentText = ""
    private var rowFields: [FeatureField] = []
    private var rowRings: [[[Double]]] = []
    private var insideFeature = false
    private let geometryNames: Set<String> = [
        "posList", "pos", "coordinates", "ag_geom",
    ]
    private let skipNames: Set<String> = [
        "lowerCorner", "upperCorner",
        "exterior", "interior", "LinearRing", "Polygon", "MultiSurface",
        "surfaceMember", "Envelope", "boundedBy", "featureMember", "featureMembers",
        "MultiPolygon", "polygonMember", "Point", "MultiPoint", "pointMember",
        "LineString", "MultiCurve", "curveMember",
    ]

    init(keepGeometry: Bool) {
        self.keepGeometry = keepGeometry
        super.init()
    }

    @objc func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        depth += 1
        let name = local(elementName)
        if name == "featureMember" || name == "featureMembers" {
            insideFeature = true
            wrapperDepth = depth
            bodyDepth = 0
            rowFields = []
            rowRings = []
        } else if insideFeature, bodyDepth == 0, depth == wrapperDepth + 1 {
            bodyDepth = depth
            rowFields = []
            rowRings = []
        }
        currentText = ""
    }

    @objc func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    @objc func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = local(elementName)
        let value = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        if insideFeature, bodyDepth > 0, depth > bodyDepth, !value.isEmpty {
            if keepGeometry, geometryNames.contains(name) {
                for ring in Self.parseRings(value) where ring.count >= 3 {
                    rowRings.append(ring)
                }
            } else if !geometryNames.contains(name), !skipNames.contains(name), !looksLikeCoordinates(value) {
                rowFields.append(FeatureField(name: name, value: value))
            }
        }
        if insideFeature, bodyDepth > 0, depth == bodyDepth {
            if rows.count < 120 {
                rows.append(ParsedFeatureRow(fields: rowFields, rings: rowRings))
            }
            rowFields = []
            rowRings = []
            bodyDepth = 0
        }
        if (name == "featureMember" || name == "featureMembers"), depth == wrapperDepth {
            insideFeature = false
        }
        currentText = ""
        depth -= 1
    }

    private func local(_ name: String) -> String {
        if let colon = name.lastIndex(of: ":") {
            return String(name[name.index(after: colon)...])
        }
        return name
    }

    private func looksLikeCoordinates(_ value: String) -> Bool {
        let parts = value.split(separator: " ")
        guard parts.count > 4 else { return false }
        return parts.allSatisfy { Double($0) != nil }
    }

    /// posList·WKT에서 고리를 읽습니다. EPSG:4326은 lon lat 순입니다.
    fileprivate static func parseRings(_ raw: String) -> [[[Double]]] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.uppercased().contains("POLYGON") || text.uppercased().contains("MULTIPOLYGON") {
            return parseWKT(text)
        }
        let numbers = text
            .replacingOccurrences(of: ",", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .compactMap { Double($0) }
        guard numbers.count >= 6, numbers.count % 2 == 0 else { return [] }
        var ring: [[Double]] = []
        var index = 0
        while index + 1 < numbers.count {
            ring.append([numbers[index], numbers[index + 1]])
            index += 2
        }
        if let first = ring.first, let last = ring.last, first != last {
            ring.append(first)
        }
        return ring.count >= 4 ? [ring] : []
    }

    private static func parseWKT(_ raw: String) -> [[[Double]]] {
        var rings: [[[Double]]] = []
        let upper = raw.uppercased()
        guard let start = upper.range(of: "((") else { return [] }
        let body = String(raw[start.lowerBound...])
        let chunks = body.components(separatedBy: "),(")
        for chunk in chunks {
            let cleaned = chunk
                .replacingOccurrences(of: "(", with: " ")
                .replacingOccurrences(of: ")", with: " ")
            let pairs = cleaned.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            var ring: [[Double]] = []
            for pair in pairs {
                let nums = pair.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
                guard nums.count >= 2 else { continue }
                ring.append([nums[0], nums[1]])
            }
            if let first = ring.first, let last = ring.last, first != last {
                ring.append(first)
            }
            if ring.count >= 4 {
                rings.append(ring)
            }
        }
        return rings
    }
}
