import Application
import Domain
import Foundation
import Infrastructure
import Testing
import zlib

private func withTempDir(_ body: (URL) throws -> Void) throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("bro-finance-v2-backup-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try body(dir)
}

@discardableResult
private func writeFile(_ data: Data, to root: URL, relativePath: String) throws -> URL {
    let url = root.appendingPathComponent(relativePath, isDirectory: false)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
    return url
}

private struct RawZipEntrySpec {
    let name: String
    let payload: Data
    let method: UInt16
    let declaredUncompressedSize: UInt32?
    let declaredCRC32: UInt32?
    let useDataDescriptor: Bool
    let unixMode: UInt16?
    let flags: UInt16

    init(
        name: String,
        payload: Data = Data(),
        method: UInt16 = 0,
        declaredUncompressedSize: UInt32? = nil,
        declaredCRC32: UInt32? = nil,
        useDataDescriptor: Bool = false,
        unixMode: UInt16? = 0o100_644,
        flags: UInt16 = 0x0800
    ) {
        self.name = name
        self.payload = payload
        self.method = method
        self.declaredUncompressedSize = declaredUncompressedSize
        self.declaredCRC32 = declaredCRC32
        self.useDataDescriptor = useDataDescriptor
        self.unixMode = unixMode
        self.flags = flags
    }
}

private func rawDeflate(_ data: Data) -> Data {
    var stream = z_stream()
    deflateInit2_(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
    defer { deflateEnd(&stream) }
    var out = Data()
    var buffer = [UInt8](repeating: 0, count: 16_384)
    data.withUnsafeBytes { rawIn in
        stream.next_in = rawIn.baseAddress.map { UnsafeMutablePointer(mutating: $0.assumingMemoryBound(to: Bytef.self)) }
        stream.avail_in = uInt(data.count)
        var status: Int32 = Z_OK
        while status != Z_STREAM_END {
            buffer.withUnsafeMutableBytes { rawOut in
                stream.next_out = rawOut.baseAddress?.assumingMemoryBound(to: Bytef.self)
                stream.avail_out = uInt(rawOut.count)
                status = deflate(&stream, Z_FINISH)
                let produced = rawOut.count - Int(stream.avail_out)
                if produced > 0 {
                    out.append(contentsOf: rawOut.prefix(produced))
                }
            }
            if status != Z_OK && status != Z_STREAM_END { break }
        }
    }
    return out
}

private func computeCRC32(_ data: Data) -> UInt32 {
    let crc = data.withUnsafeBytes { raw in
        zlib.crc32(0, raw.baseAddress?.assumingMemoryBound(to: Bytef.self), uInt(data.count))
    }
    return UInt32(truncatingIfNeeded: crc)
}

/// Builds a custom raw ZIP file so security tests can craft traversal paths, symlinks,
/// duplicate entries, data descriptors, Finder metadata, corrupt CRCs, or lying-header bombs.
private func buildRawZIP(entries: [RawZipEntrySpec], to url: URL) throws {
    var out = Data()
    var cd = Data()

    func appendLE<T: FixedWidthInteger>(_ target: inout Data, _ val: T) {
        var little = val.littleEndian
        Swift.withUnsafeBytes(of: &little) { target.append(contentsOf: $0) }
    }

    for entry in entries {
        let nameData = Data(entry.name.utf8)
        let compressed: Data
        if entry.method == 8 {
            compressed = rawDeflate(entry.payload)
        } else {
            compressed = entry.payload
        }
        let actualCRC = computeCRC32(entry.payload)
        let crc = entry.declaredCRC32 ?? actualCRC
        let uncompressedSize = entry.declaredUncompressedSize ?? UInt32(entry.payload.count)
        let compressedSize = UInt32(compressed.count)
        let flags = entry.flags | (entry.useDataDescriptor ? 0x0008 : 0)
        let localOffset = UInt32(out.count)

        appendLE(&out, UInt32(0x0403_4b50))
        appendLE(&out, UInt16(20))
        appendLE(&out, flags)
        appendLE(&out, entry.method)
        appendLE(&out, UInt16(0))
        appendLE(&out, UInt16(0))
        appendLE(&out, entry.useDataDescriptor ? UInt32(0) : crc)
        appendLE(&out, entry.useDataDescriptor ? UInt32(0) : compressedSize)
        appendLE(&out, entry.useDataDescriptor ? UInt32(0) : uncompressedSize)
        appendLE(&out, UInt16(nameData.count))
        appendLE(&out, UInt16(0))
        out.append(nameData)
        out.append(compressed)

        if entry.useDataDescriptor {
            appendLE(&out, UInt32(0x0807_4b50))
            appendLE(&out, crc)
            appendLE(&out, compressedSize)
            appendLE(&out, uncompressedSize)
        }

        appendLE(&cd, UInt32(0x0201_4b50))
        appendLE(&cd, UInt16((3 << 8) | 20))
        appendLE(&cd, UInt16(20))
        appendLE(&cd, flags)
        appendLE(&cd, entry.method)
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, crc)
        appendLE(&cd, compressedSize)
        appendLE(&cd, uncompressedSize)
        appendLE(&cd, UInt16(nameData.count))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        appendLE(&cd, UInt16(0))
        let extAttrs: UInt32 = entry.unixMode.map { UInt32($0) << 16 } ?? 0
        appendLE(&cd, extAttrs)
        appendLE(&cd, localOffset)
        cd.append(nameData)
    }

    let cdOffset = UInt32(out.count)
    out.append(cd)

    appendLE(&out, UInt32(0x0605_4b50))
    appendLE(&out, UInt16(0))
    appendLE(&out, UInt16(0))
    appendLE(&out, UInt16(entries.count))
    appendLE(&out, UInt16(entries.count))
    appendLE(&out, UInt32(cd.count))
    appendLE(&out, cdOffset)
    appendLE(&out, UInt16(0))

    try out.write(to: url, options: .atomic)
}

