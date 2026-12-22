import Domain
import Foundation
import PhotosUI
import SwiftUI
import UIKit

private enum ReceiptCaptureSheet: Identifiable {
    case camera
    case scanner
    case files

    var id: String {
        switch self {
        case .camera: "camera"
        case .scanner: "scanner"
        case .files: "files"
        }
    }
}

struct ReceiptsCardView: View {
    let attachments: [ReceiptAttachment]
    @Binding var isImporting: Bool
    var isCancelled: Bool = false
    var compactChip: Bool = false
    var store: ReceiptFileStore = .shared
    var onBeginCapture: (() -> Void)?
    var onAdd: (ReceiptAttachment) -> Void
    var onRemove: (UUID) -> Void

    @State private var activeSheet: ReceiptCaptureSheet?
    @State private var showingPhotosPicker = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var previewing: ReceiptAttachment?
    @State private var importTask: Task<Void, Never>?
    @State private var importToken: UUID?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if compactChip {
                compactChipMenu
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    headerRow

                    if attachments.isEmpty {
                        Text("Attach photos, PDFs, or scanned receipts. Saved in Files.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 4)
                    } else {
                        Divider()
                        ScrollView(.horizontal) {
                            HStack(spacing: 12) {
                                ForEach(attachments) { attachment in
                                    attachmentTile(attachment)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .scrollIndicators(.hidden)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .registrySurface()
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("expense.receipts.card")
            }
        }
        .photosPicker(
            isPresented: $showingPhotosPicker,
            selection: $selectedPhotoItems,
            maxSelectionCount: 5,
            matching: .images
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            let toImport = items
            selectedPhotoItems = []
            importPhotoItems(toImport)
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .camera:
                ReceiptCameraPicker(
                    onImage: { image in
                        activeSheet = nil
                        saveCapturedImages([image])
                    },
                    onCancel: { activeSheet = nil }
                )
                .ignoresSafeArea()
            case .scanner:
                ReceiptDocumentScanner(
                    onScan: { pages in
                        activeSheet = nil
                        saveCapturedImages(pages)
                    },
                    onError: { error in
                        activeSheet = nil
                        presentDeferredError(error.localizedDescription)
                    },
                    onCancel: { activeSheet = nil }
                )
                .ignoresSafeArea()
            case .files:
                ReceiptFileImporter(
                    onPick: { result in
                        activeSheet = nil
                        handlePickedFiles(result)
                    },
                    onCancel: { activeSheet = nil }
                )
                .ignoresSafeArea()
            }
        }
        .sheet(item: $previewing) { attachment in
            ReceiptPreviewSheet(
                attachment: attachment,
                store: store,
                onUnlinkMissing: { onRemove(attachment.id) }
            )
        }
        .alert("Couldn’t attach receipt", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onChange(of: isCancelled) { _, cancelled in
            if cancelled {
                cancelActiveImport()
            }
        }
        .onDisappear {
            cancelActiveImport()
        }
    }

    private func cancelActiveImport() {
        importTask?.cancel()
        importTask = nil
        importToken = nil
        isImporting = false
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "paperclip")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.financeAccent)
                .accessibilityHidden(true)
            Text("Receipts")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.primary)
            if !attachments.isEmpty {
                Text("\(attachments.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.financeAccent)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.financeAccent.opacity(0.14), in: Capsule())
            }
            Spacer()
            if isImporting {
                ProgressView()
                    .controlSize(.small)
            }
            addMenu
        }
        .frame(minHeight: 36)
    }

