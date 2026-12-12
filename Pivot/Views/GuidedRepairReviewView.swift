import SwiftUI

struct GuidedRepairReviewView: View {
    @EnvironmentObject private var store: PivotStore
    @State private var input = ""
    @State private var recipe: GuidedRepairRecipe?
    @State private var preview: GuidedRepairAdvancePreview?
    @State private var rejected = false
    @State private var feedback: String?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PivotHeader(title: "Riparazione guidata", subtitle: "Verifica una ricetta su questo dispositivo.")
            Text("Incolla solo il codice della ricetta, non un backup, una password o dati personali.")
                .font(.subheadline)
            TextField("Codice ricetta", text: Binding(get: { input }, set: updateInput))
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("guided-repair-input")
                .focused($editing)
                .submitLabel(.done)
                .onSubmit(verifyRecipe)
            Button("Verifica ricetta", action: verifyRecipe)
                .buttonStyle(PivotPrimaryButton())
                .accessibilityIdentifier("guided-repair-verify")
                .disabled(input.isEmpty)
            if rejected {
                Text("Ricetta non valida o non supportata. Nessun dato modificato.")
                    .foregroundStyle(PivotTheme.amber)
                    .accessibilityIdentifier("guided-repair-invalid")
            }
            if let feedback {
                Text(feedback).accessibilityIdentifier("guided-repair-feedback")
            }
            if recipe == .cancelMistakenAdvance {
                Text("Anticipo registrato per errore").font(.headline)
                    .accessibilityIdentifier("guided-repair-reviewed")
                Text("Scegli solo un anticipo che non hai mai ricevuto. Un rimborso reale non è una correzione.")
                    .font(.subheadline)
                if let preview { previewCard(preview) }
                else { receiptPicker }
            }
            if recipe == .replaceMistakenCashWithAdvance {
                Text("Lezione saldata con incassi registrati per errore").font(.headline)
                    .accessibilityIdentifier("guided-repair-direct-reviewed")
                Text("Usa questa correzione solo se non hai ricevuto nessuno degli incassi diretti della lezione. La lezione resta saldata usando il credito già ricevuto.")
                    .font(.subheadline)
                if let preview { previewCard(preview) }
                else { directLessonPicker }
            }
        }
        .onDisappear {
            input = ""
            recipe = nil
            preview = nil
            rejected = false
            feedback = nil
        }
    }

    private var receiptPicker: some View {
        let receipts = store.data.payments.filter { $0.receiptKind == .advance }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Scegli il movimento dentro Pivot. La ricetta non sceglie persone o importi.")
                .font(.caption).foregroundStyle(PivotTheme.muted)
            if receipts.isEmpty { Text("Nessun anticipo selezionabile.") }
            ForEach(receipts) { receipt in
                Button {
                    requestPreview(receipt.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(receipt.clientName)
                        Text(Money.display(receipt.amountCents))
                        if let date = receipt.date {
                            Text(DisplayDate.label(date, format: "d MMM yyyy · HH:mm:ss"))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PivotSecondaryButton())
                .accessibilityIdentifier("guided-repair-receipt-" + receipt.id.uuidString)
                .disabled(store.locked || store.isRestoring)
            }
        }
    }

    private var directLessonPicker: some View {
        let data = store.data
        let now = Date()
        let byLesson = Dictionary(grouping: data.payments.filter {
            $0.receiptKind == .compensation && $0.amountCents > 0
        }, by: \.incomeID)
        let candidates = data.income.filter {
            $0.date <= now && $0.amountCents > 0 && $0.outstandingCents == 0 && byLesson[$0.id] != nil
        }
        let credits = Dictionary(uniqueKeysWithValues: Set(candidates.map(\.clientID)).map { id in
            (id, IncomeSettlement.available(clientID: id, data: data, at: now))
        })
        let lessons = candidates.filter { lesson in
            guard let receipts = byLesson[lesson.id],
                  receipts.allSatisfy({ $0.excludedFromBudget != true && ($0.date.map { $0 <= now } ?? false) }),
                  let amount = try? IncomeSettlement.sum(receipts.map(\.amountCents)) else { return false }
            return amount <= credits[lesson.clientID, default: 0]
        }.sorted { $0.date > $1.date }
        return VStack(alignment: .leading, spacing: 8) {
            if lessons.isEmpty { Text("Nessuna lezione con credito sufficiente per questa correzione.") }
            ForEach(lessons) { lesson in
                Button {
                    requestDirectPreview(lesson.id)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lesson.clientName)
                        Text(DisplayDate.label(lesson.date, format: "d MMM yyyy · HH:mm"))
                        Text("\((byLesson[lesson.id] ?? []).count) incassi diretti")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(PivotSecondaryButton())
                .disabled(store.locked || store.isRestoring)
                .accessibilityIdentifier("guided-repair-direct-lesson-" + lesson.id.uuidString)
            }
        }
    }

    private func previewCard(_ value: GuidedRepairAdvancePreview) -> some View {
        PivotCard {
            Text("Anteprima · \(value.clientName)").font(.headline)
                .accessibilityIdentifier("guided-repair-preview")
            if let receipts = value.directReceipts {
                Text("Incassi diretti da sostituire: \(Money.display(value.amount))")
                    .accessibilityIdentifier("guided-repair-direct-amount")
                ForEach(receipts) { receipt in
                    HStack {
                        Text(Money.display(receipt.amountCents))
                        if let date = receipt.date {
                            Text(DisplayDate.label(date, format: "d MMM yyyy · HH:mm:ss"))
                        }
                    }
                    .font(.caption)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("guided-repair-direct-receipt-" + receipt.id.uuidString)
                }
                Text("Conferma solo se nessuno di questi incassi è stato ricevuto a parte.")
            } else {
                Text("Anticipo da annullare: \(Money.display(value.amount))")
                    .accessibilityIdentifier("guided-repair-receipt-amount")
            }
            if let date = value.receiptDate {
                Text(DisplayDate.label(date, format: "d MMM yyyy · HH:mm:ss")).font(.caption)
            }
            Text("Incassato dal contatto: \(Money.display(value.cashBefore)) → \(Money.display(value.cashAfter))")
                .accessibilityIdentifier("guided-repair-cash")
            Text("Credito residuo: \(Money.display(value.creditBefore)) → \(Money.display(value.creditAfter))")
                .accessibilityIdentifier("guided-repair-credit")
            if value.affectedLessons.isEmpty {
                Text("Nessuna lezione cambia.")
            } else {
                Text("Lezioni interessate").font(.subheadline.weight(.semibold))
                ForEach(value.affectedLessons) { lesson in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(DisplayDate.label(lesson.date, format: "d MMM yyyy · HH:mm:ss"))
                        Text("Da incassare: \(Money.display(lesson.beforeOutstanding)) → \(Money.display(lesson.afterOutstanding))")
                        Text("Coperto con anticipi: \(Money.display(lesson.beforeFromAdvance)) → \(Money.display(lesson.afterFromAdvance))")
                    }
                    .font(.caption)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("guided-repair-affected-" + lesson.id.uuidString)
                }
            }
            Text("Nessun dato viene modificato finché non confermi. Non c’è un annullamento automatico.")
                .font(.caption).foregroundStyle(PivotTheme.muted)
            Button("Conferma correzione", role: .destructive) { confirm(value) }
                .buttonStyle(PivotPrimaryButton())
                .accessibilityIdentifier("guided-repair-confirm")
                .disabled(store.locked || store.isRestoring)
            Button("Annulla anteprima") { preview = nil }
                .buttonStyle(PivotSecondaryButton())
                .accessibilityIdentifier("guided-repair-discard")
        }
    }

    private func verifyRecipe() {
        guard !input.isEmpty else { return }
        let parsed = try? GuidedRepairRecipe.parse(input)
        input = ""
        recipe = parsed
        preview = nil
        feedback = nil
        rejected = parsed == nil
        editing = false
    }

    private func updateInput(_ value: String) {
        recipe = nil
        preview = nil
        feedback = nil
        rejected = value.utf8.prefix(GuidedRepairRecipe.maximumInputBytes + 1).count > GuidedRepairRecipe.maximumInputBytes
        input = rejected ? "" : value
    }

    private func requestPreview(_ id: UUID) {
        guard !store.locked, !store.isRestoring else { return }
        do {
            preview = try GuidedRepairAdvancePreview.prepare(receiptID: id, data: store.data)
            feedback = nil
        } catch { feedback = "Impossibile preparare la correzione. Nessun dato è stato modificato." }
    }

    private func requestDirectPreview(_ id: UUID) {
        guard !store.locked, !store.isRestoring else { return }
        do {
            preview = try GuidedRepairAdvancePreview.prepareDirect(incomeID: id, data: store.data)
            feedback = nil
        } catch { feedback = "Impossibile preparare la correzione. Nessun dato è stato modificato." }
    }

    private func confirm(_ value: GuidedRepairAdvancePreview) {
        guard !store.locked, !store.isRestoring else { return }
        var current = store.data
        do {
            try value.apply(to: &current)
            guard store.change({ $0 = current }) else {
                feedback = "Impossibile salvare la correzione. Nessun dato è stato modificato."
                return
            }
            preview = nil
            feedback = "Correzione applicata. Nessun nuovo incasso."
        } catch {
            preview = nil
            feedback = "Il registro è cambiato: scegli di nuovo il movimento e controlla la nuova anteprima. Nessun dato è stato modificato."
        }
    }
}
