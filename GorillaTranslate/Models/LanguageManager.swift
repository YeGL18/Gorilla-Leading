import Foundation
import MapKit
import NaturalLanguage
import Translation
enum LanguageManager {
    private final class Selection: @unchecked Sendable {
        private let lock = NSLock()
        private var code: String?

        func read() -> String? {
            lock.lock()
            defer { lock.unlock() }
            return code
        }

        func update(_ value: String) {
            lock.lock()
            defer { lock.unlock() }
            code = value
        }
    }

    private static let selection = Selection()
    private static let localizedBundles = NSCache<NSString, Bundle>()

    static func resolveLanguage(appLanguages: [String]?, preferredLanguages: [String],
                                localizations: [String]) -> String {
        let supported = localizations.filter { $0 != "Base" }
        let preferences: [String]
        if let appLanguages, !appLanguages.isEmpty { preferences = appLanguages }
        else { preferences = preferredLanguages }
        return Bundle.preferredLocalizations(from: supported, forPreferences: preferences).first ?? "en"
    }

    static var languageCode: String {
        if let cached = selection.read() { return cached }
        return readLanguageCode()
    }

    private static func readLanguageCode() -> String {
        let defaults = UserDefaults.standard
        let domain = Bundle.main.bundleIdentifier.flatMap { defaults.persistentDomain(forName: $0) }
        return resolveLanguage(appLanguages: domain?["AppleLanguages"] as? [String],
                               preferredLanguages: defaults.stringArray(forKey: "AppleLanguages") ?? Locale.preferredLanguages,
                               localizations: Bundle.main.localizations)
    }

    /// Call only after protected preferences become available, and on returning from Settings.
    static func refresh() {
        selection.update(readLanguageCode())
    }

    /// Native names keep all supported languages identifiable regardless of the current UI language.
    static var displayName: String {
        let names = ["en": "English", "zh-Hant": "繁體中文", "yue": "粵語", "zh-Hans": "简体中文",
                     "ja": "日本語", "ko": "한국어", "fr": "Français", "de": "Deutsch", "es": "Español",
                     "pt": "Português", "it": "Italiano", "nl": "Nederlands", "pl": "Polski", "tr": "Türkçe",
                     "ru": "Русский", "uk": "Українська", "id": "Bahasa Indonesia", "ms": "Bahasa Melayu",
                     "th": "ไทย", "vi": "Tiếng Việt"]
        return names[languageCode] ?? Locale(identifier: languageCode).localizedString(forIdentifier: languageCode) ?? languageCode
    }

    static var locale: Locale { Locale(identifier: languageCode) }

    static var bundle: Bundle {
        bundle(for: languageCode)
    }

    static func bundle(for code: String) -> Bundle {
        if let cached = localizedBundles.object(forKey: code as NSString) { return cached }
        // Select an explicit lproj instead of relying on the main bundle's launch-time language cache.
        guard let path = Bundle.main.path(forResource: code, ofType: "lproj"),
              let localized = Bundle(path: path) else { return .main }
        localizedBundles.setObject(localized, forKey: code as NSString)
        return localized
    }

    @discardableResult
    static func syncSharedLanguage() -> Bool {
        guard let defaults = UserDefaults(suiteName: "group.com.gorilla.translate") else { return false }
        let code = languageCode
        guard defaults.string(forKey: GorillaActivityLocalization.sharedLanguageKey) != code else { return false }
        defaults.set(code, forKey: GorillaActivityLocalization.sharedLanguageKey)
        return true
    }

    static func migrateLegacyOverride(defaults: UserDefaults = .standard) {
        // AppleLanguages belongs to iOS's per-app language picker. Matching the old
        // preference does not prove it is ours, so never delete or rewrite it.
        defaults.removeObject(forKey: "appLanguage")
    }
}

enum MapDisplayLanguage {
    struct BilingualName: Decodable, Hashable {
        let english: String
        let chinese: String

        func name(for language: String) -> String? {
            switch language {
            case "en": english
            case "zh-Hant", "zh-Hans", "yue": MapDisplayLanguage.normalize(chinese, language: language)
            default: nil
            }
        }
    }