private func v2FullFixture(
    receiptsRoot: URL
) throws -> (ledger: Ledger, jpegPath: String, pdfPath: String, jpegData: Data, pdfData: Data) {
    let openedAt = Date(timeIntervalSince1970: 1_735_689_600)
    let bank = Account(
        name: "Bank",
        kind: .bank,
        openingBalance: 100_000,
        currencyCode: "USD",
        displayAtShortcut: true,
        openedAt: openedAt
    )
    let savings = Account(
        name: "Vault",
        kind: .savings,
        openingBalance: 50_000,
        currencyCode: "USD",
        displayAtShortcut: false,
        openedAt: openedAt
    )
    let invest = Account(
        name: "ETF Portfolio",
        kind: .investment,
        openingBalance: 200_000,
        currencyCode: "USD",
        displayAtShortcut: false,
        openedAt: openedAt
    )

    let jpegPath = "Receipts/2026/12/20261215-101500-aabbccdd.jpg"
    let pdfPath = "Receipts/2026/12/20261215-102000-11223344.pdf"
    let jpegData = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]) + Data(repeating: 0xAB, count: 512)
    let pdfData = Data("%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n".utf8)

    try writeFile(jpegData, to: receiptsRoot, relativePath: jpegPath)
    try writeFile(pdfData, to: receiptsRoot, relativePath: pdfPath)

    let jpegAttachment = ReceiptAttachment(
        relativePath: jpegPath,
        fileName: "dinner.jpg",
        mimeType: "image/jpeg",
        byteSize: Int64(jpegData.count),
        createdAt: openedAt.addingTimeInterval(3600)
    )
    let pdfAttachment = ReceiptAttachment(
        relativePath: pdfPath,
        fileName: "invoice.pdf",
        mimeType: "application/pdf",
        byteSize: Int64(pdfData.count),
        createdAt: openedAt.addingTimeInterval(7200)
    )

    let dinner = Purchase(
        title: "Team Dinner",
        category: "Food/Dinner",
        accountID: bank.id,
        total: 8_500,
        date: openedAt.addingTimeInterval(86_400),
        tags: ["receipts"],
        receipts: [jpegAttachment, pdfAttachment]
    )
    let shortcutExpense = Purchase(
        title: "Quick Coffee",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 550,
        date: openedAt.addingTimeInterval(90_000),
        tags: ["shortcut"]
    )

    let goalEvent = GoalEvent(
        kind: .topUp,
        accountID: bank.id,
        amount: 25_000,
        date: openedAt.addingTimeInterval(10_000),
        note: "Initial pot"
    )
    let goal = SavingsGoal(
        name: "Japan Trip",
        icon: "airplane",
        colorName: "ocean",
        currencyCode: "USD",
        targetCents: 100_000,
        allocations: [GoalAllocation(accountID: bank.id, reservedCents: 25_000)],
        events: [goalEvent]
    )

    let valuation = InvestmentValuation(
        accountID: invest.id,
        valueCents: 215_000,
        date: openedAt.addingTimeInterval(100_000),
        note: "Q4 update",
        createdAt: openedAt.addingTimeInterval(100_000)
    )

    let budget = Budget(category: "Food", limit: 50_000)
    let schedule = RecurringSchedule(
        title: "Rent",
        category: "Housing",
        accountID: bank.id,
        amount: 120_000,
        cadence: .monthly,
        anchorDay: 1,
        nextDueDate: openedAt.addingTimeInterval(30 * 86_400)
    )

    let ledger = Ledger(
        accounts: [bank, savings, invest],
        purchases: [dinner, shortcutExpense],
        schedules: [schedule],
        currencyCode: "USD",
        budgets: [budget],
        savingsGoals: [goal],
        investmentValuations: [valuation],
        defaultShortcutAccountID: bank.id
    )
    try ledger.validate()
    return (ledger, jpegPath, pdfPath, jpegData, pdfData)
}

