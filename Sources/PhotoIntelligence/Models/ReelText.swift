import Foundation

struct SpeechQuote: Codable, Hashable, Identifiable, Sendable {
    let text: String
    let start: Double
    let end: Double

    var id: Double { start }
    var length: Double { end - start }

    func cut(within duration: Double) -> ShotTimeRange? {
        guard start >= 0, end <= duration, length >= 0.15 else { return nil }
        let inPoint = max(0, start - 0.12)
        let outPoint = min(duration, end + 0.20)
        return ShotTimeRange(start: inPoint, duration: outPoint - inPoint, moment: (start + end) / 2)
    }
}

struct ReelCaption: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    let shotID: String
    let assetID: String
    var text: String
    var start: Double
    var end: Double
}

enum ReelTextPlacement: String, CaseIterable, Codable, Identifiable, Sendable {
    case upper, center, lower, captions

    static let titleOptions: [Self] = [.upper, .center, .lower]

    var id: Self { self }

    var label: String {
        switch self {
        case .upper: "Upper"
        case .center: "Center"
        case .lower: "Lower"
        case .captions: "Captions"
        }
    }

    func rect(in canvas: CGSize) -> CGRect {
        let top: Double
        switch self {
        case .upper: top = 0.12
        case .center: top = 0.43
        case .lower: top = 0.54
        case .captions: top = 0.68
        }
        return CGRect(x: canvas.width * 0.10, y: canvas.height * top,
                      width: canvas.width * 0.80, height: canvas.height * (self == .captions ? 0.095 : 0.12))
    }

    static func safeArea(in canvas: CGSize) -> CGRect {
        CGRect(x: canvas.width * 0.10, y: canvas.height * 0.12,
               width: canvas.width * 0.80, height: canvas.height * 0.68)
    }
}

enum ReelTitleCopy: String, CaseIterable, Codable, Identifiable, Sendable {
    case hook, projectTitle, hidden

    var id: Self { self }

    var label: String {
        switch self {
        case .hook: "Hook"
        case .projectTitle: "Project name"
        case .hidden: "Hidden"
        }
    }

    func text(hook: String, title: String) -> String? {
        switch self {
        case .hook: hook
        case .projectTitle: title
        case .hidden: nil
        }
    }
}
