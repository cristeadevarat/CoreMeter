import AppKit
import CTelemetry
import SwiftUI

enum AppTheme: String, CaseIterable, Sendable {
    case dark
    case light
    case system

    var title: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .dark: return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        case .system: return nil
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

enum StylePreset: String, CaseIterable, Sendable {
    case scopes
    case crimson
    case emerald
    case frost

    var title: String {
        switch self {
        case .scopes: return "Scopes"
        case .crimson: return "Crimson"
        case .emerald: return "Emerald"
        case .frost: return "Frost"
        }
    }

    var swatchColor: Color {
        switch self {
        case .scopes: return Color(hex: 0x38D9F5)
        case .crimson: return Color(hex: 0xFF2A3C)
        case .emerald: return Color(hex: 0x8CE600)
        case .frost: return Color(hex: 0x64D2FF)
        }
    }
}

enum MotionMode: String, CaseIterable, Sendable {
    case full
    case reduced

    var title: String {
        switch self {
        case .full: return "Full"
        case .reduced: return "Reduced"
        }
    }
}

extension Color {
    fileprivate init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

private func nsColor(hex: UInt32, alpha: CGFloat = 1.0) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
        green: CGFloat((hex >> 8) & 0xFF) / 255.0,
        blue: CGFloat(hex & 0xFF) / 255.0,
        alpha: alpha
    )
}

struct InstrumentPalette: Sendable {
    let preset: StylePreset
    let isDark: Bool
    let backgroundStops: [Color]
    let windowBackgroundHex: UInt32

    let cardFill: Color
    let cardBorder: Color
    let cardBorderHover: Color
    let cardTopSheen: Color
    let hairline: Color
    let track: Color
    let badgeFill: Color

    let hudTint: Color
    let hudBorder: Color

    let primaryText: Color
    let secondaryText: Color
    let tertiaryText: Color

    let accentPrimary: Color
    let accentAlert: Color
    let signalThermalPower: Color
    let signalActivity: Color
    let signalSecondary: Color

    let scopeRed: Color
    let scopeGreen: Color
    let scopeBlue: Color
    let scopeWhite: Color

    let powerStrokeStart: Color
    let powerStrokeEnd: Color
    let thermalStroke: Color
    let cpuTotalStroke: Color
    let eCoreBar: Color
    let pCoreBar: Color
    let memActive: Color
    let memWired: Color
    let memCompressed: Color
    let diskRead: Color
    let diskWrite: Color

    let ambientPrimary: Color
    let ambientPrimaryAlpha: Double
    let ambientSecondary: Color
    let ambientSecondaryAlpha: Double

    let gridLine: Color
    let graticuleLine: Color
    let graticuleLabel: Color

    let frostRim: Color
    let snowColor: Color
    let snowBoost: Float

    let showGraticule: Bool
    let showCornerBrackets: Bool
    let cornerBracketColor: Color
    let cornerBracketLength: CGFloat
    let cornerBracketWidth: CGFloat

    var windowBackgroundNSColor: NSColor {
        nsColor(hex: windowBackgroundHex)
    }

    static func palette(for preset: StylePreset, colorScheme: ColorScheme) -> InstrumentPalette {
        colorScheme == .light ? lightPalette(for: preset) : darkPalette(for: preset)
    }

