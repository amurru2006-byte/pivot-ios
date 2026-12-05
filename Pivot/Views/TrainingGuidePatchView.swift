import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct TrainingGuidePatchView: View {
    @EnvironmentObject private var store: PivotStore
    @State private var importing = false
    @State private var busy = false
    @State private var message: String?
    @State private var pending: TrainingGuideChanges?
    @State private var expected: TrainingGuideLibrary?

    var body: some View {
        Form {
            Section("Solo guide e dimostrazioni") {
                Text("Importa un file TXT o PDF con il blocco PIVOT-GUIDES-PATCH-V1. Schede, carichi, risultati e promemoria non vengono modificati. Una guida con lo stesso ID e la stessa variante viene sostituita per intero.")
                Button("Apri patch guide") { importing = true }.disabled(busy || store.locked || store.isRestoring)
            }
            if let pending {
                Section("Controlla prima di applicare") {
                    ForEach(pending.guides) { guide in Text("Aggiungi o sostituisci: " + Self.label(guide.key)) }
                    ForEach(pending.remove ?? [], id: \.self) { key in Text("Rimuovi: " + Self.label(key)) }
                    Text("\(pending.assets?.count ?? 0) file incorporati").font(.caption)
                    Button("Conferma modifica delle guide") { apply(pending) }.disabled(busy || store.locked || store.isRestoring)
                    Button("Annulla", role: .cancel) { self.pending = nil; expected = nil }
                }
            }
            if let message { Text(message).foregroundStyle(PivotTheme.amber) }
        }.navigationTitle("Patch guide tecniche")
            .fileImporter(isPresented: $importing, allowedContentTypes: [.plainText, .pdf]) { result in
                switch result {
                case .success(let url): read(url)
                case .failure(let error): message = error.localizedDescription
                }
            }
    }

    private static func label(_ key: TrainingGuideKey) -> String {
        guard let v = key.variant else { return key.exerciseID + " · generale" }
        let properties = [v.pausePosition, v.barPosition, v.laterality, v.grip, v.stance].compactMap { $0 }
        return ([key.exerciseID, v.paused == true ? "con pausa" : v.paused == false ? "senza pausa" : "variante"] + properties).joined(separator: " · ")
    }

    private func read(_ url: URL) {
        busy = true; pending = nil; message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let updates = try await Task.detached(priority: .utility) { try Self.readFile(url) }.value
                let library = store.data.training ?? .init()
                _ = try updates.validate(known: TrainingIdentity.allExercises(library), existing: library.technicalGuides, fullDecode: false)
                expected = library.technicalGuides; pending = updates
            } catch { message = error.localizedDescription }
        }
    }

    private func apply(_ changes: TrainingGuideChanges) {
        busy = true
        Task { @MainActor in
            defer { busy = false; pending = nil; expected = nil }
            do {
                let saved = try await store.applyTrainingGuidePatch(changes, expected: expected)
                message = saved ? "Guide salvate. Schede, risultati e promemoria sono intatti." :
                    "Guide in memoria; salvataggio su disco non confermato. Tieni Pivot aperto."
            } catch { message = error.localizedDescription }
        }
    }

    nonisolated static func readFile(_ url: URL) throws -> TrainingGuideChanges {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let pdf = url.pathExtension.lowercased() == "pdf"
        let limit = pdf ? StudyFiles.maximumBytes : TrainingGuideImport.maximumTextBytes
        guard let stream = InputStream(url: url) else { throw TrainingGuideError.invalid }
        stream.open(); defer { stream.close() }
        var bytes = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = stream.read(&buffer, maxLength: min(buffer.count, limit - bytes.count + 1))
            guard count >= 0 else { throw TrainingGuideError.invalid }
            if count == 0 { break }
            guard bytes.count + count <= limit else { throw TrainingGuideError.invalid }
            bytes.append(contentsOf: buffer.prefix(count))
        }
        let text: String
        if pdf {
            try StudyFiles.validate(bytes)
            guard let document = PDFDocument(data: bytes), !document.isLocked, (1...500).contains(document.pageCount),
                  let extracted = document.string else { throw TrainingGuideError.invalid }
            text = extracted
        } else {
            guard let decoded = String(data: bytes, encoding: .utf8) else { throw TrainingGuideError.invalid }
            text = decoded
        }
        return try TrainingGuideImport.parsePatch(text)
    }
}
