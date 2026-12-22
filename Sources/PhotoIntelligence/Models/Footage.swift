import Foundation

struct FootageScope: Codable, Equatable {
    var album = ""
    var kind = "any"
    var orientation = "any"
    var fromDate = ""
    var toDate = ""
    var tags = ""
    var role = ""
    var person = ""
    var category = ""
    var favoritesOnly = false
    var clearOnly = false
    var minimumSeconds: Double = 0
    var facets: [String: String]?
    var excludedPeople: [String]?
    var excludedTags: [String]?
    var excludedCategories: [String]?
    var excludeWeak: Bool?
    var excludeDuplicates: Bool?
    var collection: String?

    var isDefault: Bool { self == Self() }
}

struct SearchChip: Decodable, Identifiable {
    let id: String
    let label: String
}

struct SearchReason: Decodable, Hashable {
    let source: String
    let text: String
}

struct SavedShotCollection: Decodable, Identifiable {
    let id: String
    let name: String
    let count: Int
}

struct SlotSearch: Encodable {
    struct Neighbor: Encodable {
        let assetID: String
        let tick: Int
    }

    let role: String
    let length: Double
    let portrait: Bool
    let neighbors: [Neighbor]
}

struct FootageSearchOptions {
    var ignoredIntent: [String]? = nil
    var includedIDs: [String]? = nil
    var referenceTick: Int? = nil
    var exactOnly: Bool? = nil
    var slot: SlotSearch? = nil
}

struct IndexCoverage: Decodable {
    let items: Int
    let indexedItems: Int
    let moments: Int
    let waitingItems: Int
    let waitingMoments: Int
    let unavailable: Int
    let originalsUnavailable: Int
    let checked: Int
}

struct AnalysisPlan {
    let matches: Int
    let pending: Int
}

enum WorkspaceTab: String, Codable, CaseIterable {
    case search = "Library Search"
    case footage = "Shot Browser"
    case ideas = "Create Posts"
}

struct SavedFootageScope: Identifiable, Codable {
    var id = UUID()
    let name: String
    var scope: FootageScope
}

struct LibraryPreferences: Codable {
    var search = ""
    var shotSearch = ""
    var scope = FootageScope()
    var presets: [SavedFootageScope] = []
}

struct WorkspacePreferences: Codable {
    var library: URL?
    var tab = WorkspaceTab.search
    var libraries: [String: LibraryPreferences] = [:]
}

enum ShotRole: String, Codable, CaseIterable, Identifiable {
    case opener, establishing, action, cutaway, reaction, transition, payoff

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ShotCategory: String, Codable, CaseIterable, Identifiable {
    case people, animals
    case foodAndDrink = "food-and-drink"
    case natureAndOutdoors = "nature-and-outdoors"
    case placesAndTravel = "places-and-travel"
    case sportsAndFitness = "sports-and-fitness"
    case eventsAndCelebrations = "events-and-celebrations"
    case workAndProducts = "work-and-products"
    case artAndPerformance = "art-and-performance"
    case vehiclesAndTransit = "vehicles-and-transit"
    case screensAndText = "screens-and-text"
    case dailyLife = "daily-life"

    var id: String { rawValue }
    var title: String { rawValue.replacingOccurrences(of: "-and-", with: " & ")
        .replacingOccurrences(of: "-", with: " ").capitalized }
}

struct ShotLabels: Codable, Equatable {
    var description = ""
    var tags: [String] = []
    var roles: [ShotRole] = []
    var categories: [ShotCategory] = []
    var visibleAction: String?
    var editorialReason: String?
    var needsReview: Bool?
    var technical: ShotTechnicalSignals?
    var generatedAt: String?

    var editable: Self {
        Self(description: description, tags: tags, roles: roles, categories: categories)
    }
}

struct ShotTechnicalSignals: Codable, Equatable {
    let width: Int?
    let height: Int?
    let exposure: String?
    let detail: Double?
    let edgeSharpness: Double?
    let blank: Bool?
    let motion: Double?
    let cropRisk: Bool?
}

struct ShotAnnotation: Decodable, Equatable {
    let suggestion: ShotLabels?
    let effective: ShotLabels
    let reviewed: Bool
    let provider: String?
    let reviewedAt: String?
}

struct FootageAlbum: Decodable, Identifiable {
    let id: String
    let title: String
}

struct FootageMoment: Decodable, Identifiable {
    let id: String
    let asset: PhotoAsset
    let tick: Int
    let indexed: Bool
    let orientation: String?
    let tags: [String]
    let editableTags: [String]
    let assetTags: [String]
    let visualTags: [String]
    let description: String
    let annotation: ShotAnnotation?
    let technical: ShotTechnicalSignals?
    let peopleDetails: [LocalPerson]?
    let effectiveCategories: [String]?
    let facets: [String: String]?
    let correctionDate: String?
    let matchReasons: [SearchReason]?
    let timeRange: ShotTimeRange?

    var detail: String {
        [asset.kind.name, orientation?.capitalized, timeRange?.label ?? asset.displayDate]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    func rangeToFit(_ requestedDuration: Double?) -> ShotTimeRange? {
        guard let timeRange else { return nil }
        guard let requestedDuration else { return timeRange }
        let duration = min(requestedDuration, timeRange.duration)
        let latestStart = timeRange.start + timeRange.duration - duration
        let start = min(latestStart, max(timeRange.start, timeRange.moment - duration * 0.4))
        return ShotTimeRange(start: start, duration: duration, moment: timeRange.moment)
    }
}

struct ShotReplacement: Identifiable {
    let ideaID: ContentIdea.ID
    let shotID: PhotoAsset.ID

    var id: PhotoAsset.ID { shotID }
}