    private static func darkPalette(for preset: StylePreset) -> InstrumentPalette {
        switch preset {
        case .scopes:
            return InstrumentPalette(
                preset: .scopes,
                isDark: true,
                backgroundStops: [Color(hex: 0x070C12), Color(hex: 0x0D1922), Color(hex: 0x05090E)],
                windowBackgroundHex: 0x070C12,
                cardFill: Color(hex: 0x101C26, alpha: 0.58),
                cardBorder: Color(hex: 0x6ED2F0, alpha: 0.16),
                cardBorderHover: Color(hex: 0x6ED2F0, alpha: 0.36),
                cardTopSheen: Color(hex: 0x9BE8FF, alpha: 0.12),
                hairline: Color(hex: 0x8CD8EE, alpha: 0.12),
                track: Color(hex: 0x70C8E8, alpha: 0.12),
                badgeFill: Color(hex: 0x38D9F5, alpha: 0.12),
                hudTint: Color(hex: 0x081018, alpha: 0.58),
                hudBorder: Color(hex: 0x6ED2F0, alpha: 0.28),
                primaryText: Color(hex: 0xEAF8FC),
                secondaryText: Color(hex: 0xB8DCE8, alpha: 0.72),
                tertiaryText: Color(hex: 0x8EC4D8, alpha: 0.52),
                accentPrimary: Color(hex: 0x38D9F5),
                accentAlert: Color(hex: 0xFF4D57),
                signalThermalPower: Color(hex: 0xFF4D57),
                signalActivity: Color(hex: 0x3CA6FF),
                signalSecondary: Color(hex: 0xC8F4FF, alpha: 0.50),
                scopeRed: Color(hex: 0xFF4D57),
                scopeGreen: Color(hex: 0x28E88A),
                scopeBlue: Color(hex: 0x3CA6FF),
                scopeWhite: Color(hex: 0xC8F4FF),
                powerStrokeStart: Color(hex: 0xFF4D57),
                powerStrokeEnd: Color(hex: 0xFF7078),
                thermalStroke: Color(hex: 0x28E88A),
                cpuTotalStroke: Color(hex: 0x3CA6FF),
                eCoreBar: Color(hex: 0x28E88A),
                pCoreBar: Color(hex: 0xFF4D57),
                memActive: Color(hex: 0x3CA6FF),
                memWired: Color(hex: 0x28E88A),
                memCompressed: Color(hex: 0xC8F4FF, alpha: 0.55),
                diskRead: Color(hex: 0x3CA6FF),
                diskWrite: Color(hex: 0xFF4D57),
                ambientPrimary: Color(hex: 0x0E3A42),
                ambientPrimaryAlpha: 0.50,
                ambientSecondary: Color(hex: 0x10283A),
                ambientSecondaryAlpha: 0.44,
                gridLine: Color(hex: 0x7ED4EA, alpha: 0.045),
                graticuleLine: Color(hex: 0xA0DCEB, alpha: 0.16),
                graticuleLabel: Color(hex: 0xB4E8F5, alpha: 0.58),
                frostRim: Color(hex: 0xCCF4FF),
                snowColor: Color(hex: 0xF0FAFF),
                snowBoost: 1.0,
                showGraticule: true,
                showCornerBrackets: false,
                cornerBracketColor: .clear,
                cornerBracketLength: 0,
                cornerBracketWidth: 0
            )

        case .crimson:
            return InstrumentPalette(
                preset: .crimson,
                isDark: true,
                backgroundStops: [Color(hex: 0x190508), Color(hex: 0x0E0305), Color(hex: 0x090204)],
                windowBackgroundHex: 0x190508,
                cardFill: Color(hex: 0x240A0E, alpha: 0.62),
                cardBorder: Color(hex: 0xFF3B47, alpha: 0.28),
                cardBorderHover: Color(hex: 0xFF5A64, alpha: 0.52),
                cardTopSheen: Color(hex: 0xFF7078, alpha: 0.14),
                hairline: Color(hex: 0xFF4D5A, alpha: 0.16),
                track: Color(hex: 0xFF4D5A, alpha: 0.13),
                badgeFill: Color(hex: 0xED1C24, alpha: 0.20),
                hudTint: Color(hex: 0x20080C, alpha: 0.62),
                hudBorder: Color(hex: 0xFF3B47, alpha: 0.36),
                primaryText: Color(hex: 0xFFF2F3),
                secondaryText: Color(hex: 0xF5BFC4, alpha: 0.72),
                tertiaryText: Color(hex: 0xDF8E96, alpha: 0.54),
                accentPrimary: Color(hex: 0xFF2A3C),
                accentAlert: Color(hex: 0xFF7A45),
                signalThermalPower: Color(hex: 0xFF2A3C),
                signalActivity: Color(hex: 0xFF7A45),
                signalSecondary: Color(hex: 0xFFB3BA, alpha: 0.60),
                scopeRed: Color(hex: 0xFF2A3C),
                scopeGreen: Color(hex: 0xFF7A45),
                scopeBlue: Color(hex: 0xFFB3BA),
                scopeWhite: Color(hex: 0xFFF2F3),
                powerStrokeStart: Color(hex: 0xFF2A3C),
                powerStrokeEnd: Color(hex: 0xFF7A45),
                thermalStroke: Color(hex: 0xFF7A45),
                cpuTotalStroke: Color(hex: 0xFF2A3C),
                eCoreBar: Color(hex: 0xFF7A45),
                pCoreBar: Color(hex: 0xFF2A3C),
                memActive: Color(hex: 0xFF2A3C),
                memWired: Color(hex: 0xFF8C42),
                memCompressed: Color(hex: 0xFFB3BA),
                diskRead: Color(hex: 0xFF7A45),
                diskWrite: Color(hex: 0xFF2A3C),
                ambientPrimary: Color(hex: 0xC8102E),
                ambientPrimaryAlpha: 0.34,
                ambientSecondary: Color(hex: 0xED1C24),
                ambientSecondaryAlpha: 0.28,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0xFF6B74, alpha: 0.12),
                graticuleLabel: Color(hex: 0xFFC2C6, alpha: 0.52),
                frostRim: Color(hex: 0xFFD0D6),
                snowColor: Color(hex: 0xFFF2F3),
                snowBoost: 1.0,
                showGraticule: false,
                showCornerBrackets: true,
                cornerBracketColor: Color(hex: 0xFF3B47),
                cornerBracketLength: 8,
                cornerBracketWidth: 1.2
            )

        case .emerald:
            return InstrumentPalette(
                preset: .emerald,
                isDark: true,
                backgroundStops: [Color(hex: 0x070D09), Color(hex: 0x0C170F), Color(hex: 0x050806)],
                windowBackgroundHex: 0x070D09,
                cardFill: Color(hex: 0x0E1810, alpha: 0.64),
                cardBorder: Color(hex: 0x76B900, alpha: 0.30),
                cardBorderHover: Color(hex: 0x8CE600, alpha: 0.54),
                cardTopSheen: Color(hex: 0xB8F550, alpha: 0.14),
                hairline: Color(hex: 0x76B900, alpha: 0.16),
                track: Color(hex: 0x76B900, alpha: 0.14),
                badgeFill: Color(hex: 0x76B900, alpha: 0.20),
                hudTint: Color(hex: 0x0A140C, alpha: 0.64),
                hudBorder: Color(hex: 0x8CE600, alpha: 0.34),
                primaryText: Color(hex: 0xEFFFF0),
                secondaryText: Color(hex: 0xBCE2BE, alpha: 0.72),
                tertiaryText: Color(hex: 0x88BC8C, alpha: 0.54),
                accentPrimary: Color(hex: 0x8CE600),
                accentAlert: Color(hex: 0xA8FF35),
                signalThermalPower: Color(hex: 0x8CE600),
                signalActivity: Color(hex: 0x22D3A6),
                signalSecondary: Color(hex: 0xB8F2D6, alpha: 0.60),
                scopeRed: Color(hex: 0x8CE600),
                scopeGreen: Color(hex: 0x22D3A6),
                scopeBlue: Color(hex: 0xE4FFD1),
                scopeWhite: Color(hex: 0xE4FFD1),
                powerStrokeStart: Color(hex: 0x76B900),
                powerStrokeEnd: Color(hex: 0x8CE600),
                thermalStroke: Color(hex: 0x22D3A6),
                cpuTotalStroke: Color(hex: 0x8CE600),
                eCoreBar: Color(hex: 0x22D3A6),
                pCoreBar: Color(hex: 0x8CE600),
                memActive: Color(hex: 0x8CE600),
                memWired: Color(hex: 0x22D3A6),
                memCompressed: Color(hex: 0xB8F2D6),
                diskRead: Color(hex: 0x22D3A6),
                diskWrite: Color(hex: 0x8CE600),
                ambientPrimary: Color(hex: 0x76B900),
                ambientPrimaryAlpha: 0.28,
                ambientSecondary: Color(hex: 0x1F5C36),
                ambientSecondaryAlpha: 0.34,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0x8CE600, alpha: 0.12),
                graticuleLabel: Color(hex: 0xCBEFA0, alpha: 0.52),
                frostRim: Color(hex: 0xE4FFD1),
                snowColor: Color(hex: 0xF2FFF0),
                snowBoost: 1.0,
                showGraticule: false,
                showCornerBrackets: true,
                cornerBracketColor: Color(hex: 0x8CE600),
                cornerBracketLength: 7,
                cornerBracketWidth: 1.0
            )

