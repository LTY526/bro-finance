import CryptoKit
import Domain
import Foundation
import SQLite3

public enum MoneyManagerImporter {
    private static let sqliteMagic = Data("SQLite format 3\0".utf8)
    private static let importNamespace = UUID(uuid: (
        0x7F, 0x3B, 0x5C, 0x1A, 0x4B, 0x2E, 0x4F, 0x88,
        0x9C, 0x31, 0x6D, 0x4E, 0x2A, 0x90, 0x1B, 0x52
    ))
    private static let maxFileBytes: Int64 = 128 * 1024 * 1024
    private static let maxUnixSeconds: Double = 253_402_300_799

    private static let assetGroupToKind: [String: AccountKind] = [
        "11": .cash,
        "1": .bank,
        "3": .bank,
        "2": .creditCard,
        "4": .savings,
        "5": .loan,
        "6": .wallet,
        "7": .bank,
        "8": .investment,
        "9": .loan,
        "10": .bank
    ]

    private static let assetGroupNameFallback: [String: AccountKind] = [
        "cash": .cash,
        "accounts": .bank,
        "debit card": .bank,
        "card": .creditCard,
        "credit card": .creditCard,
        "savings": .savings,
        "loan": .loan,
        "top-up/prepaid": .wallet,
        "investments": .investment,
        "overdrafts": .loan
    ]

    private static let defaultIconsByName: [String: String] = [
        "food": "fork.knife",
        "transportation": "car.fill",
        "apparel": "tshirt.fill",
        "health": "heart.fill",
        "home": "house.fill",
        "bills": "doc.text.fill",
        "bill": "doc.text.fill",
        "entertainment": "ticket.fill",
        "software": "laptopcomputer",
        "gift": "gift.fill",
        "other": "square.grid.2x2.fill",
        "salary": "banknote.fill",
        "bonus": "star.circle.fill",
        "allowance": "dollarsign.circle.fill",
        "dividend": "chart.line.uptrend.xyaxis",
        "refund": "arrow.uturn.backward.circle.fill",
        "food delivery": "bag.fill",
        "gadget": "headphones",
        "insurance": "shield.fill",
        "iphone": "iphone",
        "contribution": "heart.circle.fill",
        "tng": "creditcard.fill",
        "rent": "key.fill",
        "payback": "arrow.uturn.backward.circle.fill",
        "bill payback": "arrow.uturn.backward.circle.fill",
        "rebate": "sparkles",
        "borrow": "hand.raised.fill",
        "petty cash": "banknote.fill",
        "japan": "airplane",
        "kl": "building.2.fill",
        "sg": "airplane",
        "household": "house.fill",
        "culture": "book.fill",
        "education": "graduationcap.fill",
        "beauty": "sparkles",
        "social life": "person.2.fill"
    ]

    private static let repeatTypeToCadence: [Int: RecurringSchedule.Cadence] = [
        1: .monthly,
        2: .weekly,
        3: .yearly,
        4: .biweekly,
        5: .quarterly
    ]

    public static func hasSQLiteMagicBytes(at url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let prefix = try handle.read(upToCount: sqliteMagic.count),
              prefix.count == sqliteMagic.count else {
            return false
        }
        return prefix == sqliteMagic
    }

