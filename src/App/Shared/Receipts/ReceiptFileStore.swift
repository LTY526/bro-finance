import Domain
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum ReceiptFileStoreError: LocalizedError, Equatable {
    case emptyData
    case unsupportedFile
    case invalidImage
    case encodingFailed
    case invalidPath

    var errorDescription: String? {
        switch self {
        case .emptyData: "The selected receipt file is empty."
        case .unsupportedFile: "Only images and PDF files can be attached as receipts."
        case .invalidImage: "Couldn’t read the selected image."
        case .encodingFailed: "Couldn’t compress the receipt image."
        case .invalidPath: "Invalid receipt file path."
        }
    }
}

struct ReceiptStorageSummary: Equatable, Sendable {
    let attachmentCount: Int
    let existingCount: Int
    let missingCount: Int
    let totalBytes: Int64
}

struct ReceiptFileStore: Sendable {
    static let shared = ReceiptFileStore()
    static let filesDisplayPath = "On My iPhone › bro-finance › Receipts"
    static let maxImageDimension: CGFloat = 2048
    static let jpegCompressionQuality: CGFloat = 0.80

    let rootDirectory: URL
    let isIsolated: Bool

    var receiptsDirectory: URL {
        rootDirectory.appending(path: "Receipts", directoryHint: .isDirectory)
    }

