import Application
import Domain
import Foundation

public enum FXRateSyncError: LocalizedError, Equatable, Sendable {
    case invalidResponse
    case httpError(Int)
    case noValidRates

    public var errorDescription: String? {
        switch self {
        case .invalidResponse: "Received an invalid response from the exchange rate service."
        case .httpError(let code): "Exchange rate service returned HTTP \(code)."
        case .noValidRates: "No valid exchange rates were returned."
        }
    }
}

public enum FXRateSyncService {
    private struct FrankfurterResponse: Decodable {
        let base: String
        let date: String
        let rates: [String: Double]
    }

    public static let endpointBaseURL = "https://api.frankfurter.dev/v1/latest"

    public static func makeRequestURL() -> URL {
        let symbols = Ledger.supportedCurrencies
            .filter { $0 != "USD" }
            .sorted()
            .joined(separator: ",")
        guard var components = URLComponents(string: endpointBaseURL) else {
            preconditionFailure("Invalid static FX endpoint URL: \(endpointBaseURL)")
        }
        components.queryItems = [
            URLQueryItem(name: "base", value: "USD"),
            URLQueryItem(name: "symbols", value: symbols)
        ]
        guard let url = components.url else {
            preconditionFailure("Unable to build FX request URL from static components")
        }
        return url
    }

    public static func makeEphemeralSession(timeout: TimeInterval = 8) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        return URLSession(configuration: config)
    }

    public static func fetchLatestSnapshot(session: URLSession? = nil) async throws -> ExchangeRateSnapshot {
        let activeSession: URLSession
        let ownedSession: URLSession?
        if let session {
            activeSession = session
            ownedSession = nil
        } else {
            let created = makeEphemeralSession()
            activeSession = created
            ownedSession = created
        }
        defer { ownedSession?.finishTasksAndInvalidate() }
        let request = URLRequest(url: makeRequestURL())
        let (data, response) = try await activeSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FXRateSyncError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw FXRateSyncError.httpError(http.statusCode)
        }
        let dto: FrankfurterResponse
        do {
            dto = try JSONDecoder().decode(FrankfurterResponse.self, from: data)
        } catch {
            throw FXRateSyncError.invalidResponse
        }
        guard dto.base == "USD", ExchangeRateSnapshot.isValidDayKey(dto.date) else {
            throw FXRateSyncError.invalidResponse
        }
        let supported = Set(Ledger.supportedCurrencies)
        var unitsPerUSD: [String: Double] = ["USD": 1.0]
        var validForeignCount = 0
        for (code, value) in dto.rates where code != "USD" && supported.contains(code) {
            if value.isFinite, value > 0 {
                unitsPerUSD[code] = value
                validForeignCount += 1
            }
        }
        guard validForeignCount > 0 else {
            throw FXRateSyncError.noValidRates
        }
        return ExchangeRateSnapshot(day: dto.date, unitsPerUSD: unitsPerUSD, source: .auto)
    }

    @MainActor
    @discardableResult
    public static func sync(
        into session: LedgerSession,
        urlSession: URLSession? = nil,
        now: Date = .now,
        calendar: Calendar = .current
    ) async throws -> ExchangeRateSnapshot {
        let snapshot = try await fetchLatestSnapshot(session: urlSession)
        try session.applyFXSyncSnapshot(snapshot, now: now, calendar: calendar)
        return snapshot
    }
}
