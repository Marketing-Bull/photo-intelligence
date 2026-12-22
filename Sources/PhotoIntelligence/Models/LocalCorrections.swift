import Foundation

struct LocalPerson: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let aliases: [String]
    let original: String?
    let source: String?

    var origin: String {
        if source == "shot" { return "Added to this shot" }
        if source == "local" { return "Added to this item" }
        return original != nil ? "Photos · whole item" : "Local profile"
    }

    var menuTitle: String {
        if let original, original != name { return "\(name) · Photos: \(original)" }
        return name
    }
}

struct LocalCategory: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let parent: String
}

struct PhotoSummary: Codable {
    let text: String
    let provider: String?
    let generatedAt: String?
}

struct CorrectionCommand: Encodable {
    let operation: String
    var key: String? = nil
    var name: String? = nil
    var aliases: [String]? = nil
    var parent: String? = nil
    var field: String? = nil
    var value: String? = nil
    var mode: String? = nil
    var rating: Int? = nil
    var diversity: Int? = nil
    var complete: Bool? = nil
}

struct LocalCorrectionPreview {
    let token: String
    let count: Int
    let examples: [String]
}
