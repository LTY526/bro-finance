import Foundation
import zlib

public enum ZipArchiveError: LocalizedError, Equatable, Sendable {
    case invalidArchive(String)
    case unsupportedCompression(UInt16)
    case encryptedArchiveUnsupported
    case symlinkNotAllowed(String)
    case unsafePath(String)
    case duplicateEntry(String)
    case entryLimitExceeded(Int)
    case sizeLimitExceeded(Int64)
    case checksumMismatch(String)
    case ioError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidArchive(let reason): "Invalid ZIP archive: \(reason)"
        case .unsupportedCompression(let method): "Unsupported ZIP compression method (\(method))."
        case .encryptedArchiveUnsupported: "Encrypted ZIP archives are not supported."
        case .symlinkNotAllowed(let path): "Archive contains a symbolic link that is not allowed: \(path)"
        case .unsafePath(let path): "Archive contains an unsafe path: \(path)"
        case .duplicateEntry(let path): "Archive contains a duplicate entry: \(path)"
        case .entryLimitExceeded(let limit): "Archive exceeds the maximum allowed entry count (\(limit))."
        case .sizeLimitExceeded(let limit): "Archive exceeds the maximum allowed uncompressed size (\(limit / (1024 * 1024)) MB)."
        case .checksumMismatch(let path): "Archive entry failed integrity verification: \(path)"
        case .ioError(let reason): "Archive file operation failed: \(reason)"
        }
    }
}

public struct ZipLimits: Sendable, Equatable {
    public let maxEntries: Int
    public let maxTotalUncompressedBytes: Int64

    public static let `default` = ZipLimits(
        maxEntries: 5_000,
        maxTotalUncompressedBytes: 512 * 1024 * 1024
    )

    public init(maxEntries: Int, maxTotalUncompressedBytes: Int64) {
        self.maxEntries = maxEntries
        self.maxTotalUncompressedBytes = maxTotalUncompressedBytes
    }
}

public enum ZipCompressionMethod: UInt16, Sendable, Equatable {
    case store = 0
    case deflate = 8
}

public enum ZipEntrySource: Sendable {
    case data(Data)
    case file(URL)
}

public struct ZipWriteEntry: Sendable {
    public let path: String
    public let source: ZipEntrySource
    public let compression: ZipCompressionMethod
    public let modifiedAt: Date

    public init(
        path: String,
        source: ZipEntrySource,
        compression: ZipCompressionMethod = .deflate,
        modifiedAt: Date = .now
    ) {
        self.path = path
        self.source = source
        self.compression = compression
        self.modifiedAt = modifiedAt
    }
}

public enum ZipEntryDisposition: Sendable, Equatable {
    case extract
    case skip
    case reject(String)
}

public enum ZipArchive {
    private static let localFileHeaderSignature: UInt32 = 0x0403_4b50
    private static let centralDirectorySignature: UInt32 = 0x0201_4b50
    private static let endOfCentralDirectorySignature: UInt32 = 0x0605_4b50
    private static let utf8Flag: UInt16 = 0x0800
    private static let encryptedFlag: UInt16 = 0x0001
    private static let dataDescriptorFlag: UInt16 = 0x0008
    private static let zip64Sentinel32: UInt32 = 0xFFFF_FFFF
    private static let zip64Sentinel16: UInt16 = 0xFFFF
    private static let chunkSize = 64 * 1024
    private static let maxEOCDSearchWindow = 65_557 // 22-byte EOCD + 65,535-byte max comment

    private struct CentralDirectoryRecord {
        let name: String
        let flags: UInt16
        let method: UInt16
        let crc32: UInt32
        let compressedSize: UInt64
        let uncompressedSize: UInt64
        let localHeaderOffset: UInt64
        let versionMadeBy: UInt16
        let externalAttributes: UInt32

        var isDirectory: Bool {
            name.hasSuffix("/")
        }

        var unixFileType: UInt16? {
            let hostOS = versionMadeBy >> 8
            guard hostOS == 3 || hostOS == 19 else { return nil }
            let mode = UInt16((externalAttributes >> 16) & 0xFFFF)
            let fileType = mode & 0o170_000
            return fileType == 0 ? nil : fileType
        }

        var isSymlink: Bool {
            unixFileType == 0o120_000
        }

        var isDisallowedSpecialFile: Bool {
            guard let fileType = unixFileType else { return false }
            // Allow only regular files (0o100000) and directories (0o040000).
            return fileType != 0o100_000 && fileType != 0o040_000
        }
    }

    private struct WrittenEntryMetadata {
        let pathData: Data
        let method: UInt16
        let dosTime: UInt16
        let dosDate: UInt16
        let crc32: UInt32
        let compressedSize: UInt32
        let uncompressedSize: UInt32
        let localHeaderOffset: UInt32
    }

    /// Returns true if the leading bytes match a standard ZIP signature (local file header, empty archive EOCD, or spanned archive).
    public static func hasZIPMagicBytes(at url: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let prefix = try handle.read(upToCount: 4) ?? Data()
        return hasZIPMagicBytes(prefix)
    }

