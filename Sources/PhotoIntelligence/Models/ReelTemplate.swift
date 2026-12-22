import Foundation

struct ReelTemplate: Decodable, Identifiable {
    let id: String
    let title: String
    let summary: String
    var source: String? = nil
    var effectiveDate: String? = nil
    var slots: [ReelTemplateSlot]? = nil

    static let automatic = ReelTemplate(id: "automatic", title: "Best fit", summary: "")

    static let choices: [ReelTemplate] = {
        guard let url = Bundle.main.url(forResource: "reel_formats", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let templates = try? JSONDecoder().decode([ReelTemplate].self, from: data) else {
            return [.automatic]
        }
        return [.automatic] + templates
    }()
}

struct ReelTemplateSlot: Decodable, Identifiable {
    let id: String
    let role: String
    let seconds: Double
    let motion: String
    let framing: String
    let media: [String]
    let optional: Bool?
}

struct ReelTemplateFit: Decodable, Identifiable {
    struct Slot: Decodable, Identifiable {
        let id: String
        let role: String
        let seconds: Double
        let optional: Bool
        let eligible: Int
        let pending: Int
    }

    let id: String
    let title: String
    let slots: [Slot]
    let sample: Int
    let scopeCount: Int
    let missing: Int
}

struct ReelTemplateMetrics: Decodable, Identifiable {
    let id: String
    let rated: Int
    let fit: Double
    let diversity: Double
    let complete: Int
}

struct StoryOptions: Encodable {
    struct Pinned: Encodable {
        let position: Int
        let assetID: String
        let moment: Double
        let visible: String
        let subject: String
        let action: String
        let outcome: String
    }

    let beats: [String: String]
    let pinned: [Pinned]
    let size: Int
    let previous: [String]
}
