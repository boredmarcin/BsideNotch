<p align="center">
  <img src="docs/banner.jpg" alt="BsideNotch - a notch on the side of your screen: AI agents on the right, your Mac on the left">
</p>

<p align="center">
  Made by <a href="https://github.com/boredmarcin">@boredmarcin</a> · <a href="https://boredmarcin.com">boredmarcin.com</a>
  <br><sub>macOS 26+</sub>
</p>

---

A thin black line sits on each edge; push the cursor against it and a bump slides out.

<p align="center">
  <img src="docs/agents.jpg" width="32%" alt="Right edge: Claude Code and Codex with their usage limits">
  <img src="docs/calendar.jpg" width="32%" alt="Today's events on the right edge">
  <img src="docs/batteries.jpg" width="32%" alt="Device batteries on the left edge">
</p>
<p align="center">
  <img src="docs/music.jpg" width="32%" alt="Music controls">
  <img src="docs/controls.jpg" width="32%" alt="Left edge: sound, keep awake and microphone">
  <img src="docs/menu.jpg" width="32%" alt="Menu bar window with limits and batteries">
</p>
<p align="center">
  <img src="docs/settings-clipboard.jpg" width="49%" alt="Settings: clipboard history">
  <img src="docs/settings-statistics.jpg" width="49%" alt="Settings: usage statistics">
</p>

## Right edge - AI agents

- **Claude Code** and **Codex** as rings that fill with your usage limit; hover for the 5-hour and weekly limits, reset times and live sessions per project
- **Status in colour only** - nothing pops up: blue while an agent waits for you, green waves when it finishes, red when it fails, yellow when a limit renews, red glow near the end of a limit
- **Calendar** - a dot while events are left today; on hover the day, the next event with the time left to it, and the rest. From 10 minutes before a Meet, Zoom, Teams or Webex call a click joins it. Google calendars come in through System Settings > Internet Accounts
- **Weather** - the sky as an icon, the temperature and today's high and low in its bubble
- **GitHub page** - pull requests waiting for your review, your open pull requests, today's commits and contributions, each with a count badge
- **File tray** - drop files on the edge, drag them out later
- **Statistics** - tokens per day and week, with what they would cost at API prices
- **Desktop widget** - limit rings, reset times, live sessions and today's cost in a small, medium or large widget; Edit Widget picks what it shows

## Left edge - your Mac

- **Volume and brightness** keys show their level on the strip instead of the system HUD; Settings warns when another app, such as BetterDisplay, takes these keys over
- **Silent**, **audio output** drawer, **music** controls (a sideways two-finger swipe changes the track), **keep awake**
- **Processor and memory** load in percent, read only while the strip is open; network speed the same way
- **Color picker** - an eyedropper on the left strip copies any colour on screen as #RRGGBB; hover it for the last five colours, click one to copy it again
- **Device batteries** (trackpad, AirPods, keyboard...) with a red wave when one runs low; a spin when a device connects
- **Camera mirror** on hover, and a green / orange line while a camera or microphone is in use
- **AirDrop** - drop files on the edge

## Anywhere

- **Clipboard history** - Cmd+Shift+V opens the last 15 things you copied (text and images) with search; Return pastes. A week of history is kept and can be browsed in Settings. Cmd+P pins a copy so it stays and lists first; Cmd+Return marks several to paste together
- **Cleaner copies** - every copied text without its formatting and every copied link without tracking parameters, each with its own switch
- **Quick notes** - Cmd+Shift+1 opens a field, Return keeps the note; notes have their own tab in the clipboard window and can also go to a note in the Notes app
- **Screenshots** - Cmd+Shift+2, then copy, save, drag out or copy the text in the shot (read on the Mac)
- **Snippets** - type a shortcut such as `:sig` in any app and it is replaced by its text
- **Three looks** for the strips: black, dark glass with a light tint of your choice (graphite, navy, baby blue, plum, forest, wine), or the system's Liquid Glass (experimental)
- **Hidden in apps** you choose, e.g. games or full-screen video, and **shortcuts left to apps** that use ⌘⇧V, ⌘⇧1 or ⌘⇧2 themselves, e.g. photo editors
- English and Polish

Scroll on a strip to switch pages. Everything can be turned off and rearranged in Settings, page by page.

## Permissions

Asked for in the welcome guide, never at launch, and each is optional:

| Permission | For |
|---|---|
| Accessibility | Volume and brightness keys instead of the system HUD; pasting from the clipboard history; snippets |
| Automation | Asking Spotify or Music which track is playing; adding quick notes to the Notes app |
| Bluetooth | Instant connect / disconnect notices |
| Calendar | Today's events |
| Camera | The mirror |

Live Claude Code status needs a small hook in `~/.claude/settings.json`; Settings > AI Agents > Connect adds it (with a backup) and Disconnect removes it. The hook passes on only the event name, session id, working folder and notification type - never prompts, tool input or output - and only while BsideNotch runs. Usage data comes from the agents' own CLI and local logs - nothing leaves your Mac.

The weather widget is off until you turn it on and type a city in Settings > Calendar & Weather; then the city name goes to [Open-Meteo](https://open-meteo.com) to get its temperature, and nothing else.

The GitHub page is off until you turn it on in Settings > GitHub. It then asks api.github.com every five minutes for your pull requests, review requests and contributions, with the token of the GitHub CLI (`gh`) or one you paste, which is kept in the Keychain.

A screenshot taken with Cmd+Shift+2 is copied to the clipboard on its own after 8 seconds unless you close it first, so it also reaches Universal Clipboard and clipboard managers. Shots kept in the tray are deleted when they leave it and when BsideNotch quits.

Clipboard history is off until you turn it on. It keeps copied text and images for 7 days in `~/Library/Application Support/BsideNotch/Clipboard`, readable only by your account, and removes older ones by itself. Copies that password managers mark as secret, and copied files, are not recorded. Removing formatting and link tracking also works with the history off; nothing is stored then. Quick notes typed under ⌘⇧1 are kept in the same folder until you remove them. With "Also add quick notes to the Notes app" on, each one is also added to a note in Notes (macOS asks for permission to control Notes the first time).

The desktop widget reads the figures from `~/Library/Application Support/BsideNotch/Widget/agents.json` (limits, project names of live sessions, cost); BsideNotch rewrites the file when they change and deletes it when it quits. The widget runs sandboxed and may read only that folder.

Snippets need BsideNotch to watch the keys you type in other apps. It does so only while at least one snippet exists, remembers just the last 32 characters in memory and never writes them anywhere; macOS does not show it what you type in password fields. Snippets themselves are saved unencrypted in the app's preferences, so do not keep passwords in them.

## Requirements

macOS 26 or later.

## Build

```sh
brew install xcodegen
xcodegen
open BsideNotch.xcodeproj
```

The Xcode project is generated from `project.yml` and is not committed. Sign with your own team in Xcode - the Accessibility permission is tied to the signature.

## Download

Get the latest `BsideNotch-x.y.z.dmg` from [Releases](https://github.com/boredmarcin/BsideNotch/releases), open it and drag BsideNotch to Applications. Signed with Developer ID and notarized by Apple.

## Credits

Agent logos come from [Simple Icons](https://simpleicons.org) (CC0). The logos are trademarks of their respective owners and are used only to identify each tool.

## License

[MIT](LICENSE)

<p align="center">
  <img src="docs/banner-icon.jpg" alt="BsideNotch: AI agent limits, volume and brightness, clipboard history, snippets">
</p>
