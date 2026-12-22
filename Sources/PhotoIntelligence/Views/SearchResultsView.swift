import SwiftUI

struct SearchResultsView: View {
    let results: [PhotoAsset]
    let total: Int
    @Binding var selection: PhotoAsset.ID?
    let selected: PhotoAsset?
    let preview: PreviewSources?
    let previewError: String?
    let browseShots: (PhotoAsset) -> Void

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Text(resultCount)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 11)
                Divider()
                List(selection: $selection) {
                    ForEach(results) { asset in
                        HStack(spacing: 11) {
                            Image(systemName: asset.kind.icon)
                                .foregroundStyle(.secondary)
                                .frame(width: 21)
                                .accessibilityLabel(asset.kind.name)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(asset.displayTitle)
                                    .lineLimit(1)
                                Text(asset.displayDate ?? asset.kind.name)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 4)
                        .tag(asset.id)
                    }
                }
                .listStyle(.inset)
            }
            .frame(minWidth: 310, idealWidth: 410)
            Group {
                if let selected {
                    AssetDetailsView(asset: selected, preview: preview, previewError: previewError,
                                     browseShots: { browseShots(selected) })
                } else {
                    ContentUnavailableView("Select a result", systemImage: "list.bullet.rectangle")
                }
            }
            .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var resultCount: String {
        if total > results.count {
            return "\(results.count.formatted()) of \(total.formatted()) matches"
        }
        return total == 1 ? "1 match" : "\(total.formatted()) matches"
    }
}

private struct AssetDetailsView: View {
    let asset: PhotoAsset
    let preview: PreviewSources?
    let previewError: String?
    let browseShots: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 19) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: asset.kind.icon)
                        .font(.system(size: 24))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 53, height: 53)
                        .background(Color.accentColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(asset.displayTitle)
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        Text([asset.kind.name, asset.displayDate].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                }
                AssetPreviewView(sources: preview, error: previewError, asset: asset)
                if let availability = preview?.availability {
                    Label(availability.title, systemImage: availability.usable ? "internaldrive" : "icloud")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button("Find Shots in This Item", systemImage: "viewfinder", action: browseShots)
                if let summary = asset.photoSummary { PhotoSummaryView(summary: summary) }
                Divider()
                if let name = asset.filename, name != asset.displayTitle {
                    metadata("Filename", icon: "doc", values: [name])
                }
                metadata("Apple classifications", icon: "sparkle.magnifyingglass", values: asset.labels)
                metadata("People", icon: "person.2",
                         values: asset.peopleDetails?.map { "\($0.name) · \($0.origin)" } ?? asset.people)
                metadata("Places", icon: "mappin", values: asset.places)
                metadata("Photos keywords", icon: "tag", values: asset.keywords)
                metadata("Apple search terms", icon: "text.magnifyingglass", values: asset.context)
                if let description = asset.description, !description.isEmpty {
                    metadata("Description", icon: "text.alignleft", values: [description])
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(25)
        }
        .id(asset.id)
    }

    @ViewBuilder
    private func metadata(_ name: String, icon: String, values: [String]) -> some View {
        if !values.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Label(name, systemImage: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(values.joined(separator: ", "))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct PhotoSummaryView: View {
    let summary: PhotoSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Photo Summary").font(.callout.bold())
            Text(summary.text)
            Text([summary.provider, summary.generatedAt.map(localDate)].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
