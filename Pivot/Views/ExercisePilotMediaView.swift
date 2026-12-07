import SwiftUI
import UIKit

struct ExercisePilotThumbnail: View {
    let media: ExercisePilotMedia?
    let height: CGFloat

    var body: some View {
        Group {
            if let name = media?.assetName(frame: 1), let image = UIImage(named: name) {
                Image(uiImage: image).resizable().scaledToFit().padding(6)
            } else {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.largeTitle).foregroundStyle(PivotTheme.muted)
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}

struct ExercisePilotMediaCard: View {
    let media: ExercisePilotMedia
    @State private var source: WorkoutGuideExercise?
    @State private var frameIndex = 0
    @State private var zoom = false
    @State private var loaded = false

    private var selectedIndex: Int { min(frameIndex, media.frames.count - 1) }
    private var frame: Int { media.frames[selectedIndex] }
    private var caption: String {
        media.frames.count == 1 ? "Illustrazione della posizione" : "Posa \(selectedIndex + 1) di \(media.frames.count)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if media.slug == nil || source?.slug == media.slug,
               let name = media.assetName(frame: frame), let image = UIImage(named: name) {
                Button { zoom = true } label: {
                    Image(uiImage: image).resizable().scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 230).padding(10)
                        .background(PivotTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain)
                    .accessibilityLabel("Ingrandisci: " + caption)
                    .accessibilityIdentifier("exercise-pilot-zoom")
                    .sheet(isPresented: $zoom) { TrainingGuideZoom(image: Image(uiImage: image), caption: caption) }
                if media.frames.count > 1 {
                    HStack {
                        Button("Indietro") { frameIndex = selectedIndex - 1 }.disabled(selectedIndex == 0).frame(minHeight: 44)
                        Spacer()
                        Text(caption).font(.caption).monospacedDigit()
                        Spacer()
                        Button("Avanti") { frameIndex = selectedIndex + 1 }
                            .disabled(selectedIndex == media.frames.count - 1).frame(minHeight: 44)
                            .accessibilityIdentifier("exercise-pilot-next")
                    }.buttonStyle(.borderless)
                }
                muscleLabels
                credits
            } else if loaded {
                ExercisePilotThumbnail(media: nil, height: 110)
                Text("Illustrazione non disponibile.").font(.caption).foregroundStyle(PivotTheme.muted)
            } else {
                ProgressView("Carico le pose…")
            }
        }
        .task(id: media.slug) {
            frameIndex = 0
            loaded = false
            source = nil
            if media.slug != nil {
                do {
                    let entries = try await WorkoutGuideCatalogLoader.shared.entries()
                    guard !Task.isCancelled else { return }
                    source = media.source(in: entries)
                } catch {
                    source = nil
                }
            }
            loaded = true
        }
    }

    private var muscleLabels: some View {
        let main = source?.primaryMuscle ?? "Chest"
        let secondary = source?.secondaryMuscles ?? ["Shoulders", "Triceps"]
        return VStack(alignment: .leading, spacing: 4) {
            Text("Principale · " + muscleName(main)).font(.subheadline.weight(.semibold))
                .foregroundStyle(PivotTheme.accent)
            if !secondary.isEmpty {
                Text("Coinvolti · " + secondary.map(muscleName).joined(separator: ", ")).font(.caption)
            }
        }
    }

    @ViewBuilder private var credits: some View {
        if let source {
            let revision = WorkoutGuideCatalog.sourceRevision
            DisclosureGroup("Fonte e licenza") {
                Text("Bryl Lim · Workout Guide · CC BY-SA 4.0. PNG della fonte, senza modifiche in Pivot.")
                if media == .pushUp {
                    Text("Posa adattata da Everkinetic (Greg Priday), esercizio 0077.")
                    if let original = URL(string: "https://github.com/everkinetic/data/blob/446bb9a3d0c3beb6b84f7c9d77dfc8af707a2ab6/dist/svg/0077-tension.svg") {
                        Link("Posa originale Everkinetic", destination: original)
                    }
                }
                if let original = source.imageURL(frame: frame) { Link("PNG della posa", destination: original) }
                if let manifest = URL(string: "https://github.com/bryllim/workout-guide/blob/\(revision)/packages/workout-guide/manifest.json") {
                    Link("Manifesto con attribuzioni", destination: manifest)
                }
                if let license = URL(string: "https://creativecommons.org/licenses/by-sa/4.0/") {
                    Link("CC BY-SA 4.0", destination: license)
                }
            }.font(.caption)
        } else {
            Text("Illustrazione originale Pivot, generata con ImageGen.").font(.caption).foregroundStyle(PivotTheme.muted)
        }
    }

    private func muscleName(_ value: String) -> String {
        let labels = ["Chest": "Pettorali", "Shoulders": "Spalle", "Triceps": "Tricipiti", "Core": "Core"]
        return labels[value] ?? value
    }
}

struct ExercisePilotMediaDisclosure: View {
    let media: ExercisePilotMedia
    @State private var expanded = false

    var body: some View {
        DisclosureGroup("Illustrazione dell’esercizio", isExpanded: $expanded) {
            if expanded { ExercisePilotMediaCard(media: media) }
        }
    }
}
