#if DEBUG
import SwiftUI

struct GuidedRepairReviewView: View {
    @State private var input = ""
    @State private var recipe: GuidedRepairRecipe?
    @State private var rejected = false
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
            if recipe == .cancelMistakenAdvance {
                PivotCard {
                    Text("Anticipo registrato per errore").font(.headline)
                        .accessibilityIdentifier("guided-repair-reviewed")
                    Text("La ricetta indica solo il tipo di intervento. La scelta del movimento avverrà in Pivot.")
                    Text("In questa build puoi solo verificare la ricetta. Non è stato modificato nessun dato.")
                        .font(.caption).foregroundStyle(PivotTheme.muted)
                        .accessibilityIdentifier("guided-repair-preview-only")
                }
            }
        }
        .onDisappear {
            input = ""
            recipe = nil
            rejected = false
        }
    }

    private func verifyRecipe() {
        guard !input.isEmpty else { return }
        let parsed = try? GuidedRepairRecipe.parse(input)
        input = ""
        recipe = parsed
        rejected = parsed == nil
        editing = false
    }

    private func updateInput(_ value: String) {
        recipe = nil
        rejected = value.utf8.prefix(GuidedRepairRecipe.maximumInputBytes + 1).count > GuidedRepairRecipe.maximumInputBytes
        input = rejected ? "" : value
    }
}
#endif
