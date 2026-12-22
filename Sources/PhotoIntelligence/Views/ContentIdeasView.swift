import AppKit
import SwiftUI

struct ContentIdeasView: View {
    @Bindable var model: LibrarySearch
    let chooseLibrary: () -> Void
    @State private var topic = ""
    @State private var format = PostFormat.automatic
    @State private var template = ReelTemplate.automatic.id
    @State private var showingFootageScope = false
    @State private var showingTemplateFit = false
    @State private var showingTemplateLibrary = false

    var body: some View {
        VStack(spacing: 0) {
            controls
            Divider()
            content
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Create Posts")
                .font(.system(size: 30, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Build a post or reel from your library with a shot list, hook, and caption.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                TextField("Topic or Photos search", text: $topic,
                          prompt: Text("Try “dogs from 2024”"))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.large)
                    .onSubmit(generate)

                Picker("Post format", selection: $format) {
                    ForEach(PostFormat.choices) { option in
                        Text(option.title).tag(option)
                    }
                }
                .labelsHidden()
                .fixedSize()
                .controlSize(.large)

                Button("Generate Ideas", action: generate)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canGenerate)
            }

            HStack {
                if !model.pickedShots.isEmpty {
                    Button("Make Reel from \(model.pickedShots.count) Picks", systemImage: "film") {
                        model.createFromPicks()
                    }
                }
                if format != .carousel {
                    Picker("Reel template", selection: $template) {
                        ForEach(model.reelTemplates) { option in
                            Text(option.title).tag(option.id)
                        }
                    }
                    .fixedSize()
                    if let detail = model.reelTemplates.first(where: { $0.id == template }),
                       !detail.summary.isEmpty {
                        Text(detail.summary)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .help(detail.summary)
                    }
                    Menu("Templates") {
                        Button("Check Slot Fit") {
                            model.checkTemplateFit(topic, template: template)
                            showingTemplateFit = true
                        }
                        Button("Open Template Library") { showingTemplateLibrary = true }
                    }
                    .fixedSize()
                    .popover(isPresented: $showingTemplateFit) { ReelTemplateFitView(model: model) }
                }
                Spacer()
                Button(model.footageScope.isDefault ? "Shot Filters" : "Shot Filters Applied",
                       systemImage: "slider.horizontal.3") {
                    showingFootageScope.toggle()
                }
                .popover(isPresented: $showingFootageScope) {
                    FootageScopeView(scope: $model.footageScope, model: model)
                }
                if let query = model.submittedQuery, query != topic {
                    Button("Use Last Search") { topic = query }
                        .buttonStyle(.link)
                }
            }
            .font(.callout)
            Text("Leave the topic empty to review recent photos and videos.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
        }
        .padding(.horizontal, 26)
        .padding(.top, 17)
        .padding(.bottom, 18)
        .sheet(isPresented: $showingTemplateLibrary) { ReelTemplateLibraryView(model: model) }
        .onChange(of: model.reelTemplates.map(\.id)) {
            if !model.reelTemplates.contains(where: { $0.id == template }) { template = ReelTemplate.automatic.id }
        }
    }