        case .frost:
            return InstrumentPalette(
                preset: .frost,
                isDark: true,
                backgroundStops: [Color(hex: 0x071420), Color(hex: 0x0E2738), Color(hex: 0x061019)],
                windowBackgroundHex: 0x071420,
                cardFill: Color(hex: 0xB4E1FF, alpha: 0.08),
                cardBorder: Color(hex: 0xBEEBFF, alpha: 0.30),
                cardBorderHover: Color(hex: 0xE2F6FF, alpha: 0.56),
                cardTopSheen: Color(hex: 0xF0FAFF, alpha: 0.20),
                hairline: Color(hex: 0xC8ECFF, alpha: 0.16),
                track: Color(hex: 0x9BD8FF, alpha: 0.14),
                badgeFill: Color(hex: 0x64D2FF, alpha: 0.18),
                hudTint: Color(hex: 0x0C2234, alpha: 0.56),
                hudBorder: Color(hex: 0xBEEBFF, alpha: 0.38),
                primaryText: Color(hex: 0xF0F8FF),
                secondaryText: Color(hex: 0xC2E4F8, alpha: 0.78),
                tertiaryText: Color(hex: 0x8CC2E2, alpha: 0.58),
                accentPrimary: Color(hex: 0x64D2FF),
                accentAlert: Color(hex: 0x5EEAD4),
                signalThermalPower: Color(hex: 0x64D2FF),
                signalActivity: Color(hex: 0x3B82F6),
                signalSecondary: Color(hex: 0xF0F8FF, alpha: 0.65),
                scopeRed: Color(hex: 0x64D2FF),
                scopeGreen: Color(hex: 0x5EEAD4),
                scopeBlue: Color(hex: 0x3B82F6),
                scopeWhite: Color(hex: 0xF0F8FF),
                powerStrokeStart: Color(hex: 0x64D2FF),
                powerStrokeEnd: Color(hex: 0xF0F8FF),
                thermalStroke: Color(hex: 0x5EEAD4),
                cpuTotalStroke: Color(hex: 0x64D2FF),
                eCoreBar: Color(hex: 0x5EEAD4),
                pCoreBar: Color(hex: 0x64D2FF),
                memActive: Color(hex: 0x64D2FF),
                memWired: Color(hex: 0x3B82F6),
                memCompressed: Color(hex: 0xF0F8FF, alpha: 0.68),
                diskRead: Color(hex: 0x64D2FF),
                diskWrite: Color(hex: 0x5EEAD4),
                ambientPrimary: Color(hex: 0x4CC9F0),
                ambientPrimaryAlpha: 0.32,
                ambientSecondary: Color(hex: 0x145369),
                ambientSecondaryAlpha: 0.38,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0xBEEBFF, alpha: 0.14),
                graticuleLabel: Color(hex: 0xD8F2FF, alpha: 0.56),
                frostRim: Color(hex: 0xE8F8FF),
                snowColor: Color(hex: 0xE4F7FF),
                snowBoost: 1.35,
                showGraticule: false,
                showCornerBrackets: false,
                cornerBracketColor: .clear,
                cornerBracketLength: 0,
                cornerBracketWidth: 0
            )
        }
    }

    private static func lightPalette(for preset: StylePreset) -> InstrumentPalette {
        switch preset {
        case .scopes:
            return InstrumentPalette(
                preset: .scopes,
                isDark: false,
                backgroundStops: [Color(hex: 0xEEF5F8), Color(hex: 0xE1EEF3)],
                windowBackgroundHex: 0xEEF5F8,
                cardFill: Color.white.opacity(0.76),
                cardBorder: Color(hex: 0x0E7490, alpha: 0.22),
                cardBorderHover: Color(hex: 0x0E7490, alpha: 0.42),
                cardTopSheen: Color.white.opacity(0.65),
                hairline: Color(hex: 0x0E4A5C, alpha: 0.12),
                track: Color(hex: 0x0E4A5C, alpha: 0.10),
                badgeFill: Color(hex: 0x0891B2, alpha: 0.12),
                hudTint: Color(hex: 0xEDF5F8, alpha: 0.72),
                hudBorder: Color(hex: 0x0E7490, alpha: 0.28),
                primaryText: Color(hex: 0x0F222B),
                secondaryText: Color(hex: 0x244756, alpha: 0.78),
                tertiaryText: Color(hex: 0x3C6475, alpha: 0.65),
                accentPrimary: Color(hex: 0x0891B2),
                accentAlert: Color(hex: 0xD92D3A),
                signalThermalPower: Color(hex: 0xD92D3A),
                signalActivity: Color(hex: 0x1D6FE2),
                signalSecondary: Color(hex: 0x2B4A58, alpha: 0.45),
                scopeRed: Color(hex: 0xD92D3A),
                scopeGreen: Color(hex: 0x0F9D58),
                scopeBlue: Color(hex: 0x1D6FE2),
                scopeWhite: Color(hex: 0x1B3642),
                powerStrokeStart: Color(hex: 0xD92D3A),
                powerStrokeEnd: Color(hex: 0xF0525E),
                thermalStroke: Color(hex: 0x0F9D58),
                cpuTotalStroke: Color(hex: 0x1D6FE2),
                eCoreBar: Color(hex: 0x0F9D58),
                pCoreBar: Color(hex: 0xD92D3A),
                memActive: Color(hex: 0x1D6FE2),
                memWired: Color(hex: 0x0F9D58),
                memCompressed: Color(hex: 0x5C7B88),
                diskRead: Color(hex: 0x1D6FE2),
                diskWrite: Color(hex: 0xD92D3A),
                ambientPrimary: Color(hex: 0x38BDF8),
                ambientPrimaryAlpha: 0.16,
                ambientSecondary: Color(hex: 0x2DD4BF),
                ambientSecondaryAlpha: 0.12,
                gridLine: Color(hex: 0x0E7490, alpha: 0.05),
                graticuleLine: Color(hex: 0x0E5A6E, alpha: 0.16),
                graticuleLabel: Color(hex: 0x164E63, alpha: 0.62),
                frostRim: Color.white,
                snowColor: Color(hex: 0x6296B2),
                snowBoost: 1.0,
                showGraticule: true,
                showCornerBrackets: false,
                cornerBracketColor: .clear,
                cornerBracketLength: 0,
                cornerBracketWidth: 0
            )

        case .crimson:
            return InstrumentPalette(
                preset: .crimson,
                isDark: false,
                backgroundStops: [Color(hex: 0xFAF0F1), Color(hex: 0xF4E1E4)],
                windowBackgroundHex: 0xFAF0F1,
                cardFill: Color.white.opacity(0.76),
                cardBorder: Color(hex: 0xC8102E, alpha: 0.24),
                cardBorderHover: Color(hex: 0xC8102E, alpha: 0.45),
                cardTopSheen: Color.white.opacity(0.65),
                hairline: Color(hex: 0x8F1D2C, alpha: 0.12),
                track: Color(hex: 0x8F1D2C, alpha: 0.10),
                badgeFill: Color(hex: 0xD61920, alpha: 0.12),
                hudTint: Color(hex: 0xFAF0F1, alpha: 0.72),
                hudBorder: Color(hex: 0xC8102E, alpha: 0.30),
                primaryText: Color(hex: 0x2A0B10),
                secondaryText: Color(hex: 0x5C222B, alpha: 0.80),
                tertiaryText: Color(hex: 0x7A3D47, alpha: 0.66),
                accentPrimary: Color(hex: 0xD61920),
                accentAlert: Color(hex: 0xE05A2B),
                signalThermalPower: Color(hex: 0xD61920),
                signalActivity: Color(hex: 0xE05A2B),
                signalSecondary: Color(hex: 0xB86B74),
                scopeRed: Color(hex: 0xD61920),
                scopeGreen: Color(hex: 0xE05A2B),
                scopeBlue: Color(hex: 0xB86B74),
                scopeWhite: Color(hex: 0x2A0B10),
                powerStrokeStart: Color(hex: 0xC8102E),
                powerStrokeEnd: Color(hex: 0xF05E34),
                thermalStroke: Color(hex: 0xE05A2B),
                cpuTotalStroke: Color(hex: 0xC8102E),
                eCoreBar: Color(hex: 0xE05A2B),
                pCoreBar: Color(hex: 0xC8102E),
                memActive: Color(hex: 0xC8102E),
                memWired: Color(hex: 0xE06A30),
                memCompressed: Color(hex: 0xC98A92),
                diskRead: Color(hex: 0xE05A2B),
                diskWrite: Color(hex: 0xC8102E),
                ambientPrimary: Color(hex: 0xED1C24),
                ambientPrimaryAlpha: 0.14,
                ambientSecondary: Color(hex: 0xF97316),
                ambientSecondaryAlpha: 0.10,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0x8F1D2C, alpha: 0.12),
                graticuleLabel: Color(hex: 0x7A1E2B, alpha: 0.58),
                frostRim: Color.white,
                snowColor: Color(hex: 0xA86E76),
                snowBoost: 1.0,
                showGraticule: false,
                showCornerBrackets: true,
                cornerBracketColor: Color(hex: 0xD61920, alpha: 0.75),
                cornerBracketLength: 8,
                cornerBracketWidth: 1.2
            )

        case .emerald:
            return InstrumentPalette(
                preset: .emerald,
                isDark: false,
                backgroundStops: [Color(hex: 0xF0F7F1), Color(hex: 0xE3F0E5)],
                windowBackgroundHex: 0xF0F7F1,
                cardFill: Color.white.opacity(0.76),
                cardBorder: Color(hex: 0x4E8700, alpha: 0.24),
                cardBorderHover: Color(hex: 0x4E8700, alpha: 0.46),
                cardTopSheen: Color.white.opacity(0.65),
                hairline: Color(hex: 0x2F5E1E, alpha: 0.12),
                track: Color(hex: 0x2F5E1E, alpha: 0.10),
                badgeFill: Color(hex: 0x5C9E00, alpha: 0.14),
                hudTint: Color(hex: 0xF0F7F1, alpha: 0.72),
                hudBorder: Color(hex: 0x4E8700, alpha: 0.30),
                primaryText: Color(hex: 0x102214),
                secondaryText: Color(hex: 0x284C30, alpha: 0.80),
                tertiaryText: Color(hex: 0x436E4B, alpha: 0.66),
                accentPrimary: Color(hex: 0x4E8C00),
                accentAlert: Color(hex: 0x0D9488),
                signalThermalPower: Color(hex: 0x4E8C00),
                signalActivity: Color(hex: 0x0D9488),
                signalSecondary: Color(hex: 0x6AA387),
                scopeRed: Color(hex: 0x4E8C00),
                scopeGreen: Color(hex: 0x0D9488),
                scopeBlue: Color(hex: 0x15803D),
                scopeWhite: Color(hex: 0x102214),
                powerStrokeStart: Color(hex: 0x4E8C00),
                powerStrokeEnd: Color(hex: 0x0D9488),
                thermalStroke: Color(hex: 0x0D9488),
                cpuTotalStroke: Color(hex: 0x4E8C00),
                eCoreBar: Color(hex: 0x0D9488),
                pCoreBar: Color(hex: 0x4E8C00),
                memActive: Color(hex: 0x4E8C00),
                memWired: Color(hex: 0x0D9488),
                memCompressed: Color(hex: 0x7CAE94),
                diskRead: Color(hex: 0x0D9488),
                diskWrite: Color(hex: 0x4E8C00),
                ambientPrimary: Color(hex: 0x76B900),
                ambientPrimaryAlpha: 0.14,
                ambientSecondary: Color(hex: 0x14B8A6),
                ambientSecondaryAlpha: 0.10,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0x2F5E1E, alpha: 0.12),
                graticuleLabel: Color(hex: 0x285420, alpha: 0.58),
                frostRim: Color.white,
                snowColor: Color(hex: 0x6B9674),
                snowBoost: 1.0,
                showGraticule: false,
                showCornerBrackets: true,
                cornerBracketColor: Color(hex: 0x4E8C00, alpha: 0.75),
                cornerBracketLength: 7,
                cornerBracketWidth: 1.0
            )

        case .frost:
            return InstrumentPalette(
                preset: .frost,
                isDark: false,
                backgroundStops: [Color(hex: 0xEEF6FC), Color(hex: 0xDFEEF9)],
                windowBackgroundHex: 0xEEF6FC,
                cardFill: Color.white.opacity(0.72),
                cardBorder: Color(hex: 0x0284C7, alpha: 0.24),
                cardBorderHover: Color(hex: 0x0284C7, alpha: 0.46),
                cardTopSheen: Color.white.opacity(0.80),
                hairline: Color(hex: 0x0369A1, alpha: 0.12),
                track: Color(hex: 0x0369A1, alpha: 0.10),
                badgeFill: Color(hex: 0x0EA5E9, alpha: 0.14),
                hudTint: Color(hex: 0xEEF6FC, alpha: 0.72),
                hudBorder: Color(hex: 0x0284C7, alpha: 0.30),
                primaryText: Color(hex: 0x0C2234),
                secondaryText: Color(hex: 0x1E4666, alpha: 0.80),
                tertiaryText: Color(hex: 0x3C6B91, alpha: 0.66),
                accentPrimary: Color(hex: 0x0284C7),
                accentAlert: Color(hex: 0x0D9488),
                signalThermalPower: Color(hex: 0x0284C7),
                signalActivity: Color(hex: 0x2563EB),
                signalSecondary: Color(hex: 0x648EB0),
                scopeRed: Color(hex: 0x0284C7),
                scopeGreen: Color(hex: 0x0D9488),
                scopeBlue: Color(hex: 0x2563EB),
                scopeWhite: Color(hex: 0x0C2234),
                powerStrokeStart: Color(hex: 0x0284C7),
                powerStrokeEnd: Color(hex: 0x2563EB),
                thermalStroke: Color(hex: 0x0D9488),
                cpuTotalStroke: Color(hex: 0x0284C7),
                eCoreBar: Color(hex: 0x0D9488),
                pCoreBar: Color(hex: 0x0284C7),
                memActive: Color(hex: 0x0284C7),
                memWired: Color(hex: 0x2563EB),
                memCompressed: Color(hex: 0x7BA4C4),
                diskRead: Color(hex: 0x0284C7),
                diskWrite: Color(hex: 0x0D9488),
                ambientPrimary: Color(hex: 0x38BDF8),
                ambientPrimaryAlpha: 0.18,
                ambientSecondary: Color(hex: 0x60A5FA),
                ambientSecondaryAlpha: 0.14,
                gridLine: Color.clear,
                graticuleLine: Color(hex: 0x0369A1, alpha: 0.14),
                graticuleLabel: Color(hex: 0x0C4A6E, alpha: 0.58),
                frostRim: Color.white,
                snowColor: Color(hex: 0x5B9EC4),
                snowBoost: 1.35,
                showGraticule: false,
                showCornerBrackets: false,
                cornerBracketColor: .clear,
                cornerBracketLength: 0,
                cornerBracketWidth: 0
            )
        }
    }
}

