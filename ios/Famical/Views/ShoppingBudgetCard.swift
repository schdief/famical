import SwiftUI

struct ShoppingBudgetCard: View {
    let budget: ShoppingBudget
    let now: Date

    private var appearance: (color: Color, label: String?) {
        switch budget.status(at: now) {
        case .available: return (.green, nil)
        case .low: return (.orange, "Knapp")
        case .exhausted: return (.red, "Aufgebraucht")
        case .stale: return (.gray, "Stand veraltet")
        case .unavailable: return (.gray, nil)
        }
    }

    var body: some View {
        let style = appearance
        HStack(spacing: 10) {
            Image(systemName: "bag.fill")
                .font(.title3)
                .foregroundColor(style.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Shopping").font(.subheadline.weight(.bold))
                detail.font(.caption).foregroundColor(.secondary)
            }
            if case let .balance(amount, _) = budget {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(amount, format: .currency(code: "EUR"))
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                    if let label = style.label {
                        Text(label).font(.caption.weight(.semibold))
                    }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(style.color.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(style.color.opacity(0.5)))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var detail: some View {
        switch budget {
        case .missing: Text("Erinnerung „shopping“ fehlt")
        case .multiple: Text("Mehrere offene Erinnerungen „shopping“")
        case .invalidAmount: Text("Betrag in der Notiz prüfen")
        case .balance(_, let updatedAt):
            if let updatedAt {
                if Calendar.famical.isDate(updatedAt, inSameDayAs: now) {
                    Text("\(updatedAt, format: .dateTime.month(.wide)) · heute \(updatedAt, style: .time)")
                } else {
                    Text("\(updatedAt, format: .dateTime.day().month(.wide)) · \(updatedAt, style: .time)")
                }
            } else {
                Text("Stand unbekannt")
            }
        }
    }
}
