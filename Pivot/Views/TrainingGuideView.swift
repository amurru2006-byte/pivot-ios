import SwiftUI
import ImageIO
import UIKit

struct TrainingGuideDisclosure: View {
    @EnvironmentObject private var store: PivotStore
    let exercise: TrainingExercise
    let guide: TrainingGuide
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { expanded.toggle() } label: {
                HStack {
                    Text("Guida all’esecuzione")
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Aperta" : "Chiusa")
            .accessibilityIdentifier("exercise-guide-\(exercise.id)")
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    Text(guide.key.variant == nil ? "Guida generale personale" : "Guida personale · variante")
                        .font(.caption.weight(.semibold)).foregroundStyle(PivotTheme.accent)
                    if guide.key.variant == nil, !exercise.variantLabel.isEmpty {
                        Text("Per pause, tempo e altri dettagli segui la variante prescritta.")
                            .font(.caption).foregroundStyle(PivotTheme.muted)
                    }
                    instructions(guide)
                    if let references = guide.media, !references.isEmpty {
                        TrainingGuideMediaGallery(references: references, assets: store.data.training?.technicalGuides?.assets ?? [:])
                            .id(guide.key)
                    } else if guide.key.variant == nil && exercise.variantLabel.isEmpty {
                        TrainingGuideCatalogFallback(exercise: exercise)
                    }
                    if guide.key.variant != nil, let general = store.data.training?.technicalGuides?.general(for: exercise) {
                        DisclosureGroup("Guida generale · solo come riferimento") {
                            Text("Per questa seduta prevale la guida della variante e il programma prescritto.")
                                .font(.caption).foregroundStyle(PivotTheme.muted)
                            instructions(general)
                        }
                    }
                }.padding(.vertical, 8)
            }
        }.font(.subheadline)
    }

    @ViewBuilder private func instructions(_ value: TrainingGuide) -> some View {
        section("Obiettivo", value.objective)
        section("Posizione di partenza", value.startingPosition)
        list("Esecuzione passo passo", value.steps, numbered: true)
        section("Sensazioni muscolari attese", value.muscularSensations)
        section("Sensazioni articolari attese", value.jointSensations)
        list("Errori da evitare", value.commonErrors, numbered: false)
    }

    @ViewBuilder private func section(_ title: String, _ detail: String?) -> some View {
        if let detail {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.caption.weight(.semibold))
                Text(detail)
            }
        }
    }

    @ViewBuilder private func list(_ title: String, _ values: [String]?, numbered: Bool) -> some View {
        if let values, !values.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption.weight(.semibold))
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    Text(numbered ? "\(index + 1). \(value)" : "• \(value)")
                }
            }
        }
    }
}

private struct TrainingGuideCatalogFallback: View {
    let exercise: TrainingExercise
    @State private var entry: CatalogExercise?
    @State private var loadRemote = false
    @State private var zoom = false

    var body: some View {
        Group {
            if let media = ExercisePilotMedia.match(exercise) {
                ExercisePilotMediaCard(media: media)
            } else if ExercisePilotMedia.isPilot(exercise) {
                ExercisePilotThumbnail(media: nil, height: 100)
            } else if ExerciseCatalog.hasBenchIllustration(exercise) {
                Button { zoom = true } label: { bench.resizable().scaledToFit().frame(maxHeight: 180) }
                    .buttonStyle(.plain).accessibilityLabel("Ingrandisci illustrazione del catalogo")
            } else if let url = entry?.photoURL {
                if loadRemote {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit().frame(maxHeight: 180).accessibilityLabel("Illustrazione del catalogo")
                        case .failure: Text("Illustrazione del catalogo non disponibile offline.").font(.caption)
                        default: ProgressView()
                        }
                    }
                } else {
                    Button("Mostra illustrazione dal catalogo (online)") { loadRemote = true }.font(.caption)
                }
            }
        }.task(id: exercise.canonicalID) {
            guard !ExercisePilotMedia.isPilot(exercise) else { return }
            if let entries = try? await ExerciseCatalogLoader.shared.entries(), !Task.isCancelled {
                entry = ExerciseCatalog.match(exercise, in: entries)
            }
        }.sheet(isPresented: $zoom) { TrainingGuideZoom(image: bench, caption: exercise.name) }
    }
    private var bench: Image { Image("ExerciseBenchPress") }
}

private struct TrainingGuideMediaGallery: View {
    let references: [TrainingGuideReference]
    let assets: [String: TrainingGuideAsset]
    @State private var index = 0

