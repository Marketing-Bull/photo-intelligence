import Foundation
@main
struct ReelProof {
    static func main() async throws {
        let folder = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Marketing/Source")
        let inputs = [0,1,4,5,8].map { i in
            ReelInput(name:"v\(i)",isVideo:false,sources:PreviewSources(video:nil,images:[folder.appendingPathComponent("v\(i).png").path],availability:.localFile))
        }
        let assembler = ReelAssembler()
        let result = try await assembler.render(inputs,openingHook:"We said one more wave.")
        defer {result.removePreview()}
        try await assembler.save(result,to:URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
