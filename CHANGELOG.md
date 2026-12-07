# Changelog

## Unreleased

### Added
- Screenshots with ⌘⇧2 (off by default, Settings > Right Edge): the system area picker, then a drawer at the right edge with Copy, Save and a close button. Left alone, the shot is copied after 8 seconds. Every shot lands in the tray, and the save folder can be chosen.
- Tray files show Quick Look previews; the hovered file grows into a large preview and has a close button.
- Daily update check against GitHub releases: a dot on the menu bar icon and a Download row (Settings > General to turn it off).

### Changed
- The strip and whatever grows out of it (labels, tray, audio outputs, camera mirror) are drawn as one outline. Labels and drawers slide out of the strip, morph from one icon to the next and slide back in, with their content cut to the outline.
- Alert colours (low battery, agent limit, agent status) glow around that whole outline, open label or drawer included.
- The camera mirror gives way to the label of another icon as soon as the pointer is on it.

### Fixed
- Labels and drawers near the ends of the strip no longer run into its curved ends.
- No hairline gap between the strip and a drawer while it resizes.

## 0.1.1 - 2026-12-07

- Connecting or disconnecting a device shows its icon and blinks the inner edge twice (green / red).
- No false low-battery alerts from 0% readings.
- Headphones in their case leave the battery list.
- Nameless Bluetooth links are not announced.
- MIT license.

## 0.1.0 - 2026-12-07

- First public release.
