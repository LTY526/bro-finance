import Application
import Domain
import Foundation
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var errorMessage: String?

    var body: some View {
        List {
            NavigationLink("Categories") { CategoryManagerView() }
                .accessibilityIdentifier("settings.categories")
                .listRowBackground(Color.financeCard)

            NavigationLink {
                CurrencySettingsView()
            } label: {
                LabeledContent("Currency & Exchange Rates", value: model.currencyCode)
            }
            .accessibilityIdentifier("settings.currencies")
            .listRowBackground(Color.financeCard)

            Section {
                Picker("Month start day", selection: Binding(
                    get: { model.ledger.monthStartDay },
                    set: { day in
                        do { try model.setMonthStartDay(day) }
                        catch { errorMessage = error.localizedDescription }
                    }
                )) {
                    ForEach(1...28, id: \.self) { day in Text(String(day)).tag(day) }
                }
                .accessibilityIdentifier("settings.monthStartDay")
            } footer: {
                Text("Home totals and the calendar start on this day each month. Day 25 shows 25 Nov – 24 Dec.")
            }
            .listRowBackground(Color.financeCard)
        }
        .alert("Couldn’t update settings", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Settings")
    }
}

private struct CurrencySettingsView: View {
    private struct EditingCurrency: Identifiable {
        let id: String
    }

    private static let commonCurrencyOrder = [
        "SGD", "USD", "EUR", "GBP", "MYR", "JPY", "CNY", "AUD", "THB", "IDR", "HKD", "CAD", "NZD", "INR", "PHP"
    ]

    @Environment(AppModel.self) private var model
    @State private var editingCurrency: EditingCurrency?
    @State private var errorMessage: String?

    var body: some View {
        let foreignInUse = foreignAccountCurrencies
        let inUseSet = Set(foreignInUse)
        let displayed = orderedForeignCurrencies(inUse: foreignInUse)

        List {
            Section {
                Picker("Base currency", selection: Binding(
                    get: { model.currencyCode },
                    set: { code in
                        do { try model.changeCurrency(code) }
                        catch { errorMessage = error.localizedDescription }
                    }
                )) {
                    ForEach(Ledger.supportedCurrencies, id: \.self) { code in
                        Text(code).tag(code)
                    }
                }
                .accessibilityIdentifier("settings.baseCurrency")
            } footer: {
                Text("Used for Home summaries and Net Worth. Individual accounts can use any currency.")
            }
            .listRowBackground(Color.financeCard)

            Section {
                ForEach(displayed, id: \.self) { code in
                    let rate = model.ledger.rate(from: code, to: model.currencyCode)
                    let isCustom = model.ledger.exchangeRates[code] != nil
                    let isInUse = inUseSet.contains(code)
                    Button {
                        editingCurrency = EditingCurrency(id: code)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(code)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(statusLabel(inUse: isInUse, custom: isCustom))
                                    .font(.caption)
                                    .foregroundStyle(isCustom ? Color.financeAccent : .secondary)
                            }
                            Spacer(minLength: 8)
                            Text("1 \(code) = \(RateFormat.display(rate)) \(model.currencyCode)")
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.rate.\(code)")
                }
            } header: {
                Text("Exchange rates")
            } footer: {
                Text("Tap any currency to set a custom rate relative to \(model.currencyCode).")
            }
            .listRowBackground(Color.financeCard)
        }
        .scrollContentBackground(.hidden)
        .background(Color.financePaper)
        .tint(Color.financeAccent)
        .navigationTitle("Currency & Exchange Rates")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingCurrency) { item in
            ExchangeRateEditorSheet(currency: item.id)
        }
        .alert("Couldn’t update settings", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var foreignAccountCurrencies: [String] {
        var seen = Set<String>([model.currencyCode])
        var result: [String] = []
        for account in model.ledger.visibleAccounts {
            if seen.insert(account.currencyCode).inserted {
                result.append(account.currencyCode)
            }
        }
        return result
    }

    private func orderedForeignCurrencies(inUse: [String]) -> [String] {
        var seen = Set<String>([model.currencyCode])
        var result: [String] = []
        for code in inUse where seen.insert(code).inserted {
            result.append(code)
        }
        for code in Self.commonCurrencyOrder where Ledger.supportedCurrencies.contains(code) {
            if seen.insert(code).inserted {
                result.append(code)
            }
        }
        for code in Ledger.supportedCurrencies where seen.insert(code).inserted {
            result.append(code)
        }
        return result
    }

    private func statusLabel(inUse: Bool, custom: Bool) -> String {
        switch (inUse, custom) {
        case (true, true): "In use · Custom"
        case (true, false): "In use"
        case (false, true): "Custom"
        case (false, false): "Default"
        }
    }
}

private struct ExchangeRateEditorSheet: View {
    let currency: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var rateText = ""
    @State private var didLoadInitial = false
    @State private var errorMessage: String?
    @FocusState private var typingRate: Bool

