import SwiftUI

/// Colours of agent states, alerts and charging: the built-in set, a colour-blind friendly set, or the user's own four.
enum StatusColors {
    /// Blue and orange stay apart with red-green colour blindness; order: waiting, finished, error, renewed.
    static let friendly = ["#CC79A7", "#56B4E9", "#E69F00", "#F0E442"]
    static let customKeys = [Prefs.colorWaiting, Prefs.colorDone, Prefs.colorFailed, Prefs.colorRenewed]

    static var waiting: Color { pick(0) }
    static var done: Color { pick(1) }      // also charging and a device connecting
    static var failed: Color { pick(2) }    // also limit and battery alerts
    static var renewed: Color { pick(3) }

    static func pick(_ index: Int, palette: String = Prefs.string(Prefs.statusPalette)) -> Color {
        switch palette {
        case "friendly": Color(hex: friendly[index])
        case "custom": Color(hex: Prefs.string(customKeys[index]))
        default: [Color.blue, .green, .red, .yellow][index]
        }
    }
}

extension Color {
    /// Colour of a "#RRGGBB" string; white when the string is not one.
    init(hex: String) {
        let c = hexRGB(hex) ?? (1, 1, 1)
        self.init(red: c.r, green: c.g, blue: c.b)
    }

    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#FFFFFF" }
        return rgbHex(c.redComponent, c.greenComponent, c.blueComponent)
    }
}
