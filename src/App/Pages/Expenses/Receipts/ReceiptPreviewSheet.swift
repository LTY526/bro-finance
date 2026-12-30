import Domain
import Foundation
import ImageIO
import PDFKit
import QuickLook
import SwiftUI
import UIKit

struct ReceiptThumbnailView: View {
    let attachment: ReceiptAttachment
    var store: ReceiptFileStore = .shared
    var size: CGFloat = 68

    @State private var thumbnail: UIImage?
    @State private var isMissing = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous)
                .fill(isMissing ? BroColor.statusWarning.opacity(0.12) : BroColor.surfaceSubtle)

            if isMissing {
                VStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: size * 0.28, weight: .semibold))
                        .foregroundStyle(BroColor.statusWarning)
                    Text("Missing")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BroColor.statusWarning)
                }
                .padding(4)
            } else if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if attachment.isPDF {
                            pdfBadge
                        }
                    }
            } else if attachment.isPDF {
                VStack(spacing: 4) {
                    Image(systemName: "doc.richtext.fill")
                        .font(.system(size: size * 0.34, weight: .medium))
                        .foregroundStyle(BroColor.accent)
                    Text("PDF")
                        .font(BroTypography.pillLabel)
                        .foregroundStyle(BroColor.accent)
                }
            } else {
                Image(systemName: "photo")
                    .font(.system(size: size * 0.32, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: BroRadius.inner, style: .continuous)
                .stroke(isMissing ? BroColor.statusWarning.opacity(0.45) : BroColor.border, lineWidth: 1)
        )
        .accessibilityLabel(accessibilityDescription)
        .task(id: attachment.relativePath) {
            await loadThumbnail()
        }
    }

    private var pdfBadge: some View {
        Text("PDF")
            .font(BroTypography.pillLabel)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Color.black.opacity(0.72), in: Capsule())
            .padding(4)
    }

    private var accessibilityDescription: String {
        if isMissing {
            return "\(attachment.fileName), missing in Files"
        }
        return attachment.isPDF ? "PDF receipt \(attachment.fileName)" : "Photo receipt \(attachment.fileName)"
    }

    private func loadThumbnail() async {
        guard let fileURL = store.url(for: attachment), store.fileExists(for: attachment) else {
            isMissing = true
            thumbnail = nil
            return
        }
        isMissing = false
        let pixelSize = size * 3
        let isPDF = attachment.isPDF
        let rendered = await Task.detached(priority: .userInitiated) {
            Self.renderThumbnail(at: fileURL, isPDF: isPDF, maxPixelSize: pixelSize)
        }.value
        guard !Task.isCancelled else { return }
        thumbnail = rendered
    }

    private nonisolated static func renderThumbnail(at url: URL, isPDF: Bool, maxPixelSize: CGFloat) -> UIImage? {
        if isPDF {
            guard let document = PDFDocument(url: url), let page = document.page(at: 0) else {
                return nil
            }
            return page.thumbnail(of: CGSize(width: maxPixelSize, height: maxPixelSize), for: .cropBox)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}

struct ReceiptPreviewSheet: View {
    let attachment: ReceiptAttachment
    var store: ReceiptFileStore = .shared
    var onUnlinkMissing: (() -> Void)?
    var onOpenTransaction: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    private var resolvedURL: URL? {
        guard store.fileExists(for: attachment) else { return nil }
        return store.url(for: attachment)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let fileURL = resolvedURL {
                    QuickLookPreviewView(url: fileURL)
                        .ignoresSafeArea(edges: .bottom)
                        .accessibilityIdentifier("receipt.preview.quicklook")
                } else {
                    missingContent
                }
            }
            .background(BroColor.paper)
            .navigationTitle(attachment.fileName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("receipt.preview.done")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let onOpenTransaction {
                        Button {
                            dismiss()
                            onOpenTransaction()
                        } label: {
                            Label("View Transaction", systemImage: "doc.text.magnifyingglass")
                        }
                        .accessibilityIdentifier("receipt.preview.transaction")
                    }
                    if let fileURL = resolvedURL {
                        ShareLink(item: fileURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("receipt.preview.share")
                    }
                }
            }
        }
        .tint(BroColor.accent)
    }

    private var missingContent: some View {
        ContentUnavailableView {
            Label("Missing in Files", systemImage: "doc.questionmark")
        } description: {
            Text("“\(attachment.fileName)” could not be found in \(ReceiptFileStore.filesDisplayPath). It may have been moved or deleted in the Files app.")
        } actions: {
            if let onUnlinkMissing {
                Button("Unlink Missing Receipt", role: .destructive) {
                    onUnlinkMissing()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("receipt.preview.unlinkMissing")
            }
        }
        .padding()
        .accessibilityIdentifier("receipt.preview.missing")
    }
}

private struct QuickLookPreviewView: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.currentPreviewItemIndex = 0
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {
        if context.coordinator.url != url {
            context.coordinator.url = url
            uiViewController.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
            url as NSURL
        }
    }
}
