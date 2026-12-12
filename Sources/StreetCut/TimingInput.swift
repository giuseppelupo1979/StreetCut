import Foundation

enum TimingInput: String, CaseIterable {
    case shift = "Scarto"
    case before = "Prima del clic"
    case after = "Dopo il clic"

    var key: WritableKeyPath<Settings, Double> {
        switch self {
        case .shift: return \.shift
        case .before: return \.before
        case .after: return \.after
        }
    }

    var minimum:Double { self == .after ? 0.1 : 0 }

    func parse(_ text:String) -> Double? {
        let normalized = text.trimmingCharacters(in:.whitespacesAndNewlines)
            .replacingOccurrences(of:",",with:".")
            .replacingOccurrences(of:"−",with:"-")
        guard normalized.allSatisfy({ "0123456789.+-".contains($0) }),
              let value = Double(normalized), value.isFinite else {return nil}
        if self != .shift && !(minimum...86400).contains(value) {return nil}
        return value
    }

    var message:String {
        switch self {
        case .shift: return "Inserisci uno scarto numerico in secondi."
        case .before: return "Prima del clic richiede da 0 a 86400 secondi."
        case .after: return "Dopo il clic richiede da 0,1 a 86400 secondi."
        }
    }
}

// Keep partial edits such as a minus sign or decimal separator visible.
struct TimingEdits {
    var text = [TimingInput:String]()
    func invalidField(in settings:Settings) -> TimingInput? {
        TimingInput.allCases.first { field in
            guard field == .shift || settings.trim, let raw = text[field] else {return false}
            return field.parse(raw) == nil
        }
    }
    mutating func edit(_ field:TimingInput,_ raw:String,settings:inout Settings) {
        text[field] = raw
        if let value = field.parse(raw) {settings[keyPath:field.key] = value}
    }
}
