import Domain
import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import BroFinance

private func makeTempStore() throws -> (ReceiptFileStore, URL) {
    let root = URL.temporaryDirectory.appending(path: "bro-finance-receipt-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return (ReceiptFileStore(rootDirectory: root, isIsolated: true), root)
}

private func makeSolidImage(width: Int, height: Int, color: UIColor = .systemGreen) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
    return renderer.image { context in
        color.setFill()
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
}

private func fixedCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

@Test func receiptFileStoreIsolatesTestLedgerEnvironment() {
    #expect(ReceiptFileStore.isIsolated(environment: [:]) == false)
    #expect(ReceiptFileStore.isIsolated(environment: ["BRO_FINANCE_TEST_LEDGER": "temporary"]) == true)

    let prodRoot = ReceiptFileStore.defaultRootDirectory(environment: [:])
    let documentsRoot = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
    #expect(prodRoot == documentsRoot)

    let runID = UUID().uuidString
    let testRoot = ReceiptFileStore.defaultRootDirectory(environment: ["BRO_FINANCE_TEST_LEDGER": runID])
    #expect(testRoot.path.contains("bro-finance-test-receipts-\(runID)"))
    #expect(testRoot != documentsRoot)

    let store = ReceiptFileStore(environment: ["BRO_FINANCE_TEST_LEDGER": runID])
    #expect(store.isIsolated == true)
    #expect(store.rootDirectory == testRoot)
}

@Test func receiptFileStoreNamingDownscalesPhotosAndCompressesJPEG() throws {
    let (store, root) = try makeTempStore()
    defer { try? FileManager.default.removeItem(at: root) }

    let calendar = fixedCalendar()
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14, minute: 30, second: 22)))
    let id = UUID(uuidString: "A1B2C3D4-1111-2222-3333-444455556666")!

    // Large 4000x3000 image must be downscaled to <= 2048px (2048x1536) and JPEG-encoded.
    let largeImage = makeSolidImage(width: 4000, height: 3000, color: .systemTeal)
    let attachment = try store.saveImage(largeImage, id: id, date: date, calendar: calendar)

    #expect(attachment.relativePath == "Receipts/2026/12/20261215-143022-a1b2c3d4.jpg")
    #expect(attachment.fileName == "20261215-143022-a1b2c3d4.jpg")
    #expect(attachment.mimeType == "image/jpeg")
    #expect(attachment.isPDF == false)
    #expect(attachment.byteSize > 0)
    #expect(store.fileExists(for: attachment) == true)

    let fileURL = try #require(store.url(for: attachment))
    let savedBytes = try Data(contentsOf: fileURL)
    #expect(Int64(savedBytes.count) == attachment.byteSize)
    // JPEG magic bytes FF D8
    #expect(savedBytes.starts(with: [0xFF, 0xD8]))

    let decoded = try #require(UIImage(data: savedBytes))
    let pixelWidth = Int((decoded.size.width * decoded.scale).rounded())
    let pixelHeight = Int((decoded.size.height * decoded.scale).rounded())
    #expect(max(pixelWidth, pixelHeight) <= Int(ReceiptFileStore.maxImageDimension))
    #expect(pixelWidth == 2048)
    #expect(pixelHeight == 1536)

    // Small 600x400 image must NOT be upscaled.
    let smallImage = makeSolidImage(width: 600, height: 400, color: .systemOrange)
    let smallAttachment = try store.saveImage(smallImage, date: date, calendar: calendar)
    let smallURL = try #require(store.url(for: smallAttachment))
    let smallDecoded = try #require(UIImage(data: try Data(contentsOf: smallURL)))
    #expect(Int((smallDecoded.size.width * smallDecoded.scale).rounded()) == 600)
    #expect(Int((smallDecoded.size.height * smallDecoded.scale).rounded()) == 400)
}

@Test func receiptFileStorePreservesRawPDFBytes() throws {
    let (store, root) = try makeTempStore()
    defer { try? FileManager.default.removeItem(at: root) }

    let calendar = fixedCalendar()
    let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 5, hour: 9, minute: 15, second: 4)))
    let rawPDF = Data("%PDF-1.4\n1 0 obj\n<< /Type /Catalog >>\nendobj\n%%EOF\n".utf8)

    let attachment = try store.importFile(
        data: rawPDF,
        suggestedFileName: "Utility-Bill.pdf",
        contentType: .pdf,
        date: date,
        calendar: calendar
    )

    #expect(attachment.relativePath.hasPrefix("Receipts/2026/03/20260305-091504-"))
    #expect(attachment.relativePath.hasSuffix(".pdf"))
    #expect(attachment.fileName == "Utility-Bill.pdf")
    #expect(attachment.mimeType == "application/pdf")
    #expect(attachment.isPDF == true)
    #expect(attachment.byteSize == Int64(rawPDF.count))

    let storedURL = try #require(store.url(for: attachment))
    #expect(try Data(contentsOf: storedURL) == rawPDF)
}

