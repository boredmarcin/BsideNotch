<p align="center">
  <img src="docs/icon.png" width="128" alt="BsideNotch icon">
</p>

<h1 align="center">BsideNotch</h1>

<p align="center">
  A notch that lives on the side of your screen.<br>
  AI agent limits on the right, Mac controls on the left.
</p>

<p align="center">
  Made by <a href="https://github.com/boredmarcin">@boredmarcin</a> · <a href="https://boredmarcin.com">boredmarcin.com</a>
  <br><sub>macOS 26+</sub>
</p>

---

A thin black line sits on each edge; push the cursor against it and a bump slides out.

<p>
  <img src="docs/agents.png" width="49%" alt="Right edge: AI agents with their usage limits">
  <img src="docs/audio-output.png" width="49%" alt="Left edge: audio output drawer">
</p>
<p>
  <img src="docs/volume.png" width="49%" alt="Volume level instead of the system HUD">
  <img src="docs/batteries.png" width="49%" alt="Device batteries, low battery glow">
</p>

## Right edge - AI agents

- **Claude Code** and **Codex** as rings that fill with your usage limit; hover for the 5-hour and weekly limits, reset times and live sessions per project
- **Status in colour only** - nothing pops up: blue while an agent waits for you, green waves when it finishes, red when it fails, yellow when a limit renews, red glow near the end of a limit
- **Calendar** - a dot while events are left today, the list on hover
- **File tray** - drop files on the edge, drag them out later
- **Statistics** - tokens per day and week, with what they would cost at API prices

## Left edge - your Mac

- **Volume and brightness** keys show their level on the strip instead of the system HUD
- **Silent**, **audio output** drawer, **music** controls, **keep awake**
- **Device batteries** (trackpad, AirPods, keyboard...) with a red wave when one runs low; a spin when a device connects
- **Camera mirror** on hover, and a green / orange line while a camera or microphone is in use
- **AirDrop** - drop files on the edge

Scroll on a strip to switch pages. Everything can be turned off and rearranged in Settings, page by page.

## Permissions

Asked for in the welcome guide, never at launch, and each is optional:

| Permission | For |
|---|---|
| Accessibility | Volume and brightness keys instead of the system HUD |
| Bluetooth | Instant connect / disconnect notices |
| Calendar | Today's events |
| Camera | The mirror |

Live Claude Code status needs a small hook in `~/.claude/settings.json`; Settings > AI Agents > Connect adds it (with a backup) and Disconnect removes it. Usage data comes from the agents' own CLI and local logs - nothing leaves your Mac.

## Requirements

macOS 26 or later.

## Build

```sh
brew install xcodegen
xcodegen
open BsideNotch.xcodeproj
```

The Xcode project is generated from `project.yml` and is not committed. Sign with your own team in Xcode - the Accessibility permission is tied to the signature.

## Credits

Agent logos come from [Simple Icons](https://simpleicons.org) (CC0). The logos are trademarks of their respective owners and are used only to identify each tool.
