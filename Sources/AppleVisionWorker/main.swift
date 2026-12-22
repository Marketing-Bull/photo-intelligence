import Foundation
#if canImport(FoundationModels)
import FoundationModels
import ImageIO
#endif

enum WorkerError: Error {
    case invalidRequest
}

func send(_ payload: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return }
    FileHandle.standardOutput.write(data + Data([10]))
}

#if canImport(FoundationModels)
@available(macOS 27.0, *)
func dynamicSchema(_ dictionary: [String: Any], name: String) throws -> DynamicGenerationSchema {
    switch dictionary["type"] as? String {
    case "string":
        if let choices = dictionary["enum"] as? [String] {
            return .init(name: name, anyOf: choices)
        }
        return .init(type: String.self)
    case "integer": return .init(type: Int.self)
    case "array":
        guard let item = dictionary["items"] as? [String: Any] else { throw WorkerError.invalidRequest }
        return .init(arrayOf: try dynamicSchema(item, name: "\(name)Item"),
                     minimumElements: dictionary["minItems"] as? Int,
                     maximumElements: dictionary["maxItems"] as? Int)
    case "object":
        guard let properties = dictionary["properties"] as? [String: [String: Any]] else {
            throw WorkerError.invalidRequest
        }
        return .init(name: name, properties: try properties.sorted(by: { $0.key < $1.key }).map {
            .init(name: $0.key, schema: try dynamicSchema($0.value, name: "\(name)_\($0.key)"))
        })
    default: throw WorkerError.invalidRequest
    }
}

@available(macOS 27.0, *)
func generate() async throws {
    // SystemLanguageModel is the on-device Apple Intelligence model.
    let model = SystemLanguageModel.default
    if CommandLine.arguments.contains("--status") {
        send(["available": model.isAvailable,
              "vision": model.isAvailable && model.capabilities.contains(.vision),
              "status": String(describing: model.availability)])
        return
    }
    guard model.isAvailable else {
        send(["error": "Apple Intelligence is unavailable on this Mac."])
        return
    }
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard let request = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let system = request["system"] as? String,
          let user = request["user"] as? String,
          let schema = request["schema"] as? [String: Any],
          let images = request["images"] as? [String], images.count <= 3
    else { throw WorkerError.invalidRequest }

    let attachments = try images.map { value in
        guard let data = Data(base64Encoded: value),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw WorkerError.invalidRequest
        }
        return Attachment<ImageAttachmentContent>(image)
    }
    let responseSchema = try GenerationSchema(root: dynamicSchema(schema, name: "Result"), dependencies: [])
    let session = LanguageModelSession(model: model, instructions: system)
    let answer = try await session.respond(schema: responseSchema,
        options: GenerationOptions(temperature: 0.25, maximumResponseTokens: request["tokens"] as? Int ?? 800)
    ) {
        user
        for image in attachments { image }
    }
    send(["response": answer.content.jsonString])
}

if #available(macOS 27.0, *) {
    do {
        try await generate()
    } catch {
        let detail = error as NSError
        send(["error": "Apple Intelligence could not complete the request (\(detail.domain), \(detail.code))."])
    }
} else {
    send(["available": false, "vision": false, "status": "macOS 27 required"])
}
#else
send(["available": false, "vision": false, "status": "Foundation Models unavailable"])
#endif