private final class FailingPurchaseStore: PurchaseStore {
    var ledger: Ledger
    var shouldFailSave = false

    init(ledger: Ledger) {
        self.ledger = ledger
    }

    func load() throws -> Ledger { ledger }

    func save(_ ledger: Ledger) throws {
        if shouldFailSave {
            throw LedgerFileError.changed
        }
        self.ledger = ledger
    }
}

@Test func zipRoundTripPreservesFullV2LedgerAndReceiptsAndEntityCounts() throws {
    try withTempDir { dir in
        let sourceReceiptsRoot = dir.appendingPathComponent("source-docs", isDirectory: true)
        let targetReceiptsRoot = dir.appendingPathComponent("target-docs", isDirectory: true)
        let archiveURL = dir.appendingPathComponent("bro-finance-backup-2026-12-15.zip")
        let targetLedgerURL = dir.appendingPathComponent("target-ledger.json")

        let fixture = try v2FullFixture(receiptsRoot: sourceReceiptsRoot)
        try LedgerBackup.exportZIP(
            fixture.ledger,
            receiptsRootDirectory: sourceReceiptsRoot,
            to: archiveURL,
            appVersion: "0.2.0",
            exportedAt: Date(timeIntervalSince1970: 1_765_800_000)
        )

        #expect(try ZipArchive.hasZIPMagicBytes(at: archiveURL))

        // Seed target with an old ledger + old receipt file that should be replaced by the ZIP restore.
        let oldReceiptPath = "Receipts/2025/01/old-receipt.jpg"
        try writeFile(Data("old".utf8), to: targetReceiptsRoot, relativePath: oldReceiptPath)
        let session = try LedgerSession(
            store: LocalPurchaseStore(url: targetLedgerURL),
            initial: Ledger(accounts: [Account(name: "OldCash", kind: .cash)])
        )

        let prepared = try LedgerBackup.prepareRestore(from: archiveURL, stagingParentDirectory: dir)
        #expect(prepared.format == .zip)
        #expect(prepared.ledger == fixture.ledger)
        #expect(prepared.bundledReceiptCount == 2)
        #expect(prepared.referencedReceiptCount == 2)
        #expect(prepared.missingReceiptCount == 0)

        let confirmText = prepared.confirmationMessage()
        #expect(confirmText.contains("3 accounts"))
        #expect(confirmText.contains("2 transactions"))
        #expect(confirmText.contains("1 savings goal"))
        #expect(confirmText.contains("1 valuation"))
        #expect(confirmText.contains("1 budget"))
        #expect(confirmText.contains("1 schedule"))
        #expect(confirmText.contains("2 receipts"))

        try LedgerBackup.applyRestore(prepared, into: session, receiptsRootDirectory: targetReceiptsRoot)

        #expect(session.ledger == fixture.ledger)
        #expect(try LocalPurchaseStore(url: targetLedgerURL).load() == fixture.ledger)
        #expect(try Data(contentsOf: targetReceiptsRoot.appendingPathComponent(fixture.jpegPath)) == fixture.jpegData)
        #expect(try Data(contentsOf: targetReceiptsRoot.appendingPathComponent(fixture.pdfPath)) == fixture.pdfData)
        #expect(!FileManager.default.fileExists(atPath: targetReceiptsRoot.appendingPathComponent(oldReceiptPath).path))
        if let stagingDir = prepared.stagingDirectory {
            #expect(!FileManager.default.fileExists(atPath: stagingDir.path))
        }
    }
}

@Test func missingOnDiskReceiptExportsGracefullyAndRestoresCleanly() throws {
    try withTempDir { dir in
        let receiptsRoot = dir.appendingPathComponent("docs", isDirectory: true)
        let archiveURL = dir.appendingPathComponent("backup.zip")
        let fixture = try v2FullFixture(receiptsRoot: receiptsRoot)

        // Simulate user deleting one receipt externally via iOS Files app.
        try FileManager.default.removeItem(at: receiptsRoot.appendingPathComponent(fixture.pdfPath))

        try LedgerBackup.exportZIP(
            fixture.ledger,
            receiptsRootDirectory: receiptsRoot,
            to: archiveURL,
            appVersion: "0.2.0"
        )

        let prepared = try LedgerBackup.prepareRestore(from: archiveURL, stagingParentDirectory: dir)
        defer { prepared.cleanup() }
        #expect(prepared.format == .zip)
        #expect(prepared.ledger == fixture.ledger)
        #expect(prepared.bundledReceiptCount == 1)
        #expect(prepared.referencedReceiptCount == 2)
        #expect(prepared.missingReceiptCount == 1)
    }
}