    private var compactChipMenu: some View {
        let filled = !attachments.isEmpty
        let title = attachments.isEmpty
            ? "Receipt"
            : (attachments.count == 1 ? "1 receipt" : "\(attachments.count) receipts")
        return captureMenu {
            HStack(spacing: 5) {
                if isImporting {
                    ProgressView()
                        .controlSize(.mini)
                } else {
                    Image(systemName: "doc.text")
                        .font(.caption.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(filled ? Color.financeAccent : .secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .frame(minHeight: 32)
            .background(
                Capsule()
                    .fill(filled ? Color.financeAccent.opacity(0.14) : Color.financeCard)
            )
            .overlay(
                Capsule()
                    .stroke(filled ? Color.financeAccent.opacity(0.32) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .accessibilityLabel("Add receipt")
        .accessibilityValue(attachments.isEmpty ? "None attached" : "\(attachments.count) attached")
        .accessibilityIdentifier("expense.receipts.add")
    }

    private func captureMenu<LabelContent: View>(@ViewBuilder label: () -> LabelContent) -> some View {
        let cameraAvailable = ReceiptCaptureCapability.isCameraAvailable
        let scannerSupported = ReceiptCaptureCapability.isDocumentScannerSupported

        return Menu {
            Button {
                guard ReceiptCaptureCapability.isCameraAvailable else { return }
                onBeginCapture?()
                activeSheet = .camera
            } label: {
                Label("Take Photo", systemImage: "camera")
            }
            .disabled(!cameraAvailable)
            .accessibilityIdentifier("receipt.source.camera")

            Button {
                onBeginCapture?()
                showingPhotosPicker = true
            } label: {
                Label("Choose from Photos", systemImage: "photo.on.rectangle")
            }
            .accessibilityIdentifier("receipt.source.photos")

            Button {
                onBeginCapture?()
                activeSheet = .files
            } label: {
                Label("Choose from Files", systemImage: "folder")
            }
            .accessibilityIdentifier("receipt.source.files")

            Button {
                guard ReceiptCaptureCapability.isDocumentScannerSupported else { return }
                onBeginCapture?()
                activeSheet = .scanner
            } label: {
                Label("Scan Document", systemImage: "doc.viewfinder")
            }
            .disabled(!scannerSupported)
            .accessibilityIdentifier("receipt.source.scan")
        } label: {
            label()
        }
        .disabled(isImporting)
    }

    private var addMenu: some View {
        captureMenu {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                Text("Add")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.financeAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.financeAccent.opacity(0.12), in: Capsule())
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Add receipt")
        .accessibilityIdentifier("expense.receipts.add")
    }

    private func attachmentTile(_ attachment: ReceiptAttachment) -> some View {
        let missing = !store.fileExists(for: attachment)
        return VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .topTrailing) {
                Button {
                    onBeginCapture?()
                    previewing = attachment
                } label: {
                    ReceiptThumbnailView(attachment: attachment, store: store, size: 74)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("expense.receipt.item.\(attachment.id.uuidString)")

                Button {
                    onRemove(attachment.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.black.opacity(0.7))
                        .background(Circle().fill(Color.clear))
                }
                .buttonStyle(.plain)
                .offset(x: 6, y: -6)
                .accessibilityLabel("Remove \(attachment.fileName)")
                .accessibilityIdentifier("expense.receipt.remove.\(attachment.id.uuidString)")
            }
            .padding(.top, 6)
            .padding(.trailing, 6)

            Text(missing ? "Missing in Files" : attachment.fileName)
                .font(.caption2.weight(missing ? .semibold : .medium))
                .foregroundStyle(missing ? .orange : .primary)
                .lineLimit(1)
                .frame(width: 74, alignment: .leading)

            Text(ByteCountFormatter.string(fromByteCount: attachment.byteSize, countStyle: .file))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func saveCapturedImages(_ images: [UIImage]) {
        guard !images.isEmpty, !isCancelled else { return }
        importTask?.cancel()
        let token = UUID()
        importToken = token
        isImporting = true
        let store = self.store
        importTask = Task {
            defer {
                if importToken == token {
                    isImporting = false
                    importTask = nil
                    importToken = nil
                }
            }
            var firstError: String?
            for image in images {
                guard !Task.isCancelled && !isCancelled else { break }
                let result = await Task.detached(priority: .userInitiated) {
                    Result { try store.saveImage(image) }
                }.value
                switch result {
                case .success(let attachment):
                    if Task.isCancelled || isCancelled {
                        store.delete(attachment)
                        return
                    }
                    onAdd(attachment)
                case .failure(let error):
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            if !Task.isCancelled, !isCancelled, let firstError {
                presentDeferredError(firstError)
            }
        }
    }

    private func importPhotoItems(_ items: [PhotosPickerItem]) {
        guard !isCancelled else { return }
        importTask?.cancel()
        let token = UUID()
        importToken = token
        isImporting = true
        let store = self.store
        importTask = Task {
            defer {
                if importToken == token {
                    isImporting = false
                    importTask = nil
                    importToken = nil
                }
            }
            var firstError: String?
            for item in items {
                guard !Task.isCancelled && !isCancelled else { break }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else {
                        throw ReceiptFileStoreError.invalidImage
                    }
                    guard !Task.isCancelled && !isCancelled else { break }
                    let attachment = try await Task.detached(priority: .userInitiated) {
                        try store.saveImageData(data)
                    }.value
                    if Task.isCancelled || isCancelled {
                        store.delete(attachment)
                        return
                    }
                    onAdd(attachment)
                } catch is CancellationError {
                    break
                } catch {
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            if !Task.isCancelled, !isCancelled, let firstError {
                errorMessage = firstError
            }
        }
    }

    private func handlePickedFiles(_ result: Result<[PickedReceiptFile], any Error>) {
        switch result {
        case .success(let files):
            guard !files.isEmpty, !isCancelled else { return }
            importTask?.cancel()
            let token = UUID()
            importToken = token
            isImporting = true
            let store = self.store
            importTask = Task {
                defer {
                    if importToken == token {
                        isImporting = false
                        importTask = nil
                        importToken = nil
                    }
                }
                var firstError: String?
                for file in files {
                    guard !Task.isCancelled && !isCancelled else { break }
                    do {
                        let attachment = try await Task.detached(priority: .userInitiated) {
                            try store.importFile(
                                data: file.data,
                                suggestedFileName: file.fileName,
                                contentType: file.contentType
                            )
                        }.value
                        if Task.isCancelled || isCancelled {
                            store.delete(attachment)
                            return
                        }
                        onAdd(attachment)
                    } catch {
                        if firstError == nil { firstError = error.localizedDescription }
                    }
                }
                if !Task.isCancelled, !isCancelled, let firstError {
                    presentDeferredError(firstError)
                }
            }
        case .failure(let error):
            presentDeferredError(error.localizedDescription)
        }
    }

    private func presentDeferredError(_ message: String) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            errorMessage = message
        }
    }
}

struct PurchaseDetailReceiptsSection: View {
    let receipts: [ReceiptAttachment]
    var store: ReceiptFileStore = .shared
    var onSelect: (ReceiptAttachment) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let missingCount = receipts.filter { !store.fileExists(for: $0) }.count
        let missingFooter: String? = missingCount > 0
            ? "\(missingCount) \(missingCount == 1 ? "file is" : "files are") missing in Files. Tap a missing receipt to unlink it."
            : nil

        EditorialCardContainer(
            title: receipts.count == 1 ? "RECEIPT" : "RECEIPTS (\(receipts.count))",
            trailing: "Tap to preview",
            footer: missingFooter
        ) {
            VStack(spacing: EditorialLayoutMetrics.insetRowSpacing) {
                ForEach(receipts) { attachment in
                    let missing = !store.fileExists(for: attachment)
                    Button {
                        onSelect(attachment)
                    } label: {
                        HStack(spacing: 12) {
                            ReceiptThumbnailView(attachment: attachment, store: store, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(missing ? "Missing in Files" : attachment.fileName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(missing ? .orange : .primary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                                Text("\(ByteCountFormatter.string(fromByteCount: attachment.byteSize, countStyle: .file)) · \(missing ? "Tap to unlink" : "Saved in Files")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            }
                            Spacer(minLength: 8)
                            Text(missing ? "Unlink" : "Preview")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(missing ? .orange : Color.financeAccent)
                                .fixedSize()
                        }
                        .padding(EditorialLayoutMetrics.insetRowHorizontalPadding)
                        .editorialInsetSubCard()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("detail.receipt.\(attachment.id.uuidString)")
                }
            }
        }
    }
}