    private static let railSuffix = #"(?i)\s*(?:\b(?:mtr|subway|metro|railway|train)\s+station|\bstation|港鐵站|港铁站|地鐵站|地铁站|火車站|火车站|站)\s*$"#
    private static let transitMarker = #"(?i)\b(?:mtr|subway|metro|railway|train station|light rail)\b|\bstation(?:\s+exit\b|\s*$)|港[鐵铁]|地[鐵铁]|[輕轻][鐵铁]|火[車车]站|(?:車|车)站|站$"#
    // Official MTR heavy-rail names, from mtr_lines_and_stations.csv.
    private static let stationNames: [String: BilingualName] = {
        guard let file = Bundle.main.url(forResource: "mtr_station_names", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let stations = try? JSONDecoder().decode([BilingualName].self, from: data) else { return [:] }
        var names: [String: BilingualName] = [:]
        for station in stations {
            names[searchKey(station.english)] = station
            names[searchKey(station.chinese)] = station
        }
        return names
    }()

    // Hong Kong Transport Department Road Network centreline names.
    private static let hongKongRoadNames: [String: BilingualName] = {
        guard let file = Bundle.main.url(forResource: "hk_road_names", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let roads = try? JSONDecoder().decode([BilingualName].self, from: data) else { return [:] }
        var names: [String: Set<BilingualName>] = [:]
        for road in roads {
            for title in [road.english, road.chinese] {
                let key = title.lowercased().filter { $0.isLetter || $0.isNumber }
                names[key, default: []].insert(road)
            }
        }
        return names.compactMapValues { $0.count == 1 ? $0.first : nil }
    }()

    static func isChinese(_ language: String) -> Bool {
        language.hasPrefix("zh") || language == "yue"
    }

    static func containsHan(_ label: String) -> Bool {
        label.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) || (0x20000...0x323AF).contains($0.value) }
    }

