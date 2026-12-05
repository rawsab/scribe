import SwiftUI
import UniformTypeIdentifiers

struct CustomVocabularyView: View {
    @ObservedObject var store: CustomVocabularyStore
    @State private var input = ""
    @State private var editingTerm: String?
    @State private var errorMessage: String?
    @State private var importMessage: String?
    @State private var showingImporter = false
    @State private var importing = false
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add names, acronyms, and short phrases. Changes apply to your next dictation.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                TextField("Word or phrase", text: $input)
                    .focused($inputFocused)
                    .onSubmit(save)
                Button(editingTerm == nil ? "Add" : "Save", action: save)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if editingTerm != nil {
                    Button("Cancel", action: resetEditor)
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            } else if let importMessage {
                Text(importMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            List(store.vocabulary.terms, id: \.self) { term in
                HStack {
                    Text(term)
                    Spacer()
                    Button {
                        editingTerm = term
                        input = term
                        errorMessage = nil
                        importMessage = nil
                        inputFocused = true
                    } label: {
                        Label("Edit \(term)", systemImage: "pencil")
                            .labelStyle(.iconOnly)
                    }
                    .help("Edit")

                    Button {
                        store.remove(term)
                        if editingTerm == term { resetEditor() }
                        errorMessage = nil
                        importMessage = nil
                    } label: {
                        Label("Remove \(term)", systemImage: "minus.circle")
                            .labelStyle(.iconOnly)
                    }
                    .help("Remove")
                }
                .buttonStyle(.borderless)
            }
            .overlay {
                if store.vocabulary.terms.isEmpty {
                    Text("No custom terms yet")
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("\(store.vocabulary.terms.count) of \(CustomVocabulary.maximumTerms) terms")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(importing ? "Importing…" : "Import Text File…") {
                    showingImporter = true
                }
                .disabled(importing)
                .help("Import one word or phrase per line")
            }
        }
        .padding(18)
        .frame(minWidth: 360, minHeight: 280)
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.plainText], onCompletion: importFile)
    }

    private func save() {
        importMessage = nil
        do {
            try store.save(input, replacing: editingTerm)
            resetEditor()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func importFile(_ selection: Result<URL, Error>) {
        errorMessage = nil
        importMessage = nil
        importing = true
        Task {
            defer { importing = false }
            do {
                let url = try selection.get()
                let lines = try await Task.detached(priority: .userInitiated) {
                    try CustomVocabulary.readTerms(from: url)
                }.value
                let result = store.importTerms(lines)
                let count = result.addedCount
                let summary = count == 1 ? "Imported 1 term." : "Imported \(count) terms."
                if result.skippedDueToLimit {
                    importMessage = summary + " The vocabulary is full."
                } else if count == 0 {
                    importMessage = "The file contained no new terms."
                } else {
                    importMessage = summary
                }
            } catch {
                errorMessage = "Couldn’t read the text file."
            }
        }
    }

    private func resetEditor() {
        input = ""
        editingTerm = nil
        errorMessage = nil
        inputFocused = true
    }
}
