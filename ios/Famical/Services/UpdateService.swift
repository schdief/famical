import Combine
import Foundation

struct AltStoreSource: Decodable {
    struct App: Decodable {
        struct Version: Decodable {
            let version: String
            let buildVersion: String?
            let downloadURL: URL
            let localizedDescription: String?
        }
        let versions: [Version]
    }
    let apps: [App]
}

@MainActor
final class UpdateService: ObservableObject {
    @Published private(set) var latestVersion: AltStoreSource.App.Version?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isChecking = false

    let sourceURL = URL(string: "https://schdief.github.io/famical/altstore-source.json")!

    var updateAvailable: Bool {
        guard let latestVersion,
              let installed = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String else { return false }
        if VersionComparison.isNewer(latestVersion.version, than: installed) { return true }
        guard latestVersion.version == installed,
              let latestBuild = latestVersion.buildVersion,
              let installedBuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String else { return false }
        return VersionComparison.isNewer(latestBuild, than: installedBuild)
    }

    func check() async {
        isChecking = true
        defer { isChecking = false }
        do {
            let (data, _) = try await URLSession.shared.data(from: sourceURL)
            let source = try JSONDecoder().decode(AltStoreSource.self, from: data)
            latestVersion = source.apps.first?.versions.first
            errorMessage = nil
        } catch {
            errorMessage = "App-Update konnte nicht geprüft werden: \(error.localizedDescription)"
        }
    }
}
