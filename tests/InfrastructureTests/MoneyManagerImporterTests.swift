import Application
import Domain
import Foundation
import Infrastructure
import SQLite3
import Testing

@Suite("Money Manager (.mmbak) Native SQLite Importer")
struct MoneyManagerImporterTests {
    private static let baseSchema = """
    CREATE TABLE ZCURRENCY (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZISO TEXT, ZRATE REAL, ZISMAINCURRENCY INTEGER, ZISDEL INTEGER);
    CREATE TABLE ZASSETGROUP (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZASSETGROUPNAME TEXT);
    CREATE TABLE ZASSET (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZNICNAME TEXT, ZGROUPUID TEXT, ZCURRENCYUID TEXT, ZISDEL INTEGER, ZORDER INTEGER, ZTRANSFEREXPENSE INTEGER, ZISREFLECT INTEGER);
    CREATE TABLE ZCATEGORY (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZPUID TEXT, ZNAME TEXT, ZDOTYPE INTEGER, ZISDEL INTEGER, ZORDER INTEGER);
    CREATE TABLE ZTAG (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZNAME TEXT, ZISDEL INTEGER);
    CREATE TABLE ZTXTAG (Z_PK INTEGER PRIMARY KEY, ZTXUID TEXT, ZTAGUID TEXT, ZISDEL INTEGER, ZORDERSEQ INTEGER);
    CREATE TABLE ZINOUTCOME (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZDO_TYPE TEXT, ZDATE REAL, ZTXDATESTR TEXT, ZASSETUID TEXT, ZTOASSETUID TEXT, ZCATEGORYUID TEXT, ZCURRENCYUID TEXT, ZAMOUNT REAL, ZAMOUNTACCOUNT REAL, ZAMOUNTSUB REAL, ZCONTENT TEXT, ZMEMO TEXT, ZTXUIDTRANS TEXT, ZCARDDIVIDEUID TEXT, ZCARDDIVIDEMONTHSTR TEXT, ZISDEL INTEGER);
    CREATE TABLE ZREPEATTRANSACTION (Z_PK INTEGER PRIMARY KEY, ZUID TEXT, ZDOTYPE INTEGER, ZREPEATTYPE INTEGER, ZAMOUNTSUB REAL, ZASSETUID TEXT, ZCATEGORYUID TEXT, ZCURRENCYUID TEXT, ZPAYEE TEXT, ZMEMO TEXT, ZNEXTDATE REAL, ZENDDATE REAL, ZISDEL INTEGER);
    """