@Test func schemaVersionOnePlainJSONBackupRestoresCleanlyAndPreservesExistingReceipts() throws {
    try withTempDir { dir in
        let bankID = UUID()
        let purchaseID = UUID()
        let v1JSON = """
        {
          "appVersion": "0.1.5",
          "exportedAt": "2026-01-15T12:00:00.000000000Z",
          "ledger": {
            "accounts": [
              {
                "currencyCode": "USD",
                "id": "\(bankID.uuidString)",
                "isArchived": false,
                "isDeleted": false,
                "kind": "bank",
                "name": "Checking",
                "openingBalance": 50000
              }
            ],
            "budgets": [],
            "categories": [
              {
                "icon": "fork.knife",
                "id": "\(UUID().uuidString)",
                "kind": "expense",
                "name": "Food",
                "subcategories": ["Coffee"]
              },
              {
                "icon": "dollarsign.circle",
                "id": "\(UUID().uuidString)",
                "kind": "income",
                "name": "Salary",
                "subcategories": []
              }
            ],
            "currencyCode": "USD",
            "exchangeRates": {},
            "monthStartDay": 1,
            "purchases": [
              {
                "accountID": "\(bankID.uuidString)",
                "category": "Food/Coffee",
                "date": "2026-01-15T10:30:00.000000000Z",
                "id": "\(purchaseID.uuidString)",
                "kind": "expense",
                "repayments": [],
                "shares": [],
                "tags": ["morning"],
                "title": "Latte",
                "total": 450
              }
            ],
            "schedules": []
          },
          "schemaVersion": 1
        }
        """

        let jsonURL = dir.appendingPathComponent("v015-backup.json")
        try Data(v1JSON.utf8).write(to: jsonURL)

        let receiptsRoot = dir.appendingPathComponent("docs", isDirectory: true)
        let existingReceipt = try writeFile(Data("keep-me".utf8), to: receiptsRoot, relativePath: "Receipts/2026/12/keep.jpg")
        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let session = try LedgerSession(store: LocalPurchaseStore(url: ledgerURL))

        let prepared = try LedgerBackup.restore(from: jsonURL, into: session, receiptsRootDirectory: receiptsRoot)
        #expect(prepared.format == .json)
        #expect(session.ledger.accounts.count == 1)
        #expect(session.ledger.accounts[0].displayAtShortcut == true)
        #expect(session.ledger.accounts[0].openedAt == nil)
        #expect(session.ledger.savingsGoals.isEmpty)
        #expect(session.ledger.investmentValuations.isEmpty)
        #expect(session.ledger.defaultShortcutAccountID == nil)
        #expect(session.ledger.purchases.count == 1)
        #expect(session.ledger.purchases[0].receipts.isEmpty)
        // Plain JSON restore does not destroy existing files in Receipts/.
        #expect(try Data(contentsOf: existingReceipt) == Data("keep-me".utf8))
    }
}

