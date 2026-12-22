import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class StyleDebugStore {
    static let shared = StyleDebugStore()

    enum AccentPreset: String, CaseIterable, Identifiable, Codable, Sendable {
        case evergreen
        case emerald
        case teal
        case blue
        case indigo
        case orange
        case rose

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .evergreen: "Evergreen"
            case .emerald: "Emerald"
            case .teal: "Teal"
            case .blue: "Blue"
            case .indigo: "Indigo"
            case .orange: "Orange"
            case .rose: "Rose"
            }
        }

        var color: Color {
            switch self {
            case .evergreen: Color("AccentColor")
            case .emerald: Color(red: 0.06, green: 0.58, blue: 0.41)
            case .teal: .teal
            case .blue: .blue
            case .indigo: .indigo
            case .orange: .orange
            case .rose: Color(red: 0.88, green: 0.24, blue: 0.42)
            }
        }

        var onAccentColor: Color {
            switch self {
            case .evergreen:
                Color(uiColor: UIColor { traits in
                    traits.userInterfaceStyle == .dark
                        ? UIColor(red: 0.03, green: 0.19, blue: 0.15, alpha: 1)
                        : .white
                })
            default:
                .white
            }
        }
    }

    enum TransactionUIStyle: String, CaseIterable, Identifiable, Codable, Sendable {
        case current
        case nativeProto

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .current: "Current"
            case .nativeProto: "Prototype"
            }
        }
    }

    enum Defaults {
        static let fieldLabelSize: Double = 14.5
        static let fieldValueSize: Double = 14.5
        static let amountValueSize: Double = 17.5
        static let formRowHeight: Double = 44
        static let trayHeight: Double = 295
        static let trayBottomPadding: Double = 20
        static let keyboardBarGap: Double = 10
        static let cardCornerRadius: Double = 24
        static let accentPreset: AccentPreset = .evergreen
        static let transactionUIStyle: TransactionUIStyle = .current
    }

    enum Ranges {
        static let fieldLabelSize: ClosedRange<Double> = 12...20
        static let fieldValueSize: ClosedRange<Double> = 12...22
        static let amountValueSize: ClosedRange<Double> = 14...28
        static let formRowHeight: ClosedRange<Double> = 36...58
        static let trayHeight: ClosedRange<Double> = 230...360
        static let trayBottomPadding: ClosedRange<Double> = 0...48
        static let keyboardBarGap: ClosedRange<Double> = 0...28
        static let cardCornerRadius: ClosedRange<Double> = 12...34
    }

    struct Snapshot: Codable, Equatable, Sendable {
        var fieldLabelSize: Double
        var fieldValueSize: Double
        var amountValueSize: Double
        var formRowHeight: Double
        var trayHeight: Double
        var trayBottomPadding: Double
        var keyboardBarGap: Double
        var cardCornerRadius: Double
        var accentPreset: String
        var transactionUIStyle: String = Defaults.transactionUIStyle.rawValue
    }

    // Resetting style values should leave the overlay and its panel available.
    static let showOverlayStorageKey = "styleDebug.showOverlay"

    enum StorageKey: String, CaseIterable {
        case fieldLabelSize = "styleDebug.fieldLabelSize"
        case fieldValueSize = "styleDebug.fieldValueSize"
        case amountValueSize = "styleDebug.amountValueSize"
        case formRowHeight = "styleDebug.formRowHeight"
        case trayHeight = "styleDebug.trayHeight"
        case trayBottomPadding = "styleDebug.trayBottomPadding"
        case keyboardBarGap = "styleDebug.keyboardBarGap"
        case cardCornerRadius = "styleDebug.cardCornerRadius"
        case accentPreset = "styleDebug.accentPreset"
        case transactionUIStyle = "styleDebug.transactionUIStyle"
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var isPersisting = true

    var isPanelOpen: Bool = false

    var showOverlay: Bool {
        didSet {
            if !showOverlay { isPanelOpen = false }
            defaults.set(showOverlay, forKey: Self.showOverlayStorageKey)
        }
    }

    var fieldLabelSize: Double {
        didSet {
            let clamped = Self.clamp(fieldLabelSize, to: Ranges.fieldLabelSize)
            if clamped != fieldLabelSize {
                fieldLabelSize = clamped
                return
            }
            persist(clamped, for: .fieldLabelSize)
        }
    }

    var fieldValueSize: Double {
        didSet {
            let clamped = Self.clamp(fieldValueSize, to: Ranges.fieldValueSize)
            if clamped != fieldValueSize {
                fieldValueSize = clamped
                return
            }
            persist(clamped, for: .fieldValueSize)
        }
    }

    var amountValueSize: Double {
        didSet {
            let clamped = Self.clamp(amountValueSize, to: Ranges.amountValueSize)
            if clamped != amountValueSize {
                amountValueSize = clamped
                return
            }
            persist(clamped, for: .amountValueSize)
        }
    }

    var formRowHeight: Double {
        didSet {
            let clamped = Self.clamp(formRowHeight, to: Ranges.formRowHeight)
            if clamped != formRowHeight {
                formRowHeight = clamped
                return
            }
            persist(clamped, for: .formRowHeight)
        }
    }

    var trayHeight: Double {
        didSet {
            let clamped = Self.clamp(trayHeight, to: Ranges.trayHeight)
            if clamped != trayHeight {
                trayHeight = clamped
                return
            }
            persist(clamped, for: .trayHeight)
        }
    }

    var trayBottomPadding: Double {
        didSet {
            let clamped = Self.clamp(trayBottomPadding, to: Ranges.trayBottomPadding)
            if clamped != trayBottomPadding {
                trayBottomPadding = clamped
                return
            }
            persist(clamped, for: .trayBottomPadding)
        }
    }

    var keyboardBarGap: Double {
        didSet {
            let clamped = Self.clamp(keyboardBarGap, to: Ranges.keyboardBarGap)
            if clamped != keyboardBarGap {
                keyboardBarGap = clamped
                return
            }
            persist(clamped, for: .keyboardBarGap)
        }
    }

    var cardCornerRadius: Double {
        didSet {
            let clamped = Self.clamp(cardCornerRadius, to: Ranges.cardCornerRadius)
            if clamped != cardCornerRadius {
                cardCornerRadius = clamped
                return
            }
            persist(clamped, for: .cardCornerRadius)
        }
    }

    var accentPreset: AccentPreset {
        didSet {
            guard isPersisting else { return }
            defaults.set(accentPreset.rawValue, forKey: StorageKey.accentPreset.rawValue)
        }
    }

    var transactionUIStyle: TransactionUIStyle {
        didSet {
            guard isPersisting else { return }
            defaults.set(transactionUIStyle.rawValue, forKey: StorageKey.transactionUIStyle.rawValue)
        }
    }

    var isNativeTransactionUI: Bool {
        Self.isEnabled && transactionUIStyle == .nativeProto
    }

    var accentColor: Color { accentPreset.color }
    var onAccentColor: Color { accentPreset.onAccentColor }

    nonisolated static var isEnabled: Bool {
        isEnabled(environment: ProcessInfo.processInfo.environment)
    }

    nonisolated static func isEnabled(environment: [String: String]) -> Bool {
        environment["BRO_FINANCE_TEST_LEDGER"] == nil
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.showOverlay = defaults.bool(forKey: Self.showOverlayStorageKey)
        self.fieldLabelSize = Self.loadDouble(
            from: defaults,
            key: .fieldLabelSize,
            defaultValue: Defaults.fieldLabelSize,
            range: Ranges.fieldLabelSize
        )
        self.fieldValueSize = Self.loadDouble(
            from: defaults,
            key: .fieldValueSize,
            defaultValue: Defaults.fieldValueSize,
            range: Ranges.fieldValueSize
        )
        self.amountValueSize = Self.loadDouble(
            from: defaults,
            key: .amountValueSize,
            defaultValue: Defaults.amountValueSize,
            range: Ranges.amountValueSize
        )
        self.formRowHeight = Self.loadDouble(
            from: defaults,
            key: .formRowHeight,
            defaultValue: Defaults.formRowHeight,
            range: Ranges.formRowHeight
        )
        self.trayHeight = Self.loadDouble(
            from: defaults,
            key: .trayHeight,
            defaultValue: Defaults.trayHeight,
            range: Ranges.trayHeight
        )
        self.trayBottomPadding = Self.loadDouble(
            from: defaults,
            key: .trayBottomPadding,
            defaultValue: Defaults.trayBottomPadding,
            range: Ranges.trayBottomPadding
        )
        self.keyboardBarGap = Self.loadDouble(
            from: defaults,
            key: .keyboardBarGap,
            defaultValue: Defaults.keyboardBarGap,
            range: Ranges.keyboardBarGap
        )
        self.cardCornerRadius = Self.loadDouble(
            from: defaults,
            key: .cardCornerRadius,
            defaultValue: Defaults.cardCornerRadius,
            range: Ranges.cardCornerRadius
        )
        if let raw = defaults.string(forKey: StorageKey.accentPreset.rawValue),
           let preset = AccentPreset(rawValue: raw) {
            self.accentPreset = preset
        } else {
            self.accentPreset = Defaults.accentPreset
        }
        if let raw = defaults.string(forKey: StorageKey.transactionUIStyle.rawValue),
           let style = TransactionUIStyle(rawValue: raw) {
            self.transactionUIStyle = style
        } else {
            self.transactionUIStyle = Defaults.transactionUIStyle
        }
    }

    func resetDefaults() {
        isPersisting = false
        fieldLabelSize = Defaults.fieldLabelSize
        fieldValueSize = Defaults.fieldValueSize
        amountValueSize = Defaults.amountValueSize
        formRowHeight = Defaults.formRowHeight
        trayHeight = Defaults.trayHeight
        trayBottomPadding = Defaults.trayBottomPadding
        keyboardBarGap = Defaults.keyboardBarGap
        cardCornerRadius = Defaults.cardCornerRadius
        accentPreset = Defaults.accentPreset
        transactionUIStyle = Defaults.transactionUIStyle
        isPersisting = true
        for key in StorageKey.allCases {
            defaults.removeObject(forKey: key.rawValue)
        }
    }

    var snapshot: Snapshot {
        Snapshot(
            fieldLabelSize: Self.rounded(fieldLabelSize),
            fieldValueSize: Self.rounded(fieldValueSize),
            amountValueSize: Self.rounded(amountValueSize),
            formRowHeight: Self.rounded(formRowHeight),
            trayHeight: Self.rounded(trayHeight),
            trayBottomPadding: Self.rounded(trayBottomPadding),
            keyboardBarGap: Self.rounded(keyboardBarGap),
            cardCornerRadius: Self.rounded(cardCornerRadius),
            accentPreset: accentPreset.rawValue,
            transactionUIStyle: transactionUIStyle.rawValue
        )
    }

    var exportedJSON: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(snapshot),
              let string = String(data: data, encoding: .utf8)
        else {
            return "{}"
        }
        return string
    }

    private func persist(_ value: Double, for key: StorageKey) {
        guard isPersisting else { return }
        defaults.set(value, forKey: key.rawValue)
    }

    private static func loadDouble(
        from defaults: UserDefaults,
        key: StorageKey,
        defaultValue: Double,
        range: ClosedRange<Double>
    ) -> Double {
        guard let number = defaults.object(forKey: key.rawValue) as? NSNumber else {
            return defaultValue
        }
        return clamp(number.doubleValue, to: range)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }
}
