import TokenMeterKit
import TokenMeterUI
import SwiftUI

/// The colors of the agents and the models, the same on every page (P-024).
/// One color per model, not shades per provider: two models of a provider stay
/// easy to tell apart. Sixteen colors cannot all stay apart for color-blind
/// eyes: the name is always written next to the color, never the color alone.
enum UsagePalette {
    /// In the order the models are first seen (`SeenModels`). After the last
    /// one the colors start again.
    static let models: [Color] = [
        Color(light: 0x2A78D6, dark: 0x3987E5),
        Color(light: 0xEB6834, dark: 0xD95926),
        Color(light: 0x1BAF7A, dark: 0x199E70),
        Color(light: 0xEDA100, dark: 0xC98500),
        Color(light: 0xE87BA4, dark: 0xD55181),
        Color(light: 0x008300, dark: 0x0CA30C),
        Color(light: 0x6250D6, dark: 0x9085E9),
        Color(light: 0xC11432, dark: 0xFD8A8A),
        Color(light: 0x6BCEFF, dark: 0xB1E3FE),
        Color(light: 0x712482, dark: 0x8A3D9A),
        Color(light: 0x64DE8C, dark: 0x80F9A5),
        Color(light: 0x753C05, dark: 0x954D05),
        Color(light: 0xBB88F5, dark: 0xCFA9FF),
        Color(light: 0x1D44A3, dark: 0x325CBD),
        Color(light: 0x035B44, dark: 0x057558),
        Color(light: 0x9649A7, dark: 0xAF62C1),
    ]

    static let agents: [AgentID: Color] = [
        .claudeCode: Color(light: 0xD75A21, dark: 0xEF713B),
        .codex: Color(light: 0x01976D, dark: 0x10A87A),
        .geminiCLI: Color(light: 0x1A73D5, dark: 0x2E83E6),
        .copilot: Color(light: 0x7536A2, dark: 0xAE57BB),
        .openCode: Color(light: 0xC79F00, dark: 0xE6BC17),
    ]
}
