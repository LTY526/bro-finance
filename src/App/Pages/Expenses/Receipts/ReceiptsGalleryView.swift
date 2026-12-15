import Domain
import Foundation
import SwiftUI

struct ReceiptGalleryEntry: Identifiable, Equatable {
    let purchase: Purchase
    let attachment: ReceiptAttachment

    var id: UUID { attachment.id }
}

struct ReceiptGalleryMonthGroup: Identifiable, Equatable {
    let monthKey: String
    let entries: [ReceiptGalleryEntry]

    var id: String { monthKey }
}

struct ReceiptsGalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(PrivacyLock.self) private var privacy
    @Environment(\.calendar) private var calendar

    var store: ReceiptFileStore = .shared

    @State private var previewingEntry: ReceiptGalleryEntry?
    @State private var selectedPurchaseID: UUID?
    @State private var confirmingUnlinkAllMissing = false
    @State private var errorMessage: String?

    var body: some View {
        let purchases = model.ledger.purchases
        let summary = store.storageSummary(for: purchases)
        let groups = Self.groupedEntries(from: purchases, calendar: calendar)

        List {
            storageSummarySection(summary: summary)

            if groups.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No Receipts Yet", systemImage: "doc.text.image")
                    } description: {
                        Text("Receipts you attach to transactions are saved in \(ReceiptFileStore.filesDisplayPath).")
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .accessibilityIdentifier("receipts.gallery.empty")
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } else {
                ForEach(groups) { group in
                    Section(group.monthKey) {
                        ForEach(group.entries) { entry in
                            galleryRow(entry)
                        }
                    }
                    .listRowBackground(Color.financeCard)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Receipts Gallery")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $selectedPurchaseID) { purchaseID in
            PurchaseDetailView(purchaseID: purchaseID)
        }
        .sheet(item: $previewingEntry) { entry in
            ReceiptPreviewSheet(
                attachment: entry.attachment,
                store: store,
                onUnlinkMissing: {
                    unlinkAttachment(id: entry.attachment.id, from: entry.purchase.id)
                },
                onOpenTransaction: {
                    selectedPurchaseID = entry.purchase.id
                }
            )
        }
        .alert("Unlink all missing receipts?", isPresented: $confirmingUnlinkAllMissing) {
            Button("Unlink Missing", role: .destructive) {
                unlinkAllMissingReceipts()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes broken receipt links whose files were deleted from Files. Your transactions stay intact.")
        }
        .alert("Couldn’t update receipts", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func storageSummarySection(summary: ReceiptStorageSummary) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "folder.fill")
                        .font(.title3)
                        .foregroundStyle(Color.financeAccent)
                        .frame(width: 36, height: 36)
                        .background(Color.financeAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Files Storage")
                            .font(.subheadline.weight(.semibold))
                        Text(ReceiptFileStore.filesDisplayPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Receipts")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("\(summary.attachmentCount)")
                            .font(.headline.monospacedDigit())
                            .accessibilityIdentifier("receipts.gallery.count")
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Storage used")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(ByteCountFormatter.string(fromByteCount: summary.totalBytes, countStyle: .file))
                            .font(.headline.monospacedDigit())
                            .accessibilityIdentifier("receipts.gallery.bytes")
                    }
                }

                if summary.missingCount > 0 {
                    Divider()
                    HStack(spacing: 8) {
                        Label(
                            "\(summary.missingCount) missing in Files",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        Spacer()
                        Button("Unlink all") {
                            confirmingUnlinkAllMissing = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("receipts.gallery.unlinkAllMissing")
                    }
                }
            }
            .padding(.vertical, 4)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("receipts.gallery.summary")
        }
        .listRowBackground(Color.financeCard)
    }

    private func galleryRow(_ entry: ReceiptGalleryEntry) -> some View {
        let missing = !store.fileExists(for: entry.attachment)
        let currency = model.accountCurrency(entry.purchase.accountID)
        let formattedDate = entry.purchase.date.formatted(.dateTime.month(.abbreviated).day().year())

        return HStack(spacing: 12) {
            Button {
                previewingEntry = entry
            } label: {
                HStack(spacing: 12) {
                    ReceiptThumbnailView(attachment: entry.attachment, store: store, size: 54)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.purchase.title)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if missing {
                                Text("Missing in Files")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.14), in: Capsule())
                                    .fixedSize()
                            }
                        }

                        Text("\(entry.purchase.category) · \(formattedDate)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Text(entry.attachment.fileName)
                                .lineLimit(1)
                            Text("·")
                            Text(ByteCountFormatter.string(fromByteCount: entry.attachment.byteSize, countStyle: .file))
                                .fixedSize()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    privacy.amountText(model.money(entry.purchase.total, currency: currency))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.primary)
                        .fixedSize()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                selectedPurchaseID = entry.purchase.id
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(minWidth: 28, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View transaction \(entry.purchase.title)")
        }
        .padding(.vertical, 2)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if missing {
                Button("Unlink", systemImage: "link.badge.minus", role: .destructive) {
                    unlinkAttachment(id: entry.attachment.id, from: entry.purchase.id)
                }
            }
        }
        .contextMenu {
            Button("Preview Receipt", systemImage: "eye") {
                previewingEntry = entry
            }
            Button("View Transaction", systemImage: "doc.text.magnifyingglass") {
                selectedPurchaseID = entry.purchase.id
            }
            if missing {
                Button("Unlink Missing Receipt", systemImage: "link.badge.minus", role: .destructive) {
                    unlinkAttachment(id: entry.attachment.id, from: entry.purchase.id)
                }
            }
        }
    }

    private func unlinkAttachment(id attachmentID: UUID, from purchaseID: UUID) {
        guard var purchase = model.ledger.purchases.first(where: { $0.id == purchaseID }) else { return }
        let before = purchase.receipts.count
        purchase.receipts.removeAll { $0.id == attachmentID }
        guard purchase.receipts.count != before else { return }
        do {
            try model.savePurchase(purchase)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func unlinkAllMissingReceipts() {
        var firstError: String?
        for var purchase in model.ledger.purchases where !purchase.receipts.isEmpty {
            let surviving = purchase.receipts.filter { store.fileExists(for: $0) }
            guard surviving.count != purchase.receipts.count else { continue }
            purchase.receipts = surviving
            do {
                try model.savePurchase(purchase)
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }
        if let firstError {
            errorMessage = firstError
        }
    }

    nonisolated static func groupedEntries(from purchases: [Purchase], calendar: Calendar = .current) -> [ReceiptGalleryMonthGroup] {
        let entries = purchases.flatMap { purchase in
            purchase.receipts.map { ReceiptGalleryEntry(purchase: purchase, attachment: $0) }
        }
        .sorted { lhs, rhs in
            if lhs.attachment.createdAt != rhs.attachment.createdAt {
                return lhs.attachment.createdAt > rhs.attachment.createdAt
            }
            if lhs.purchase.date != rhs.purchase.date {
                return lhs.purchase.date > rhs.purchase.date
            }
            return lhs.attachment.id.uuidString < rhs.attachment.id.uuidString
        }

        let byMonth = Dictionary(grouping: entries) { entry in
            entry.attachment.monthSectionKey(calendar: calendar)
        }

        return byMonth.keys.sorted(by: >).map { monthKey in
            ReceiptGalleryMonthGroup(monthKey: monthKey, entries: byMonth[monthKey] ?? [])
        }
    }
}
