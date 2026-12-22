import SwiftUI

extension LibrarySearch {
    func personOption(_ person: LocalPerson) -> String {
        peopleDetails.filter { $0.name == person.name }.count > 1
            ? "\(person.menuTitle) · \(person.id.suffix(8))" : person.menuTitle
    }

    func categoryOption(_ category: LocalCategory) -> String {
        guard let parent = categoryDetails.first(where: { $0.id == category.parent }) else { return category.name }
        return "\(parent.name) / \(category.name)"
    }

    func categoryName(_ id: String) -> String {
        categoryDetails.first { $0.id == id }?.name ?? id
    }
}

struct LocalCorrectionsView: View {
    let model: LibrarySearch
    let scope: FootageScope
    let query: String
    let onlyAsset: PhotoAsset.ID?
    @Environment(\.dismiss) private var dismiss
    @State private var section = "People"
    @State private var key = ""
    @State private var name = ""
    @State private var aliases = ""
    @State private var parent = ""
    @State private var destination = ""
    @State private var field = "people"
    @State private var mode = "add"
    @State private var value = ""
    @State private var showPreview = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Local Corrections").font(.title2.weight(.semibold))
                Spacer()
                Button("Undo Last Edit", systemImage: "arrow.uturn.backward") {
                    model.correct(CorrectionCommand(operation: "undo"))
                    showPreview = false
                }
                .disabled(model.isSavingCorrection)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Editor", selection: $section) {
                ForEach(["People", "Categories", "Collections", "Bulk Edit"], id: \.self) { Text($0) }
            }
            .pickerStyle(.segmented)
            .onChange(of: section) { key = ""; load(); showPreview = false }
            Form {
                if section == "People" { peopleForm }
                if section == "Categories" { categoryForm }
                if section == "Collections" {
                    Section("Shot Collections") {
                        TextField("Collection name", text: $name)
                        Button("Create Collection") {
                            model.correct(CorrectionCommand(operation: "collection", name: name))
                            name = ""
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSavingCorrection)
                        ForEach(model.collections) { LabeledContent($0.name, value: "\($0.count) shots") }
                    }
                }
                if section == "Bulk Edit" { bulkForm }
                if let status = model.correctionStatus { Text(status).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .frame(width: 550, height: 480)
    }

    private var peopleForm: some View {
        Section {
            Picker("Person", selection: $key) {
                Text("New local person").tag("")
                ForEach(model.peopleDetails) { Text(model.personOption($0)).tag($0.id) }
            }
            .onChange(of: key) { load() }
            if let original = model.peopleDetails.first(where: { $0.id == key })?.original {
                LabeledContent("Name in Photos", value: original)
            }
            TextField("Display name", text: $name)
            TextField("Nicknames and aliases", text: $aliases, prompt: Text("Comma-separated"))
            Button("Save Person") {
                model.correct(CorrectionCommand(operation: "person", key: key.isEmpty ? nil : key, name: name,
                                                aliases: aliases.split(separator: ",").map(String.init)))
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSavingCorrection)
        }
    }

    private var categoryForm: some View {
        Section {
            Picker("Category", selection: $key) {
                Text("New category").tag("")
                ForEach(model.categoryDetails) { Text(model.categoryOption($0)).tag($0.id) }
            }
            .onChange(of: key) { load() }
            TextField("Category name", text: $name)
            Picker("Parent category", selection: $parent) {
                Text("None").tag("")
                ForEach(model.categoryDetails.filter { $0.id != key }) { Text(model.categoryOption($0)).tag($0.id) }
            }
            Button("Save Category") {
                model.correct(CorrectionCommand(operation: "category", key: key.isEmpty ? nil : key,
                                                name: name, parent: parent))
            }
            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSavingCorrection)
            if !key.isEmpty {
                Picker("Merge into", selection: $destination) {
                    Text("Choose category").tag("")
                    ForEach(model.categoryDetails.filter { $0.id != key }) { Text(model.categoryOption($0)).tag($0.id) }
                }
                Button("Merge Categories") {
                    model.correct(CorrectionCommand(operation: "merge", key: key, value: destination))
                    key = ""
                }
                .disabled(destination.isEmpty || model.isSavingCorrection)
            }
        }
    }

    private var bulkForm: some View {
        Section {
            Picker("Field", selection: $field) {
                Text("Person").tag("people")
                Text("Category").tag("category")
                Text("Tag").tag("tag")
            }
            .onChange(of: field) { value = ""; showPreview = false }
            Picker("Action", selection: $mode) {
                Text("Add").tag("add")
                Text("Remove").tag("remove")
            }
            .onChange(of: mode) { showPreview = false }
            if field == "people" {
                Picker("Person", selection: $value) {
                    Text("Choose person").tag("")
                    ForEach(model.peopleDetails) { Text(model.personOption($0)).tag($0.id) }
                }
            } else if field == "category" {
                Picker("Category", selection: $value) {
                    Text("Choose category").tag("")
                    ForEach(model.categoryDetails) { Text(model.categoryOption($0)).tag($0.id) }
                }
            } else {
                TextField("Tag", text: $value)
            }
            Button("Preview Matching Shots") {
                model.correct(CorrectionCommand(operation: "previewBulk", field: field, value: value, mode: mode),
                              scope: scope, query: query, onlyAsset: onlyAsset)
                showPreview = true
            }
            .onChange(of: value) { showPreview = false }
            .disabled(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSavingCorrection)
            if showPreview, let preview = model.correctionPreview {
                Text("\(preview.count.formatted()) matched photos and indexed shots")
                ForEach(preview.examples, id: \.self) { Text($0).foregroundStyle(.secondary) }
                Button("Apply to \(preview.count.formatted()) Matches") {
                    model.correct(CorrectionCommand(operation: "applyBulk", key: preview.token))
                    showPreview = false
                }
                .disabled(preview.count == 0 || model.isSavingCorrection)
            }
        }
    }

    private func load() {
        let person = model.peopleDetails.first { $0.id == key }
        let category = model.categoryDetails.first { $0.id == key }
        name = section == "People" ? person?.name ?? "" : category?.name ?? ""
        aliases = person?.aliases.joined(separator: ", ") ?? ""
        parent = category?.parent ?? ""
        destination = ""
    }
}

