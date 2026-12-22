import SwiftUI

struct ReelOpeningTextView: View {
    let model: LibrarySearch
    let idea: ContentIdea
    let sources: PreviewSources?
    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    private var choice: ReelTitleCopy { model.drafts[idea.id]?.titleCopy ?? (idea.reelTemplate == nil ? .hidden : .hook) }
    private var placement: ReelTextPlacement { model.drafts[idea.id]?.titlePlacement ?? .upper }
    private var preset: ReelExportPreset { model.drafts[idea.id]?.exportPreset ?? .vertical }

    private var copy: String? {
        choice.text(hook: model.drafts[idea.id]?.hook ?? idea.hook, title: idea.title)
    }

    var body: some View {
        let size = preset.previewSize(inside: CGSize(width: 320, height: 384))
        HStack(alignment: .top, spacing: 24) {
            GeometryReader { geometry in
                let canvas = geometry.size
                let safe = ReelTextPlacement.safeArea(in: canvas)
                let box = placement.rect(in: canvas)
                ZStack {
                    Color.black
                    if let image {
                        let crop = (idea.shots.first?.crop ?? ReelCrop()).rect(
                            for: CGSize(width: image.width, height: image.height), in: canvas)
                        Image(image, scale: 1, label: Text("Opening shot"))
                            .resizable().frame(width: crop.width, height: crop.height)
                            .position(x: crop.midX, y: crop.midY)
                    }
                    if let copy, !copy.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                       let card = try? ReelAssembler.textCard(copy, placement: placement, preset: preset) {
                        Image(card, scale: 1, label: Text(copy)).resizable()
                            .frame(width: box.width, height: box.height)
                            .position(x: box.midX, y: box.midY).opacity(0.9)
                    }
                    Rectangle().strokeBorder(.white.opacity(0.65), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .frame(width: safe.width, height: safe.height).position(x: safe.midX, y: safe.midY)
                }
                .clipped()
            }
            .frame(width: size.width, height: size.height)
            VStack(alignment: .leading, spacing: 12) {
                Text("Opening Text").font(.title2.weight(.semibold))
                Picker("Text", selection: Binding(get: { choice }, set: { value in
                    model.updateDraft(idea.id) { $0.titleCopy = value }
                })) {
                    ForEach(ReelTitleCopy.allCases) { Text($0.label).tag($0) }
                }
                Picker("Placement", selection: Binding(get: { placement }, set: { value in
                    model.updateDraft(idea.id) { $0.titlePlacement = value }
                })) {
                    ForEach(ReelTextPlacement.titleOptions) { Text($0.label).tag($0) }
                }.disabled(choice == .hidden)
                if choice == .hook {
                    TextField("Opening hook", text: Binding(
                        get: { model.drafts[idea.id]?.hook ?? idea.hook },
                        set: { value in model.updateDraft(idea.id) { $0.hook = value } }
                    ), axis: .vertical)
                    .lineLimit(2...4).textFieldStyle(.roundedBorder)
                }
                Text("The dashed border marks the safe area. Opening text lasts up to 2.5 seconds.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("Done", action: { dismiss() }).keyboardShortcut(.defaultAction)
            }
            .frame(width: 250)
        }
        .padding(22).frame(height: 430)
        .task {
            if let sources {
                image = await LocalMedia.thumbnail(sources, seconds: idea.shots.first?.timeRange?.start)
            }
        }
    }
}