    var body: some View {
        if !references.isEmpty {
            let selection = min(index, references.count - 1)
            let reference = references[selection]
            VStack(alignment: .leading, spacing: 8) {
                if let asset = assets[reference.assetID] {
                    TrainingGuideMediaView(asset: asset, caption: reference.caption).id(asset.id)
                } else {
                    Text("File della guida non disponibile.").font(.caption)
                }
                Text(reference.caption).font(.caption).foregroundStyle(PivotTheme.muted)
                if references.count > 1 {
                    HStack {
                        Button("Indietro") { index = selection - 1 }.disabled(selection == 0)
                        Spacer()
                        Text("\(selection + 1) / \(references.count)").monospacedDigit()
                        Spacer()
                        Button("Avanti") { index = selection + 1 }.disabled(selection + 1 == references.count)
                            .accessibilityIdentifier("exercise-guide-next")
                    }.buttonStyle(.borderless).font(.caption)
                }
            }
        }
    }
}

/// Keeps only the current frame at display resolution; no frame array or global media cache.
private actor TrainingGuideFrames {
    let source: CGImageSource
    let count: Int
    let maximumPixelSize: Int
    init(_ bytes: Data, gif: Bool) throws {
        guard let source = CGImageSourceCreateWithData(bytes as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(source) > 0 else { throw TrainingGuideError.invalidMedia }
        self.source = source
        count = CGImageSourceGetCount(source)
        maximumPixelSize = gif ? 600 : 1600
    }

    func frame(_ index: Int) throws -> (CGImage, Double) {
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize
        ] as CFDictionary) else { throw TrainingGuideError.invalidMedia }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double
            ?? gif?[kCGImagePropertyGIFDelayTime as String] as? Double ?? 0.1
        return (image, delay.isFinite ? min(10, max(0.06, delay)) : 0.1)
    }
}

private struct TrainingGuideMediaView: View {
    @EnvironmentObject private var store: PivotStore
    @Environment(\.scenePhase) private var scenePhase
    let asset: TrainingGuideAsset
    let caption: String
    @State private var decoder: TrainingGuideFrames?
    @State private var frame: UIImage?
    @State private var failed = false
    @State private var playing = false
    @State private var zoom = false
    @State private var index = 0
    @State private var delay = 0.1

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let frame {
                Button {
                    playing = false
                    zoom = true
                } label: {
                    Image(uiImage: frame).resizable().scaledToFit().frame(maxHeight: 230)
                }.buttonStyle(.plain).accessibilityLabel("Ingrandisci: " + caption)
                    .accessibilityIdentifier("exercise-guide-zoom")
                if asset.kind == .gif, !failed {
                    Button(playing ? "Pausa GIF" : "Riproduci GIF") { playing.toggle() }
                        .buttonStyle(.borderless).accessibilityIdentifier("exercise-guide-gif")
                }
            } else if !failed { ProgressView("Caricamento dimostrazione…") }
            if failed { Text("Dimostrazione non leggibile. Le istruzioni rimangono disponibili.").font(.caption) }
        }
        .task {
            do {
                let bytes = try await store.guideMedia(asset)
                let frames = try TrainingGuideFrames(bytes, gif: asset.kind == .gif)
                let initial = try await frames.frame(0)
                guard !Task.isCancelled else { return }
                frame = UIImage(cgImage: initial.0); delay = initial.1; decoder = frames
            } catch { if !Task.isCancelled { failed = true } }
        }
        .task(id: playing) {
            guard playing, let decoder, asset.kind == .gif else { return }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    let next = (index + 1) % decoder.count
                    let decoded = try await decoder.frame(next)
                    try Task.checkCancellation()
                    frame = UIImage(cgImage: decoded.0); delay = decoded.1; index = next
                }
            } catch { if !Task.isCancelled { failed = true; playing = false } }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { playing = false } }
        .sheet(isPresented: $zoom) {
            if let frame { TrainingGuideZoom(image: Image(uiImage: frame), caption: caption) }
        }
    }
}

struct TrainingGuideZoom: View {
    @Environment(\.dismiss) private var dismiss
    let image: Image
    let caption: String
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView([.horizontal, .vertical]) {
                    image.resizable().scaledToFit()
                        .frame(width: geometry.size.width * min(4, max(1, zoom * pinch)),
                               height: geometry.size.height * min(4, max(1, zoom * pinch)))
                        .gesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in zoom = min(4, max(1, zoom * value.magnification)) })
                        .accessibilityLabel(caption)
                }
            }.navigationTitle("Dimostrazione").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() } }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { zoom = max(1, zoom - 0.5) } label: { Image(systemName: "minus.magnifyingglass") }.accessibilityLabel("Riduci zoom")
                        Button { zoom = min(4, zoom + 0.5) } label: { Image(systemName: "plus.magnifyingglass") }.accessibilityLabel("Aumenta zoom")
                    }
                }
        }
    }
}
