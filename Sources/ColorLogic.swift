/// Red, green and blue (0...1) of a "#RRGGBB" string; nil when it is not one.
func hexRGB(_ hex: String) -> (r: Double, g: Double, b: Double)? {
    let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
    guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
    return (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
}

/// "#RRGGBB" of red, green and blue given as 0...1; values outside are clamped.
func rgbHex(_ r: Double, _ g: Double, _ b: Double) -> String {
    let byte = { (v: Double) in Int((min(1, max(0, v)) * 255).rounded()) }
    let value = byte(r) << 16 | byte(g) << 8 | byte(b)
    let text = String(value, radix: 16, uppercase: true)
    return "#" + String(repeating: "0", count: 6 - text.count) + text
}

/// Recently picked colours, newest first: `hex` moves to the front, duplicates go, at most `keep` stay.
func recentColors(_ list: [String], adding hex: String, keep: Int = 5) -> [String] {
    Array(([hex] + list.filter { $0 != hex }).prefix(keep))
}
