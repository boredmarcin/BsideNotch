import Foundation

/// Display text for an identifier that doubles as its English label (item ids, usage window labels, statuses);
/// anything without a translation (device names, model names) comes back unchanged.
func localized(_ id: String) -> String { Bundle.main.localizedString(forKey: id, value: id, table: nil) }