    public static func hasZIPMagicBytes(_ data: Data) -> Bool {
        guard data.count >= 4 else { return false }
        let b0 = data[data.startIndex]
        let b1 = data[data.index(data.startIndex, offsetBy: 1)]
        let b2 = data[data.index(data.startIndex, offsetBy: 2)]
        let b3 = data[data.index(data.startIndex, offsetBy: 3)]
        guard b0 == 0x50, b1 == 0x4B else { return false }
        return (b2 == 0x03 && b3 == 0x04)
            || (b2 == 0x05 && b3 == 0x06)
            || (b2 == 0x07 && b3 == 0x08)
    }

    // MARK: - Writer

    public static func write(entries: [ZipWriteEntry], to destinationURL: URL) throws {
        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)

        let tempURL = parent.appendingPathComponent(".zip-\(UUID().uuidString).tmp")
        var moved = false
        defer {
            if !moved {
                try? fm.removeItem(at: tempURL)
            }
        }

        guard fm.createFile(atPath: tempURL.path, contents: nil) else {
            throw ZipArchiveError.ioError("Unable to create temporary archive file.")
        }

        let handle = try FileHandle(forWritingTo: tempURL)
        var handleClosed = false
        defer {
            if !handleClosed {
                try? handle.close()
            }
        }

        var seenPaths = Set<String>()
        var metadataList: [WrittenEntryMetadata] = []
        metadataList.reserveCapacity(entries.count)

        for entry in entries {
            try validateArchivePath(entry.path, allowDirectory: false)
            let normalizedKey = entry.path.lowercased()
            guard seenPaths.insert(normalizedKey).inserted else {
                throw ZipArchiveError.duplicateEntry(entry.path)
            }

            let pathData = Data(entry.path.utf8)
            guard pathData.count <= Int(UInt16.max) else {
                throw ZipArchiveError.unsafePath(entry.path)
            }

            let localHeaderOffset64 = try handle.offset()
            guard localHeaderOffset64 <= UInt64(UInt32.max) else {
                throw ZipArchiveError.ioError("Archive exceeds standard 4 GB ZIP limit.")
            }
            let localHeaderOffset = UInt32(localHeaderOffset64)
            let (dosTime, dosDate) = dosDateTime(from: entry.modifiedAt)

            // Reserve space for the 30-byte local file header + filename, then backfill sizes/CRC after streaming payload.
            var placeholderHeader = Data(count: 30)
            placeholderHeader.append(pathData)
            try handle.write(contentsOf: placeholderHeader)

            let payloadStartOffset = try handle.offset()
            let (crc, uncompressedSize, compressedSize, actualMethod) = try writePayload(
                entry: entry,
                to: handle,
                payloadStartOffset: payloadStartOffset
            )

            guard uncompressedSize <= UInt64(UInt32.max), compressedSize <= UInt64(UInt32.max) else {
                throw ZipArchiveError.ioError("Entry exceeds standard 4 GB ZIP limit.")
            }

            let endOfPayloadOffset = try handle.offset()
            var localHeader = Data()
            localHeader.reserveCapacity(30)
            localHeader.appendLittleEndian(localFileHeaderSignature)
            localHeader.appendLittleEndian(UInt16(20)) // version needed to extract (2.0)
            localHeader.appendLittleEndian(utf8Flag)
            localHeader.appendLittleEndian(actualMethod.rawValue)
            localHeader.appendLittleEndian(dosTime)
            localHeader.appendLittleEndian(dosDate)
            localHeader.appendLittleEndian(crc)
            localHeader.appendLittleEndian(UInt32(compressedSize))
            localHeader.appendLittleEndian(UInt32(uncompressedSize))
            localHeader.appendLittleEndian(UInt16(pathData.count))
            localHeader.appendLittleEndian(UInt16(0)) // extra field length

            try handle.seek(toOffset: localHeaderOffset64)
            try handle.write(contentsOf: localHeader)
            try handle.seek(toOffset: endOfPayloadOffset)

            metadataList.append(WrittenEntryMetadata(
                pathData: pathData,
                method: actualMethod.rawValue,
                dosTime: dosTime,
                dosDate: dosDate,
                crc32: crc,
                compressedSize: UInt32(compressedSize),
                uncompressedSize: UInt32(uncompressedSize),
                localHeaderOffset: localHeaderOffset
            ))
        }

        let centralDirectoryOffset64 = try handle.offset()
        guard centralDirectoryOffset64 <= UInt64(UInt32.max), metadataList.count <= Int(UInt16.max) else {
            throw ZipArchiveError.ioError("Archive central directory exceeds standard ZIP limits.")
        }

