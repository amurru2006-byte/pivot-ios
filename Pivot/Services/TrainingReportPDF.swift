import Foundation
import UIKit
import CoreText
import PDFKit

enum TrainingReportPDF {
    static func write(program: TrainingProgram, increment: Double) throws -> URL {
        try program.validate()
        let block = try TrainingPDFFormatV2.encodedBlock(program)
        let data = render(program: program, increment: increment, block: block)
        guard let pdf = PDFDocument(data: data), pdf.pageCount <= 500,
              let text = pdf.string, try TrainingPDFFormatV2.parse(text) == program else { throw TrainingError.invalidPlan }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Pivot-programma-V2-\(UUID().uuidString).pdf")
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
    static func render(program: TrainingProgram, increment: Double, block: String) -> Data {
        UIGraphicsPDFRenderer(bounds: ReportCanvas.bounds).pdfData { context in
            let page = ReportCanvas(context); page.begin(); page.hero(program.name)
            for line in TrainingPrescriptionText.review(program, increment: increment) { page.text(line, size: 9) }
            page.begin(raw: true); page.text("Dati strutturati Pivot V2 · non modificare il blocco", size: 12)
            // Explicit short lines survive PDF text extraction without losing Base64 characters.
            for row in block.components(separatedBy: "\n") {
                if row == TrainingPDFFormatV2.begin || row == TrainingPDFFormatV2.end { page.text(row, size: 8); continue }
                var cursor = row.startIndex
                while cursor < row.endIndex {
                    let end = row.index(cursor, offsetBy: 96, limitedBy: row.endIndex) ?? row.endIndex
                    page.text(String(row[cursor..<end]), size: 7, gap: 1); cursor = end
                }
            }
        }
    }
    enum ExportError: LocalizedError {
        case empty, unfinished
        var errorDescription: String? {
            switch self {
            case .empty: return "In questa settimana non ci sono allenamenti con serie svolte."
            case .unfinished: return "Termina e salva l’allenamento prima di aprire il PDF finale."
            }
        }
    }
    static func write(sessions: [TrainingSession], library: TrainingLibrary, title: String, interval: DateInterval? = nil, destination: URL? = nil) throws -> URL {
        let data = render(sessions: sessions, library: library, title: title, interval: interval)
        let first = sessions.first?.start ?? Date()
        let url = destination ?? FileManager.default.temporaryDirectory.appendingPathComponent("Pivot-\(interval == nil ? "allenamento" : "settimana")-\(PivotDate.key(first))-\(UUID().uuidString.prefix(8)).pdf")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return url
    }
    static func render(sessions: [TrainingSession], library: TrainingLibrary, title: String, interval: DateInterval? = nil) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: ReportCanvas.bounds)
        return renderer.pdfData { context in
            let page = ReportCanvas(context)
            page.begin()
            page.hero(title)
            if let interval {
                let last = PivotDate.calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
                page.text("\(PivotDate.shortDate(interval.start)) – \(PivotDate.shortDate(last)) · \(sessions.count) allenamenti svolti", size: 11, color: ReportCanvas.muted)
                page.text("Solo allenamenti con lavoro registrato. Serie fatte, non svolte e da fare sono distinte nelle tabelle.", size: 9, color: ReportCanvas.muted)
            }
            for (si, session) in sessions.enumerated() {
                if si > 0 { page.begin() }
                let plan = session.prescriptionSnapshot?.planName ?? session.programName ?? library.plans.first { $0.id == session.planID }?.payload.name ?? "Scheda registrata nel diario"
                let done = session.exercises.flatMap(\.sets).filter(\.done).count
                let skipped = session.exercises.reduce(0) { $0 + ($1.skipped == true ? $1.sets.count : $1.sets.filter { $0.skipped == true }.count) }
                let phase = session.phase.map { "Fase dichiarata: " + $0.label }
                let counts = "\(session.exercises.count) esercizi · \(done) serie fatte · \(skipped) non svolte"
                let headerHeight = page.textHeight(session.dayName, size: 23, weight: .bold)
                    + page.textHeight(plan, size: 11, weight: .medium)
                    + (phase.map { page.textHeight($0, size: 9) } ?? 0) + 57 + page.textHeight(counts, size: 10)
                page.ensure(headerHeight)
                page.text(session.dayName, size: 23, weight: .bold, color: ReportCanvas.ink)
                page.text(plan, size: 11, weight: .medium, color: ReportCanvas.accent)
                if let phase { page.text(phase, size: 9, color: ReportCanvas.muted) }
                if let week = session.programWeekNumber { page.text("Programma · W\(week)", size: 10) }
                page.summary([
                    ("DATA", PivotDate.shortDate(session.start)),
                    ("INIZIO / FINE", "\(PivotDate.time(session.start)) / \(session.end.map(PivotDate.time) ?? "in corso")"),
                    ("DURATA TOTALE", session.end.map { ActivityTiming.duration(max(0, Int($0.timeIntervalSince(session.start)))) } ?? "in corso")
                ])
                page.text(counts, size: 10, color: ReportCanvas.muted)
                for (ei, log) in session.exercises.enumerated() {
                    let heading = "\(ei + 1). \(log.exercise.name)"
                    page.ensure(100); page.y += 8
                    page.text(heading, size: 15, weight: .bold, color: ReportCanvas.accent, gap: 4)
                    if !log.exercise.variantLabel.isEmpty { page.text("Variante: " + log.exercise.variantLabel, size: 10) }
                    if log.sets.allSatisfy({ $0.prescription == nil }) {
                        page.text("Programma: \(log.exercise.prescriptionSummary)", size: 10, color: ReportCanvas.muted, gap: 6)
                    }
                    if !log.exercise.coachNotes.isEmpty { page.note("INDICAZIONI PT", log.exercise.coachNotes) }
                    if let reason = log.skipReason { page.note(log.skipped == true ? "ESERCIZIO NON SVOLTO" : "SERIE NON SVOLTE", reason) }
                    if log.skipped == true && log.skipReason == nil { page.text("ESERCIZIO NON SVOLTO", size: 10, weight: .semibold, color: ReportCanvas.muted) }
                    var lastTarget: String?
                    for (row, set) in log.sets.enumerated() {
                        let isSkipped = log.skipped == true || set.skipped == true
                        let status = isSkipped ? "NON SVOLTA" : set.done ? "FATTA" : "DA FARE"
                        let group = (set.supersetGroup ?? "").isEmpty ? "" : " · superset"
                        let kind = set.resolvedKind.label + group + (set.reachesFailure ? " · cedimento" : "") + (set.isAdditional == true ? " · extra" : "")
                        let performance = isSkipped ? (set.explicitlySkippedHold(log.exercise)
                            ? (log.exercise.separateSides == true ? "Sx 0 s / Dx 0 s" : "0 s") : "—")
                            : TrainingReports.performance(set, exercise: log.exercise)
                        let cells = [
                            String(set.number), kind,
                            performance,
                            timeLines(set, exercise: log.exercise, session: session).joined(separator: "\n"),
                            set.completedAt.map(PivotDate.time) ?? "—", status
                        ]
                        if row == 0 { page.ensureTableSpace(heading, firstCells: cells); page.tableHeader() }
                        page.tableRow(cells, striped: row.isMultiple(of: 2), done: set.done, heading: heading)
                        let target = set.prescription.map {
                            TrainingPrescriptionText.label($0, exercise: log.exercise, loadKg: set.prescribedLoadKg)
                        }
                        if let target, target != lastTarget {
                            page.text("Obiettivo: " + target, size: 9, color: ReportCanvas.muted)
                        }
                        lastTarget = target
                        var effort: [String] = []
                        if let value = set.actualRPE { effort.append("RPE " + value.formatted()) }
                        if let value = set.actualRIR { effort.append("RIR " + value.formatted()) }
                        if let outcome = set.attemptOutcome { effort.append(outcome == .notAttempted ? "Tentativo non svolto" : "Esito: " + outcome.rawValue) }
                        if !effort.isEmpty { page.text(effort.joined(separator: " · "), size: 9) }
                        if let note = set.note { page.note("NOTA SERIE", note) }
                        if let kg = set.legacyKG, let reps = set.legacyReps {
                            page.text("Conversione isometria: originale conservato \(kg.formatted()) kg × \(reps).", size: 9, color: ReportCanvas.muted)
                        }
                    }
                    page.y += 6
                    if !log.notes.isEmpty { page.note("NOTE SESSIONE / REGOLAZIONI MACCHINA", log.notes) }
                }
                if !session.notes.isEmpty { page.note("NOTE ALLENAMENTO", session.notes) }
            }
        }
    }

    private static func timeLines(_ set: TrainingSet, exercise: TrainingExercise, session: TrainingSession) -> [String] {
        var lines = ["Previsto \(TrainingRecovery.normal(set, exercise: exercise)) s"]
        if set.appliedRestSeconds == 0 { lines.append("Timer non avviato") }
        else if let applied = set.appliedRestSeconds { lines.append("Timer \(applied) s") }
        guard set.done, session.retroactiveRecordedAt == nil else { return lines }
        if let observed = set.actualRestSeconds, observed >= 0 { lines.append("Timer rilevato \(observed) s") }
        if let sample = set.effortTiming, sample.isValid, let interval = sample.interval {
            let observed = interval.completedAt.timeIntervalSince(interval.previousConfirmation)
            if (0...172_800).contains(observed) {
                lines.append("Tra conferme \(Int(observed)) s")
                if session.durationExcluded != true && sample.eligibleForLearning && interval.learningWeight == 1 {
                    lines.append("Campione regolare")
                } else { lines.append("Campione non pieno") }
            }
        }
        return lines
    }
}

