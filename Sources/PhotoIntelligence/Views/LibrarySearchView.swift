import AppKit
import SwiftUI

struct LibrarySearchView: View {
    @State private var model = LibrarySearch()
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if model.tab != .footage && (model.isIndexingFootage || model.isAnalyzingShots) {
                FootageJobStatus(model: model)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                Divider()
            }
            switch model.tab {
            case .search:
                header
                Divider()
                content
            case .footage:
                FootageBrowser(model: model, scope: $model.footageScope)
            case .ideas:
                ContentIdeasView(model: model, chooseLibrary: chooseLibrary)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Workspace", selection: $model.tab) {
                    ForEach(WorkspaceTab.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)
            }
            ToolbarItemGroup {
                Button("Choose Library", systemImage: "folder", action: chooseLibrary)
                    .help("Choose a Photos library")
                    .disabled(model.isIndexingFootage || model.isAnalyzingShots)
                Button("Reload Library", systemImage: "arrow.clockwise") {
                    model.open(model.library)
                }
                .help("Reload metadata from the current library")
                .disabled(model.isIndexingFootage || model.isAnalyzingShots)
            }
        }
        .task {
            query = model.submittedQuery ?? ""
            model.open(model.library)
        }
        .task(id: activeAssetID) { model.requestPreview(for: activeAssetID) }
        .onDisappear { model.stop() }
        .defaultFocus($searchFocused, true)
    }

    private var activeAssetID: PhotoAsset.ID? {
        switch model.tab {
        case .search: model.selection
        case .footage: model.selectedMoment?.asset.id
        case .ideas: model.selectedIdeaShot?.asset.id
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("Search your library")
                    .font(.system(size: 30, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Label(libraryStatus, systemImage: "internaldrive")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(model.library.path)
            }

            Text("Find whole photos and videos by people, places, dates, and other Photos metadata.")
                .font(.callout)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    TextField("Search photos and videos", text: $query,
                              prompt: Text("Try “photos of dogs from 2024”"))
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit(submit)
                    if !query.isEmpty {
                        Button("Clear search field", systemImage: "xmark.circle.fill") {
                            query = ""
                            model.submit("")
                            searchFocused = true
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(searchFocused ? Color.accentColor : .secondary.opacity(0.2))
                }

                Button("Search", action: submit)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 17)
        .padding(.bottom, 19)
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .reading, .indexing:
            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text(model.phase == .reading ? "Reading the Photos library" : "Preparing search")
                    .font(.headline)
                Text(model.submittedQuery == nil
                     ? "The first load can take a minute."
                     : "Your search will start when the library is ready.")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let reason):
            ContentUnavailableView {
                Label("Library unavailable", systemImage: "exclamationmark.triangle")
            } description: {
                Text(reason)
                Text("Check that the selected library is available and that macOS allows this app to read it.")
            } actions: {
                Button("Retry") { model.open(model.library) }
                Button("Choose Library", action: chooseLibrary)
            }
        case .ready:
            if let reason = model.searchError {
                ContentUnavailableView("Check your search", systemImage: "magnifyingglass", description: Text(reason))
            } else if model.isSearching {
                ProgressView("Searching the library")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.results.isEmpty {
                SearchResultsView(results: model.results, total: model.total,
                                  selection: $model.selection, selected: model.selectedAsset,
                                  preview: model.previewAssetID == model.selection ? model.preview : nil,
                                  previewError: model.previewAssetID == model.selection ? model.previewError : nil,
                                  browseShots: model.openInShotBrowser)
            } else if let submitted = model.submittedQuery {
                ContentUnavailableView.search(text: submitted)
            } else {
                searchExamples
            }
        }
    }

    private var searchExamples: some View {
        ContentUnavailableView {
            Label("Find a photo or video", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Search by subject, person, place, date, or Photos keyword.")
        } actions: {
            HStack(spacing: 8) {
                ForEach(["Photos of dogs from 2024", "Videos from last month", "Photos at the beach"], id: \.self) { example in
                    Button(example) {
                        query = example
                        submit()
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var libraryStatus: String {
        if case .ready(let count) = model.phase {
            return "\(count.formatted()) items"
        }
        return model.library.deletingPathExtension().lastPathComponent
    }

    private func submit() {
        model.submit(query)
    }

    private func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Photos Library"
        panel.prompt = "Open Library"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowedContentTypes = [.init(filenameExtension: "photoslibrary") ?? .package]
        panel.directoryURL = model.library.deletingLastPathComponent()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            model.open(url)
            query = model.submittedQuery ?? ""
        }
    }
}