        var centralDirectory = Data()
        for meta in metadataList {
            centralDirectory.appendLittleEndian(centralDirectorySignature)
            centralDirectory.appendLittleEndian(UInt16((3 << 8) | 20)) // Unix + version 2.0
            centralDirectory.appendLittleEndian(UInt16(20)) // version needed
            centralDirectory.appendLittleEndian(utf8Flag)
            centralDirectory.appendLittleEndian(meta.method)
            centralDirectory.appendLittleEndian(meta.dosTime)
            centralDirectory.appendLittleEndian(meta.dosDate)
            centralDirectory.appendLittleEndian(meta.crc32)
            centralDirectory.appendLittleEndian(meta.compressedSize)
            centralDirectory.appendLittleEndian(meta.uncompressedSize)
            centralDirectory.appendLittleEndian(UInt16(meta.pathData.count))
            centralDirectory.appendLittleEndian(UInt16(0)) // extra length
            centralDirectory.appendLittleEndian(UInt16(0)) // comment length
            centralDirectory.appendLittleEndian(UInt16(0)) // disk number start
            centralDirectory.appendLittleEndian(UInt16(0)) // internal file attributes
            centralDirectory.appendLittleEndian(UInt32(0o100_644 << 16)) // regular file rw-r--r--
            centralDirectory.appendLittleEndian(meta.localHeaderOffset)
            centralDirectory.append(meta.pathData)
        }

        guard centralDirectory.count <= Int(UInt32.max) else {
            throw ZipArchiveError.ioError("Central directory is too large.")
        }

        try handle.write(contentsOf: centralDirectory)

        var eocd = Data()
        eocd.reserveCapacity(22)
        eocd.appendLittleEndian(endOfCentralDirectorySignature)
        eocd.appendLittleEndian(UInt16(0)) // disk number
        eocd.appendLittleEndian(UInt16(0)) // central directory start disk
        eocd.appendLittleEndian(UInt16(metadataList.count))
        eocd.appendLittleEndian(UInt16(metadataList.count))
        eocd.appendLittleEndian(UInt32(centralDirectory.count))
        eocd.appendLittleEndian(UInt32(centralDirectoryOffset64))
        eocd.appendLittleEndian(UInt16(0)) // archive comment length
        try handle.write(contentsOf: eocd)

