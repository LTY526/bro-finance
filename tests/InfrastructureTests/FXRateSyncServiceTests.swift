import Application
import Domain
import Foundation
import Infrastructure
import Testing
@testable import BroFinance

private final class MockFXURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class FXSyncMemoryStore: PurchaseStore {
    var ledger: Ledger
    init(_ ledger: Ledger) { self.ledger = ledger }
    func load() throws -> Ledger { ledger }
    func save(_ ledger: Ledger) throws { self.ledger = ledger }
}

private func makeMockURLSession(handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) -> URLSession {
    MockFXURLProtocol.handler = handler
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockFXURLProtocol.self]
    return URLSession(configuration: config)
}

@Suite("V6-T04 — Automated Frankfurter FX sync service & schedule settings", .serialized)
struct FXRateSyncServiceTests {
    @Test("Frankfurter URL contains only non-USD supported currency symbols and zero personal data")
    func requestURLContainsOnlySupportedSymbols() {
        let url = FXRateSyncService.makeRequestURL()
        #expect(url.absoluteString.hasPrefix("https://api.frankfurter.dev/v1/latest?"))
        #expect(url.absoluteString.contains("base=USD"))
        #expect(url.absoluteString.contains("MYR"))
        #expect(url.absoluteString.contains("SGD"))
        #expect(!url.absoluteString.contains("symbols=USD"))
    }

    @Test("Valid Frankfurter payload updates unpinned rates, preserves pinned rates & appends audit entry")
    @MainActor
    func syncUpdatesUnpinnedPreservesPinnedAndLogsAudit() async throws {
        let json = """
        {"amount":1.0,"base":"USD","date":"2026-12-21","rates":{"AUD":1.54,"CAD":1.44,"CNY":6.70,"EUR":0.93,"GBP":0.78,"HKD":7.83,"IDR":18380,"INR":92.38,"JPY":161.62,"MYR":4.20,"NZD":1.86,"PHP":64.28,"SGD":1.30,"THB":34.17}}
        """
        let urlSession = makeMockURLSession { req in
            let response = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(json.utf8))
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fx-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let audit = AuditLogStore(url: dir.appendingPathComponent("audit-log.jsonl"))
        let bank = Account(name: "MYR", kind: .bank, currencyCode: "MYR")
        let session = try LedgerSession(
            store: FXSyncMemoryStore(Ledger(accounts: [bank], currencyCode: "MYR")),
            auditLog: audit
        )
        try session.setExchangeRate(3.40, for: "SGD")

        let snapshot = try await FXRateSyncService.sync(into: session, urlSession: urlSession)
        #expect(snapshot.day == "2026-12-21")
        #expect(snapshot.unitsPerUSD["MYR"] == 4.20)
        // Pinned SGD remains 3.40 while unpinned EUR updates to 4.20 / 0.93.
        #expect(abs(session.ledger.rate(from: "SGD", to: "MYR") - 3.40) < 1e-6)
        #expect(abs(session.ledger.rate(from: "EUR", to: "MYR") - (4.20 / 0.93)) < 1e-6)
        #expect(audit.readEntries().first?.action == .exchangeRatesSynced)
    }

    @Test("HTTP 500, malformed JSON and non-positive rates fail cleanly without modifying existing rates")
    @MainActor
    func errorPayloadsLeaveLedgerUntouched() async throws {
        let bank = Account(name: "MYR", kind: .bank, currencyCode: "MYR")
        let session = try LedgerSession(store: FXSyncMemoryStore(Ledger(accounts: [bank], currencyCode: "MYR")))
        let before = session.ledger

        let cases: [(Int, String)] = [
            (500, "Server error"),
            (200, "{broken"),
            (200, #"{"base":"USD","date":"2026-12-21","rates":{"SGD":-1.0,"EUR":0}}"#)
        ]
        for (status, body) in cases {
            let urlSession = makeMockURLSession { req in
                let response = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                return (response, Data(body.utf8))
            }
            do {
                _ = try await FXRateSyncService.sync(into: session, urlSession: urlSession)
                Issue.record("Expected FXRateSyncError for status \(status)")
            } catch {
                // Expected
            }
            #expect(session.ledger == before)
        }
    }

    @Test("FXSyncSettings defaults to Off, respects intervals & suppresses auto-sync in tests")
    @MainActor
    func settingsDefaultOffAndRespectsSchedule() {
        let suiteName = "fx-settings-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = FXSyncSettings(defaults: defaults)
        #expect(settings.frequency == .off)
        #expect(!settings.isDue(now: .now, isRunningTests: false))

        settings.frequency = .daily
        #expect(settings.isDue(now: .now, isRunningTests: false))
        #expect(!settings.isDue(now: .now, isRunningTests: true))

        let t0 = Date(timeIntervalSince1970: 1_766_000_000)
        settings.lastSyncedAt = t0
        #expect(!settings.isDue(now: t0.addingTimeInterval(3600), isRunningTests: false))
        #expect(settings.isDue(now: t0.addingTimeInterval(24 * 3600 + 1), isRunningTests: false))

        settings.frequency = .weekly
        #expect(!settings.isDue(now: t0.addingTimeInterval(3 * 24 * 3600), isRunningTests: false))
        #expect(settings.isDue(now: t0.addingTimeInterval(7 * 24 * 3600 + 1), isRunningTests: false))
    }
}
