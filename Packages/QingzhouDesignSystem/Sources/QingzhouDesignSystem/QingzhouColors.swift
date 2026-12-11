import SwiftUI
import QingzhouCore

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

public struct QingzhouPalette: Sendable {
    public let primary: Color
    public let primaryContainer: Color
    public let tertiary: Color
    public let background: Color
    public let surfaceLowest: Color
    public let surfaceLow: Color
    public let surface: Color
    public let onBackground: Color
    public let onSurfaceVariant: Color
    public let outline: Color
    public let primaryGlow: Color
    public let secondaryGlow: Color

    /// Crisp Sapphire & Cool Cloud (Light)
    public static let light = QingzhouPalette(
        primary: Color(hex: 0x2855C7),
        primaryContainer: Color(hex: 0xDCE5FF),
        tertiary: Color(hex: 0x006B5E),
        background: Color(hex: 0xECEFF5),
        surfaceLowest: Color(hex: 0xFFFFFF),
        surfaceLow: Color(hex: 0xF4F6FA),
        surface: Color(hex: 0xE4E9F2),
        onBackground: Color(hex: 0x151A24),
        onSurfaceVariant: Color(hex: 0x535D71),
        outline: Color(hex: 0xC4CDDF),
        primaryGlow: Color(hex: 0x2855C7, alpha: 0.14),
        secondaryGlow: Color(hex: 0x006B5E, alpha: 0.10)
    )

    /// Luminous Sky & Deep Slate (Dark)
    public static let dark = QingzhouPalette(
        primary: Color(hex: 0x93B8FF),
        primaryContainer: Color(hex: 0x183D8E),
        tertiary: Color(hex: 0x6DD8C8),
        background: Color(hex: 0x0B0E14),
        surfaceLowest: Color(hex: 0x161C28),
        surfaceLow: Color(hex: 0x111622),
        surface: Color(hex: 0x1E2636),
        onBackground: Color(hex: 0xE8EDF6),
        onSurfaceVariant: Color(hex: 0x9BA6BC),
        outline: Color(hex: 0x424E66),
        primaryGlow: Color(hex: 0x93B8FF, alpha: 0.16),
        secondaryGlow: Color(hex: 0x6DD8C8, alpha: 0.12)
    )

    public static func current(for colorScheme: ColorScheme) -> QingzhouPalette {
        colorScheme == .dark ? .dark : .light
    }
}

public enum QingzhouCategoryAccent {
    public static let folder = Color(hex: 0xE59B1A)
    public static let image = Color(hex: 0x1E9E68)
    public static let video = Color(hex: 0xE04F5F)
    public static let audio = Color(hex: 0x8B5CF6)
    public static let document = Color(hex: 0x2F80ED)
    public static let archive = Color(hex: 0xEA7C24)
    public static let code = Color(hex: 0x0EA5A4)
    public static let apk = Color(hex: 0x56A82E)
    public static let other = Color(hex: 0x64748B)

    public static func color(for category: FileCategory) -> Color {
        switch category {
        case .folder: return folder
        case .image: return image
        case .video: return video
        case .audio: return audio
        case .document: return document
        case .archive: return archive
        case .code: return code
        case .apk: return apk
        case .other: return other
        }
    }
}