        try handle.synchronize()
        try handle.close()
        handleClosed = true

        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: destinationURL)
        }
        moved = true
    }

    private static func writePayload(
        entry: ZipWriteEntry,
        to output: FileHandle,
        payloadStartOffset: UInt64
    ) throws -> (crc32: UInt32, uncompressed: UInt64, compressed: UInt64, method: ZipCompressionMethod) {
        switch entry.compression {
        case .store:
            let (crc, size) = try streamStore(source: entry.source, to: output)
            return (crc, size, size, .store)
        case .deflate:
            let (crc, uncompressed, compressed) = try streamDeflate(source: entry.source, to: output)
            // Fall back to STORE if DEFLATE did not save space (e.g. tiny or incompressible payload).
            if compressed >= uncompressed {
                try output.truncate(atOffset: payloadStartOffset)
                try output.seek(toOffset: payloadStartOffset)
                let (storeCRC, storeSize) = try streamStore(source: entry.source, to: output)
                return (storeCRC, storeSize, storeSize, .store)
            }
            return (crc, uncompressed, compressed, .deflate)
        }
    }

    private static func streamStore(source: ZipEntrySource, to output: FileHandle) throws -> (UInt32, UInt64) {
        var crc: uLong = zlib.crc32(0, nil, 0)
        var total: UInt64 = 0

        try forEachChunk(in: source) { chunk in
            crc = updateCRC32(crc, with: chunk)
            total += UInt64(chunk.count)
            try output.write(contentsOf: chunk)
        }

        return (UInt32(truncatingIfNeeded: crc), total)
    }

    private static func streamDeflate(source: ZipEntrySource, to output: FileHandle) throws -> (UInt32, UInt64, UInt64) {
        var stream = z_stream()
        let initStatus = deflateInit2_(
            &stream,
            Z_DEFAULT_COMPRESSION,
            Z_DEFLATED,
            -MAX_WBITS, // raw deflate stream (no zlib header/trailer)
            8,
            Z_DEFAULT_STRATEGY,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw ZipArchiveError.ioError("Failed to initialize zlib deflate (\(initStatus)).")
        }
        defer { deflateEnd(&stream) }

        var crc: uLong = zlib.crc32(0, nil, 0)
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var outBuffer = [UInt8](repeating: 0, count: chunkSize)

        try forEachChunk(in: source) { chunk in
            crc = updateCRC32(crc, with: chunk)
            totalIn += UInt64(chunk.count)
            try chunk.withUnsafeBytes { rawInput in
                guard let base = rawInput.bindMemory(to: Bytef.self).baseAddress else { return }
                stream.next_in = UnsafeMutablePointer(mutating: base)
                stream.avail_in = uInt(chunk.count)

                while stream.avail_in > 0 {
                    let produced = try outBuffer.withUnsafeMutableBytes { rawOutput -> Int in
                        stream.next_out = rawOutput.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(rawOutput.count)
                        let status = deflate(&stream, Z_NO_FLUSH)
                        guard status == Z_OK || status == Z_BUF_ERROR else {
                            throw ZipArchiveError.ioError("zlib deflate failed (\(status)).")
                        }
                        return rawOutput.count - Int(stream.avail_out)
                    }
                    if produced > 0 {
                        totalOut += UInt64(produced)
                        try output.write(contentsOf: Data(outBuffer[0..<produced]))
                    }
                }
            }
        }

        // Flush remaining compressed bytes with Z_FINISH.
        var finishStatus: Int32 = Z_OK
        while finishStatus != Z_STREAM_END {
            stream.next_in = nil
            stream.avail_in = 0
            let produced = try outBuffer.withUnsafeMutableBytes { rawOutput -> Int in
                stream.next_out = rawOutput.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(rawOutput.count)
                finishStatus = deflate(&stream, Z_FINISH)
                guard finishStatus == Z_OK || finishStatus == Z_STREAM_END || finishStatus == Z_BUF_ERROR else {
                    throw ZipArchiveError.ioError("zlib deflate finish failed (\(finishStatus)).")
                }
                return rawOutput.count - Int(stream.avail_out)
            }
            if produced > 0 {
                totalOut += UInt64(produced)
                try output.write(contentsOf: Data(outBuffer[0..<produced]))
            } else if finishStatus == Z_BUF_ERROR {
                throw ZipArchiveError.ioError("zlib deflate stalled while finishing stream.")
            }
        }

        return (UInt32(truncatingIfNeeded: crc), totalIn, totalOut)
    }

    private static func forEachChunk(in source: ZipEntrySource, _ body: (Data) throws -> Void) throws {
        switch source {
        case .data(let data):
            if data.isEmpty { return }
            var offset = data.startIndex
            while offset < data.endIndex {
                let end = data.index(offset, offsetBy: chunkSize, limitedBy: data.endIndex) ?? data.endIndex
                try body(data[offset..<end])
                offset = end
            }
        case .file(let url):
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            while true {
                guard let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty else {
                    break
                }
                try body(chunk)
            }
        }
    }

    // MARK: - Reader & Extractor

    /// Extracts entries from a ZIP archive at `archiveURL` into `destinationDirectory`.
    /// Returns the list of extracted archive-relative file paths (excluding skipped metadata and directory entries).
    @discardableResult
    public static func extract(
        from archiveURL: URL,
        to destinationDirectory: URL,
        limits: ZipLimits = .default,
        disposition: (String, Bool) -> ZipEntryDisposition = { _, _ in .extract }
    ) throws -> [String] {
        let fm = FileManager.default
        let resolvedDestRoot = destinationDirectory.standardizedFileURL
        try fm.createDirectory(at: resolvedDestRoot, withIntermediateDirectories: true)

        let handle = try FileHandle(forReadingFrom: archiveURL)
        defer { try? handle.close() }

        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else {
            throw ZipArchiveError.invalidArchive("Archive is truncated.")
        }

        let records = try readCentralDirectory(from: handle, fileSize: fileSize, limits: limits)
        var seenFilePaths = Set<String>()
        var seenDirectoryPaths = Set<String>()
        var seenImplicitDirectoryPaths = Set<String>()
        var cumulativeUncompressed: Int64 = 0
        var extractedPaths: [String] = []

        let rootPrefix = resolvedDestRoot.path.hasSuffix("/") ? resolvedDestRoot.path : resolvedDestRoot.path + "/"

        for record in records {
            if record.isSymlink {
                throw ZipArchiveError.symlinkNotAllowed(record.name)
            }
            if record.isDisallowedSpecialFile {
                throw ZipArchiveError.unsafePath(record.name)
            }
            if (record.flags & encryptedFlag) != 0 {
                throw ZipArchiveError.encryptedArchiveUnsupported
            }

            let decision = disposition(record.name, record.isDirectory)
            switch decision {
            case .skip:
                if record.name.contains("\0") {
                    throw ZipArchiveError.unsafePath(record.name)
                }
                continue
            case .reject(let reason):
                throw ZipArchiveError.unsafePath(reason)
            case .extract:
                break
            }

            try validateArchivePath(record.name, allowDirectory: record.isDirectory)
            let normalizedKey = record.name.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
            let ancestorKeys = ancestorDirectoryKeys(of: normalizedKey)
            if ancestorKeys.contains(where: { seenFilePaths.contains($0) }) {
                throw ZipArchiveError.duplicateEntry(record.name)
            }
            if record.isDirectory {
                guard !seenFilePaths.contains(normalizedKey),
                      seenDirectoryPaths.insert(normalizedKey).inserted else {
                    throw ZipArchiveError.duplicateEntry(record.name)
                }
            } else {
                guard !seenDirectoryPaths.contains(normalizedKey),
                      !seenImplicitDirectoryPaths.contains(normalizedKey),
                      seenFilePaths.insert(normalizedKey).inserted else {
                    throw ZipArchiveError.duplicateEntry(record.name)
                }
                for ancestor in ancestorKeys {
                    seenImplicitDirectoryPaths.insert(ancestor)
                }
            }

            if record.isDirectory {
                guard record.uncompressedSize == 0 else {
                    throw ZipArchiveError.invalidArchive("Directory entry '\(record.name)' declares non-zero size.")
                }
                let trimmed = String(record.name.dropLast())
                if !trimmed.isEmpty {
                    let dirURL = resolvedDestRoot.appendingPathComponent(trimmed, isDirectory: true).standardizedFileURL
                    guard dirURL.path.hasPrefix(rootPrefix) else {
                        throw ZipArchiveError.unsafePath(record.name)
                    }
                    try fm.createDirectory(at: dirURL, withIntermediateDirectories: true)
                }
                continue
            }

            guard record.uncompressedSize <= UInt64(limits.maxTotalUncompressedBytes) else {
                throw ZipArchiveError.sizeLimitExceeded(limits.maxTotalUncompressedBytes)
            }
            if cumulativeUncompressed > limits.maxTotalUncompressedBytes - Int64(record.uncompressedSize) {
                throw ZipArchiveError.sizeLimitExceeded(limits.maxTotalUncompressedBytes)
            }

            let targetURL = resolvedDestRoot.appendingPathComponent(record.name, isDirectory: false).standardizedFileURL
            guard targetURL.path.hasPrefix(rootPrefix) else {
                throw ZipArchiveError.unsafePath(record.name)
            }

            try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let bytesWritten = try extractFileEntry(
                record: record,
                from: handle,
                fileSize: fileSize,
                to: targetURL,
                remainingBudget: limits.maxTotalUncompressedBytes - cumulativeUncompressed,
                maxTotalLimit: limits.maxTotalUncompressedBytes
            )
            cumulativeUncompressed += bytesWritten
            extractedPaths.append(record.name)
        }

        return extractedPaths
    }

    private static func ancestorDirectoryKeys(of normalizedKey: String) -> [String] {
        let components = normalizedKey.split(separator: "/")
        guard components.count > 1 else { return [] }
        var ancestors: [String] = []
        ancestors.reserveCapacity(components.count - 1)
        var current = ""
        for idx in 0..<(components.count - 1) {
            current = current.isEmpty ? String(components[idx]) : current + "/" + components[idx]
            ancestors.append(current)
        }
        return ancestors
    }

    private static func readCentralDirectory(
        from handle: FileHandle,
        fileSize: UInt64,
        limits: ZipLimits
    ) throws -> [CentralDirectoryRecord] {
        let searchLength = Int(min(fileSize, UInt64(maxEOCDSearchWindow)))
        let searchStart = fileSize - UInt64(searchLength)
        try handle.seek(toOffset: searchStart)
        guard let tail = try handle.read(upToCount: searchLength), tail.count == searchLength else {
            throw ZipArchiveError.invalidArchive("Unable to read end of central directory.")
        }

        var eocdIndex: Int?
        var idx = tail.count - 22
        while idx >= 0 {
            if tail.readUInt32LE(at: idx) == endOfCentralDirectorySignature {
                let commentLength = Int(tail.readUInt16LE(at: idx + 20))
                if idx + 22 + commentLength == tail.count {
                    eocdIndex = idx
                    break
                }
            }
            idx -= 1
        }

        guard let eocdPos = eocdIndex else {
            throw ZipArchiveError.invalidArchive("Missing ZIP end of central directory record.")
        }

        let diskNumber = tail.readUInt16LE(at: eocdPos + 4)
        let cdStartDisk = tail.readUInt16LE(at: eocdPos + 6)
        let entriesOnDisk = tail.readUInt16LE(at: eocdPos + 8)
        let totalEntries = tail.readUInt16LE(at: eocdPos + 10)
        let cdSize32 = tail.readUInt32LE(at: eocdPos + 12)
        let cdOffset32 = tail.readUInt32LE(at: eocdPos + 16)

        guard diskNumber == 0, cdStartDisk == 0, entriesOnDisk == totalEntries else {
            throw ZipArchiveError.invalidArchive("Multi-disk ZIP archives are not supported.")
        }
        guard totalEntries != zip64Sentinel16, cdSize32 != zip64Sentinel32, cdOffset32 != zip64Sentinel32 else {
            throw ZipArchiveError.invalidArchive("ZIP64 archives are not supported.")
        }
        guard Int(totalEntries) <= limits.maxEntries else {
            throw ZipArchiveError.entryLimitExceeded(limits.maxEntries)
        }

        let cdOffset = UInt64(cdOffset32)
        let cdSize = UInt64(cdSize32)
        let eocdAbsoluteOffset = searchStart + UInt64(eocdPos)
        guard cdOffset <= eocdAbsoluteOffset, cdSize <= eocdAbsoluteOffset - cdOffset else {
            throw ZipArchiveError.invalidArchive("Central directory bounds are invalid.")
        }
        // Cap central directory buffer to avoid huge corrupt allocations (at most 64 MB).
        guard cdSize <= 64 * 1024 * 1024 else {
            throw ZipArchiveError.invalidArchive("Central directory is unexpectedly large.")
        }

        try handle.seek(toOffset: cdOffset)
        let cdData: Data
        if cdSize == 0 {
            cdData = Data()
        } else {
            guard let readData = try handle.read(upToCount: Int(cdSize)), UInt64(readData.count) == cdSize else {
                throw ZipArchiveError.invalidArchive("Unable to read central directory.")
            }
            cdData = readData
        }

        var cursor = 0
        var records: [CentralDirectoryRecord] = []
        records.reserveCapacity(Int(totalEntries))

        for _ in 0..<Int(totalEntries) {
            guard cursor + 46 <= cdData.count else {
                throw ZipArchiveError.invalidArchive("Central directory entry is truncated.")
            }
            guard cdData.readUInt32LE(at: cursor) == centralDirectorySignature else {
                throw ZipArchiveError.invalidArchive("Invalid central directory entry signature.")
            }
            let versionMadeBy = cdData.readUInt16LE(at: cursor + 4)
            let flags = cdData.readUInt16LE(at: cursor + 8)
            let method = cdData.readUInt16LE(at: cursor + 10)
            let crc = cdData.readUInt32LE(at: cursor + 16)
            let compressedSize32 = cdData.readUInt32LE(at: cursor + 20)
            let uncompressedSize32 = cdData.readUInt32LE(at: cursor + 24)
            let nameLength = Int(cdData.readUInt16LE(at: cursor + 28))
            let extraLength = Int(cdData.readUInt16LE(at: cursor + 30))
            let commentLength = Int(cdData.readUInt16LE(at: cursor + 32))
            let externalAttributes = cdData.readUInt32LE(at: cursor + 38)
            let localHeaderOffset32 = cdData.readUInt32LE(at: cursor + 42)

            guard compressedSize32 != zip64Sentinel32,
                  uncompressedSize32 != zip64Sentinel32,
                  localHeaderOffset32 != zip64Sentinel32 else {
                throw ZipArchiveError.invalidArchive("ZIP64 entries are not supported.")
            }

            let nameStart = cursor + 46
            let nextCursor = nameStart + nameLength + extraLength + commentLength
            guard nextCursor <= cdData.count else {
                throw ZipArchiveError.invalidArchive("Central directory entry extends past central directory.")
            }

            let nameData = cdData[nameStart..<(nameStart + nameLength)]
            guard let name = String(data: nameData, encoding: .utf8) else {
                throw ZipArchiveError.invalidArchive("Archive entry filename is not valid UTF-8.")
            }

            records.append(CentralDirectoryRecord(
                name: name,
                flags: flags,
                method: method,
                crc32: crc,
                compressedSize: UInt64(compressedSize32),
                uncompressedSize: UInt64(uncompressedSize32),
                localHeaderOffset: UInt64(localHeaderOffset32),
                versionMadeBy: versionMadeBy,
                externalAttributes: externalAttributes
            ))
            cursor = nextCursor
        }

        return records
    }

    private static func extractFileEntry(
        record: CentralDirectoryRecord,
        from archiveHandle: FileHandle,
        fileSize: UInt64,
        to destinationURL: URL,
        remainingBudget: Int64,
        maxTotalLimit: Int64
    ) throws -> Int64 {
        guard record.localHeaderOffset <= fileSize, fileSize - record.localHeaderOffset >= 30 else {
            throw ZipArchiveError.invalidArchive("Local file header offset out of bounds for '\(record.name)'.")
        }
        try archiveHandle.seek(toOffset: record.localHeaderOffset)
        guard let localHeader = try archiveHandle.read(upToCount: 30), localHeader.count == 30 else {
            throw ZipArchiveError.invalidArchive("Truncated local file header for '\(record.name)'.")
        }
        guard localHeader.readUInt32LE(at: 0) == localFileHeaderSignature else {
            throw ZipArchiveError.invalidArchive("Invalid local file header signature for '\(record.name)'.")
        }

        let localFlags = localHeader.readUInt16LE(at: 6)
        if (localFlags & encryptedFlag) != 0 {
            throw ZipArchiveError.encryptedArchiveUnsupported
        }
        let localMethod = localHeader.readUInt16LE(at: 8)
        guard localMethod == record.method else {
            throw ZipArchiveError.invalidArchive("Mismatched compression method for '\(record.name)'.")
        }

        let localNameLength = UInt64(localHeader.readUInt16LE(at: 26))
        let localExtraLength = UInt64(localHeader.readUInt16LE(at: 28))
        let dataStart = record.localHeaderOffset + 30 + localNameLength + localExtraLength
        guard dataStart <= fileSize, record.compressedSize <= fileSize - dataStart else {
            throw ZipArchiveError.invalidArchive("Compressed payload out of bounds for '\(record.name)'.")
        }

        // If no data descriptor bit is set, sanity check that local header does not contradict central directory.
        if (localFlags & dataDescriptorFlag) == 0 && (record.flags & dataDescriptorFlag) == 0 {
            let localCRC = localHeader.readUInt32LE(at: 14)
            let localCompressed = UInt64(localHeader.readUInt32LE(at: 18))
            let localUncompressed = UInt64(localHeader.readUInt32LE(at: 22))
            if localCRC != record.crc32 || localCompressed != record.compressedSize || localUncompressed != record.uncompressedSize {
                throw ZipArchiveError.invalidArchive("Local header metadata disagrees with central directory for '\(record.name)'.")
            }
        }

        guard let method = ZipCompressionMethod(rawValue: record.method) else {
            throw ZipArchiveError.unsupportedCompression(record.method)
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: destinationURL.path) {
            throw ZipArchiveError.duplicateEntry(record.name)
        }
        guard fm.createFile(atPath: destinationURL.path, contents: nil) else {
            throw ZipArchiveError.ioError("Unable to create extracted file for '\(record.name)'.")
        }
        let outputHandle = try FileHandle(forWritingTo: destinationURL)
        defer { try? outputHandle.close() }

        try archiveHandle.seek(toOffset: dataStart)

        let (actualCRC, actualBytes): (UInt32, Int64)
        switch method {
        case .store:
            guard record.compressedSize == record.uncompressedSize else {
                throw ZipArchiveError.invalidArchive("Stored entry size mismatch for '\(record.name)'.")
            }
            (actualCRC, actualBytes) = try extractStored(
                from: archiveHandle,
                byteCount: record.compressedSize,
                to: outputHandle,
                remainingBudget: remainingBudget,
                maxTotalLimit: maxTotalLimit
            )
        case .deflate:
            (actualCRC, actualBytes) = try extractDeflated(
                from: archiveHandle,
                compressedByteCount: record.compressedSize,
                to: outputHandle,
                remainingBudget: remainingBudget,
                maxTotalLimit: maxTotalLimit
            )
        }

        guard UInt64(actualBytes) == record.uncompressedSize else {
            throw ZipArchiveError.invalidArchive("Actual uncompressed size mismatch for '\(record.name)'.")
        }
        guard actualCRC == record.crc32 else {
            throw ZipArchiveError.checksumMismatch(record.name)
        }

        return actualBytes
    }

    private static func extractStored(
        from input: FileHandle,
        byteCount: UInt64,
        to output: FileHandle,
        remainingBudget: Int64,
        maxTotalLimit: Int64
    ) throws -> (UInt32, Int64) {
        var remaining = byteCount
        var crc: uLong = zlib.crc32(0, nil, 0)
        var written: Int64 = 0

        while remaining > 0 {
            let toRead = Int(min(remaining, UInt64(chunkSize)))
            guard let chunk = try input.read(upToCount: toRead), !chunk.isEmpty else {
                throw ZipArchiveError.invalidArchive("Unexpected end of file while reading stored entry.")
            }
            let chunkBytes = Int64(chunk.count)
            guard written <= remainingBudget - chunkBytes else {
                throw ZipArchiveError.sizeLimitExceeded(maxTotalLimit)
            }
            crc = updateCRC32(crc, with: chunk)
            try output.write(contentsOf: chunk)
            written += chunkBytes
            remaining -= UInt64(chunk.count)
        }

        return (UInt32(truncatingIfNeeded: crc), written)
    }

    private static func extractDeflated(
        from input: FileHandle,
        compressedByteCount: UInt64,
        to output: FileHandle,
        remainingBudget: Int64,
        maxTotalLimit: Int64
    ) throws -> (UInt32, Int64) {
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            -MAX_WBITS, // raw deflate stream
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else {
            throw ZipArchiveError.ioError("Failed to initialize zlib inflate (\(initStatus)).")
        }
        defer { inflateEnd(&stream) }

        var remainingIn = compressedByteCount
        var crc: uLong = zlib.crc32(0, nil, 0)
        var totalWritten: Int64 = 0
        var outBuffer = [UInt8](repeating: 0, count: chunkSize)
        var streamEnded = false

        while remainingIn > 0 && !streamEnded {
            let toRead = Int(min(remainingIn, UInt64(chunkSize)))
            guard let chunk = try input.read(upToCount: toRead), !chunk.isEmpty else {
                throw ZipArchiveError.invalidArchive("Unexpected end of file while inflating entry.")
            }
            remainingIn -= UInt64(chunk.count)

            try chunk.withUnsafeBytes { rawInput in
                guard let base = rawInput.bindMemory(to: Bytef.self).baseAddress else { return }
                stream.next_in = UnsafeMutablePointer(mutating: base)
                stream.avail_in = uInt(chunk.count)

                while stream.avail_in > 0 && !streamEnded {
                    let (produced, status) = try outBuffer.withUnsafeMutableBytes { rawOutput -> (Int, Int32) in
                        stream.next_out = rawOutput.bindMemory(to: Bytef.self).baseAddress
                        stream.avail_out = uInt(rawOutput.count)
                        let s = inflate(&stream, Z_NO_FLUSH)
                        guard s == Z_OK || s == Z_STREAM_END || s == Z_BUF_ERROR else {
                            throw ZipArchiveError.invalidArchive("Corrupt compressed data (zlib \(s)).")
                        }
                        return (rawOutput.count - Int(stream.avail_out), s)
                    }
                    if produced > 0 {
                        let producedBytes = Int64(produced)
                        guard totalWritten <= remainingBudget - producedBytes else {
                            throw ZipArchiveError.sizeLimitExceeded(maxTotalLimit)
                        }
                        let dataSlice = Data(outBuffer[0..<produced])
                        crc = updateCRC32(crc, with: dataSlice)
                        try output.write(contentsOf: dataSlice)
                        totalWritten += producedBytes
                    }
                    if status == Z_STREAM_END {
                        streamEnded = true
                    } else if produced == 0 && status == Z_BUF_ERROR {
                        break
                    }
                }
            }
        }

        // Drain any remaining buffered output if stream didn't hit Z_STREAM_END yet (e.g. empty deflated payload).
        while !streamEnded {
            stream.next_in = nil
            stream.avail_in = 0
            let (produced, status) = try outBuffer.withUnsafeMutableBytes { rawOutput -> (Int, Int32) in
                stream.next_out = rawOutput.bindMemory(to: Bytef.self).baseAddress
                stream.avail_out = uInt(rawOutput.count)
                let s = inflate(&stream, Z_FINISH)
                guard s == Z_OK || s == Z_STREAM_END || s == Z_BUF_ERROR else {
                    throw ZipArchiveError.invalidArchive("Corrupt compressed stream tail (zlib \(s)).")
                }
                return (rawOutput.count - Int(stream.avail_out), s)
            }
            if produced > 0 {
                let producedBytes = Int64(produced)
                guard totalWritten <= remainingBudget - producedBytes else {
                    throw ZipArchiveError.sizeLimitExceeded(maxTotalLimit)
                }
                let dataSlice = Data(outBuffer[0..<produced])
                crc = updateCRC32(crc, with: dataSlice)
                try output.write(contentsOf: dataSlice)
                totalWritten += producedBytes
            }
            if status == Z_STREAM_END {
                streamEnded = true
            } else if produced == 0 {
                throw ZipArchiveError.invalidArchive("Truncated deflate stream.")
            }
        }

        return (UInt32(truncatingIfNeeded: crc), totalWritten)
    }

    // MARK: - Path Validation & Helpers

    public static func validateArchivePath(_ path: String, allowDirectory: Bool) throws {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              !path.contains("\0") else {
            throw ZipArchiveError.unsafePath(path)
        }
        let stripped: String
        if path.hasSuffix("/") {
            guard allowDirectory else { throw ZipArchiveError.unsafePath(path) }
            stripped = String(path.dropLast())
            guard !stripped.isEmpty else { throw ZipArchiveError.unsafePath(path) }
        } else {
            stripped = path
        }
        let components = stripped.split(separator: "/", omittingEmptySubsequences: false)
        guard !components.isEmpty else {
            throw ZipArchiveError.unsafePath(path)
        }
        for component in components {
            if component.isEmpty || component == "." || component == ".." {
                throw ZipArchiveError.unsafePath(path)
            }
        }
    }

    private static func updateCRC32(_ crc: uLong, with data: Data) -> uLong {
        guard !data.isEmpty else { return crc }
        return data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return crc }
            return zlib.crc32(crc, base, uInt(data.count))
        }
    }

    private static func dosDateTime(from date: Date) -> (UInt16, UInt16) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = min(max((comps.year ?? 1980) - 1980, 0), 127)
        let month = min(max(comps.month ?? 1, 1), 12)
        let day = min(max(comps.day ?? 1, 1), 31)
        let hour = min(max(comps.hour ?? 0, 0), 23)
        let minute = min(max(comps.minute ?? 0, 0), 59)
        let second = min(max(comps.second ?? 0, 0), 59) / 2
        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }

    func readUInt16LE(at offset: Int) -> UInt16 {
        let i0 = index(startIndex, offsetBy: offset)
        let i1 = index(after: i0)
        return UInt16(self[i0]) | (UInt16(self[i1]) << 8)
    }

    func readUInt32LE(at offset: Int) -> UInt32 {
        let i0 = index(startIndex, offsetBy: offset)
        let i1 = index(after: i0)
        let i2 = index(after: i1)
        let i3 = index(after: i2)
        return UInt32(self[i0])
            | (UInt32(self[i1]) << 8)
            | (UInt32(self[i2]) << 16)
            | (UInt32(self[i3]) << 24)
    }
}
