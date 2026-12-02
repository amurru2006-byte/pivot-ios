import SwiftUI
import UniformTypeIdentifiers
import PDFKit
import UIKit

struct TrainingProgramPatchView: View {
    @EnvironmentObject private var store: PivotStore
    let planID: UUID
    @State private var text = ""
    @State private var importing = false
    @State private var busy = false
    @State private var message: String?
    @State private var patch: TrainingProgramPatch?
    @State private var preview: TrainingProgramPatch.Preview?
    private var library: TrainingLibrary { store.data.training ?? .init() }
    var body: some View {
        Form {
            Section("Aggiornamento delle sole prescrizioni future") {
                Text("Una patch non reinstalla la scheda e non cambia risultati, promemoria personali o sedute già iniziate. Controlla ogni modifica prima di confermare.")
                if let program = library.plans.first(where: { $0.id == planID })?.program {
                    Text(program.name).font(.headline)
                    Text("programID: " + program.id.uuidString).textSelection(.enabled).font(.caption)
                    if let version = try? TrainingProgramPatch.version(of: program) {
                        Text("baseProgramVersion: " + version).textSelection(.enabled).font(.caption)
                    }
                }
                Text("Formato PIVOT-WORKOUT-PATCH-V1: JSON o blocco Base64 in TXT/PDF. dayID obbligatorio; setID per warm-up, drop e tentativi. Senza setID si aggiornano soltanto working/back-off del movimento indicato. Per una variante ripetuta specifica occurrenceID.").font(.caption)
                Text("Un campo null rimuove quella proprietà opzionale. Per passare da percentuale a kg, rimuovi esplicitamente targetPercentOfTrainingMax; RIR e RPE sono alternativi.").font(.caption)
            }
            Section("Patch da controllare") {
                TrainingPatchTextEditor(text: $text, editable: !busy).frame(minHeight: 180).accessibilityIdentifier("program-patch-text")
                    .disabled(busy).onChange(of: text) { _, _ in patch = nil; preview = nil }
                Button("Leggi JSON, TXT o PDF") { importing = true }.disabled(busy || store.locked)
                Button("Mostra modifiche previste") { review() }.disabled(busy || store.locked || text.isEmpty)
                    .accessibilityIdentifier("program-patch-preview")
            }
            if let preview {
                Section("Modifiche previste · \(preview.lines.count) serie") {
                    ForEach(Array(preview.lines.enumerated()), id: \.offset) { line in Text(line.element).font(.subheadline) }
                    Button("Conferma e applica queste modifiche") { apply() }
                        .disabled(busy || store.locked || store.isRestoring)
                        .accessibilityIdentifier("program-patch-apply")
                }
            }
            if let message { Text(message).foregroundStyle(PivotTheme.amber).accessibilityIdentifier("program-patch-status") }
        }.navigationTitle("Patch del programma")

            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .pdf]) { result in
                switch result {
                case .success(let url):
                    busy = true
                    Task { @MainActor in
                        defer { busy = false }
                        do {
                            let incoming = try await Task.detached(priority: .utility) { try Self.read(url) }.value
                            guard !store.locked, !store.isRestoring else { throw TrainingError.invalidPlan }
                            text = incoming; patch = nil; preview = nil; message = "File letto. Mostra le modifiche prima di applicare."
                        } catch { message = "File non letto: usa una patch valida entro i limiti indicati. Nessun programma modificato." }
                    }
                case .failure: message = "Importazione annullata o file non accessibile. Nessuna modifica."
                }
            }
    }
    private func review() {
        do {
            let parsed = try TrainingProgramPatch.parse(text)
            let shown = try parsed.preview(planID: planID, library: library)
            patch = parsed; preview = shown; message = nil
        } catch { patch = nil; preview = nil; message = "Patch non applicabile: controlla versione, identità, campi e giornate già iniziate. Nessuna modifica eseguita." }
    }
    private func apply() {
        guard let patch, let preview, !busy, !store.locked, !store.isRestoring else { return }
        do {
            var current = library
            try patch.apply(planID: planID, expected: preview, confirmed: true, library: &current)
            guard store.change({ $0.training = current }) else { throw TrainingError.invalidPlan }
            self.patch = nil; self.preview = nil; busy = true
            Task { @MainActor in
                let saved = await store.flushWorkoutChanges(); busy = false
                message = saved ? "Patch salvata. Sessioni precedenti e promemoria personali conservati." : "Modifiche in memoria; salvataggio su disco non confermato. Tieni Pivot aperto e riprova il salvataggio."
            }
        } catch { self.patch = nil; self.preview = nil; message = "Il programma o le sessioni sono cambiati. Riapri l’anteprima; nessuna modifica applicata." }
    }
    nonisolated static func read(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let stream = InputStream(url: url) else { throw TrainingError.invalidPlan }
        let pdf = url.pathExtension.lowercased() == "pdf"
        let limit = pdf ? 4 * 1024 * 1024 : TrainingProgramPatch.maximumBytes
        stream.open(); defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = stream.read(&buffer, maxLength: min(buffer.count, limit - data.count + 1))
            guard count >= 0 else { throw TrainingError.invalidPlan }
            if count == 0 { break }
            guard data.count + count <= limit else { throw TrainingError.invalidPlan }
            data.append(contentsOf: buffer.prefix(count))
        }
        let text: String
        if pdf {
            guard let document = PDFDocument(data: data), !document.isLocked, (1...100).contains(document.pageCount),
                  let extracted = document.string, extracted.utf8.count <= TrainingProgramPatch.maximumBytes else { throw TrainingError.invalidPlan }
            text = extracted
        } else { guard let decoded = String(data: data, encoding: .utf8) else { throw TrainingError.invalidPlan }; text = decoded }
        _ = try TrainingProgramPatch.parse(text)
        return text
    }
}

/// JSON must not acquire smart quotes, smart dashes or spelling corrections.
private struct TrainingPatchTextEditor: UIViewRepresentable {
    @Binding var text: String
    let editable: Bool
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator; view.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        view.backgroundColor = .clear; view.textColor = .label
        view.autocorrectionType = .no; view.spellCheckingType = .no; view.autocapitalizationType = .none
        view.smartQuotesType = .no; view.smartDashesType = .no; view.smartInsertDeleteType = .no
        view.keyboardType = .asciiCapable; view.accessibilityIdentifier = "program-patch-text"
        context.coordinator.textView = view
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 0, height: 44))
        let done = UIBarButtonItem(title: "Fine", style: .done, target: context.coordinator, action: #selector(Coordinator.done))
        done.accessibilityIdentifier = "program-patch-keyboard-done"
        toolbar.items = [UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil), done]
        view.inputAccessoryView = toolbar
        return view
    }
    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self; view.isEditable = editable
        if view.text != text { view.text = text }
    }
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: TrainingPatchTextEditor
        weak var textView: UITextView?
        init(_ parent: TrainingPatchTextEditor) { self.parent = parent }
        func textViewDidChange(_ textView: UITextView) { parent.text = textView.text }
        @objc func done() { textView?.resignFirstResponder() }
    }
}
