import Foundation

struct PhotoAsset: Codable, Identifiable {
    enum Kind: String, Codable {
        case photo, video

        var name: String { rawValue.capitalized }
        var icon: String { self == .photo ? "photo" : "film" }
    }

    let id: String
    let kind: Kind
    let filename: String?
    let title: String?
    let description: String?
    let date: String?
    let labels: [String]
    let keywords: [String]
    let people: [String]
    let peopleDetails: [LocalPerson]?
    let photoSummary: PhotoSummary?
    let places: [String]
    let context: [String]

    var displayTitle: String { title ?? filename ?? kind.name }

    var displayDate: String? {
        guard let date else { return nil }
        // Keep the calendar day recorded by Photos, including for photos taken abroad.
        let day = String(date.prefix(10))
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        guard let parsed = formatter.date(from: day) else { return day }
        return parsed.formatted(date: .abbreviated, time: .omitted)
    }
}
