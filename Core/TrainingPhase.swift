import Foundation

/// Declared programming context, never a load prescription or medical clearance.
/// Absence means unknown; older sessions must not inherit a later plan's phase.
enum TrainingPhase: String, Codable, CaseIterable, Identifiable {
    case loading, deload, returning, accumulation, strength, peak, taper, test
    var id: String { rawValue }
    var label: String {
        switch self {
        case .loading: return "Carico"
        case .accumulation: return "Accumulo"
        case .strength: return "Forza"
        case .peak: return "Peak"
        case .taper: return "Taper"
        case .test: return "Test 1RM"
        case .deload: return "Scarico"
        case .returning: return "Recupero / rientro"
        }
    }
    static func resolved(plan: TrainingPlanPayload, day: TrainingDay) -> TrainingPhase? {
        day.phase ?? plan.phase
    }
}
