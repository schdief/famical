import Combine
import CoreLocation
import Foundation

struct DailyWeather: Equatable {
    let weatherCode: Int
    let maximumTemperature: Double

    var condition: WeatherCondition { WeatherCode.condition(for: weatherCode) }
}

final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorizationStatus: CLAuthorizationStatus
    @Published private(set) var dailyForecasts: [String: DailyWeather] = [:]
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?

    private let locationManager = CLLocationManager()
    private var lastForecastDate: Date?
    private var forceNextForecast = false

    var forecast: DailyWeather? { forecast(for: Date()) }

    func forecast(for date: Date, calendar: Calendar = .famical) -> DailyWeather? {
        dailyForecasts[OpenMeteoForecastParser.dateKey(for: date, calendar: calendar)]
    }

    override init() {
        authorizationStatus = CLLocationManager.authorizationStatus()
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    var statusDescription: String {
        guard CLLocationManager.locationServicesEnabled() else {
            return "Ortungsdienste sind deaktiviert."
        }
        switch authorizationStatus {
        case .notDetermined:
            return "Standortzugriff wurde noch nicht angefragt."
        case .restricted:
            return "Standortzugriff ist durch iOS eingeschränkt."
        case .denied:
            return "Standortzugriff wurde abgelehnt."
        case .authorizedAlways, .authorizedWhenInUse:
            return "Standortzugriff ist erlaubt."
        @unknown default:
            return "Standortstatus ist nicht verfügbar."
        }
    }

    func requestPermission() {
        authorizationStatus = locationManager.authorizationStatus
        switch authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            refresh(force: true)
        default:
            break
        }
    }

    func refresh(force: Bool = false) {
        authorizationStatus = locationManager.authorizationStatus
        guard authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse else {
            return
        }
        if !force, let lastForecastDate, Date().timeIntervalSince(lastForecastDate) < 30 * 60 {
            return
        }
        guard !isLoading else { return }
        forceNextForecast = force
        errorMessage = nil
        isLoading = true
        locationManager.requestLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async {
            self.authorizationStatus = manager.authorizationStatus
            if manager.authorizationStatus == .authorizedAlways ||
                manager.authorizationStatus == .authorizedWhenInUse {
                self.refresh()
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        let force = forceNextForecast
        forceNextForecast = false
        if !force, let lastForecastDate, Date().timeIntervalSince(lastForecastDate) < 30 * 60 {
            return
        }
        fetchForecast(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        DispatchQueue.main.async {
            self.isLoading = false
            self.errorMessage = "Wetter konnte nicht geladen werden: \(error.localizedDescription)"
        }
    }

    private func fetchForecast(latitude: CLLocationDegrees, longitude: CLLocationDegrees) {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(latitude)),
            URLQueryItem(name: "longitude", value: String(longitude)),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "16")
        ]
        guard let url = components?.url else {
            errorMessage = "Wetteradresse konnte nicht erstellt werden."
            return
        }

        isLoading = true
        URLSession.shared.dataTask(with: url) { [weak self] data, response, error in
            guard let self else { return }
            let result: Result<[String: DailyWeather], Error>
            if let error {
                result = .failure(error)
            } else if let response = response as? HTTPURLResponse, !(200..<300).contains(response.statusCode) {
                result = .failure(WeatherError.httpStatus(response.statusCode))
            } else if let data {
                do {
                    result = .success(try OpenMeteoForecastParser.parse(data))
                } catch {
                    result = .failure(error)
                }
            } else {
                result = .failure(WeatherError.emptyForecast)
            }

            DispatchQueue.main.async {
                self.isLoading = false
                switch result {
                case .success(let forecasts):
                    self.dailyForecasts = forecasts
                    self.lastForecastDate = Date()
                    self.errorMessage = nil
                case .failure(let error):
                    self.errorMessage = "Wetter konnte nicht geladen werden: \(error.localizedDescription)"
                }
            }
        }.resume()
    }
}

enum OpenMeteoForecastParser {
    static func parse(_ data: Data) throws -> [String: DailyWeather] {
        let payload = try JSONDecoder().decode(OpenMeteoResponse.self, from: data)
        guard !payload.daily.time.isEmpty,
              payload.daily.time.count == payload.daily.weatherCode.count,
              payload.daily.time.count == payload.daily.maximumTemperature.count else {
            throw WeatherError.emptyForecast
        }
        var forecasts: [String: DailyWeather] = [:]
        for index in payload.daily.time.indices {
            forecasts[payload.daily.time[index]] = DailyWeather(
                weatherCode: payload.daily.weatherCode[index],
                maximumTemperature: payload.daily.maximumTemperature[index]
            )
        }
        return forecasts
    }

    static func dateKey(for date: Date, calendar: Calendar = .famical) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private struct OpenMeteoResponse: Decodable {
    struct Daily: Decodable {
        let time: [String]
        let weatherCode: [Int]
        let maximumTemperature: [Double]

        enum CodingKeys: String, CodingKey {
            case time
            case weatherCode = "weather_code"
            case maximumTemperature = "temperature_2m_max"
        }
    }

    let daily: Daily
}

private enum WeatherError: LocalizedError {
    case httpStatus(Int)
    case emptyForecast

    var errorDescription: String? {
        switch self {
        case .httpStatus(let status): return "Wetterdienst antwortet mit HTTP \(status)."
        case .emptyForecast: return "Der Wetterdienst hat keine gültige Vorhersage geliefert."
        }
    }
}