/// A4, fixed table columns and measured line wrapping. Continuations repeat
/// exercise titles and table headers; long notes paginate without truncation.
private final class ReportCanvas {
    static let bounds = CGRect(x: 0, y: 0, width: 595, height: 842)
    static let ink = UIColor(red: 0.09, green: 0.15, blue: 0.20, alpha: 1)
    static let muted = UIColor(red: 0.36, green: 0.41, blue: 0.46, alpha: 1)
    static let accent = UIColor(red: 0.04, green: 0.36, blue: 0.31, alpha: 1)
    private let context: UIGraphicsPDFRendererContext
    private let width: CGFloat = 523
    private let columns: [CGFloat] = [28, 104, 142, 104, 59, 86]
    private var number = 0
    private var tablePage: Int? = nil
    private var raw = false
    var y: CGFloat = 70
    init(_ context: UIGraphicsPDFRendererContext) { self.context = context }
    func begin(raw: Bool? = nil) {
        if let raw { self.raw = raw }
        context.beginPage(); number += 1; tablePage = nil; y = 70
        UIColor.white.setFill(); context.cgContext.fill(Self.bounds)
        if self.raw { return } // machine-readable pages contain no interleaved header/footer characters
        draw("PIVOT", x: 36, y: 24, size: 15, weight: .heavy, color: Self.accent)
        draw("DIARIO DI ALLENAMENTO", x: 110, y: 28, size: 9, weight: .semibold, color: Self.muted)
        line(at: 52)
        draw("Per il personal trainer · Recupero previsto e timer separati dall’intervallo tra conferme", x: 36, y: 801, size: 8, color: Self.muted)
        draw(String(number), x: 548, y: 801, size: 9, weight: .semibold, color: Self.accent)
    }
    func ensure(_ height: CGFloat) { if y + height > 782 { begin() } }
    func hero(_ title: String) {
        let lines = wrapped(title, font: .systemFont(ofSize: 25, weight: .bold), width: width - 28)
        if lines.count > 3 { text(title, size: 25, weight: .bold); return }
        let height = CGFloat(lines.count) * 30 + 28
        Self.ink.setFill(); UIBezierPath(roundedRect: CGRect(x: 36, y: y, width: width, height: height), cornerRadius: 12).fill()
        for (index, value) in lines.enumerated() { draw(value, x: 50, y: y + 14 + CGFloat(index) * 30, size: 25, weight: .bold, color: .white) }
        y += height + 16
    }
    func summary(_ values: [(String, String)]) {
        let cardWidth = (width - 16) / 3
        for (i, value) in values.enumerated() {
            let x = 36 + CGFloat(i) * (cardWidth + 8)
            UIColor(red: 0.94, green: 0.97, blue: 0.96, alpha: 1).setFill()
            UIBezierPath(roundedRect: CGRect(x: x, y: y, width: cardWidth, height: 47), cornerRadius: 8).fill()
            draw(value.0, x: x + 10, y: y + 8, size: 8, weight: .semibold, color: Self.accent)
            draw(value.1, x: x + 10, y: y + 23, size: 11, weight: .semibold, color: Self.ink)
        }
        y += 57
    }
    func textHeight(_ value: String, size: CGFloat, weight: UIFont.Weight = .regular, gap: CGFloat = 7) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return CGFloat(wrapped(value, font: font, width: width).count) * (font.lineHeight + 3) + gap
    }
    func text(_ value: String, size: CGFloat = 10, weight: UIFont.Weight = .regular, color: UIColor = ReportCanvas.ink, gap: CGFloat = 7) {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        for value in wrapped(value, font: font, width: width) {
            ensure(font.lineHeight + 3)
            draw(value, x: 36, y: y, size: size, weight: weight, color: color)
            y += font.lineHeight + 3
        }
        y += gap
    }
    func note(_ label: String, _ value: String) {
        guard !value.isEmpty else { return }
        ensure(35)
        text(label, size: 8, weight: .bold, color: Self.accent, gap: 2)
        text(value, size: 9, color: Self.muted, gap: 7)
    }
    func ensureTableSpace(_ heading: String, firstCells: [String]) {
        let required = 23 + rowHeight(rowLines(firstCells))
        if y + required > 782 { begin(); text(heading + " · continua", size: 14, weight: .bold, color: Self.accent) }
    }
    func tableHeader() {
        tablePage = number
        Self.accent.setFill(); context.cgContext.fill(CGRect(x: 36, y: y, width: width, height: 23))
        var x: CGFloat = 36
        for (i, title) in ["SET", "TIPO / INTENSITÀ", "PRESTAZIONE", "RECUPERO", "ORA", "STATO"].enumerated() {
            draw(title, x: x + 5, y: y + 7, size: 7, weight: .bold, color: .white); x += columns[i]
        }
        y += 23
    }
    func tableRow(_ cells: [String], striped: Bool, done: Bool, heading: String) {
        let lines = rowLines(cells)
        let height = rowHeight(lines)
        if tablePage != number {
            text(heading + " · continua", size: 14, weight: .bold, color: Self.accent); tableHeader()
        }
        if y + height > 782 { begin(); text(heading + " · continua", size: 14, weight: .bold, color: Self.accent); tableHeader() }
        if striped {
            UIColor(white: 0.96, alpha: 1).setFill(); context.cgContext.fill(CGRect(x: 36, y: y, width: width, height: height))
        }
        var x: CGFloat = 36
        for i in cells.indices {
            for (j, value) in lines[i].enumerated() {
                draw(value, x: x + 5, y: y + 6 + CGFloat(j) * 13, size: 9,
                     weight: i == 2 || i == 5 ? .semibold : .regular,
                     color: i == 5 && done ? Self.accent : i >= 3 ? Self.muted : Self.ink)
            }
            x += columns[i]
        }
        y += height
        line(at: y)
    }
    private func rowLines(_ cells: [String]) -> [[String]] {
        cells.enumerated().map {
            wrapped($0.element, font: .systemFont(ofSize: 9, weight: $0.offset == 2 || $0.offset == 5 ? .semibold : .regular), width: columns[$0.offset] - 10)
        }
    }
    private func rowHeight(_ lines: [[String]]) -> CGFloat { max(34, CGFloat(lines.map(\.count).max() ?? 1) * 13 + 12) }
    private func line(at y: CGFloat) {
        context.cgContext.setStrokeColor(UIColor(white: 0.88, alpha: 1).cgColor); context.cgContext.setLineWidth(0.5)
        context.cgContext.move(to: CGPoint(x: 36, y: y)); context.cgContext.addLine(to: CGPoint(x: 559, y: y)); context.cgContext.strokePath()
    }
    private func draw(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor) {
        (value as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    }
    private func wrapped(_ value: String, font: UIFont, width: CGFloat) -> [String] {
        var result: [String] = []
        for paragraph in value.components(separatedBy: "\n") {
            if paragraph.isEmpty { result.append(""); continue }
            let string = paragraph as NSString
            let attributed = NSAttributedString(string: paragraph, attributes: [.font: font])
            let typesetter = CTTypesetterCreateWithAttributedString(attributed as CFAttributedString)
            var offset = 0
            while offset < string.length {
                var count = CTTypesetterSuggestLineBreak(typesetter, offset, Double(width))
                if count == 0 { count = max(1, CTTypesetterSuggestClusterBreak(typesetter, offset, Double(width))) }
                result.append(string.substring(with: NSRange(location: offset, length: count)).trimmingCharacters(in: .whitespaces))
                offset += count
            }
        }
        return result
    }
}