    init(rootDirectory: URL, isIsolated: Bool = false) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.isIsolated = isIsolated
    }

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        let isolated = Self.isIsolated(environment: environment)
        let root = Self.defaultRootDirectory(environment: environment)
        self.init(rootDirectory: root, isIsolated: isolated)
    }

    static func isIsolated(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment["BRO_FINANCE_TEST_LEDGER"] != nil
    }

    static func defaultRootDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let rawRunID = environment["BRO_FINANCE_TEST_LEDGER"] {
            let trimmed = rawRunID.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeRunID: String
            if let uuid = UUID(uuidString: trimmed) {
                safeRunID = uuid.uuidString
            } else {
                let cleaned = trimmed.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
                safeRunID = cleaned.isEmpty ? UUID().uuidString : cleaned
            }
            return URL.temporaryDirectory
                .appending(path: "bro-finance-test-receipts-\(safeRunID)", directoryHint: .isDirectory)
                .standardizedFileURL
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].standardizedFileURL
    }

    // MARK: - Path Resolution

    func url(for relativePath: String) -> URL? {
        guard ReceiptAttachment.isValidRelativePath(relativePath) else { return nil }
        let candidate = rootDirectory.appending(path: relativePath).standardizedFileURL
        let rootPrefix = rootDirectory.path.hasSuffix("/") ? rootDirectory.path : rootDirectory.path + "/"
        guard candidate.path.hasPrefix(rootPrefix) else { return nil }
        return candidate
    }

    func url(for attachment: ReceiptAttachment) -> URL? {
        url(for: attachment.relativePath)
    }

    func fileExists(for attachment: ReceiptAttachment) -> Bool {
        guard let fileURL = url(for: attachment) else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    // MARK: - Saving & Importing

    func saveImage(
        _ image: UIImage,
        preferredName: String? = nil,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ReceiptAttachment {
        let jpegData = try Self.downscaledJPEGData(from: image)
        return try writeReceiptData(
            jpegData,
            fileExtension: "jpg",
            mimeType: "image/jpeg",
            preferredName: preferredName,
            id: id,
            date: date,
            calendar: calendar
        )
    }

    func saveImageData(
        _ data: Data,
        preferredName: String? = nil,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ReceiptAttachment {
        guard !data.isEmpty else { throw ReceiptFileStoreError.emptyData }
        guard let image = UIImage(data: data) else { throw ReceiptFileStoreError.invalidImage }
        return try saveImage(image, preferredName: preferredName, id: id, date: date, calendar: calendar)
    }

    func savePDFData(
        _ data: Data,
        preferredName: String? = nil,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ReceiptAttachment {
        guard !data.isEmpty else { throw ReceiptFileStoreError.emptyData }
        return try writeReceiptData(
            data,
            fileExtension: "pdf",
            mimeType: "application/pdf",
            preferredName: preferredName,
            id: id,
            date: date,
            calendar: calendar
        )
    }

    func importFile(
        data: Data,
        suggestedFileName: String,
        contentType: UTType? = nil,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ReceiptAttachment {
        guard !data.isEmpty else { throw ReceiptFileStoreError.emptyData }
        let isPDF = contentType?.conforms(to: .pdf) == true
            || suggestedFileName.lowercased().hasSuffix(".pdf")
            || data.starts(with: Data("%PDF".utf8))
        if isPDF {
            return try savePDFData(data, preferredName: suggestedFileName, id: id, date: date, calendar: calendar)
        }
        if let image = UIImage(data: data) {
            return try saveImage(image, preferredName: suggestedFileName, id: id, date: date, calendar: calendar)
        }
        throw ReceiptFileStoreError.unsupportedFile
    }

    func importFile(
        at sourceURL: URL,
        id: UUID = UUID(),
        date: Date = .now,
        calendar: Calendar = .current
    ) throws -> ReceiptAttachment {
        var coordinatorError: NSError?
        var readResult: Result<Data, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: sourceURL, options: .withoutChanges, error: &coordinatorError) { coordinatedURL in
            readResult = Result { try Data(contentsOf: coordinatedURL) }
        }
        if let coordinatorError { throw coordinatorError }
        guard let readResult else { throw ReceiptFileStoreError.unsupportedFile }
        let data = try readResult.get()
        let contentType = (try? sourceURL.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: sourceURL.pathExtension)
        return try importFile(
            data: data,
            suggestedFileName: sourceURL.lastPathComponent,
            contentType: contentType,
            id: id,
            date: date,
            calendar: calendar
        )
    }

    // MARK: - Deletion & Cleanup

    func delete(_ attachment: ReceiptAttachment) {
        guard let fileURL = url(for: attachment) else { return }
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            try? fm.removeItem(at: fileURL)
        }
        pruneEmptyParentDirectories(startingAt: fileURL.deletingLastPathComponent())
    }

    func delete(_ attachments: [ReceiptAttachment]) {
        for attachment in attachments {
            delete(attachment)
        }
    }

    func deleteAllReceipts() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: receiptsDirectory.path) else { return }
        try? fm.removeItem(at: receiptsDirectory)
    }

    // MARK: - Storage Accounting

    func storageSummary(for purchases: [Purchase]) -> ReceiptStorageSummary {
        let attachments = purchases.flatMap(\.receipts)
        var existingCount = 0
        var missingCount = 0
        var totalBytes: Int64 = 0
        let fm = FileManager.default

        for attachment in attachments {
            if let fileURL = url(for: attachment), fm.fileExists(atPath: fileURL.path) {
                existingCount += 1
                if let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
                    totalBytes += Int64(size)
                } else {
                    totalBytes += attachment.byteSize
                }
            } else {
                missingCount += 1
            }
        }

        return ReceiptStorageSummary(
            attachmentCount: attachments.count,
            existingCount: existingCount,
            missingCount: missingCount,
            totalBytes: totalBytes
        )
    }

    func totalDiskUsageBytes() -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: receiptsDirectory.path),
              let enumerator = fm.enumerator(
                  at: receiptsDirectory,
                  includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true,
                  let size = values.fileSize else { continue }
            total += Int64(size)
        }
        return total
    }

    // MARK: - Helpers

    static func downscaledJPEGData(
        from image: UIImage,
        maxDimension: CGFloat = maxImageDimension,
        quality: CGFloat = jpegCompressionQuality
    ) throws -> Data {
        let pixelWidth = image.size.width * image.scale
        let pixelHeight = image.size.height * image.scale
        guard pixelWidth > 0, pixelHeight > 0 else {
            throw ReceiptFileStoreError.invalidImage
        }

        let longest = max(pixelWidth, pixelHeight)
        let ratio = longest > maxDimension ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (pixelWidth * ratio).rounded()),
            height: max(1, (pixelHeight * ratio).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        format.preferredRange = .standard

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        guard let jpegData = rendered.jpegData(compressionQuality: quality), !jpegData.isEmpty else {
            throw ReceiptFileStoreError.encodingFailed
        }
        return jpegData
    }

    private func writeReceiptData(
        _ data: Data,
        fileExtension: String,
        mimeType: String,
        preferredName: String?,
        id: UUID,
        date: Date,
        calendar: Calendar
    ) throws -> ReceiptAttachment {
        let relativePath = Self.relativePath(for: id, fileExtension: fileExtension, date: date, calendar: calendar)
        guard let destinationURL = url(for: relativePath) else {
            throw ReceiptFileStoreError.invalidPath
        }
        let directory = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: destinationURL, options: [.atomic])

        let storedName = destinationURL.lastPathComponent
        let displayName = Self.sanitizedDisplayFileName(preferredName, fallback: storedName, requiredExtension: fileExtension)
        return ReceiptAttachment(
            id: id,
            relativePath: relativePath,
            fileName: displayName,
            mimeType: mimeType,
            byteSize: Int64(data.count),
            createdAt: date
        )
    }

    static func relativePath(for id: UUID, fileExtension: String, date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = components.year ?? 1970
        let month = components.month ?? 1
        let day = components.day ?? 1
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0
        let second = components.second ?? 0
        let stamp = String(format: "%04d%02d%02d-%02d%02d%02d", year, month, day, hour, minute, second)
        let shortID = String(id.uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(8))
        let ext = fileExtension.lowercased()
        return String(format: "Receipts/%04d/%02d/%@-%@.%@", year, month, stamp, shortID, ext)
    }

    private static func sanitizedDisplayFileName(
        _ preferred: String?,
        fallback: String,
        requiredExtension: String
    ) -> String {
        guard let preferred else { return fallback }
        let lastComponent = URL(fileURLWithPath: preferred).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lastComponent.isEmpty,
              lastComponent != ".",
              lastComponent != "..",
              !lastComponent.contains("/"),
              !lastComponent.contains("\\"),
              !lastComponent.contains("\0") else {
            return fallback
        }
        let stem = URL(fileURLWithPath: lastComponent).deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stem.isEmpty, stem != ".", stem != ".." else { return fallback }
        return "\(stem).\(requiredExtension.lowercased())"
    }

    private func pruneEmptyParentDirectories(startingAt directory: URL) {
        let fm = FileManager.default
        let receiptsRoot = receiptsDirectory.standardizedFileURL.path
        var current = directory.standardizedFileURL

        while current.path != receiptsRoot && current.path.hasPrefix(receiptsRoot + "/") {
            guard fm.fileExists(atPath: current.path) else {
                current = current.deletingLastPathComponent().standardizedFileURL
                continue
            }
            guard let contents = try? fm.contentsOfDirectory(atPath: current.path), contents.isEmpty else {
                break
            }
            try? fm.removeItem(at: current)
            current = current.deletingLastPathComponent().standardizedFileURL
        }
    }
}