struct MomentCorrectionsView: View {
    let model: LibrarySearch
    let moment: FootageMoment
    @State private var editing = false
    @State private var facet = "subject"
    @State private var detail = ""

    private let facets = [("subject", "Subject"), ("action", "Action"), ("setting", "Setting"),
                          ("framing", "Framing"), ("visibleText", "Visible text")]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("People").font(.callout.bold())
            if let people = moment.peopleDetails, !people.isEmpty {
                ForEach(people) { Text("\($0.name) · \($0.origin)").font(.callout).foregroundStyle(.secondary) }
            } else {
                Text("No named people for this result.").font(.callout).foregroundStyle(.secondary)
            }
            if let categories = moment.effectiveCategories, !categories.isEmpty {
                Text(categories.map(model.categoryName).joined(separator: " · "))
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(facets, id: \.0) { field in
                if let value = moment.facets?[field.0] { LabeledContent(field.1, value: value).font(.caption) }
            }
            if moment.indexed || moment.asset.kind == .photo {
                Button("Edit People, Categories & Details", systemImage: "tag") { editing.toggle() }
                    .popover(isPresented: $editing) { editor }
            }
            if let date = moment.correctionDate {
                Text("Local correction · \(localDate(date))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Menu("Add Person") {
                    ForEach(model.peopleDetails) { person in
                        Button(model.personOption(person)) { change("people", person.id, "add") }
                    }
                }.disabled(model.peopleDetails.isEmpty)
                Menu("Remove Person") {
                    ForEach(moment.peopleDetails ?? []) { person in
                        Button(model.personOption(person)) { change("people", person.id, "remove") }
                    }
                }.disabled(moment.peopleDetails?.isEmpty != false)
            }
            HStack {
                Menu("Add Category") {
                    ForEach(model.categoryDetails) { category in
                        Button(model.categoryOption(category)) { change("category", category.id, "add") }
                    }
                }
                Menu("Remove Category") {
                    ForEach(moment.effectiveCategories ?? [], id: \.self) { id in
                        Button(model.categoryName(id)) { change("category", id, "remove") }
                    }
                }.disabled(moment.effectiveCategories?.isEmpty != false)
            }
            Divider()
            Picker("Detail", selection: $facet) {
                ForEach(facets, id: \.0) { field in Text(field.1).tag(field.0) }
            }
            .onChange(of: facet) { detail = moment.facets?[facet] ?? "" }
            HStack {
                TextField("Value", text: $detail)
                Button("Save Detail") { change(facet, detail, "add") }
            }
            if let status = model.correctionStatus { Text(status).font(.caption) }
        }
        .padding(18)
        .frame(width: 342)
        .disabled(model.isSavingCorrection)
        .onAppear { detail = moment.facets?[facet] ?? "" }
    }

    private func change(_ field: String, _ value: String, _ mode: String) {
        model.correct(CorrectionCommand(operation: "target", field: field, value: value, mode: mode), moment: moment)
    }
}

func localDate(_ value: String) -> String {
    ISO8601DateFormatter().date(from: value)?.formatted(date: .abbreviated, time: .shortened) ?? value
}