    private var baseCurrency: String { model.currencyCode }
    private var defaultRate: Double { Ledger.defaultRate(from: currency, to: baseCurrency) }
    private var currentRate: Double { model.ledger.rate(from: currency, to: baseCurrency) }
    private var isCustom: Bool { model.ledger.exchangeRates[currency] != nil }
    private var parsedRate: Double? { RateFormat.parse(rateText) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("1 \(currency) =")
                            .foregroundStyle(.secondary)
                        TextField(RateFormat.edit(defaultRate), text: $rateText)
                            .keyboardType(.decimalPad)
                            .font(.title2.weight(.semibold).monospacedDigit())
                            .focused($typingRate)
                            .accessibilityIdentifier("settings.rate.input")
                        Text(baseCurrency)
                            .foregroundStyle(.secondary)
                        if typingRate {
                            KeyboardDismissButton { typingRate = false }
                        }
                    }
                } header: {
                    Text("Exchange rate")
                } footer: {
                    if let rate = parsedRate {
                        let sample: Int64 = 10_000
                        let converted = Int64((Double(sample) * rate).rounded(.toNearestOrAwayFromZero))
                        Text("Example: \(MoneyInput.display(sample, currency: currency)) ≈ \(MoneyInput.display(converted, currency: baseCurrency))")
                    } else {
                        Text("Enter a positive exchange rate.")
                            .foregroundStyle(.red)
                    }
                }
                .listRowBackground(Color.financeCard)

                if isCustom {
                    Section {
                        Button("Reset to default (\(RateFormat.display(defaultRate)))", role: .destructive) {
                            do {
                                try model.resetExchangeRate(for: currency)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                        .accessibilityIdentifier("settings.rate.reset")
                    }
                    .listRowBackground(Color.financeCard)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Color.financePaper)
            .navigationTitle("\(currency) to \(baseCurrency)")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if !didLoadInitial {
                    rateText = RateFormat.edit(currentRate)
                    didLoadInitial = true
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("settings.rate.cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let rate = parsedRate else { return }
                        do {
                            try model.setExchangeRate(rate, for: currency)
                            dismiss()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                    .disabled(parsedRate == nil)
                    .accessibilityIdentifier("settings.rate.save")
                }
            }
            .alert("Couldn’t save rate", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        .tint(Color.financeAccent)
        .interactiveDismissDisabled()
    }
}

enum RateFormat {
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: decimal, with: ".")
        guard !normalized.isEmpty, let value = Double(normalized), value.isFinite, value > 0 else {
            return nil
        }
        return value
    }

    static func display(_ rate: Double, locale: Locale = .current) -> String {
        if rate >= 100 {
            return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...2)))
        }
        if rate >= 1 {
            return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(2...4)))
        }
        return rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(2...6)))
    }

    static func edit(_ rate: Double, locale: Locale = .current) -> String {
        rate.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...6)))
    }
}