/// Manages cancel-safe receipt additions and deferred removals during a create/edit session.
struct ReceiptEditTracker: Sendable, Equatable {
    private let initialIDs: Set<UUID>
    private(set) var attachments: [ReceiptAttachment]
    private(set) var pendingAddedReceipts: [ReceiptAttachment] = []
    private(set) var pendingRemovedReceipts: [ReceiptAttachment] = []

    init(initial: [ReceiptAttachment] = []) {
        self.initialIDs = Set(initial.map(\.id))
        self.attachments = initial
    }

    mutating func append(_ attachment: ReceiptAttachment) {
        guard !attachments.contains(where: { $0.id == attachment.id }) else { return }
        attachments.append(attachment)
        if !initialIDs.contains(attachment.id) {
            pendingAddedReceipts.append(attachment)
        }
    }

    mutating func remove(id: UUID) {
        guard let index = attachments.firstIndex(where: { $0.id == id }) else { return }
        let removed = attachments.remove(at: index)
        if initialIDs.contains(id) {
            if !pendingRemovedReceipts.contains(where: { $0.id == id }) {
                pendingRemovedReceipts.append(removed)
            }
        }
        // Note: if `removed` was added during this session, it remains in `pendingAddedReceipts`
        // so both `commitSave` (which deletes unsaved session drafts) and `cancelEdit` clean it up.
    }

    /// Call ONLY after the ledger mutation commits successfully.
    mutating func commitSave(using store: ReceiptFileStore) {
        let finalIDs = Set(attachments.map(\.id))
        let discardedDrafts = pendingAddedReceipts.filter { !finalIDs.contains($0.id) }
        store.delete(pendingRemovedReceipts + discardedDrafts)
        pendingAddedReceipts.removeAll()
        pendingRemovedReceipts.removeAll()
    }

    /// Call when the user cancels create/edit without saving.
    mutating func cancelEdit(using store: ReceiptFileStore) {
        store.delete(pendingAddedReceipts)
        pendingAddedReceipts.removeAll()
        pendingRemovedReceipts.removeAll()
    }
}