@Test func finderMetadataAndDataDescriptorZipRestoresCleanly() throws {
    try withTempDir { dir in
        let receiptsRoot = dir.appendingPathComponent("docs", isDirectory: true)
        let fixture = try v2FullFixture(receiptsRoot: receiptsRoot)
        let ledgerJSON = try LedgerBackup.exportJSON(fixture.ledger, appVersion: "0.2.0")

        let zipURL = dir.appendingPathComponent("finder-rezipped.zip")
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "__MACOSX/", payload: Data(), unixMode: 0o040_755),
                RawZipEntrySpec(name: "__MACOSX/._ledger.json", payload: Data("appledouble".utf8)),
                RawZipEntrySpec(name: ".DS_Store", payload: Data("dsstore".utf8)),
                RawZipEntrySpec(name: "Receipts/", payload: Data(), unixMode: 0o040_755),
                RawZipEntrySpec(name: "Receipts/.DS_Store", payload: Data("dsstore".utf8)),
                RawZipEntrySpec(name: "Receipts/2026/", payload: Data(), unixMode: 0o040_755),
                RawZipEntrySpec(name: "Receipts/2026/12/", payload: Data(), unixMode: 0o040_755),
                RawZipEntrySpec(name: "ledger.json", payload: ledgerJSON, method: 8, useDataDescriptor: true),
                RawZipEntrySpec(name: fixture.jpegPath, payload: fixture.jpegData, method: 0, useDataDescriptor: true),
                RawZipEntrySpec(name: fixture.pdfPath, payload: fixture.pdfData, method: 8, useDataDescriptor: true)
            ],
            to: zipURL
        )

        let targetReceipts = dir.appendingPathComponent("restored-docs", isDirectory: true)
        let session = try LedgerSession(store: LocalPurchaseStore(url: dir.appendingPathComponent("ledger.json")))
        let prepared = try LedgerBackup.restore(from: zipURL, into: session, receiptsRootDirectory: targetReceipts)

        #expect(prepared.format == .zip)
        #expect(prepared.bundledReceiptCount == 2)
        #expect(session.ledger == fixture.ledger)
        #expect(try Data(contentsOf: targetReceipts.appendingPathComponent(fixture.jpegPath)) == fixture.jpegData)
        #expect(try Data(contentsOf: targetReceipts.appendingPathComponent(fixture.pdfPath)) == fixture.pdfData)
        #expect(!FileManager.default.fileExists(atPath: targetReceipts.appendingPathComponent("__MACOSX").path))
        #expect(!FileManager.default.fileExists(atPath: targetReceipts.appendingPathComponent(".DS_Store").path))
        #expect(!FileManager.default.fileExists(atPath: targetReceipts.appendingPathComponent("Receipts/.DS_Store").path))
    }
}

@Test func zipSlipSymlinksAndUnexpectedPathsAreRejected() throws {
    try withTempDir { dir in
        let validLedgerJSON = try LedgerBackup.exportJSON(Ledger(accounts: [Account(name: "Cash", kind: .cash)]))

        let dangerousEntries: [(String, RawZipEntrySpec)] = [
            ("dotdot", RawZipEntrySpec(name: "../evil.txt", payload: Data("x".utf8))),
            ("nested-dotdot", RawZipEntrySpec(name: "Receipts/../../evil.txt", payload: Data("x".utf8))),
            ("leading-slash", RawZipEntrySpec(name: "/etc/passwd", payload: Data("x".utf8))),
            ("backslash", RawZipEntrySpec(name: "Receipts\\2026\\a.jpg", payload: Data("x".utf8))),
            ("nul-byte", RawZipEntrySpec(name: "Receipts/2026/a\0.jpg", payload: Data("x".utf8))),
            ("macosx-traversal", RawZipEntrySpec(name: "__MACOSX/../evil.txt", payload: Data("x".utf8))),
            ("extra-root-file", RawZipEntrySpec(name: "evil.txt", payload: Data("x".utf8))),
            ("extra-dir", RawZipEntrySpec(name: "Other/file.jpg", payload: Data("x".utf8))),
            ("symlink", RawZipEntrySpec(name: "Receipts/2026/12/link.jpg", payload: Data("/etc/passwd".utf8), unixMode: 0o120_777))
        ]

        for (label, badEntry) in dangerousEntries {
            let zipURL = dir.appendingPathComponent("bad-\(label).zip")
            try buildRawZIP(
                entries: [
                    RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON),
                    badEntry
                ],
                to: zipURL
            )
            let stagingParent = dir.appendingPathComponent("stage-\(label)", isDirectory: true)
            try FileManager.default.createDirectory(at: stagingParent, withIntermediateDirectories: true)

            do {
                _ = try LedgerBackup.prepareRestore(from: zipURL, stagingParentDirectory: stagingParent)
                Issue.record("Expected security violation for case \(label)")
            } catch let error as LedgerBackupError {
                guard case .archiveSecurityViolation = error else {
                    Issue.record("Expected archiveSecurityViolation for \(label), got \(error)")
                    continue
                }
            }

            // Failed prepare must leave zero staged directories behind.
            let leftover = try FileManager.default.contentsOfDirectory(atPath: stagingParent.path)
            #expect(leftover.isEmpty, "Expected no leftover staging dirs for \(label), found \(leftover)")
        }
    }
}

