import Application
import Domain
import Foundation

public enum LedgerBackupError: LocalizedError, Equatable {
    case unsupportedVersion(Int)
    case unreadable
    case invalidLedger(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedVersion(let version): "Backup version \(version) is not supported."
        case .unreadable: "Choose a readable bro-finance JSON backup."
        case .invalidLedger(let reason): "Invalid backup: \(reason)"
        }
    }
}

public struct LedgerBackup: Codable {
    private struct Header: Decodable { let schemaVersion: Int }
    private static let version = 1
    let schemaVersion: Int
    let exportedAt: Date
    let appVersion: String?
    let ledger: Ledger

    private static func validate(_ ledger: Ledger) throws {
        do { try ledger.validate() }
        catch { throw LedgerBackupError.invalidLedger(error.localizedDescription) }
    }

    public static func exportJSON(_ ledger: Ledger, appVersion: String? = nil, exportedAt: Date = .now) throws -> Data {
        try validate(ledger)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Foundation's .iso8601 strategy discards subsecond transaction timestamps.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let seconds = date.timeIntervalSinceReferenceDate.rounded(.down)
            let whole = Date(timeIntervalSinceReferenceDate: seconds)
            let nanos = Int((date.timeIntervalSince(whole) * 1e9).rounded(.down))
            let stamp = String(whole.ISO8601Format().dropLast()) + String(format: ".%09dZ", nanos)
            var container = encoder.singleValueContainer()
            try container.encode(stamp)
        }
        return try encoder.encode(Self(schemaVersion: version, exportedAt: exportedAt, appVersion: appVersion, ledger: ledger))
    }

    public static func parseJSON(_ data: Data) throws -> Ledger {
        let decoder = JSONDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw LedgerBackupError.unreadable }
        guard header.schemaVersion == version else { throw LedgerBackupError.unsupportedVersion(header.schemaVersion) }
        decoder.dateDecodingStrategy = .custom { decoder in
            let stamp = try decoder.singleValueContainer().decode(String.self)
            if let dot = stamp.firstIndex(of: "."), stamp.hasSuffix("Z") {
                let digits = stamp[stamp.index(after: dot)...].dropLast()
                guard (1...9).contains(digits.count), digits.allSatisfy(\.isNumber),
                      let fraction = Double("0." + digits) else { throw LedgerBackupError.unreadable }
                return try Date(String(stamp[..<dot]) + "Z", strategy: .iso8601).addingTimeInterval(fraction)
            }
            return try Date(stamp, strategy: .iso8601)
        }
        guard let backup = try? decoder.decode(Self.self, from: data) else { throw LedgerBackupError.unreadable }
        try validate(backup.ledger)
        return backup.ledger
    }

    public static func restore(data: Data, into session: LedgerSession) throws {
        try session.replaceLedger(parseJSON(data))
    }

    private static func day(_ date: Date) -> String {
        date.ISO8601Format(.iso8601.year().month().day())
    }

    public static func backupFilename(date: Date = .now) -> String { "bro-finance-backup-\(day(date)).json" }
    public static func csvFilename(date: Date = .now) -> String { "bro-finance-transactions-\(day(date)).csv" }

    private static func amount(_ cents: Int64) -> String {
        let magnitude = cents.magnitude
        return (cents < 0 ? "-" : "") + "\(magnitude / 100)." + String(format: "%02d", Int(magnitude % 100))
    }

    private static func escape(_ value: String) -> String {
        guard value.rangeOfCharacter(from: CharacterSet(charactersIn: ",\"\r\n")) != nil else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func exportCSV(_ ledger: Ledger) -> String {
        var csv = "date,kind,title,category,account,currency,amount,original_currency,original_amount,exchange_rate,destination_account,destination_amount,net_cost,tags\r\n"
        let accounts = Dictionary(ledger.accounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in ledger.purchases.sorted(by: { $0.date > $1.date }) {
            let account = accounts[item.accountID]
            let destination = item.destinationAccountID.flatMap { accounts[$0] }
            let fields: [String] = [
                day(item.date), item.kind.rawValue, item.title, item.category,
                account?.name ?? "", account?.currencyCode ?? ledger.currencyCode, amount(item.total),
                item.originalCurrency ?? "", item.originalTotal.map(amount) ?? "",
                item.exchangeRate.map { String($0) } ?? "",
                destination.map { "\($0.name) (\($0.currencyCode))" } ?? "",
                destination == nil ? "" : amount(item.destinationTotal ?? item.total),
                item.kind == .expense ? amount(item.netCost) : "", item.tags.joined(separator: ";")
            ]
            csv += fields.map(escape).joined(separator: ",") + "\r\n"
        }
        return csv
    }
}
