import SwiftUI

struct HeatPumpStatusCard: View {
    let status: WolfmonStatus
    let dashboardURL: URL?

    @State private var showingDashboard = false

    private var appearance: (color: Color, symbol: String) {
        switch status {
        case .ok: return (.green, "flame.fill")
        case .collectorIssue: return (.orange, "wifi.exclamationmark")
        case .alert: return (.red, "exclamationmark.triangle.fill")
        case .unreachable: return (.orange, "wifi.exclamationmark")
        case .unconfigured, .loading: return (.gray, "flame.fill")
        }
    }

    var body: some View {
        Button {
            showingDashboard = true
        } label: {
            card
        }
        .buttonStyle(.plain)
        .disabled(dashboardURL == nil)
        .accessibilityHint(dashboardURL == nil ? "" : "Öffnet Wolfmon")
        .sheet(isPresented: $showingDashboard) {
            if let dashboardURL {
                SafariSheetView(url: dashboardURL).ignoresSafeArea()
            }
        }
    }

    private var card: some View {
        let style = appearance
        return HStack(spacing: 10) {
            Image(systemName: style.symbol)
                .font(.title3)
                .foregroundColor(style.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.subheadline.weight(.bold))
                Text(status.detail).font(.caption).foregroundColor(.secondary)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            if dashboardURL != nil {
                Image(systemName: "arrow.up.right.square")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(style.color.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(style.color.opacity(0.5)))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
