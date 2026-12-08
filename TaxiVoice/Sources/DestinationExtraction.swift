import Foundation
import FoundationModels

@MainActor
enum DestinationExtraction {
    private static let request = /(?i)(?:唔該\s*[，,。.!！]?\s*|可唔可以\s*|麻煩你?\s*|(?:改去|轉去|想去|而家去|依家去|去|到)\s*|(?:take me to|please go to|going to)\s+)(?:(?:車我|載我|送我)\s*)?(?:去|到|喺|係)?\s*([^，,。.!！?？；;\n]+)/
    private static let ending = /(?i)\s*(?:度(?:落車|落)?|落車|落低|就得(?:喇|啦)?|得唔得|可以嗎|唔該(?:晒)?|please|thanks|[呀吖啊啦喇囉㗎])\s*$/
    private static let nonDestination = /^(?:唔|咪|等|停一停|開車|坐低|快啲|慢啲|轉左|轉右|前面|前邊|呢度|嗰度|你好|多謝|拜拜)/
    private static let placeEnding = /(?:機場|車站|港鐵站|站|碼頭|口岸|商場|廣場|中心|酒店|醫院|公園|邨|村|苑|樓|大廈|花園|城|街|道|路|里|徑|號)$/
    private static let greetingOnly = /(?i)^(?:(?:hello|hi|hey|good\s+(?:morning|afternoon|evening)|你好|哈囉|哈啰|早晨|午安|晚安|唔該(?:晒)?|喂)[呀吖啊啦喇囉]*|[\s\p{P}])+$/
    private static let edges = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    static func isGreetingOnly(_ transcript: String) -> Bool {
        transcript.wholeMatch(of: greetingOnly) != nil
    }

    static func fromPhrasing(_ transcript: String) -> String? {
        for match in transcript.matches(of: request).reversed() {
            if let destination = normalized(String(match.1)) {
                return destination
            }
        }

        let phrases = transcript.split(whereSeparator: { "，,。.!！?？；;\n".contains($0) })
        for phrase in phrases.reversed() {
            if let destination = normalized(String(phrase)), destination.firstMatch(of: placeEnding) != nil {
                return destination
            }
        }
        return nil
    }

    static func usingAppleModel(_ transcript: String) async -> String? {
        guard #available(iOS 26.0, *), !transcript.isEmpty else { return nil }

        let model = SystemLanguageModel.default
        guard model.availability == .available,
              model.supportsLocale(Locale(identifier: "zh-Hant-HK")) else { return nil }

        let session = LanguageModelSession(model: model, instructions: """
            Extract the passenger's final intended taxi destination from an informal Hong Kong Cantonese transcript. The transcript may mix Cantonese and English.
            Return the exact contiguous place name or address as spoken, including a requested entrance or address number. Leave out greetings, request words, and sentence particles. If the passenger corrects a destination, return the correction. If there is no clear destination, leave the destination empty. Never translate or invent a place.
            For example, from 「Hello，唔該新港城」 return 「新港城」; from 「你好，沙田站呀，唔該」 return 「沙田站」.
            """)

        do {
            let response = try await session.respond(
                to: "Transcript:\n\(transcript)",
                generating: ExtractedDestination.self
            )
            guard let value = response.content.destination,
                  let destination = normalized(value),
                  transcript.range(of: destination, options: .literal) != nil else { return nil }
            return destination
        } catch {
            return nil
        }
    }

    private static func normalized(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: edges)
        while let tail = value.firstMatch(of: ending) {
            value = String(value[..<tail.range.lowerBound]).trimmingCharacters(in: edges)
        }
        guard (2...64).contains(value.count), value.firstMatch(of: nonDestination) == nil else { return nil }
        return value
    }
}

@available(iOS 26.0, *)
@Generable
private struct ExtractedDestination {
    @Guide(description: "Exact place or address copied from the transcript, or nil if there is no clear destination.")
    var destination: String?
}