@Test func zipBombCapsAndDuplicateEntriesAreRejected() throws {
    #expect(ZipLimits.default.maxEntries == 5_000)
    #expect(ZipLimits.default.maxTotalUncompressedBytes == 512 * 1024 * 1024)

    try withTempDir { dir in
        let validLedgerJSON = try LedgerBackup.exportJSON(Ledger(accounts: [Account(name: "Cash", kind: .cash)]))

        // 1. Entry count cap
        let manyZip = dir.appendingPathComponent("many.zip")
        var manyEntries = [RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON)]
        for i in 0..<5 {
            manyEntries.append(RawZipEntrySpec(name: "Receipts/2026/12/f\(i).jpg", payload: Data("a".utf8)))
        }
        try buildRawZIP(entries: manyEntries, to: manyZip)
        do {
            _ = try LedgerBackup.prepareRestore(
                from: manyZip,
                stagingParentDirectory: dir,
                limits: ZipLimits(maxEntries: 4, maxTotalUncompressedBytes: 1024 * 1024)
            )
            Issue.record("Expected entry limit exceeded")
        } catch let error as LedgerBackupError {
            guard case .archiveLimitExceeded = error else {
                Issue.record("Expected archiveLimitExceeded, got \(error)")
                return
            }
        }

        // 2. Decompression bomb with lying header (header claims 10 bytes, raw deflate expands to 256 KB)
        let bombZip = dir.appendingPathComponent("bomb.zip")
        let hugeZeros = Data(repeating: 0, count: 256 * 1024)
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON),
                RawZipEntrySpec(
                    name: "Receipts/2026/12/bomb.jpg",
                    payload: hugeZeros,
                    method: 8,
                    declaredUncompressedSize: 10
                )
            ],
            to: bombZip
        )
        do {
            _ = try LedgerBackup.prepareRestore(
                from: bombZip,
                stagingParentDirectory: dir,
                limits: ZipLimits(maxEntries: 100, maxTotalUncompressedBytes: 64 * 1024)
            )
            Issue.record("Expected size limit exceeded on lying-header DEFLATE bomb")
        } catch let error as LedgerBackupError {
            guard case .archiveLimitExceeded = error else {
                Issue.record("Expected archiveLimitExceeded, got \(error)")
                return
            }
        }

        // 3. Duplicate entry path (case-insensitive collision too)
        let dupZip = dir.appendingPathComponent("dup.zip")
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON),
                RawZipEntrySpec(name: "Receipts/2026/12/a.jpg", payload: Data("one".utf8)),
                RawZipEntrySpec(name: "Receipts/2026/12/A.JPG", payload: Data("two".utf8))
            ],
            to: dupZip
        )
        do {
            _ = try LedgerBackup.prepareRestore(from: dupZip, stagingParentDirectory: dir)
            Issue.record("Expected duplicate entry rejection")
        } catch let error as LedgerBackupError {
            guard case .invalidArchive(let message) = error, message.contains("Duplicate") else {
                Issue.record("Expected duplicate invalidArchive error, got \(error)")
                return
            }
        }
    }
}

@Test func corruptZipInvalidLedgerAndStoreFailureRollbackPreserveExistingData() throws {
    try withTempDir { dir in
        let liveReceiptsRoot = dir.appendingPathComponent("live-docs", isDirectory: true)
        let existingPath = "Receipts/2026/12/precious.jpg"
        let existingBytes = Data("precious-receipt".utf8)
        try writeFile(existingBytes, to: liveReceiptsRoot, relativePath: existingPath)

        let liveLedgerURL = dir.appendingPathComponent("live-ledger.json")
        let originalLedger = Ledger(accounts: [Account(name: "SafeBank", kind: .bank, openingBalance: 99_900)])
        let session = try LedgerSession(store: LocalPurchaseStore(url: liveLedgerURL), initial: originalLedger)
        let originalLedgerBytes = try Data(contentsOf: liveLedgerURL)

        // Case A: Corrupt CRC-32 checksum in ZIP
        let badCRCZip = dir.appendingPathComponent("bad-crc.zip")
        let validJSON = try LedgerBackup.exportJSON(Ledger(accounts: [Account(name: "Other", kind: .cash)]))
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: validJSON, declaredCRC32: 0xDEAD_BEEF)
            ],
            to: badCRCZip
        )
        #expect(throws: LedgerBackupError.self) {
            try LedgerBackup.restore(from: badCRCZip, into: session, receiptsRootDirectory: liveReceiptsRoot)
        }
        #expect(session.ledger == originalLedger)
        #expect(try Data(contentsOf: liveLedgerURL) == originalLedgerBytes)
        #expect(try Data(contentsOf: liveReceiptsRoot.appendingPathComponent(existingPath)) == existingBytes)

        // Case B: Invalid ledger.json inside valid ZIP (monthStartDay = 29)
        let invalidJSON = String(decoding: validJSON, as: UTF8.self)
            .replacingOccurrences(of: "\"monthStartDay\" : 1", with: "\"monthStartDay\" : 29")
        let invalidLedgerZip = dir.appendingPathComponent("invalid-ledger.zip")
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: Data(invalidJSON.utf8)),
                RawZipEntrySpec(name: "Receipts/2026/12/new.jpg", payload: Data("new".utf8))
            ],
            to: invalidLedgerZip
        )
        #expect(throws: LedgerBackupError.invalidLedger("Choose a month start day between 1 and 28.")) {
            try LedgerBackup.restore(from: invalidLedgerZip, into: session, receiptsRootDirectory: liveReceiptsRoot)
        }
        #expect(session.ledger == originalLedger)
        #expect(try Data(contentsOf: liveLedgerURL) == originalLedgerBytes)
        #expect(try Data(contentsOf: liveReceiptsRoot.appendingPathComponent(existingPath)) == existingBytes)
        #expect(!FileManager.default.fileExists(atPath: liveReceiptsRoot.appendingPathComponent("Receipts/2026/12/new.jpg").path))

        // Case C: Missing ledger.json in ZIP
        let missingLedgerZip = dir.appendingPathComponent("missing-ledger.zip")
        try buildRawZIP(
            entries: [RawZipEntrySpec(name: "Receipts/2026/12/only.jpg", payload: Data("x".utf8))],
            to: missingLedgerZip
        )
        #expect(throws: LedgerBackupError.invalidArchive("Backup archive is missing ledger.json.")) {
            try LedgerBackup.restore(from: missingLedgerZip, into: session, receiptsRootDirectory: liveReceiptsRoot)
        }

        // Case D: Store fails during replaceLedger -> atomic rollback restores live Receipts/!
        let failingStore = FailingPurchaseStore(ledger: originalLedger)
        let failingSession = try LedgerSession(store: failingStore)
        failingStore.shouldFailSave = true

        let goodZip = dir.appendingPathComponent("good-replacement.zip")
        let sourceDocs = dir.appendingPathComponent("src-docs", isDirectory: true)
        let fixture = try v2FullFixture(receiptsRoot: sourceDocs)
        try LedgerBackup.exportZIP(fixture.ledger, receiptsRootDirectory: sourceDocs, to: goodZip)

        #expect(throws: LedgerFileError.changed) {
            try LedgerBackup.restore(from: goodZip, into: failingSession, receiptsRootDirectory: liveReceiptsRoot)
        }
        #expect(failingSession.ledger == originalLedger)
        #expect(try Data(contentsOf: liveReceiptsRoot.appendingPathComponent(existingPath)) == existingBytes)
        #expect(!FileManager.default.fileExists(atPath: liveReceiptsRoot.appendingPathComponent(fixture.jpegPath).path))
    }
}