    static func searchLanguage(for query: String, fallback: String = LanguageManager.languageCode) -> String {
        if query.range(of: #"[\p{Hiragana}\p{Katakana}]"#, options: .regularExpression) != nil { return "ja" }
        if query.range(of: #"\p{Hangul}"#, options: .regularExpression) != nil { return "ko" }
        if containsHan(query) {
            if isChinese(fallback) { return fallback }
            if normalize(query, language: "zh-Hant") != query && normalize(query, language: "zh-Hans") == query {
                return "zh-Hans"
            }
            if normalize(query, language: "zh-Hans") != query { return "zh-Hant" }
            return fallback == "zh-Hans" ? "zh-Hans" : "zh-Hant"
        }
        if query.range(of: #"[A-Za-z]"#, options: .regularExpression) != nil { return "en" }
        return fallback
    }

    static func hongKongRoadName(_ title: String, language: String) -> String? {
        hongKongRoadNames[roadKey(title)]?.name(for: language)
    }

    static func hongKongPlaceName(_ title: String, language: String) -> String? {
        stationNames[searchKey(title)]?.name(for: language)
            ?? HongKongAddressNames.name(for: title, language: language)
    }

    static func isRailLabel(_ label: String) -> Bool {
        label.range(of: transitMarker, options: .regularExpression) != nil
    }

    static func localizedSearchSubtitle(_ subtitle: String, language: String) -> String {
        let category = #"(?i)^(?:subway station|metro station|railway station|train station|地[鐵铁]站|港[鐵铁]站|[鐵铁]路站)(?=\s*(?:$|[·•,，]))"#
        guard let prefix = subtitle.range(of: category, options: .regularExpression) else { return subtitle }
        let localized = String(localized: "鐵路站", bundle: LanguageManager.bundle(for: language),
                               locale: Locale(identifier: language))
        return subtitle.replacingCharacters(in: prefix, with: localized)
    }

    static func searchKey(_ title: String) -> String {
        let traditional = normalize(title, language: "zh-Hant")
        return traditional.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .filter { $0.isLetter || $0.isNumber }
    }

    static func stationName(_ title: String, context: String, language: String) -> String? {
        guard isRailLabel(title) || isRailLabel(context) else { return nil }
        let name = title.replacingOccurrences(of: #"(?i)^\s*(?:MTR\s+|港鐵\s*|港铁\s*)"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: railSuffix, with: "", options: .regularExpression)
        guard let station = stationNames[searchKey(name)], let localized = station.name(for: language) else { return nil }
        return language == "en" ? "\(localized) Station" : "\(localized)站"
    }

    static func roadKey(_ title: String) -> String {
        let fullName = title.replacingOccurrences(of: #"(?i)\brd\b\.?$"#, with: "Road", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bst\b\.?$"#, with: "Street", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bhwy\b\.?$"#, with: "Highway", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\bave\b\.?$"#, with: "Avenue", options: .regularExpression)
        return searchKey(fullName)
    }

    static func normalize(_ label: String, language: String = LanguageManager.languageCode) -> String {
        guard containsHan(label) else { return label }
        switch language {
        case "zh-Hans": return label.applyingTransform(.init("Hant-Hans"), reverse: false) ?? label
        case "zh-Hant", "yue": return label.applyingTransform(.init("Hans-Hant"), reverse: false) ?? label
        default: return label
        }
    }

    // Shenzhen's published place names provide a local fallback for mixed-language
    // provider labels. Replace known tokens only, and keep the provider's address.
    static func mainlandSearchLabel(_ label: String, language: String) -> String {
        guard isChinese(language) else { return label }
        let names: [(String, String)] = [
            (#"\bSam['’]?s\s+(?:Membership\s+)?Club\b"#, "山姆會員商店"),
            (#"\bFutian\s+(?:Store|Branch)\b"#, "福田店"),
            (#"\bFutian\s+District\b"#, "福田區"),
            (#"\bFutian\b"#, "福田"),
            (#"\bShenzhen\s+City\b"#, "深圳市"),
            (#"\bShenzhen\b"#, "深圳"),
            (#"\bGuangdong\s+Province\b"#, "廣東省"),
            (#"\bGuangdong\b"#, "廣東"),
            (#"\bQiao\s*xiang\s+(?:Road|Rd)\b\.?"#, "僑香路"),
            (#"\bNong\s*lin\s+(?:Road|Rd)\b\.?"#, "農林路"),
            (#"\bChina\b"#, "中國")
        ]
        let localized = names.reduce(label) { value, name in
            value.replacingOccurrences(of: name.0, with: name.1, options: [.regularExpression, .caseInsensitive])
        }
        return normalize(localized, language: language)
    }

    @MainActor static func reverseAddress(at location: CLLocation, language: String) async -> MKMapItem? {
        guard !Task.isCancelled, let request = MKReverseGeocodingRequest(location: location) else { return nil }
        request.preferredLocale = Locale(identifier: language == "yue" ? "zh-Hant" : language)
        let results = try? await request.mapItems
        return Task.isCancelled ? nil : results?.first
    }

    static func matchesRomanizedName(_ provider: String, localized: String) -> Bool {
        guard !containsHan(provider), containsHan(localized) else { return false }
        let name = provider.replacingOccurrences(
            of: #"(?i)\s+(?:road|rd|street|st|avenue|ave|boulevard|blvd|expressway|highway)\.?$"#,
            with: "", options: .regularExpression)
        let stem = localized.replacingOccurrences(
            of: #"(?:高速公路|快速路|大道|公路|大街|街|路)$"#, with: "", options: .regularExpression)
        guard let latin = stem.applyingTransform(.mandarinToLatin, reverse: false) else { return false }
        let key = searchKey(name)
        return key.count >= 3 && key == searchKey(latin)
    }

    @MainActor static func aliases(for labels: Set<String>, language: String) async -> [String: String] {
        let targetCode = language == "yue" ? "zh-Hant" : language
        let target = Locale.Language(identifier: targetCode)
        var groups: [String: [String]] = [:]
        let recognizer = NLLanguageRecognizer()
        for label in labels where label.count >= 2 {
            if Task.isCancelled { return [:] }
            recognizer.reset()
            recognizer.processString(label)
            guard let (source, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
                  confidence >= 0.6 else { continue }
            let sourceCode = source.rawValue
            guard sourceCode != targetCode,
                  !(sourceCode.hasPrefix("zh") && targetCode.hasPrefix("zh")) else { continue }
            groups[sourceCode, default: []].append(label)
        }
        var aliases: [String: String] = [:]
        for (source, texts) in groups {
            guard !Task.isCancelled else { return [:] }
            let session = TranslationSession(installedSource: Locale.Language(identifier: source), target: target)
            guard await session.isReady else { continue }
            let requests = texts.map { TranslationSession.Request(sourceText: $0) }
            if let responses = try? await session.translations(from: requests) {
                for response in responses where !response.targetText.isEmpty {
                    aliases[response.sourceText] = normalize(response.targetText, language: language)
                }
            }
        }
        return aliases
    }
}

enum HongKongAddressNames {
    // Named premises and estates from the Digital Policy Office Address Lookup Service.
    private static let index: [String: [String]] = {
        guard let url = Bundle.main.url(forResource: "hk_address_names", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [String]].self, from: data)) ?? [:]
    }()

    static func name(for title: String, language: String) -> String? {
        if let name = index[MapDisplayLanguage.searchKey(title)] {
            return localized(name, language: language)
        }
        // Some providers return traditional and simplified spellings in one title.
        let alternatives = title.components(separatedBy: CharacterSet(charactersIn: "、／/"))
        guard alternatives.count > 1 else { return nil }
        let keys = Set(alternatives.map(MapDisplayLanguage.searchKey).filter { !$0.isEmpty })
        guard keys.count == 1, let key = keys.first, let name = index[key] else { return nil }
        return localized(name, language: language)
    }

    private static func localized(_ name: [String], language: String) -> String? {
        guard name.count == 2 else { return nil }
        return MapDisplayLanguage.BilingualName(english: name[0], chinese: name[1]).name(for: language)
    }
}

extension String {
    init(localized value: String.LocalizationValue) {
        self.init(localized: value, bundle: LanguageManager.bundle, locale: LanguageManager.locale)
    }
}