@Test func receiptFileStoreRejectsPathTraversal() throws {
    let (store, root) = try makeTempStore()
    defer { try? FileManager.default.removeItem(at: root) }

    #expect(store.url(for: "../secret.jpg") == nil)
    #expect(store.url(for: "Receipts/../secret.jpg") == nil)
    #expect(store.url(for: "/etc/passwd") == nil)
    #expect(store.url(for: "Documents/Receipts/a.jpg") == nil)
    #expect(store.url(for: "Receipts/2026/12/ok.jpg") != nil)
}

@Test func receiptEditTrackerIsCancelSafeAndDefersDeletionUntilSave() throws {
    let (store, root) = try makeTempStore()
    defer { try? FileManager.default.removeItem(at: root) }

    let existing = try store.saveImage(makeSolidImage(width: 200, height: 200, color: .systemBlue))
    let addedThenKept = try store.saveImage(makeSolidImage(width: 200, height: 200, color: .systemRed))
    let addedThenRemoved = try store.saveImage(makeSolidImage(width: 200, height: 200, color: .systemYellow))

    // Scenario A: Remove existing, add two new, remove one new, then CANCEL.
    // Existing MUST remain on disk; both session-added drafts MUST be deleted.
    var cancelTracker = ReceiptEditTracker(initial: [existing])
    cancelTracker.remove(id: existing.id)
    cancelTracker.append(addedThenKept)
    cancelTracker.append(addedThenRemoved)
    cancelTracker.remove(id: addedThenRemoved.id)

    #expect(store.fileExists(for: existing) == true)
    cancelTracker.cancelEdit(using: store)

    #expect(store.fileExists(for: existing) == true)
    #expect(store.fileExists(for: addedThenKept) == false)
    #expect(store.fileExists(for: addedThenRemoved) == false)

    // Scenario B: Remove existing, add two new, remove one new, then SAVE.
    // Existing and discarded draft MUST be deleted; kept new receipt MUST remain on disk.
    let savedNew = try store.saveImage(makeSolidImage(width: 200, height: 200, color: .systemPurple))
    let discardedDraft = try store.saveImage(makeSolidImage(width: 200, height: 200, color: .systemPink))
    var saveTracker = ReceiptEditTracker(initial: [existing])
    saveTracker.remove(id: existing.id)
    saveTracker.append(savedNew)
    saveTracker.append(discardedDraft)
    saveTracker.remove(id: discardedDraft.id)

    // Before commitSave, existing is still intact on disk.
    #expect(store.fileExists(for: existing) == true)
    saveTracker.commitSave(using: store)

    #expect(saveTracker.attachments == [savedNew])
    #expect(store.fileExists(for: existing) == false)
    #expect(store.fileExists(for: discardedDraft) == false)
    #expect(store.fileExists(for: savedNew) == true)
}

@Test func receiptFileStoreMissingDetectionClearResetAndMonthGrouping() throws {
    let (store, root) = try makeTempStore()
    defer { try? FileManager.default.removeItem(at: root) }

    let calendar = fixedCalendar()
    let novDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12)))
    let decDate = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 18)))

    let novReceipt = try store.saveImage(makeSolidImage(width: 300, height: 300), date: novDate, calendar: calendar)
    let decReceipt = try store.savePDFData(Data("%PDF-1.4\n%%EOF\n".utf8), preferredName: "Dec.pdf", date: decDate, calendar: calendar)

    let accountID = UUID()
    let p1 = Purchase(title: "Nov Lunch", category: "Food", accountID: accountID, total: 1500, date: novDate, receipts: [novReceipt])
    let p2 = Purchase(title: "Dec Flight", category: "Travel", accountID: accountID, total: 45000, date: decDate, receipts: [decReceipt])

    let groups = ReceiptsGalleryView.groupedEntries(from: [p1, p2], calendar: calendar)
    #expect(groups.map(\.monthKey) == ["2026 / 12", "2026 / 11"])
    #expect(groups[0].entries.map(\.attachment.id) == [decReceipt.id])
    #expect(groups[1].entries.map(\.attachment.id) == [novReceipt.id])

    let initialSummary = store.storageSummary(for: [p1, p2])
    #expect(initialSummary.attachmentCount == 2)
    #expect(initialSummary.existingCount == 2)
    #expect(initialSummary.missingCount == 0)
    #expect(initialSummary.totalBytes == novReceipt.byteSize + decReceipt.byteSize)

    // Simulate user externally deleting novReceipt in the iOS Files app.
    let novURL = try #require(store.url(for: novReceipt))
    try FileManager.default.removeItem(at: novURL)
    #expect(store.fileExists(for: novReceipt) == false)

    let afterMissing = store.storageSummary(for: [p1, p2])
    #expect(afterMissing.attachmentCount == 2)
    #expect(afterMissing.existingCount == 1)
    #expect(afterMissing.missingCount == 1)
    #expect(afterMissing.totalBytes == decReceipt.byteSize)

    // Clear / Reset deletes all receipt files and directories cleanly.
    store.deleteAllReceipts()
    #expect(store.fileExists(for: decReceipt) == false)
    #expect(store.totalDiskUsageBytes() == 0)
    #expect(FileManager.default.fileExists(atPath: store.receiptsDirectory.path) == false)
}