@Test func cancelRestoreCleansUpStagedTemporaryDirectoryImmediately() throws {
    try withTempDir { dir in
        let sourceDocs = dir.appendingPathComponent("src-docs", isDirectory: true)
        let fixture = try v2FullFixture(receiptsRoot: sourceDocs)
        let zipURL = dir.appendingPathComponent("backup.zip")
        try LedgerBackup.exportZIP(fixture.ledger, receiptsRootDirectory: sourceDocs, to: zipURL)

        let prepared = try LedgerBackup.prepareRestore(from: zipURL, stagingParentDirectory: dir)
        let stagingDir = try #require(prepared.stagingDirectory)
        #expect(FileManager.default.fileExists(atPath: stagingDir.path))

        // Simulate user tapping Cancel on the restore confirmation alert.
        prepared.cleanup()
        #expect(!FileManager.default.fileExists(atPath: stagingDir.path))
        // Cleanup must be idempotent.
        prepared.cleanup()
    }
}

@Test func clearTransactionsAndResetAfterZipRestoreRemoveRestoredReceiptFiles() throws {
    try withTempDir { dir in
        let sourceDocs = dir.appendingPathComponent("src-docs", isDirectory: true)
        let liveDocs = dir.appendingPathComponent("live-docs", isDirectory: true)
        let fixture = try v2FullFixture(receiptsRoot: sourceDocs)
        let zipURL = dir.appendingPathComponent("backup.zip")
        try LedgerBackup.exportZIP(fixture.ledger, receiptsRootDirectory: sourceDocs, to: zipURL)

        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let session = try LedgerSession(store: LocalPurchaseStore(url: ledgerURL))
        try LedgerBackup.restore(from: zipURL, into: session, receiptsRootDirectory: liveDocs)

        let liveReceiptsDir = liveDocs.appendingPathComponent("Receipts", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: liveDocs.appendingPathComponent(fixture.jpegPath).path))

        // Clear transactions + delete receipts (matching SettingsView confirmClear flow)
        try session.clearTransactions()
        try FileManager.default.removeItem(at: liveReceiptsDir)
        #expect(session.ledger.purchases.isEmpty)
        #expect(session.ledger.investmentValuations.isEmpty)
        #expect(session.ledger.savingsGoals.count == 1)
        #expect(session.ledger.savingsGoals[0].allocations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: liveReceiptsDir.path))

        // Re-restore ZIP and verify Reset all data flow cleans receipts too
        try LedgerBackup.restore(from: zipURL, into: session, receiptsRootDirectory: liveDocs)
        #expect(FileManager.default.fileExists(atPath: liveDocs.appendingPathComponent(fixture.pdfPath).path))
        try session.replaceLedger(Ledger(accounts: [Account(name: "Bank", kind: .bank)]))
        try FileManager.default.removeItem(at: liveReceiptsDir)
        #expect(session.ledger.purchases.isEmpty)
        #expect(session.ledger.savingsGoals.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: liveReceiptsDir.path))
    }
}