    private func withTempDir(_ body: (URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mmbak-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try body(dir)
    }

    private func writeSQLite(at url: URL, sql: String) throws {
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        guard let db else { return }

        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if let errMsg {
            let msg = String(cString: errMsg)
            sqlite3_free(errMsg)
            Issue.record("SQLite fixture error: \(msg)")
        }
        #expect(rc == SQLITE_OK)
    }

    private func utcCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func utcDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        utcCalendar().date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test("Imports full synthetic .mmbak via LedgerBackup.prepareRestore & applyRestore with exact balances, flags, FX, tags, and Option B installments")
    func importFullSyntheticMmbakRoundTrip() throws {
        try withTempDir { dir in
            let fileURL = dir.appendingPathComponent("sample.mmbak")
            let cal = utcCalendar()
            let asOf = utcDate(2027, 2, 10)

            let pastDay = utcDate(2027, 1, 15).timeIntervalSinceReferenceDate
            let inst1 = utcDate(2027, 1, 31).timeIntervalSinceReferenceDate
            let inst2 = utcDate(2027, 2, 28).timeIntervalSinceReferenceDate
            let inst3 = utcDate(2027, 3, 31).timeIntervalSinceReferenceDate
            let nextRepeatMs = utcDate(2027, 3, 1).timeIntervalSince1970 * 1000.0

            let sql = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZCURRENCY VALUES (2, 'USD_SGD', 'SGD', 1.35, 0, 0);
            INSERT INTO ZCURRENCY VALUES (3, 'MYR_SGD', 'SGD', 3.50, 0, 0);
            INSERT INTO ZCURRENCY VALUES (4, 'MYR_USD', 'USD', 4.40, 0, 0);

            INSERT INTO ZASSETGROUP VALUES (1, '1', 'Accounts'), (2, '2', 'Card'), (3, '4', 'Savings'), (4, '5', 'Loan'), (5, '11', 'Cash');

            INSERT INTO ZASSET VALUES (1, 'A_CIMB', 'CIMB', '1', 'MYR_MYR', 0, 1, 1, 0);
            INSERT INTO ZASSET VALUES (2, 'A_UOB', 'UOB One', '2', 'MYR_MYR', 0, 2, 0, 0);
            INSERT INTO ZASSET VALUES (3, 'A_SAGA', 'Saga', '5', 'MYR_MYR', 0, 3, 1, 1);
            INSERT INTO ZASSET VALUES (4, 'A_SAVE', 'Emergency', '4', 'MYR_MYR', 0, 4, 1, 0);
            INSERT INTO ZASSET VALUES (5, 'A_SGD', 'SGD Cash', '11', 'MYR_SGD', 0, 5, 0, 0);
            INSERT INTO ZASSET VALUES (6, 'A_OLD', 'Old Bank', '1', 'MYR_MYR', 1, 6, 0, 0);
            INSERT INTO ZASSET VALUES (7, 'A_UNUSED_DEL', 'Unused Old', '1', 'MYR_MYR', 1, 7, 0, 0);

            INSERT INTO ZCATEGORY VALUES (1, 'C_SAL', '0', 'Salary', 0, 0, 1);
            INSERT INTO ZCATEGORY VALUES (2, 'C_FOOD', '0', 'Food', 1, 0, 1);
            INSERT INTO ZCATEGORY VALUES (3, 'C_LUNCH', 'C_FOOD', 'Lunch', 1, 0, 2);
            INSERT INTO ZCATEGORY VALUES (4, 'C_OTHER', '0', 'Other', 1, 0, 3);
            INSERT INTO ZCATEGORY VALUES (5, 'C_DEL', '0', 'LegacyCat', 1, 1, 4);

            INSERT INTO ZTAG VALUES (1, 'TAG_WORK', ' #Work ', 0);
            INSERT INTO ZTAG VALUES (2, 'TAG_DEL', 'DeletedTag', 1);
            INSERT INTO ZTAG VALUES (3, 'system_auto', 'System', 0);

            INSERT INTO ZTXTAG VALUES (1, 'T2', 'TAG_WORK', 0, 1);
            INSERT INTO ZTXTAG VALUES (2, 'T2', 'TAG_DEL', 0, 2);
            INSERT INTO ZTXTAG VALUES (3, 'T2', 'system_auto', 0, 3);
            INSERT INTO ZTXTAG VALUES (4, 'T4', 'TAG_WORK', 0, 1);

            -- Type 7 (+opening balance) on CIMB (+100.00)
            INSERT INTO ZINOUTCOME VALUES (1, 'T_OPEN', '7', \(pastDay), '2027-01-01', 'A_CIMB', NULL, NULL, 'MYR_MYR', 100.0, 100.0, 100.0, 'Opening', '', NULL, NULL, NULL, 0);
            -- Type 0 (income) on CIMB (+5000.00)
            INSERT INTO ZINOUTCOME VALUES (2, 'T1', '0', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_SAL', 'MYR_MYR', 5000.0, 5000.0, 5000.0, 'Salary', '', NULL, NULL, NULL, 0);
            -- Type 1 (expense) on CIMB (-120.00) with tag & ZCARDDIVIDEUID='0' (must NOT become installment)
            INSERT INTO ZINOUTCOME VALUES (3, 'T2', '1', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_LUNCH', 'MYR_MYR', 120.0, 120.0, 120.0, 'Nasi Lemak', 'Office', NULL, '0', NULL, 0);
            -- Type 1 cross-currency expense on CIMB (-44.00 MYR for 10.00 USD)
            INSERT INTO ZINOUTCOME VALUES (4, 'T_FX_EXP', '1', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_OTHER', 'MYR_USD', 44.0, 44.0, 10.0, 'Cloud Tool', '', NULL, NULL, NULL, 0);
            -- Type 1 negative expense (-25.00 -> flips to income +25.00 Refund)
            INSERT INTO ZINOUTCOME VALUES (5, 'T_NEG', '1', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_OTHER', 'MYR_MYR', -25.0, -25.0, -25.0, 'Cashback', '', NULL, NULL, NULL, 0);
            -- Type 1 zero amount (skipped) and deleted row (skipped)
            INSERT INTO ZINOUTCOME VALUES (6, 'T_ZERO', '1', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_OTHER', 'MYR_MYR', 0.0, 0.0, 0.0, 'Free', '', NULL, NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (7, 'T_DELETED', '1', \(pastDay), '2027-01-15', 'A_CIMB', NULL, 'C_OTHER', 'MYR_MYR', 999.0, 999.0, 999.0, 'Ghost', '', NULL, NULL, NULL, 1);
            -- Type 8 (-opening balance) on Saga (-30000.00)
            INSERT INTO ZINOUTCOME VALUES (8, 'T3', '8', \(pastDay), '2027-01-01', 'A_SAGA', NULL, NULL, 'MYR_MYR', 30000.0, 30000.0, 30000.0, 'Difference', '', NULL, NULL, NULL, 0);
            -- Type 3/4 transfer CIMB -> Saga (700.00)
            INSERT INTO ZINOUTCOME VALUES (9, 'T4', '3', \(pastDay), '2027-01-15', 'A_CIMB', 'A_SAGA', NULL, 'MYR_MYR', 700.0, 700.0, 700.0, 'Loan pay', '', 'TR_1', NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (10, 'T5', '4', \(pastDay), '2027-01-15', 'A_SAGA', 'A_CIMB', NULL, 'MYR_MYR', 700.0, 700.0, 700.0, 'Loan pay', '', 'TR_1', NULL, NULL, 0);
            -- Type 3/4 cross-currency transfer CIMB (350 MYR) -> SGD Cash (100 SGD)
            INSERT INTO ZINOUTCOME VALUES (11, 'T6', '3', \(pastDay), '2027-01-15', 'A_CIMB', 'A_SGD', NULL, 'MYR_SGD', 350.0, 350.0, 100.0, 'FX', '', 'TR_2', NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (12, 'T7', '4', \(pastDay), '2027-01-15', 'A_SGD', 'A_CIMB', NULL, 'MYR_SGD', 350.0, 100.0, 100.0, 'FX', '', 'TR_2', NULL, NULL, 0);
            -- Type 1 on deleted account with deleted category
            INSERT INTO ZINOUTCOME VALUES (13, 'T8', '1', \(pastDay), '2027-01-15', 'A_OLD', NULL, 'C_DEL', 'MYR_MYR', 10.0, 10.0, 10.0, 'Old spend', '', NULL, NULL, NULL, 0);
            -- Option B month-end installment series (Jan 31 past, Feb 28 & Mar 31 future -> anchorDay 31)
            INSERT INTO ZINOUTCOME VALUES (14, 'T9', '1', \(inst1), '2027-01-31', 'A_UOB', NULL, 'C_OTHER', 'MYR_MYR', 150.0, 150.0, 150.0, 'Phone', '', NULL, 'DIV_1', '(1/3)', 0);
            INSERT INTO ZINOUTCOME VALUES (15, 'T10', '1', \(inst2), '2027-02-28', 'A_UOB', NULL, 'C_OTHER', 'MYR_MYR', 150.0, 150.0, 150.0, 'Phone', '', NULL, 'DIV_1', '(2/3)', 0);
            INSERT INTO ZINOUTCOME VALUES (16, 'T11', '1', \(inst3), '2027-03-31', 'A_UOB', NULL, 'C_OTHER', 'MYR_MYR', 150.0, 150.0, 150.0, 'Phone', '', NULL, 'DIV_1', '(3/3)', 0);

            -- Active recurring rule + rule on deleted account (skipped)
            INSERT INTO ZREPEATTRANSACTION VALUES (1, 'R1', 1, 1, 23.99, 'A_CIMB', 'C_OTHER', 'MYR_MYR', 'Cloud', '', \(nextRepeatMs), 0, 0);
            INSERT INTO ZREPEATTRANSACTION VALUES (2, 'R_DEL', 1, 1, 10.00, 'A_OLD', 'C_OTHER', 'MYR_MYR', 'OldSub', '', \(nextRepeatMs), 0, 0);
            """
            try writeSQLite(at: fileURL, sql: sql)

            #expect(try MoneyManagerImporter.hasSQLiteMagicBytes(at: fileURL))

            let directLedger = try MoneyManagerImporter.importBackup(from: fileURL, asOf: asOf, calendar: cal)
            #expect(directLedger.currencyCode == "MYR")
            // MYR_SGD (3.50) must win over USD_SGD (1.35)
            #expect(directLedger.exchangeRates["SGD"] == 3.50)
            #expect(directLedger.exchangeRates["USD"] == 4.40)

            // Unreferenced deleted account A_UNUSED_DEL must not be imported
            #expect(directLedger.accounts.count == 6)
            #expect(!directLedger.accounts.contains(where: { $0.name == "Unused Old" }))

            let cimb = try #require(directLedger.accounts.first(where: { $0.name == "CIMB" }))
            let card = try #require(directLedger.accounts.first(where: { $0.name == "UOB One" }))
            let loan = try #require(directLedger.accounts.first(where: { $0.name == "Saga" }))
            let savings = try #require(directLedger.accounts.first(where: { $0.name == "Emergency" }))
            let sgd = try #require(directLedger.accounts.first(where: { $0.name == "SGD Cash" }))
            let oldAcct = try #require(directLedger.accounts.first(where: { $0.name == "Old Bank" }))

            // ZTRANSFEREXPENSE & ZISREFLECT mapping
            #expect(cimb.countTransfersAsExpense == false) // bank does not support transfer-as-expense
            #expect(cimb.includeInTotals == true)
            #expect(loan.countTransfersAsExpense == true)
            #expect(loan.includeInTotals == false)
            #expect(loan.effectiveTransferExpenseCategory == "Bills")
            #expect(savings.countTransfersAsExpense == true)
            #expect(savings.effectiveTransferExpenseCategory == "Other")
            #expect(oldAcct.isDeleted == true)

            // Deleted category excluded from active category picker, but preserved on historical tx
            #expect(!directLedger.categories.contains(where: { $0.name == "LegacyCat" }))
            let oldPurchase = try #require(directLedger.purchases.first(where: { $0.accountID == oldAcct.id }))
            #expect(oldPurchase.category == "LegacyCat")

            // Cross-currency expense metadata
            let fxExp = try #require(directLedger.purchases.first(where: { $0.title == "Cloud Tool" }))
            #expect(fxExp.originalCurrency == "USD")
            #expect(fxExp.originalTotal == 1_000)

            // Negative expense flipped to income Refund
            let cashback = try #require(directLedger.purchases.first(where: { $0.title == "Cashback" }))
            #expect(cashback.kind == .income)
            #expect(cashback.category == "Refund")
            #expect(cashback.total == 2_500)

            // Tags normalized; deleted & system_ tags excluded
            let lunch = try #require(directLedger.purchases.first(where: { $0.title == "Nasi Lemak · Office" }))
            #expect(lunch.tags == ["Work"])
            #expect(lunch.category == "Food/Lunch")

            // Exact cent balances:
            // CIMB: +100 (type 7) + 5000 - 120 - 44 + 25 - 700 - 350 = +3911.00 (391_100 cents)
            #expect(directLedger.cashFlowBalance(for: cimb.id) == 391_100)
            // Saga: -30000 (type 8) + 700 = -29300.00 (-2_930_000 cents)
            #expect(directLedger.cashFlowBalance(for: loan.id) == -2_930_000)
            // SGD Cash: +100.00 SGD
            #expect(directLedger.cashFlowBalance(for: sgd.id) == 10_000)
            // UOB One: past 1/3 (-150.00) only; 2/3 & 3/3 converted into schedule
            #expect(directLedger.cashFlowBalance(for: card.id) == -15_000)
            #expect(directLedger.heldInstallmentAmount(for: card.id) == 30_000)

            // Schedules: 1 installment (anchorDay == 31, 1/3 completed) + 1 active recurring rule
            #expect(directLedger.schedules.count == 2)
            let inst = try #require(directLedger.schedules.first(where: { $0.scheduleType == .installment }))
            #expect(inst.totalInstallments == 3)
            #expect(inst.completedInstallments == 1)
            #expect(inst.anchorDay == 31)
            #expect(inst.amount == 15_000)

            // Round-trip through LedgerBackup.prepareRestore & applyRestore preserving existing receipts
            let prepared = try LedgerBackup.prepareRestore(from: fileURL)
            defer { prepared.cleanup() }
            #expect(prepared.format == .mmbak)
            #expect(prepared.confirmationMessage().contains("Money Manager backup"))

            let receiptsRoot = dir.appendingPathComponent("docs", isDirectory: true)
            let receiptFile = receiptsRoot.appendingPathComponent("Receipts/2027/01/keep.jpg")
            try FileManager.default.createDirectory(at: receiptFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("receipt".utf8).write(to: receiptFile)

            let session = try LedgerSession(
                store: LocalPurchaseStore(url: dir.appendingPathComponent("ledger.json")),
                initial: Ledger(accounts: [Account(name: "Old", kind: .cash)])
            )
            try LedgerBackup.applyRestore(prepared, into: session, receiptsRootDirectory: receiptsRoot)
            #expect(session.ledger.accounts.count == 6)
            #expect(try Data(contentsOf: receiptFile) == Data("receipt".utf8))
        }
    }

    @Test("Deduplicates duplicate active account names and aliases duplicate active parent categories")
    func duplicateAccountsAndCategories() throws {
        try withTempDir { dir in
            let fileURL = dir.appendingPathComponent("dups.mmbak")
            let d = utcDate(2027, 1, 10).timeIntervalSinceReferenceDate
            let sql = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Checking', '1', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZASSET VALUES (2, 'A2', 'checking', '1', 'MYR_MYR', 0, 2, 0, 0);
            INSERT INTO ZCATEGORY VALUES (1, 'C_F1', '0', 'Food', 1, 0, 1);
            INSERT INTO ZCATEGORY VALUES (2, 'C_F2', '0', 'food', 1, 0, 2);
            INSERT INTO ZCATEGORY VALUES (3, 'C_S1', 'C_F1', 'Breakfast', 1, 0, 3);
            INSERT INTO ZCATEGORY VALUES (4, 'C_S2', 'C_F2', 'Dinner', 1, 0, 4);
            INSERT INTO ZINOUTCOME VALUES (1, 'T1', '0', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 100.0, 100.0, 100.0, 'In 1', '', NULL, NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (2, 'T2', '0', \(d), '2027-01-10', 'A2', NULL, NULL, 'MYR_MYR', 200.0, 200.0, 200.0, 'In 2', '', NULL, NULL, NULL, 0);
            """
            try writeSQLite(at: fileURL, sql: sql)

            let ledger = try MoneyManagerImporter.importBackup(from: fileURL)
            let names = Set(ledger.accounts.map(\.name))
            #expect(names == ["Checking", "checking 2"])
            let first = try #require(ledger.accounts.first(where: { $0.name == "Checking" }))
            let second = try #require(ledger.accounts.first(where: { $0.name == "checking 2" }))
            #expect(ledger.cashFlowBalance(for: first.id) == 10_000)
            #expect(ledger.cashFlowBalance(for: second.id) == 20_000)

            let foodGroups = ledger.categories.filter { $0.kind == .expense && $0.name.caseInsensitiveCompare("Food") == .orderedSame }
            #expect(foodGroups.count == 1)
            #expect(foodGroups[0].subcategories == ["Breakfast", "Dinner"])
        }
    }

    @Test("Pairs mutual-UID and timestamp-fallback transfers accurately and rejects unmatched transfers")
    func transferPairingMutualUIDAndFallback() throws {
        try withTempDir { dir in
            let validURL = dir.appendingPathComponent("transfers.mmbak")
            let t1 = utcDate(2027, 1, 10, hour: 9).timeIntervalSinceReferenceDate
            let t2 = utcDate(2027, 1, 10, hour: 10).timeIntervalSinceReferenceDate
            let validSQL = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Bank A', '1', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZASSET VALUES (2, 'A2', 'Bank B', '1', 'MYR_MYR', 0, 2, 0, 0);
            -- Mutual UID pair: OUT1.ZTXUIDTRANS == IN1.ZUID
            INSERT INTO ZINOUTCOME VALUES (1, 'OUT1', '3', \(t1), '2027-01-10', 'A1', 'A2', NULL, 'MYR_MYR', 50.0, 50.0, 50.0, 'Mutual', '', 'IN1', NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (2, 'IN1', '4', \(t1), '2027-01-10', 'A2', 'A1', NULL, 'MYR_MYR', 50.0, 50.0, 50.0, 'Mutual', '', 'OUT1', NULL, NULL, 0);
            -- Timestamp fallback pair: ZTXUIDTRANS is '0'
            INSERT INTO ZINOUTCOME VALUES (3, 'OUT2', '3', \(t2), '2027-01-10', 'A1', 'A2', NULL, 'MYR_MYR', 75.0, 75.0, 75.0, 'Fallback', '', '0', NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (4, 'IN2', '4', \(t2), '2027-01-10', 'A2', 'A1', NULL, 'MYR_MYR', 75.0, 75.0, 75.0, 'Fallback', '', '0', NULL, NULL, 0);
            """
            try writeSQLite(at: validURL, sql: validSQL)

            let ledger = try MoneyManagerImporter.importBackup(from: validURL)
            #expect(ledger.purchases.count == 2)
            let bankA = try #require(ledger.accounts.first(where: { $0.name == "Bank A" }))
            let bankB = try #require(ledger.accounts.first(where: { $0.name == "Bank B" }))
            #expect(ledger.cashFlowBalance(for: bankA.id) == -12_500)
            #expect(ledger.cashFlowBalance(for: bankB.id) == 12_500)

            // Unmatched transfer-out must fail
            let unmatchedURL = dir.appendingPathComponent("unmatched.mmbak")
            let unmatchedSQL = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Bank A', '1', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZASSET VALUES (2, 'A2', 'Bank B', '1', 'MYR_MYR', 0, 2, 0, 0);
            INSERT INTO ZINOUTCOME VALUES (1, 'OUT1', '3', \(t1), '2027-01-10', 'A1', 'A2', NULL, 'MYR_MYR', 50.0, 50.0, 50.0, 'Orphan', '', 'MISSING', NULL, NULL, 0);
            """
            try writeSQLite(at: unmatchedURL, sql: unmatchedSQL)
            do {
                _ = try MoneyManagerImporter.importBackup(from: unmatchedURL)
                Issue.record("Expected unmatched transfer rejection")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger = error else {
                    Issue.record("Expected invalidLedger, got \(error)")
                    return
                }
            }
        }
    }

    @Test("Falls through when ZAMOUNTACCOUNT is 0.0 or NULL and rejects cross-currency ambiguity")
    func resolveAccountCentsFallback() throws {
        try withTempDir { dir in
            let okURL = dir.appendingPathComponent("zero-acct.mmbak")
            let d = utcDate(2027, 1, 10).timeIntervalSinceReferenceDate
            let okSQL = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Cash', '11', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZINOUTCOME VALUES (1, 'T1', '0', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 42.50, 0.0, 42.50, 'ZeroAcct', '', NULL, NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (2, 'T2', '1', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 12.50, NULL, NULL, 'NullBoth', '', NULL, NULL, NULL, 0);
            """
            try writeSQLite(at: okURL, sql: okSQL)

            let ledger = try MoneyManagerImporter.importBackup(from: okURL)
            let cash = try #require(ledger.accounts.first)
            #expect(ledger.cashFlowBalance(for: cash.id) == 3_000)

            // Cross-currency NULL ZAMOUNTACCOUNT must fail instead of misapplying FX at 1:1
            let badURL = dir.appendingPathComponent("bad-fx-null.mmbak")
            let badSQL = """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZCURRENCY VALUES (2, 'MYR_SGD', 'SGD', 3.5, 0, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Cash', '11', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZINOUTCOME VALUES (1, 'T1', '1', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_SGD', 35.0, NULL, 10.0, 'Ambiguous', '', NULL, NULL, NULL, 0);
            """
            try writeSQLite(at: badURL, sql: badSQL)
            do {
                _ = try MoneyManagerImporter.importBackup(from: badURL)
                Issue.record("Expected cross-currency NULL ZAMOUNTACCOUNT rejection")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger = error else {
                    Issue.record("Expected invalidLedger, got \(error)")
                    return
                }
            }
        }
    }

    @Test("Rejects unsupported currencies, monetary overflow, opening-balance overflow, corrupt SQLite, and non-SQLite files")
    func rejectsInvalidAndCorruptBackups() throws {
        try withTempDir { dir in
            let d = utcDate(2027, 1, 10).timeIntervalSinceReferenceDate

            // 1. Unsupported 3-letter currency suffix (_KRW) must be preserved and rejected
            let unsupportedCurURL = dir.appendingPathComponent("krw.mmbak")
            try writeSQLite(at: unsupportedCurURL, sql: """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Korea Cash', '11', 'MYR_KRW', 0, 1, 0, 0);
            """)
            do {
                _ = try MoneyManagerImporter.importBackup(from: unsupportedCurURL)
                Issue.record("Expected unsupported currency rejection")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger(let msg) = error, msg.contains("KRW") else {
                    Issue.record("Expected KRW invalidLedger error, got \(error)")
                    return
                }
            }

            // 2. Monetary overflow (1e30) rejected safely without trapping
            let overflowURL = dir.appendingPathComponent("overflow.mmbak")
            try writeSQLite(at: overflowURL, sql: """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Cash', '11', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZINOUTCOME VALUES (1, 'T1', '0', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 1e30, 1e30, 1e30, 'Huge', '', NULL, NULL, NULL, 0);
            """)
            do {
                _ = try MoneyManagerImporter.importBackup(from: overflowURL)
                Issue.record("Expected monetary overflow rejection")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger = error else {
                    Issue.record("Expected invalidLedger, got \(error)")
                    return
                }
            }

            // 3. Int128 opening balance overflow across multiple ZDO_TYPE=7 rows
            let openingOverflowURL = dir.appendingPathComponent("opening-overflow.mmbak")
            try writeSQLite(at: openingOverflowURL, sql: """
            \(Self.baseSchema)
            INSERT INTO ZCURRENCY VALUES (1, 'MYR_MYR', 'MYR', 1.0, 1, 0);
            INSERT INTO ZASSET VALUES (1, 'A1', 'Cash', '11', 'MYR_MYR', 0, 1, 0, 0);
            INSERT INTO ZINOUTCOME VALUES (1, 'T1', '7', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 9000000000.0, 9000000000.0, 9000000000.0, 'Diff 1', '', NULL, NULL, NULL, 0);
            INSERT INTO ZINOUTCOME VALUES (2, 'T2', '7', \(d), '2027-01-10', 'A1', NULL, NULL, 'MYR_MYR', 9000000000.0, 9000000000.0, 9000000000.0, 'Diff 2', '', NULL, NULL, NULL, 0);
            """)
            do {
                _ = try MoneyManagerImporter.importBackup(from: openingOverflowURL)
                Issue.record("Expected opening balance limit rejection")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger = error else {
                    Issue.record("Expected invalidLedger, got \(error)")
                    return
                }
            }

            // 4. Non-SQLite file
            let textURL = dir.appendingPathComponent("not-a-db.mmbak")
            try Data("not sqlite or json".utf8).write(to: textURL)
            #expect(try !MoneyManagerImporter.hasSQLiteMagicBytes(at: textURL))
            #expect(throws: LedgerBackupError.unreadable) {
                _ = try MoneyManagerImporter.importBackup(from: textURL)
            }
            #expect(throws: LedgerBackupError.unreadable) {
                _ = try LedgerBackup.prepareRestore(from: textURL)
            }

            // 5. Corrupt SQLite file (magic bytes followed by garbage)
            let corruptURL = dir.appendingPathComponent("corrupt.mmbak")
            let corruptBytes = Data("SQLite format 3\0".utf8) + Data(repeating: 0xFF, count: 512)
            try corruptBytes.write(to: corruptURL)
            #expect(try MoneyManagerImporter.hasSQLiteMagicBytes(at: corruptURL))
            #expect(throws: LedgerBackupError.unreadable) {
                _ = try LedgerBackup.prepareRestore(from: corruptURL)
            }

            // 6. Valid SQLite database missing Money Manager tables
            let unrelatedDBURL = dir.appendingPathComponent("other.sqlite")
            try writeSQLite(at: unrelatedDBURL, sql: "CREATE TABLE FOO (ID INTEGER PRIMARY KEY);")
            do {
                _ = try LedgerBackup.prepareRestore(from: unrelatedDBURL)
                Issue.record("Expected invalidLedger for non-MM SQLite database")
            } catch let error as LedgerBackupError {
                guard case .invalidLedger = error else {
                    Issue.record("Expected invalidLedger, got \(error)")
                    return
                }
            }
        }
    }
}
