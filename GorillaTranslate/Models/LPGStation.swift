import CoreLocation
import Foundation

struct LPGStation: Decodable, Identifiable, Equatable {
    enum Availability: String, Decodable {
        case open, maintenance, construction, revalidation, restricted

        var title: String? {
            switch self {
            case .open: nil
            case .maintenance: String(localized: "加氣站維修中")
            case .construction: String(localized: "加氣站興建中")
            case .revalidation: String(localized: "加氣站覆檢中")
            case .restricted: String(localized: "只供機場禁區車輛使用")
            }
        }
    }

    let id: Int
    let nameEnglish: String
    let nameTraditionalChinese: String
    let addressEnglish: String
    let addressTraditionalChinese: String
    let latitude: Double
    let longitude: Double
    let dedicated: Bool
    let availability: Availability

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    var canNavigate: Bool { availability == .open }

    func name(language: String) -> String {
        localized(english: nameEnglish, chinese: nameTraditionalChinese, language: language)
    }

    func address(language: String) -> String {
        localized(english: addressEnglish, chinese: addressTraditionalChinese, language: language)
    }

    private func localized(english: String, chinese: String, language: String) -> String {
        let code = language.lowercased()
        if code.hasPrefix("zh-hans") {
            return chinese.applyingTransform(.init("Traditional-Simplified"), reverse: false) ?? chinese
        }
        return code.hasPrefix("zh") || code.hasPrefix("yue") ? chinese : english
    }

    private struct Catalog: Decodable { let stations: [LPGStation] }

    static let bundled: [LPGStation] = {
        guard let url = Bundle.main.url(forResource: "lpg_stations", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return [] }
        return catalog.stations.filter { CLLocationCoordinate2DIsValid($0.coordinate) }
    }()
}