@Test func csvExportIncludesUncategorizedWithoutBreakingColumns() throws {
    let bank = Account(name: "Bank", kind: .bank)
    let date = Date(timeIntervalSince1970: 1_765_756_800) // 2025-12-15T00:00:00Z
    let uncategorized = Purchase(
        title: "Quick Snack",
        category: Purchase.uncategorizedCategory,
        accountID: bank.id,
        total: 325,
        date: date,
        tags: ["shortcut"]
    )
    let ledger = Ledger(accounts: [bank], purchases: [uncategorized])
    let csv = LedgerBackup.exportCSV(ledger)
    let lines = csv.split(separator: "\r\n")
    #expect(lines.count == 2)
    #expect(lines[1] == "2025-12-15,expense,Quick Snack,Uncategorized,Bank,USD,3.25,,,,,,3.25,shortcut")
}

@Test func zipFileAndImplicitDirectoryCollisionIsRejected() throws {
    try withTempDir { dir in
        let validLedgerJSON = try LedgerBackup.exportJSON(Ledger(accounts: [Account(name: "Cash", kind: .cash)]))

        // Case 1: file inside implicit directory followed by file with same path as that directory
        let zip1 = dir.appendingPathComponent("collision-1.zip")
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON),
                RawZipEntrySpec(name: "Receipts/2026/12/a.jpg", payload: Data("img".utf8)),
                RawZipEntrySpec(name: "Receipts/2026/12", payload: Data("clobber".utf8))
            ],
            to: zip1
        )
        #expect(throws: LedgerBackupError.self) {
            _ = try LedgerBackup.prepareRestore(from: zip1, stagingParentDirectory: dir)
        }

        // Case 2: reverse order — file first, then nested file under it
        let zip2 = dir.appendingPathComponent("collision-2.zip")
        try buildRawZIP(
            entries: [
                RawZipEntrySpec(name: "ledger.json", payload: validLedgerJSON),
                RawZipEntrySpec(name: "Receipts/2026/12", payload: Data("file".utf8)),
                RawZipEntrySpec(name: "Receipts/2026/12/a.jpg", payload: Data("img".utf8))
            ],
            to: zip2
        )
        #expect(throws: LedgerBackupError.self) {
            _ = try LedgerBackup.prepareRestore(from: zip2, stagingParentDirectory: dir)
        }
    }
}

@Test func preSwapStagingFailurePreservesUntouchedLiveReceipts() throws {
    try withTempDir { dir in
        let sourceDocs = dir.appendingPathComponent("src-docs", isDirectory: true)
        let fixture = try v2FullFixture(receiptsRoot: sourceDocs)
        let zipURL = dir.appendingPathComponent("backup.zip")
        try LedgerBackup.exportZIP(fixture.ledger, receiptsRootDirectory: sourceDocs, to: zipURL)

        let liveDocs = dir.appendingPathComponent("LiveDocs", isDirectory: true)
        let existingReceipt = liveDocs.appendingPathComponent("Receipts/2025/01/precious.jpg")
        try FileManager.default.createDirectory(at: existingReceipt.deletingLastPathComponent(), withIntermediateDirectories: true)
        let existingBytes = Data("precious-receipt".utf8)
        try existingBytes.write(to: existingReceipt)

        let ledgerURL = dir.appendingPathComponent("ledger.json")
        let session = try LedgerSession(store: LocalPurchaseStore(url: ledgerURL), initial: Ledger(accounts: [Account(name: "Existing", kind: .bank)]))
        let prepared = try LedgerBackup.prepareRestore(from: zipURL, stagingParentDirectory: dir)
        defer { prepared.cleanup() }

        // Make liveDocs read-only so staging copyItem fails before liveReceiptsDir is moved to backup.
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: liveDocs.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: liveDocs.path) }

        #expect(throws: Error.self) {
            try LedgerBackup.applyRestore(prepared, into: session, receiptsRootDirectory: liveDocs)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: liveDocs.path)
        #expect(try Data(contentsOf: existingReceipt) == existingBytes)
        #expect(session.ledger.accounts.first?.name == "Existing")
    }
}