    private var canGenerate: Bool {
        if case .failed = model.phase { return false }
        return !model.isGeneratingIdeas && !model.isIndexingFootage && !model.isAnalyzingShots
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .reading, .indexing:
            ProgressView(model.isGeneratingIdeas
                         ? "Ideas will generate when the library is ready."
                         : "Preparing the Photos library")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            ContentUnavailableView {
                Label("Library unavailable", systemImage: "exclamationmark.triangle")
            } description: {
                Text(reason)
            } actions: {
                Button("Retry") { model.open(model.library) }
                Button("Choose Library", action: chooseLibrary)
            }
        case .ready:
            if model.isGeneratingIdeas {
                ProgressView(model.ideaProgress ?? "Preparing local visual analysis…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.ideas.isEmpty {
                if let reason = model.ideaError {
                    Label(reason, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                    Divider()
                }
                ideaResults
            } else if let reason = model.ideaError {
                ContentUnavailableView("Check your topic", systemImage: "magnifyingglass",
                                       description: Text(reason))
            } else if let count = model.ideaMatchCount {
                ContentUnavailableView(
                    count == 0 ? "No matching media" : "No strong visual match",
                    systemImage: "photo.on.rectangle",
                    description: Text(count == 0
                        ? "Try a broader subject or date."
                        : "Try a more specific subject, a different date, or Any format to find stronger shots.")
                )
            } else {
                ContentUnavailableView(
                    "Plan a post from your library",
                    systemImage: "text.and.media",
                    description: Text("The app reviews photos and frames from local videos, then builds a shot list and writes from what’s visible.")
                )
            }
        }
    }

    private var ideaResults: some View {
        HSplitView {
            List(selection: $model.ideaSelection) {
                ForEach(model.ideas) { idea in
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: idea.format.icon)
                            .foregroundStyle(.secondary)
                            .frame(width: 18)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(idea.title).fontWeight(.medium)
                            Text(idea.format.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if model.savedProjects.contains(where: { $0.id == idea.id }) {
                                Label("Saved project", systemImage: "folder")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(.vertical, 5)
                    .tag(idea.id)
                }
            }
            .listStyle(.inset)
            .frame(minWidth: 195, idealWidth: 235)

            if let idea = model.selectedIdea {
                ContentIdeaDetail(idea: idea, model: model)
                    .id(idea.id)
                    .frame(minWidth: 435, maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView("Select an idea", systemImage: "list.bullet.rectangle")
                    .frame(minWidth: 435, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func generate() {
        guard canGenerate else { return }
        let activeTemplate = format == .carousel ? ReelTemplate.automatic.id : template
        let activeFormat = activeTemplate == ReelTemplate.automatic.id ? format : .shortVideo
        model.generateIdeas(topic, format: activeFormat, template: activeTemplate)
    }
}

private struct ContentIdeaDetail: View {
    let idea: ContentIdea
    @Bindable var model: LibrarySearch
    @State private var assembling = false
    @State private var editingTimeline = false
    @State private var replacing: ShotReplacement?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(idea.title)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text("\(idea.reelTemplate ?? idea.format.title) · \(idea.shots.count) \(idea.shots.count == 1 ? "pick" : "picks")")
                            .foregroundStyle(.secondary)
                        if let context = idea.storyContext, !context.isEmpty {
                            Text(context.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button("Edit Timeline", systemImage: "timeline.selection") { editingTimeline = true }
                    Button("Assemble Reel", systemImage: "film") { assembling = true }
                        .buttonStyle(.borderedProminent)
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        draftColumn.frame(minWidth: 245, maxWidth: .infinity)
                        shotColumn.frame(minWidth: 290, maxWidth: .infinity)
                    }
                    .frame(minWidth: 555)
                    VStack(alignment: .leading, spacing: 22) {
                        draftColumn
                        shotColumn
                    }
                }
            }
            .padding(24)
        }
        .sheet(isPresented: $assembling) {
            ReelView(idea: idea, library: model, draft: model.drafts[idea.id])
        }
        .sheet(isPresented: $editingTimeline) {
            ReelTimelineView(model: model, projectID: idea.id)
        }
        .sheet(item: $replacing) { replacement in
            ShotPickerSheet(model: model, replacement: replacement)
        }
    }

    private var draftColumn: some View {
        VStack(alignment: .leading, spacing: 15) {
            if idea.templateID != nil {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Story beats").font(.headline)
                    TextField("Setup", text: beatBinding("setup"), prompt: Text("What should the opening establish?"))
                    TextField("Action", text: beatBinding("action"), prompt: Text("What action should follow?"))
                    TextField("Payoff", text: beatBinding("payoff"), prompt: Text("What visible result should end it?"))
                    Button("Refresh Unlocked Shots", systemImage: "arrow.clockwise") { model.refreshStory(idea) }
                        .disabled(model.isGeneratingIdeas || model.isIndexingFootage || model.isAnalyzingShots)
                    Menu("Rate Template Fit") {
                        ForEach(1...5, id: \.self) { score in
                            Button("\(score) of 5") { model.recordTemplateFit(idea, rating: score) }
                        }
                    }
                    .disabled(model.isSavingCorrection)
                    if let status = model.correctionStatus, status.hasPrefix("Template feedback") {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .textFieldStyle(.roundedBorder)
            }
            if model.changedShotLists.contains(idea.id) {
                Label("Shot list changed. Review the hook and caption.", systemImage: "text.badge.checkmark")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            DraftEditor(title: "Hook", text: draftBinding(\.hook, original: idea.hook), height: 62)
            if idea.templateID != nil { copyPin("Pin hook during refresh", field: \.pinHook) }
            DraftEditor(title: "Caption", text: draftBinding(\.caption, original: idea.caption), height: 120)
            if idea.templateID != nil { copyPin("Pin caption during refresh", field: \.pinCaption) }
            if let warnings = idea.warnings, !warnings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Review the evidence").font(.headline)
                    ForEach(warnings, id: \.self) {
                        Label($0, systemImage: "exclamationmark.circle")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("How to put it together")
                    .font(.headline)
                Text(idea.direction)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var shotColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shot list")
                .font(.headline)
            if let shot = idea.shots.first(where: { $0.id == model.shotSelection }) {
                AssetPreviewView(
                    sources: model.previewAssetID == shot.asset.id ? model.preview : nil,
                    error: model.previewAssetID == shot.asset.id ? model.previewError : nil,
                    asset: shot.asset,
                    timeRange: shot.timeRange
                )
                .id(shot.id)
            }
            ForEach(idea.shots) { shot in
                HStack(alignment: .center, spacing: 6) {
                    Button {
                        model.shotSelection = shot.id
                    } label: {
                        shotRow(shot)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(model.shotSelection == shot.id ? [.isSelected] : [])

                    let locked = model.isLocked(ideaID: idea.id, shotID: shot.id)
                    Button(locked ? "Unlock shot" : "Lock shot", systemImage: locked ? "lock.fill" : "lock.open") {
                        model.toggleShotLock(ideaID: idea.id, shotID: shot.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help(locked ? "Unlock this shot" : "Keep this shot in the reel")

                    Button("Replace shot", systemImage: "arrow.left.arrow.right") {
                        replacing = ShotReplacement(ideaID: idea.id, shotID: shot.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Browse the moment index for a replacement")
                    .disabled(locked)
                }
            }
        }
    }

    private func shotRow(_ shot: ContentIdea.Shot) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: shot.asset.kind.icon)
                .foregroundStyle(.secondary)
                .frame(width: 19)
                .accessibilityLabel(shot.asset.kind.name)
            VStack(alignment: .leading, spacing: 3) {
                Text(shot.role).font(.callout.weight(.semibold))
                Text(shot.asset.displayTitle).lineLimit(1)
                Text(shot.reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let timeRange = shot.timeRange {
                    Text(timeRange.label)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if shot.availability != .localFile {
                    Text(shot.availability.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if model.shotSelection == shot.id {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(
            model.shotSelection == shot.id ? Color.accentColor.opacity(0.12) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .contentShape(Rectangle())
    }

    private func draftBinding(_ field: WritableKeyPath<DraftCopy, String>, original: String) -> Binding<String> {
        Binding(
            get: { model.drafts[idea.id]?[keyPath: field] ?? original },
            set: { value in model.updateDraft(idea.id) { $0[keyPath: field] = value } }
        )
    }

    private func beatBinding(_ beat: String) -> Binding<String> {
        Binding(get: { model.drafts[idea.id]?.beats[beat] ?? "" },
                set: { value in model.updateDraft(idea.id) { $0.beats[beat] = String(value.prefix(220)) } })
    }

    private func copyPin(_ title: String, field: WritableKeyPath<DraftCopy, Bool?>) -> some View {
        Toggle(title, isOn: Binding(get: { model.drafts[idea.id]?[keyPath: field] == true },
                                    set: { value in model.updateDraft(idea.id) { $0[keyPath: field] = value } }))
            .font(.caption)
    }
}

private struct DraftEditor: View {
    let title: String
    @Binding var text: String
    let height: CGFloat
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button(copied ? "Copied" : "Copy") {
                    let clipboard = NSPasteboard.general
                    clipboard.clearContents()
                    copied = clipboard.setString(text, forType: .string)
                }
                .accessibilityLabel(copied ? "\(title) copied" : "Copy \(title.lowercased())")
                .controlSize(.small)
                .disabled(text.isEmpty)
            }
            TextEditor(text: $text)
                .font(.body)
                .accessibilityLabel("Edit \(title.lowercased())")
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(height: height)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                .onChange(of: text) { copied = false }
        }
    }
}
