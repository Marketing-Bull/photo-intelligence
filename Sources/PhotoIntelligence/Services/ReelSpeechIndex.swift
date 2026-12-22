import CryptoKit
import Foundation

struct ReelSpeechIndex {
    let library: URL
    var directory: URL? = nil

    func quotes(assetID: String, source: URL, locale: Locale,
                transcribe: (URL, Locale) async throws -> [SpeechQuote]) async throws -> [SpeechQuote] {
        let files = FileManager.default
        let root = directory ?? files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Photo Intelligence/Speech Index", isDirectory: true)
        let folder = root.appendingPathComponent(Self.hash(library.standardizedFileURL.resolvingSymlinksInPath().path),
                                                 isDirectory: true).resolvingSymlinksInPath()
        guard !folder.pathComponents.contains(where: { $0.lowercased().hasSuffix(".photoslibrary") }) else {
            throw ReelError.protectedDestination
        }
        let sourceVersion = try source.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let key = [assetID, source.path, locale.identifier, String(sourceVersion.fileSize ?? 0),
                   String(sourceVersion.contentModificationDate?.timeIntervalSince1970 ?? 0)].joined(separator: "\u{0}")
        let file = folder.appendingPathComponent(Self.hash(key) + ".json")
        let values = try? file.resourceValues(forKeys: [.isSymbolicLinkKey])
        guard values?.isSymbolicLink != true else { throw ReelError.protectedDestination }
        if let data = try? Data(contentsOf: file), let quotes = try? JSONDecoder().decode([SpeechQuote].self, from: data) {
            return quotes
        }
        let quotes = try await transcribe(source, locale)
        try Task.checkCancellation()
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(quotes).write(to: file, options: .atomic)
        return quotes
    }

    private static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
