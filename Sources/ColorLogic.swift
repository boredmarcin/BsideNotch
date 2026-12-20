/// Red, green and blue (0...1) of a "#RRGGBB" string; nil when it is not one.
/// "#RRGGBB" for colour components 0...1, clamped.
func hexString(_ r: Double, _ g: Double, _ b: Double) -> String {
    "#" + [r, g, b].map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
}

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
