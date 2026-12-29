import Combine
import Foundation

struct WolfmonBadge: Decodable, Equatable {
    enum State: String, Decodable {
        case ok
        case alert
        case collectorIssue = "collector_issue"
    }

    let state: State
    let mode: String?
    let headline: String
    let detail: String?
    let operatingMode: String?
    let latestSampleAt: String?
    let powerKw: Double?
    let jaz: Double?
    let collectorStatus: String?
    let collectorMessage: String?
    let ongoingGapMinutes: Double?
    let badAlertCount: Int?
}

enum WolfmonStatus: Equatable {
    case unconfigured
    case loading
    case ok(WolfmonBadge)
    case collectorIssue(WolfmonBadge)
    case alert(WolfmonBadge)
    case unreachable(String)

    init(badge: WolfmonBadge) {
        switch badge.state {
        case .ok: self = .ok(badge)
        case .collectorIssue: self = .collectorIssue(badge)
        case .alert: self = .alert(badge)
        }
    }

    var title: String {
        switch self {
        case .ok(let badge), .collectorIssue(let badge), .alert(let badge): return badge.headline
        case .unconfigured, .loading: return "Wärmepumpe"
        case .unreachable: return "Wolfmon nicht erreichbar"
        }
    }

    var detail: String {
        switch self {
        case .ok(let badge), .collectorIssue(let badge), .alert(let badge):
            let parts = [badge.detail, badge.mode == "demo" ? "Demo-Daten" : nil]
            return parts.compactMap { $0 }.joined(separator: " · ")
        case .unconfigured: return "Wolfmon-Adresse in den Einstellungen eintragen"
        case .loading: return "Status wird geladen …"
        case .unreachable(let reason): return reason
        }
    }
}

@MainActor
final class WolfmonService: ObservableObject {
    typealias Loader = (URLRequest) async throws -> (Data, URLResponse)

    static let refreshInterval: TimeInterval = 5 * 60

    @Published private(set) var status: WolfmonStatus = .unconfigured
    @Published private(set) var dashboardURL: URL?

    private(set) var lastFetchDate: Date?
    private var requestID = 0
    private var isLoading = false
    private let load: Loader

    init(load: @escaping Loader = { try await URLSession.shared.data(for: $0) }) {
        self.load = load
    }

    nonisolated static func normalizedURL(_ input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        guard let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty, !host.contains("%"),
              components.query == nil, components.fragment == nil else { return nil }
        return components.url
    }

    func refresh(urlString: String, force: Bool = false, now: Date = Date()) async {
        guard let url = Self.normalizedURL(urlString) else {
            requestID += 1
            isLoading = false
            lastFetchDate = nil
            dashboardURL = nil
            status = .unconfigured
            return
        }
        if url != dashboardURL {
            dashboardURL = url
            status = .loading
        } else if !force {
            if isLoading { return }
            if let lastFetchDate, now.timeIntervalSince(lastFetchDate) < Self.refreshInterval { return }
        }

        requestID += 1
        let id = requestID
        isLoading = true
        lastFetchDate = now
        let result = await fetch(baseURL: url)
        // A newer request (for example after the address changed) supersedes this one.
        guard id == requestID else { return }
        isLoading = false
        status = result
    }

    private func fetch(baseURL: URL) async -> WolfmonStatus {
        var request = URLRequest(url: baseURL.appendingPathComponent("api/badge"),
                                 cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await load(request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                return .unreachable("Fehler vom Server (HTTP \(http.statusCode))")
            }
            guard let badge = try? JSONDecoder().decode(WolfmonBadge.self, from: data) else {
                return .unreachable("Antwort nicht lesbar")
            }
            return WolfmonStatus(badge: badge)
        } catch let error as URLError where error.code == .timedOut {
            return .unreachable("Zeitüberschreitung")
        } catch {
            return .unreachable("Keine Verbindung")
        }
    }
}