    public static func importBackup(
        from fileURL: URL,
        asOf: Date = .now,
        calendar: Calendar = .current
    ) throws -> Ledger {
        if let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           Int64(size) > maxFileBytes {
            throw LedgerBackupError.archiveLimitExceeded("Money Manager backup exceeds the maximum allowed size (128 MB).")
        }

        let isSQLite: Bool
        do {
            isSQLite = try hasSQLiteMagicBytes(at: fileURL)
        } catch {
            throw LedgerBackupError.unreadable
        }
        guard isSQLite else {
            throw LedgerBackupError.unreadable
        }

        // Copy to a temporary sandbox file so SQLite read-only open works cleanly on Files security-scoped URLs.
        let fm = FileManager.default
        let tempCopy = fm.temporaryDirectory
            .appendingPathComponent("mmbak-import-\(UUID().uuidString).sqlite", isDirectory: false)
        do {
            try fm.copyItem(at: fileURL, to: tempCopy)
        } catch {
            throw LedgerBackupError.unreadable
        }
        defer { try? fm.removeItem(at: tempCopy) }

        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        guard sqlite3_open_v2(tempCopy.path, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw LedgerBackupError.unreadable
        }
        defer { sqlite3_close(db) }

        guard try tableExists("ZASSET", in: db),
              try tableExists("ZINOUTCOME", in: db),
              try tableExists("ZCATEGORY", in: db),
              try tableExists("ZCURRENCY", in: db) else {
            throw LedgerBackupError.invalidLedger("This SQLite file is not a valid Money Manager (.mmbak) backup.")
        }

        // 1. Currencies
        let currencyRows = try query(
            "SELECT ZUID, ZISO, ZRATE, ZISMAINCURRENCY, ZISDEL FROM ZCURRENCY",
            in: db
        )
        var currencyMap: [String: String] = [:]
        var baseCurrency = "MYR"
        var exchangeRates: [String: Double] = [:]
        var baseMatchedRates = Set<String>()
        for row in currencyRows {
            let iso = (row.string(1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard !iso.isEmpty, let uid = row.string(0) else { continue }
            currencyMap[uid] = iso
            if row.isActive(4), row.int(3) == 1 {
                baseCurrency = iso
            }
        }
        guard Ledger.supportedCurrencies.contains(baseCurrency) else {
            throw LedgerBackupError.invalidLedger("Unsupported base currency \(baseCurrency) in Money Manager backup.")
        }
        for row in currencyRows where row.isActive(4) {
            let uid = row.string(0) ?? ""
            let iso = (row.string(1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !iso.isEmpty, iso != baseCurrency, Ledger.supportedCurrencies.contains(iso),
               let rate = row.double(2), rate.isFinite, rate > 0 {
                let matchesBasePrefix = uid.uppercased().hasPrefix("\(baseCurrency)_")
                if matchesBasePrefix {
                    exchangeRates[iso] = rate
                    baseMatchedRates.insert(iso)
                } else if !baseMatchedRates.contains(iso) {
                    exchangeRates[iso] = rate
                }
            }
        }

        // 2. Asset Groups
        var groupNames: [String: String] = [:]
        if try tableExists("ZASSETGROUP", in: db) {
            for row in try query("SELECT ZUID, ZASSETGROUPNAME FROM ZASSETGROUP", in: db) {
                if let uid = row.string(0) {
                    groupNames[uid] = (row.string(1) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        // 3. Transactions & Repeats
        let txRows = try query(
            """
            SELECT Z_PK, ZUID, ZDO_TYPE, ZDATE, ZTXDATESTR, ZASSETUID, ZTOASSETUID,
                   ZCATEGORYUID, ZCURRENCYUID, ZAMOUNT, ZAMOUNTACCOUNT, ZAMOUNTSUB,
                   ZCONTENT, ZMEMO, ZTXUIDTRANS, ZCARDDIVIDEUID, ZCARDDIVIDEMONTHSTR
            FROM ZINOUTCOME
            WHERE ZISDEL IS NULL OR ZISDEL = 0
            ORDER BY ZDATE ASC, Z_PK ASC
            """,
            in: db
        )
        let repeatRows: [SQLRow] = (try tableExists("ZREPEATTRANSACTION", in: db))
            ? try query(
                """
                SELECT Z_PK, ZUID, ZDOTYPE, ZREPEATTYPE, ZAMOUNTSUB, ZASSETUID,
                       ZCATEGORYUID, ZCURRENCYUID, ZPAYEE, ZMEMO, ZNEXTDATE, ZENDDATE
                FROM ZREPEATTRANSACTION
                WHERE ZISDEL IS NULL OR ZISDEL = 0
                ORDER BY Z_PK ASC
                """,
                in: db
            )
            : []

        var referencedAssetUIDs = Set<String>()
        for row in txRows {
            if let a = row.string(5), !a.isEmpty { referencedAssetUIDs.insert(a) }
            if let b = row.string(6), !b.isEmpty { referencedAssetUIDs.insert(b) }
        }
        for row in repeatRows {
            if let a = row.string(5), !a.isEmpty { referencedAssetUIDs.insert(a) }
        }

        // 4. Assets
        let hasTransferExpenseCol = try columnExists("ZTRANSFEREXPENSE", in: "ZASSET", db: db)
        let hasIsReflectCol = try columnExists("ZISREFLECT", in: "ZASSET", db: db)
        let assetSQL = """
        SELECT ZUID, ZNICNAME, ZGROUPUID, ZCURRENCYUID, ZISDEL, ZORDER,
               \(hasTransferExpenseCol ? "ZTRANSFEREXPENSE" : "0"),
               \(hasIsReflectCol ? "ZISREFLECT" : "0")
        FROM ZASSET
        ORDER BY COALESCE(ZISDEL, 0) ASC, ZORDER ASC, Z_PK ASC
        """
        let assetRows = try query(assetSQL, in: db)

        var assetUIDToUUID: [String: UUID] = [:]
        var accountCurrencyByUID: [String: String] = [:]
        var accountActiveByUID: [String: Bool] = [:]
        var accountByUID: [String: Account] = [:]
        var accountOrder: [String] = []
        var usedActiveNames = Set<String>()

        for row in assetRows {
            guard let uid = row.string(0), !uid.isEmpty else { continue }
            guard assetUIDToUUID[uid] == nil else {
                throw LedgerBackupError.invalidLedger("Duplicate account identifier (\(uid)) in Money Manager backup.")
            }
            let active = row.isActive(4)
            if !active && !referencedAssetUIDs.contains(uid) { continue }

            let rawName = (row.string(1) ?? "").precomposedStringWithCanonicalMapping
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var name = rawName.isEmpty ? "Account \(uid.prefix(6))" : rawName
            if active {
                var candidate = name
                var suffix = 2
                while !usedActiveNames.insert(candidate.lowercased()).inserted {
                    candidate = "\(name) \(suffix)"
                    suffix += 1
                }
                name = candidate
            }

            let curCode = parseCurrencyISO(row.string(3), currencyMap: currencyMap, baseCurrency: baseCurrency)
            guard Ledger.supportedCurrencies.contains(curCode) else {
                throw LedgerBackupError.invalidLedger("Unsupported currency \(curCode) on account \(name).")
            }

            let groupUID = row.string(2)
            let kind = mapAccountKind(groupUID: groupUID, groupName: groupUID.flatMap { groupNames[$0] })
            let acctID = makeDeterministicUUID(kind: "account", rawKey: uid)
            let transferAsExpense = kind.supportsTransferAsExpense && (row.int(6) ?? 0) == 1
            let includeInTotals = (row.int(7) ?? 0) == 0

            let account = Account(
                id: acctID,
                name: name,
                kind: kind,
                openingBalance: 0,
                currencyCode: curCode,
                isDeleted: !active,
                isArchived: false,
                displayAtShortcut: active,
                includeInTotals: includeInTotals,
                countTransfersAsExpense: transferAsExpense,
                transferExpenseCategory: transferAsExpense ? kind.defaultTransferExpenseCategory : nil
            )
            assetUIDToUUID[uid] = acctID
            accountCurrencyByUID[uid] = curCode
            accountActiveByUID[uid] = active
            accountByUID[uid] = account
            accountOrder.append(uid)
        }

        if !accountOrder.isEmpty && !accountActiveByUID.values.contains(true) {
            throw LedgerBackupError.invalidLedger("Money Manager backup contains no active accounts.")
        }
        for uid in referencedAssetUIDs where assetUIDToUUID[uid] == nil {
            throw LedgerBackupError.invalidLedger("Transactions reference an unknown Money Manager account (\(uid)).")
        }

        // 5. Categories
        let catRows = try query(
            "SELECT ZUID, ZPUID, ZNAME, ZDOTYPE, ZISDEL, ZORDER FROM ZCATEGORY ORDER BY ZDOTYPE ASC, ZORDER ASC, Z_PK ASC",
            in: db
        )
        struct RawCategory {
            let uid: String
            let parentUID: String?
            let name: String
            let doType: String
            let isActive: Bool
        }
        var rawCats: [RawCategory] = []
        var catByUID: [String: RawCategory] = [:]
        for row in catRows {
            guard let uid = row.string(0), !uid.isEmpty else { continue }
            let raw = RawCategory(
                uid: uid,
                parentUID: row.string(1),
                name: row.string(2) ?? "",
                doType: (row.string(3) ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                isActive: row.isActive(4)
            )
            rawCats.append(raw)
            catByUID[uid] = raw
        }

        func resolveCategoryPath(_ catUID: String?) -> String {
            guard let catUID, let c = catByUID[catUID] else { return Purchase.uncategorizedCategory }
            let leaf = cleanCategorySegment(c.name)
            if let puid = c.parentUID, !puid.isEmpty, puid != "0", let parent = catByUID[puid] {
                let parentName = cleanCategorySegment(parent.name)
                if parentName.caseInsensitiveCompare(leaf) == .orderedSame {
                    return parentName
                }
                return "\(parentName)/\(leaf)"
            }
            return leaf
        }

        var categoryGroups: [CategoryGroupDefinition] = []
        var parentGroupIndexByUID: [String: Int] = [:]
        var groupIndexByKey: [String: Int] = [:]

        for c in rawCats where c.isActive {
            if let puid = c.parentUID, !puid.isEmpty, puid != "0" { continue }
            guard c.doType == "0" || c.doType == "1" else { continue }
            let kind: Purchase.Kind = c.doType == "0" ? .income : .expense
            let name = cleanCategorySegment(c.name)
            let key = "\(kind.rawValue)/\(name.lowercased())"
            if let existingIdx = groupIndexByKey[key] {
                parentGroupIndexByUID[c.uid] = existingIdx
                continue
            }
            let group = CategoryGroupDefinition(
                id: makeDeterministicUUID(kind: "category", rawKey: c.uid),
                kind: kind,
                name: name,
                icon: pickCategoryIcon(name: name, kind: kind),
                subcategories: []
            )
            let idx = categoryGroups.count
            categoryGroups.append(group)
            groupIndexByKey[key] = idx
            parentGroupIndexByUID[c.uid] = idx
        }

        for c in rawCats where c.isActive {
            guard let puid = c.parentUID, let parentIdx = parentGroupIndexByUID[puid] else { continue }
            let sub = cleanCategorySegment(c.name)
            if !categoryGroups[parentIdx].subcategories.contains(where: { $0.caseInsensitiveCompare(sub) == .orderedSame }) {
                var subs = categoryGroups[parentIdx].subcategories
                subs.append(sub)
                categoryGroups[parentIdx] = CategoryGroupDefinition(
                    id: categoryGroups[parentIdx].id,
                    kind: categoryGroups[parentIdx].kind,
                    name: categoryGroups[parentIdx].name,
                    icon: categoryGroups[parentIdx].icon,
                    subcategories: subs
                )
            }
        }

        if !categoryGroups.contains(where: { $0.kind == .expense }) {
            categoryGroups.append(CategoryGroupDefinition(
                id: makeDeterministicUUID(kind: "category", rawKey: "fallback-expense"),
                kind: .expense,
                name: "Other",
                icon: "square.grid.2x2.fill"
            ))
        }
        if !categoryGroups.contains(where: { $0.kind == .income }) {
            categoryGroups.append(CategoryGroupDefinition(
                id: makeDeterministicUUID(kind: "category", rawKey: "fallback-income"),
                kind: .income,
                name: "Other",
                icon: "square.grid.2x2.fill"
            ))
        }

        // 6. Tags
        var txTags: [String: [String]] = [:]
        if try tableExists("ZTAG", in: db), try tableExists("ZTXTAG", in: db) {
            var tagNames: [String: String] = [:]
            for row in try query("SELECT ZUID, ZNAME, ZISDEL FROM ZTAG", in: db) where row.isActive(2) {
                if let uid = row.string(0), !uid.hasPrefix("system_"),
                   let name = row.string(1)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    tagNames[uid] = name
                }
            }
            for row in try query("SELECT ZTXUID, ZTAGUID, ZISDEL FROM ZTXTAG ORDER BY ZORDERSEQ ASC, Z_PK ASC", in: db) where row.isActive(2) {
                if let txUID = row.string(0), let tagUID = row.string(1), let name = tagNames[tagUID] {
                    txTags[txUID, default: []].append(name)
                }
            }
        }

        // Parse transaction rows once with consistent dates & cents
        struct ParsedTx {
            let pk: Int64
            let uid: String
            let doType: String
            let date: Date
            let localDay: Date
            let assetUID: String
            let toAssetUID: String?
            let categoryUID: String?
            let currencyUID: String?
            let rawAmount: Double?
            let rawSubAmount: Double?
            let accountCents: Int64
            let content: String
            let memo: String
            let transUID: String?
            let divideUID: String?
            let divideStr: String?
        }

        let asOfDay = calendar.startOfDay(for: asOf)
        var parsedTxs: [ParsedTx] = []
        parsedTxs.reserveCapacity(txRows.count)

        for row in txRows {
            let pk = row.int64(0) ?? 0
            guard let uid = row.string(1), !uid.isEmpty,
                  let doType = row.string(2)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let assetUID = row.string(5),
                  let acctCur = accountCurrencyByUID[assetUID] else {
                continue
            }
            let date = try coreDataTimestampToDate(zdate: row.double(3), fallbackDateStr: row.string(4), calendar: calendar)
            let localDay = calendar.startOfDay(for: date)
            let txCur = parseCurrencyISO(row.string(8), currencyMap: currencyMap, baseCurrency: acctCur)
            let cents = try resolveAccountCents(
                uid: uid,
                amountAccount: row.double(10),
                amountSub: row.double(11),
                amountBase: row.double(9),
                accountCurrency: acctCur,
                txCurrency: txCur,
                baseCurrency: baseCurrency
            )
            parsedTxs.append(ParsedTx(
                pk: pk,
                uid: uid,
                doType: doType,
                date: date,
                localDay: localDay,
                assetUID: assetUID,
                toAssetUID: row.string(6),
                categoryUID: row.string(7),
                currencyUID: row.string(8),
                rawAmount: row.double(9),
                rawSubAmount: row.double(11),
                accountCents: cents,
                content: (row.string(12) ?? "").precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines),
                memo: (row.string(13) ?? "").precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines),
                transUID: row.string(14)?.trimmingCharacters(in: .whitespacesAndNewlines),
                divideUID: row.string(15)?.trimmingCharacters(in: .whitespacesAndNewlines),
                divideStr: row.string(16)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }

        // 7. Option B: Active future installment series -> RecurringSchedule(.installment)
        var convertedFutureUIDs = Set<String>()
        var schedules: [RecurringSchedule] = []
        var divideGroups: [String: [ParsedTx]] = [:]
        for tx in parsedTxs where (tx.doType == "0" || tx.doType == "1") {
            if let duid = tx.divideUID, !duid.isEmpty, duid != "0" {
                divideGroups[duid, default: []].append(tx)
            }
        }

        for (duid, groupRows) in divideGroups {
            let sorted = groupRows.sorted { ($0.date, $0.pk) < ($1.date, $1.pk) }
            let pastRows = sorted.filter { $0.localDay <= asOfDay }
            let futureRows = sorted.filter { $0.localDay > asOfDay }
            guard let first = futureRows.first else { continue }

            let assetUID = first.assetUID
            guard accountActiveByUID[assetUID] == true,
                  let acctID = assetUIDToUUID[assetUID],
                  let acctCur = accountCurrencyByUID[assetUID] else { continue }

            let uniformAsset = futureRows.allSatisfy { $0.assetUID == assetUID }
            let uniformType = futureRows.allSatisfy { $0.doType == first.doType }
            let uniformCat = futureRows.allSatisfy { $0.categoryUID == first.categoryUID }
            let uniformAmount = futureRows.allSatisfy { $0.accountCents == first.accountCents }
            let uniformCurrency = futureRows.allSatisfy { parseCurrencyISO($0.currencyUID, currencyMap: currencyMap, baseCurrency: acctCur) == acctCur }
            let uniformText = futureRows.allSatisfy { $0.content == first.content && $0.memo == first.memo }
            guard uniformAsset && uniformType && uniformCat && uniformAmount && uniformCurrency && uniformText,
                  (1...Ledger.maxMoneyCents).contains(first.accountCents) else {
                continue
            }

            if let maxPast = pastRows.map(\.localDay).max(), maxPast >= first.localDay {
                continue
            }

            let allDays = sorted.map(\.localDay)
            let anchorDay = allDays.map { calendar.component(.day, from: $0) }.max() ?? calendar.component(.day, from: first.localDay)

            var cadenceOK = true
            var cursor = first.localDay
            for idx in 1..<futureRows.count {
                cursor = RecurringSchedule.nextDate(after: cursor, cadence: .monthly, anchorDay: anchorDay, calendar: calendar)
                if !calendar.isDate(cursor, inSameDayAs: futureRows[idx].localDay) {
                    cadenceOK = false
                    break
                }
            }
            guard cadenceOK else { continue }

            let totalInstallments = pastRows.count + futureRows.count
            let completedInstallments = pastRows.count
            guard totalInstallments >= 2 else { continue }

            let catPath = resolveCategoryPath(first.categoryUID)
            let catLeaf = catPath.split(separator: "/").last.map(String.init) ?? catPath
            let seriesTags = Purchase.normalizeTags(futureRows.flatMap { txTags[$0.uid] ?? [] })
            let schedTitle: String = {
                if !first.content.isEmpty && !first.memo.isEmpty { return "\(first.content) · \(first.memo)" }
                if !first.content.isEmpty { return first.content }
                if !first.memo.isEmpty { return first.memo }
                if let tag = seriesTags.first { return tag }
                return catLeaf
            }()

            let handledKeys = Set(pastRows.map { row -> String in
                let y = calendar.component(.year, from: row.date)
                let m = calendar.component(.month, from: row.date)
                let d = calendar.component(.day, from: row.date)
                return String(format: "%04d-%02d-%02d", y, m, d)
            })

            schedules.append(RecurringSchedule(
                id: makeDeterministicUUID(kind: "installment", rawKey: duid),
                scheduleType: .installment,
                kind: first.doType == "0" ? .income : .expense,
                title: schedTitle,
                category: catPath,
                accountID: acctID,
                amount: first.accountCents,
                cadence: .monthly,
                anchorDay: anchorDay,
                nextDueDate: first.date,
                totalInstallments: totalInstallments,
                completedInstallments: completedInstallments,
                autoPost: false,
                isActive: true,
                handledOccurrenceKeys: handledKeys
            ))
            for r in futureRows { convertedFutureUIDs.insert(r.uid) }
        }

        // 8. Transfer Pairing (ZDO_TYPE 3 & 4)
        let t3Rows = parsedTxs.filter { $0.doType == "3" }
        let t4Rows = parsedTxs.filter { $0.doType == "4" }
        var t4ByUID: [String: ParsedTx] = [:]
        var t4ByTransUID: [String: [ParsedTx]] = [:]
        for r in t4Rows {
            t4ByUID[r.uid] = r
            if let tuid = r.transUID, !tuid.isEmpty, tuid != "0" {
                t4ByTransUID[tuid, default: []].append(r)
            }
        }
        var matchedT4 = Set<String>()
        var transferPairs: [(out: ParsedTx, inc: ParsedTx)] = []

        func isReversed(_ outRow: ParsedTx, _ inRow: ParsedTx) -> Bool {
            inRow.assetUID == outRow.toAssetUID && inRow.toAssetUID == outRow.assetUID
        }

        func finiteAmount(_ value: Double?) -> Double {
            guard let value, value.isFinite else { return 0 }
            return value
        }

        for outRow in t3Rows {
            var match: ParsedTx?
            if let tuid = outRow.transUID, !tuid.isEmpty, tuid != "0" {
                if let direct = t4ByUID[tuid], !matchedT4.contains(direct.uid), isReversed(outRow, direct) {
                    match = direct
                } else if let cands = t4ByTransUID[tuid] {
                    let valid = cands.filter { !matchedT4.contains($0.uid) && isReversed(outRow, $0) }
                    match = valid.first(where: { $0.date == outRow.date }) ?? valid.first
                }
            }
            if match == nil {
                let fallback = t4Rows.filter { !matchedT4.contains($0.uid) && $0.date == outRow.date && isReversed(outRow, $0) }
                let outRaw = finiteAmount(outRow.rawAmount)
                match = fallback.min {
                    abs(finiteAmount($0.rawAmount) - outRaw) < abs(finiteAmount($1.rawAmount) - outRaw)
                }
            }
            guard let inRow = match else {
                throw LedgerBackupError.invalidLedger("Unmatched transfer entry in Money Manager backup.")
            }
            matchedT4.insert(inRow.uid)
            transferPairs.append((outRow, inRow))
        }
        guard matchedT4.count == t4Rows.count else {
            throw LedgerBackupError.invalidLedger("Unmatched transfer-in entry in Money Manager backup.")
        }

        // 9. Expected balances for strict parity check
        var expectedBalanceByID: [UUID: Int128] = [:]
        for tx in parsedTxs where !convertedFutureUIDs.contains(tx.uid) {
            guard let acctID = assetUIDToUUID[tx.assetUID] else { continue }
            switch tx.doType {
            case "0", "4", "7":
                expectedBalanceByID[acctID, default: 0] += Int128(tx.accountCents)
            case "1", "3", "8":
                expectedBalanceByID[acctID, default: 0] -= Int128(tx.accountCents)
            default:
                throw LedgerBackupError.invalidLedger("Unsupported Money Manager transaction type \(tx.doType).")
            }
        }

        // 10. Purchases + Balance Adjustments (accumulated in Int128 to prevent overflow)
        var purchases: [Purchase] = []
        purchases.reserveCapacity(parsedTxs.count)
        var openingAccum: [String: Int128] = [:]

        func buildTitle(content: String, memo: String, fallback: String, divStr: String? = nil) -> String {
            var base: String
            if !content.isEmpty && !memo.isEmpty {
                base = "\(content) · \(memo)"
            } else if !content.isEmpty {
                base = content
            } else if !memo.isEmpty {
                base = memo
            } else {
                base = fallback
            }
            if let d = divStr, !d.isEmpty, !base.contains(d) {
                base = "\(base) \(d)"
            }
            let trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? fallback : trimmed
        }

        for tx in parsedTxs where !convertedFutureUIDs.contains(tx.uid) {
            if tx.doType == "3" || tx.doType == "4" { continue }
            if tx.doType == "7" {
                openingAccum[tx.assetUID, default: 0] += Int128(tx.accountCents)
                continue
            }
            if tx.doType == "8" {
                openingAccum[tx.assetUID, default: 0] -= Int128(tx.accountCents)
                continue
            }
            guard tx.doType == "0" || tx.doType == "1" else { continue }
            guard tx.accountCents != 0 else { continue }
            guard let acctID = assetUIDToUUID[tx.assetUID],
                  let acctCur = accountCurrencyByUID[tx.assetUID] else { continue }

            var kind: Purchase.Kind = tx.doType == "0" ? .income : .expense
            var cents = tx.accountCents
            var catPath = resolveCategoryPath(tx.categoryUID)
            if cents < 0 {
                cents = Int64(clamping: cents.magnitude)
                kind = kind == .expense ? .income : .expense
                catPath = kind == .income ? "Refund" : "Other"
            }
            guard (1...Ledger.maxMoneyCents).contains(cents) else {
                throw LedgerBackupError.invalidLedger("Transaction amount exceeds supported limit.")
            }

            let tags = Purchase.normalizeTags(txTags[tx.uid] ?? [])
            let catLeaf = catPath.split(separator: "/").last.map(String.init) ?? catPath
            let fallbackTitle = (tx.divideStr?.isEmpty == false ? tags.first : nil) ?? catLeaf
            let title = buildTitle(content: tx.content, memo: tx.memo, fallback: fallbackTitle, divStr: tx.divideStr)

            let txCur = parseCurrencyISO(tx.currencyUID, currencyMap: currencyMap, baseCurrency: acctCur)
            var origCurrency: String?
            var origTotal: Int64?
            var fxRate: Double?
            if txCur != acctCur, Ledger.supportedCurrencies.contains(txCur),
               let rawSub = tx.rawSubAmount {
                let subCents = Int64(clamping: (try toCents(rawSub)).magnitude)
                if (1...Ledger.maxMoneyCents).contains(subCents) {
                    let rate = Double(cents) / Double(subCents)
                    if rate.isFinite && rate > 0 {
                        origCurrency = txCur
                        origTotal = subCents
                        fxRate = rate
                    }
                }
            }

            purchases.append(Purchase(
                id: makeDeterministicUUID(kind: "purchase", rawKey: tx.uid),
                kind: kind,
                title: title,
                category: catPath,
                accountID: acctID,
                total: cents,
                date: tx.date,
                originalCurrency: origCurrency,
                originalTotal: origTotal,
                exchangeRate: fxRate,
                tags: tags
            ))
        }

        for pair in transferPairs {
            let srcUID = pair.out.assetUID
            let dstUID = pair.inc.assetUID
            let srcCents = pair.out.accountCents
            let dstCents = pair.inc.accountCents
            if srcCents == 0 && dstCents == 0 { continue }
            guard (1...Ledger.maxMoneyCents).contains(srcCents),
                  (1...Ledger.maxMoneyCents).contains(dstCents),
                  let srcID = assetUIDToUUID[srcUID],
                  let dstID = assetUIDToUUID[dstUID],
                  let srcCur = accountCurrencyByUID[srcUID],
                  let dstCur = accountCurrencyByUID[dstUID] else {
                throw LedgerBackupError.invalidLedger("Invalid transfer amounts in Money Manager backup.")
            }
            if srcUID == dstUID {
                openingAccum[srcUID, default: 0] += Int128(dstCents) - Int128(srcCents)
                continue
            }
            let mergedTags = Purchase.normalizeTags((txTags[pair.out.uid] ?? []) + (txTags[pair.inc.uid] ?? []))
            let content = pair.out.content.isEmpty ? pair.inc.content : pair.out.content
            let memo = pair.out.memo.isEmpty ? pair.inc.memo : pair.out.memo
            let title = buildTitle(content: content, memo: memo, fallback: "Transfer")
            let destTotal: Int64? = (srcCur != dstCur || srcCents != dstCents) ? dstCents : nil

            purchases.append(Purchase(
                id: makeDeterministicUUID(kind: "transfer", rawKey: "\(pair.out.uid):\(pair.inc.uid)"),
                kind: .transfer,
                title: title,
                category: "Transfer",
                accountID: srcID,
                destinationAccountID: dstID,
                total: srcCents,
                date: pair.out.date,
                destinationTotal: destTotal,
                tags: mergedTags
            ))
        }

        purchases.sort { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }

        // 11. Repeating transactions
        for row in repeatRows {
            guard let ruid = row.string(1), !ruid.isEmpty,
                  let assetUID = row.string(5),
                  accountActiveByUID[assetUID] == true,
                  let acctID = assetUIDToUUID[assetUID],
                  let acctCur = accountCurrencyByUID[assetUID] else { continue }
            let rawType = (row.string(2) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard rawType == "0" || rawType == "1" else { continue }
            guard let repeatInt = row.int(3), let cadence = repeatTypeToCadence[repeatInt] else { continue }
            let repeatCur = parseCurrencyISO(row.string(7), currencyMap: currencyMap, baseCurrency: acctCur)
            guard repeatCur == acctCur else { continue }
            guard let rawSub = row.double(4) else { continue }
            let amtCents = try toCents(rawSub)
            guard (1...Ledger.maxMoneyCents).contains(amtCents) else { continue }
            guard let nextDate = parseUnixMillis(row.double(10)) else { continue }
            let anchorDay = calendar.component(.day, from: nextDate)
            let endDate = parseUnixMillis(row.double(11))

            let catPath = resolveCategoryPath(row.string(6))
            let catLeaf = catPath.split(separator: "/").last.map(String.init) ?? catPath
            let payee = (row.string(8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let memo = (row.string(9) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = !payee.isEmpty ? payee : (!memo.isEmpty ? memo : catLeaf)

            schedules.append(RecurringSchedule(
                id: makeDeterministicUUID(kind: "repeat", rawKey: ruid),
                scheduleType: .recurring,
                kind: rawType == "0" ? .income : .expense,
                title: title,
                category: catPath,
                accountID: acctID,
                amount: amtCents,
                cadence: cadence,
                anchorDay: anchorDay,
                nextDueDate: nextDate,
                endDate: endDate,
                autoPost: false,
                isActive: true
            ))
        }

        for (uid, rawOpening) in openingAccum {
            guard rawOpening >= Int128(-Ledger.maxMoneyCents), rawOpening <= Int128(Ledger.maxMoneyCents) else {
                throw LedgerBackupError.invalidLedger("Account opening balance exceeds supported limit.")
            }
            accountByUID[uid]?.openingBalance = Int64(rawOpening)
        }

        let accounts = accountOrder.compactMap { accountByUID[$0] }
        var ledger = Ledger(
            accounts: accounts,
            purchases: purchases,
            schedules: schedules,
            currencyCode: baseCurrency,
            exchangeRates: exchangeRates,
            categories: categoryGroups,
            monthStartDay: 1
        )
        if !exchangeRates.isEmpty || accounts.contains(where: { $0.currencyCode != baseCurrency }) {
            ledger.migrateFromLegacyV2IfNeeded(sourceVersion: 2)
        }
        do {
            try ledger.validate()
        } catch {
            throw LedgerBackupError.invalidLedger(error.localizedDescription)
        }

        // Final strict cent-exact balance parity verification across every imported account
        for account in ledger.accounts {
            let got = Int128(ledger.cashFlowBalance(for: account.id))
            let expected = expectedBalanceByID[account.id, default: 0]
            guard got == expected else {
                throw LedgerBackupError.invalidLedger(
                    "Import integrity check failed for \(account.name): expected \(expected) cents, got \(got) cents."
                )
            }
        }

        return ledger
    }

    // MARK: - Helpers

    private struct SQLRow {
        let values: [SQLValue]

        func string(_ idx: Int) -> String? {
            guard idx < values.count else { return nil }
            switch values[idx] {
            case .text(let s): return s
            case .int(let i): return String(i)
            case .double(let d): return String(d)
            case .null: return nil
            }
        }

        func int(_ idx: Int) -> Int? {
            int64(idx).flatMap { Int(exactly: $0) }
        }

        func int64(_ idx: Int) -> Int64? {
            guard idx < values.count else { return nil }
            switch values[idx] {
            case .int(let i): return i
            case .double(let d):
                guard d.isFinite, d >= Double(Int64.min), d < 9_223_372_036_854_775_808.0 else { return nil }
                return Int64(d)
            case .text(let s): return Int64(s.trimmingCharacters(in: .whitespacesAndNewlines))
            case .null: return nil
            }
        }

        func double(_ idx: Int) -> Double? {
            guard idx < values.count else { return nil }
            switch values[idx] {
            case .double(let d): return d
            case .int(let i): return Double(i)
            case .text(let s): return Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
            case .null: return nil
            }
        }

        func isActive(_ idx: Int) -> Bool {
            (int64(idx) ?? 0) == 0
        }
    }

    private enum SQLValue {
        case null
        case int(Int64)
        case double(Double)
        case text(String)
    }

    private static func query(_ sql: String, in db: OpaquePointer) throws -> [SQLRow] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw LedgerBackupError.unreadable
        }
        defer { sqlite3_finalize(stmt) }
        let colCount = Int(sqlite3_column_count(stmt))
        var rows: [SQLRow] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_ROW {
                var vals: [SQLValue] = []
                vals.reserveCapacity(colCount)
                for col in 0..<colCount {
                    let c = Int32(col)
                    switch sqlite3_column_type(stmt, c) {
                    case SQLITE_INTEGER:
                        vals.append(.int(sqlite3_column_int64(stmt, c)))
                    case SQLITE_FLOAT:
                        vals.append(.double(sqlite3_column_double(stmt, c)))
                    case SQLITE_TEXT:
                        if let ptr = sqlite3_column_text(stmt, c) {
                            vals.append(.text(String(cString: ptr)))
                        } else {
                            vals.append(.null)
                        }
                    default:
                        vals.append(.null)
                    }
                }
                rows.append(SQLRow(values: vals))
            } else if rc == SQLITE_DONE {
                break
            } else {
                throw LedgerBackupError.unreadable
            }
        }
        return rows
    }

    private static func tableExists(_ name: String, in db: OpaquePointer) throws -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?1 LIMIT 1", -1, &stmt, nil) == SQLITE_OK,
              let stmt else {
            throw LedgerBackupError.unreadable
        }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(stmt, 1, name, -1, transient) == SQLITE_OK else {
            throw LedgerBackupError.unreadable
        }
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        throw LedgerBackupError.unreadable
    }

    private static func columnExists(_ column: String, in table: String, db: OpaquePointer) throws -> Bool {
        let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
        let rows = try query("PRAGMA table_info(\"\(escaped)\")", in: db)
        return rows.contains { ($0.string(1) ?? "").caseInsensitiveCompare(column) == .orderedSame }
    }

    private static func makeDeterministicUUID(kind: String, rawKey: String) -> UUID {
        var nsBytes = importNamespace.uuid
        var data = withUnsafeBytes(of: &nsBytes) { Data($0) }
        data.append(contentsOf: "\(kind):\(rawKey)".utf8)
        let digest = Array(Insecure.SHA1.hash(data: data))
        let bytes: uuid_t = (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5],
            (digest[6] & 0x0F) | 0x50, digest[7],
            (digest[8] & 0x3F) | 0x80, digest[9],
            digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]
        )
        return UUID(uuid: bytes)
    }

    private static func toCents(_ value: Double) throws -> Int64 {
        guard value.isFinite else {
            throw LedgerBackupError.invalidLedger("Non-finite monetary value in Money Manager backup.")
        }
        guard let dec = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")),
              !dec.isNaN else {
            throw LedgerBackupError.invalidLedger("Unparseable monetary value in Money Manager backup.")
        }
        var scaled = dec * Decimal(100)
        guard !scaled.isNaN else {
            throw LedgerBackupError.invalidLedger("Monetary value out of range in Money Manager backup.")
        }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        guard !rounded.isNaN,
              rounded >= Decimal(Int64.min),
              rounded <= Decimal(Int64.max) else {
            throw LedgerBackupError.invalidLedger("Monetary value exceeds supported range in Money Manager backup.")
        }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    private static func resolveAccountCents(
        uid: String,
        amountAccount: Double?,
        amountSub: Double?,
        amountBase: Double?,
        accountCurrency: String,
        txCurrency: String,
        baseCurrency: String
    ) throws -> Int64 {
        if let amountAccount {
            let acctCents = try toCents(amountAccount)
            if acctCents != 0 {
                return acctCents
            }
        }
        if let amountSub {
            let subCents = try toCents(amountSub)
            if subCents != 0 {
                guard txCurrency == accountCurrency else {
                    throw LedgerBackupError.invalidLedger("Missing account amount on cross-currency transaction \(uid).")
                }
                return subCents
            }
        }
        if let amountBase {
            let baseCents = try toCents(amountBase)
            if baseCents != 0 {
                guard accountCurrency == baseCurrency else {
                    throw LedgerBackupError.invalidLedger("Missing account amount on non-base transaction \(uid).")
                }
                return baseCents
            }
        }
        return 0
    }

    private static func coreDataTimestampToDate(zdate: Double?, fallbackDateStr: String?, calendar: Calendar) throws -> Date {
        if let zdate {
            guard zdate.isFinite else {
                throw LedgerBackupError.invalidLedger("Invalid timestamp in Money Manager backup.")
            }
            return Date(timeIntervalSinceReferenceDate: zdate)
        }
        if let str = fallbackDateStr, str.count >= 10 {
            let prefix = String(str.prefix(10))
            let parts = prefix.split(separator: "-").compactMap { Int($0) }
            if parts.count == 3,
               let d = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) {
                return d
            }
        }
        return .now
    }

    private static func parseUnixMillis(_ ms: Double?) -> Date? {
        guard let ms, ms.isFinite, ms > 0 else { return nil }
        let seconds = ms / 1000.0
        guard seconds <= maxUnixSeconds else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func parseCurrencyISO(_ zCurrencyUID: String?, currencyMap: [String: String], baseCurrency: String) -> String {
        if let uid = zCurrencyUID {
            if let iso = currencyMap[uid] {
                return iso
            }
            let rawCandidate: Substring? = uid.contains("_")
                ? uid.split(separator: "_", omittingEmptySubsequences: false).last
                : Substring(uid)
            if let suffix = rawCandidate {
                let candidate = String(suffix).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                if candidate.count == 3, candidate.allSatisfy(\.isASCII), candidate.allSatisfy(\.isLetter) {
                    return candidate
                }
            }
        }
        return baseCurrency
    }

    private static func mapAccountKind(groupUID: String?, groupName: String?) -> AccountKind {
        if let groupUID, let kind = assetGroupToKind[groupUID] {
            return kind
        }
        if let groupName, let kind = assetGroupNameFallback[groupName.lowercased()] {
            return kind
        }
        return .bank
    }

    private static func cleanCategorySegment(_ raw: String) -> String {
        let cleaned = raw.precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        if cleaned.isEmpty || Purchase.isUncategorizedCategory(cleaned) {
            return "Other"
        }
        return cleaned
    }

    private static func pickCategoryIcon(name: String, kind: Purchase.Kind) -> String {
        if let icon = defaultIconsByName[name.lowercased()] {
            return icon
        }
        return kind == .income ? "banknote.fill" : "tag.fill"
    }
}