enum TelemetryFormat {
    static func watts(_ value: Float) -> String {
        String(format: "%.1f W", value)
    }

    static func wattsCompact(_ value: Float) -> String {
        String(format: "%.1fW", value)
    }

    static func temp(_ value: Float) -> String {
        String(format: "%.1f°C", value)
    }

    static func tempCompact(_ value: Float) -> String {
        String(format: "%.0f°", value)
    }

    static func percent(_ value: Float) -> String {
        String(format: "%.1f%%", value)
    }

    static func percentCompact(_ value: Float) -> String {
        String(format: "%.0f%%", value)
    }

    static func gib(_ bytes: UInt64) -> String {
        String(format: "%.1f GiB", Double(bytes) / 1_073_741_824.0)
    }

    static func memoryCompact(_ bytes: UInt64) -> String {
        let gib = Double(bytes) / 1_073_741_824.0
        if gib >= 1.0 {
            return String(format: "%.2f GiB", gib)
        }
        return String(format: "%.0f MiB", Double(bytes) / 1_048_576.0)
    }

    static func rate(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576.0 {
            return String(format: "%.1f MiB/s", bytesPerSec / 1_048_576.0)
        }
        return String(format: "%.0f KiB/s", bytesPerSec / 1024.0)
    }

    static func rateShort(_ bytesPerSec: Double) -> String {
        if bytesPerSec >= 1_048_576.0 {
            return String(format: "%.1fM", bytesPerSec / 1_048_576.0)
        }
        return String(format: "%.0fK", bytesPerSec / 1024.0)
    }

    static func diskName(_ disk: cm_disk_t) -> String {
        withUnsafeBytes(of: disk.name) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}
