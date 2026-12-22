import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ReelTemplateFitView: View {
    let model: LibrarySearch

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Template Slot Fit").font(.headline)
            if model.isCheckingTemplateFit {
                ProgressView("Checking the selected source…")
            } else if let error = model.templateFitError {
                Text(error).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(model.templateFit) { template in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(template.title).font(.callout.bold())
                                ForEach(template.slots) { slot in
                                    LabeledContent {
                                        if slot.eligible == 0 && slot.pending == 0 {
                                            Text(slot.optional ? "Optional · empty" : "Missing").foregroundStyle(.secondary)
                                        } else {
                                            Text("\(slot.eligible) eligible · \(slot.pending) to review")
                                        }
                                    } label: {
                                        Text("\(slot.role.capitalized) · \(slot.seconds.formatted()) s")
                                    }
                                    .font(.caption)
                                }
                                if template.missing > 0 {
                                    Text("Needs \(template.missing) more distinct sources for required slots")
                                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }.frame(maxHeight: 325)
                if let first = model.templateFit.first {
                    Text("Sampled \(first.sample) locally playable items from \(first.scopeCount) in scope. Visual review checks that the story fits.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(width: 365, alignment: .leading)
    }
}

struct ReelTemplateLibraryView: View {
    let model: LibrarySearch
    @Environment(\.dismiss) private var dismiss
    @State private var selection = "story"
    @State private var name = ""
    @State private var fileError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Reel Template Library").font(.title2.weight(.semibold))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Template", selection: $selection) {
                ForEach(model.reelTemplates.filter { $0.id != "automatic" }) { entry in
                    Text(entry.title).tag(entry.id)
                }
            }
            .onChange(of: selection) { name = entry?.title ?? "" }
            if let entry {
                Text([entry.source ?? "Photo Intelligence", entry.effectiveDate].compactMap { $0 }
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(entry.slots ?? []) { slot in
                    LabeledContent(slot.role.capitalized,
                                   value: "\(slot.seconds.formatted()) s · \(slot.media.joined(separator: ", "))")
                        .font(.callout)
                    Text("Motion \(slot.motion) · Framing \(slot.framing)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            if let row = model.templateMetrics.first(where: { $0.id == selection }) {
                Text("\(row.complete) exports · \(row.diversity.formatted(.number.precision(.fractionLength(1)))) distinct shots on average")
                if row.rated > 0 {
                    Text("\(row.fit.formatted(.number.precision(.fractionLength(1)))) of 5 from \(row.rated) ratings")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            HStack {
                TextField("Template name", text: $name)
                Button("Duplicate") {
                    model.correct(CorrectionCommand(operation: "templateDuplicate", key: selection,
                                                    name: name.isEmpty || name == entry?.title ? nil : name))
                }
                if selection.hasPrefix("local-") {
                    Button("Rename") {
                        model.correct(CorrectionCommand(operation: "templateRename", key: selection, name: name))
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .disabled(model.isSavingCorrection)
            Button("Import Template JSON…", action: importTemplate).disabled(model.isSavingCorrection)
            if let status = fileError ?? model.correctionStatus {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(width: 490)
        .onAppear { name = entry?.title ?? "" }
    }

    private var entry: ReelTemplate? { model.reelTemplates.first { $0.id == selection } }

    private func importTemplate() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 65_536 else { fileError = "Choose a JSON file up to 64 KB."; return }
                let text = try String(contentsOf: url, encoding: .utf8)
                fileError = nil
                model.correct(CorrectionCommand(operation: "templateImport", value: text))
            } catch {
                fileError = "Could not read the chosen JSON file."
            }
        }
    }
}
