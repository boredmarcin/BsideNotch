# Changelog

## 0.3.1 - 2026-12-28

### Added
- A light tint for Semi Glass (Settings > Appearance): Black as before, Graphite, Navy, Baby Blue, Plum, Forest or Wine.
- Settings > Sound & Music warns when another app (BetterDisplay, for example) takes over the volume or brightness keys, so the level bar cannot react to them.

### Fixed
- Closing the welcome guide with the red button now counts as finishing it; it no longer comes back at every launch, and Show Again… starts from the first step.
- Welcome guide: calendar access can be allowed right on the Calendar tile, and after a denial the tile leads to System Settings.
- Open at login: errors are shown in the welcome guide too, and when macOS has BsideNotch turned off in Login Items, a hint with a button to System Settings appears.
- Desktop widget: an agent turned off in Settings disappears from the widget too; a widget set to that agent alone says it is hidden.
- Desktop widget: after a crash or force quit it no longer keeps showing old figures as current; within about an hour it asks to open BsideNotch.

## 0.3.0 - 2026-12-21

### Added
- Remove formatting from copied text (Settings > Clipboard, off by default): every ⌘C leaves plain text for ⌘V, with a list of apps whose copies keep their formatting.
- Remove tracking from copied links (Settings > Clipboard, off by default): utm_…, fbclid, gclid and similar parts go, the rest of the address stays.
- Paste several copies together: in the ⌘⇧V panel ⌘Return or ⌘-click marks texts, Return pastes them one under another in the order they were marked.
- Copy Text in the screenshot drawer copies the text in the shot, read on the Mac.

### Fixed
- ⌘⇧V: ⌘1 and Return paste the newest copy also when some copies are pinned; pinned ones are listed right under it.
- ⌘P keeps the same copy selected after it moves, so pressing it again unpins that copy. It no longer acts on the last note.
- Join a call: with several calls at once, the calendar icon opens the one whose start is nearest, not the earliest.
- Volume keys no longer swap an open drawer (files, AirPlay, colours) for the audio outputs.
- Network speed no longer counts VPN traffic twice.
- The colour picker's badge stays on screen near its edges and shows over full-screen apps.
- Network speed shows … instead of 0K until the first reading is in.
- The colour picker's drawer no longer lights up a colour while the pointer is on its header, and the newest colour keeps its ring while the drawer closes.
- An agent's waiting glow goes out after 30 minutes without a sign of life, e.g. when its terminal was closed on an open question.
- Hidden agents no longer glow, wave or tap the trackpad.
- Costs of Claude Opus 5.6 and Sonnet 5.6 are counted.
- More than six icons on a page go on to an extra card instead of disappearing.
- A new screenshot no longer drops the one still in the drawer; the earlier one goes to the tray.
- A screenshot that could not be saved can be copied or saved again; the drawer used to stay open with its buttons off.
- GitHub: a server error keeps the last numbers and no longer blames the token.
- Weather is retried every minute after a failed read, and its bubble no longer asks for a city that is already set.
- The track title comes from the player that is playing, not from a paused Spotify.
- Resumed Claude Code sessions no longer count their earlier messages twice in tokens and costs.
- The microphone colour no longer shows while a device with a microphone only plays sound.
- Allowing Bluetooth no longer announces devices that were already connected.

## 0.2.4 - 2026-12-21

### Added
- Join a call from the calendar: from 10 minutes before an event with a Meet, Zoom, Teams, Webex or FaceTime link until its end, the calendar bubble says so and a click on the calendar icon opens the call. Google calendars show up once the Google account is added in System Settings > Internet Accounts.
- Pinned copies in the clipboard history: ⌘P in the ⌘⇧V panel pins the selected copy; it never expires, lists first and survives Clear.
- Network speed on the left strip (Settings > System & Tools, off by default): download speed under the icon, both directions on hover; read only while the strip is open.
- Color picker on the left strip (Settings > System & Tools, off by default): click the eyedropper, then anywhere on screen; the colour is copied as #RRGGBB, with a badge at the pointer. Hovering the eyedropper shows the last five colours; click one to copy it again.

### Changed
- ⌘⇧V: ⌘1 pastes the newest copy and Return starts on it; the last quick note at the top of the Copies tab moved to ⌘0.
- Settings > Processor & Memory is now System & Tools.

### Fixed
- The area that keeps a side drawer open (files, audio outputs) now matches where the drawer is drawn.

## 0.2.3 - 2026-12-18

### Removed
- Hidden menu bar icons and hiding the System & App Protection Override icon (Settings > Menu Bar). On macOS 27 both relied on a private menu bar mode that also stops calls from an iPhone from ringing on the Mac, and BsideNotch has no way to tell when a call comes in to step aside. After a longer look and some debugging, this does not make sense for now. Icons that were folded come back once BsideNotch 0.2.3 starts.

## 0.2.2 - 2026-12-18

### Added
- Shortcuts off in apps (Settings > General): while an app on this list is in front, ⌘⇧V, ⌘⇧1 and ⌘⇧2 go to that app instead of BsideNotch - for photo and graphics editors that use them.

### Fixed
- Desktop widget: after BsideNotch was replaced by a newer copy, the widget could stay on "Open BsideNotch" for up to an hour; BsideNotch now ends the old widget process when it starts.

## 0.2.1 - 2026-12-18

### Fixed
- Folded menu bar icons (macOS 27): an app that starts while icons are folded now folds too when its icon lands left of the separator, and the separator no longer shows as a thin line while folded.

## 0.2.0 - 2026-12-18

### Added
- Agents desktop widget (small, medium, large): Claude Code and Codex limits as rings with the time to their reset, live sessions and the cost today or this week. Edit Widget picks the agent, the limit, sessions and cost. A click brings forward the agent's session, or opens the menu bar window when there is none. BsideNotch writes the figures to a file in its Application Support folder that the widget may only read; it refreshes when they change, at most every 30 s, and shows "Open BsideNotch" while the app is not running.
- Quick notes can also go to the Notes app (Settings > Clipboard, off by default): each note typed under ⌘⇧1 is added at the end of one note with a name you choose (BsideNotch to start with); the note is made when it is missing. macOS asks once whether BsideNotch may control Notes.
- Hide the System & App Protection Override icon (Settings > Menu Bar, off by default, macOS 27): takes the icon macOS shows while an app uses accessibility access off the menu bar. It relies on a part of macOS that is not public, so a system update may switch it off; BsideNotch must run from the Applications folder, and apps started from elsewhere lose their menu bar icon while it is on.
- Hide menu bar icons (Settings > Menu Bar, off by default): a separator and an arrow join the menu bar; icons ⌘-dragged to the left of the separator hide, the arrow shows them, and they hide again after a delay you choose. Icons do not fold away while another app's menu is open. On macOS 27, with Accessibility allowed and BsideNotch in the Applications folder, folding takes the apps owning those icons off the menu bar on every display (an app with icons on both sides of the separator hides all of them); otherwise the separator is widened past the bar's edge, which on a display without a camera housing leaves the icons under the system's « button. Apps that show only a menu bar icon and start later keep their icon while icons are hidden this way. Tested on macOS 27 on a MacBook display with a camera housing and a Sidecar display.
- Quick notes (Settings > Clipboard, off by default): ⌘⇧1 opens a field, Return keeps the note. Notes have their own tab in the ⌘⇧V window next to Copies (Tab switches), paste like any other entry and never expire.
- Processor & Memory (Settings, off by default): two icons on the left strip with the load in percent under each. Read only while the strip is open, every two seconds.
- GitHub page on the right strip (Settings > GitHub, off by default): four icons with count badges - pull requests waiting for your review, your open pull requests, today's commits and contributions - each with its own bubble; a click opens GitHub. Signs in with the GitHub CLI or a token kept in the Keychain.
- Weather widget on the right strip: turn it on and type a city in Settings > Calendar & Weather; the icon shows the sky, its bubble the temperature and today's high and low (from Open-Meteo; only the city name is sent).
- Music card: a sideways two-finger swipe over the strip changes the track (left = next, right = previous).

### Changed
- Settings reorganised: the sidebar is grouped, every feature has its own page with its switch, options, alerts and permissions (Calendar & Weather, Sound & Music, Batteries & Devices, Camera, Files, Pomodoro, Screenshots), a new Appearance page holds the look, state colours, labels and haptics, and the edge pages only arrange the strips - with an eye on every item to turn it on or off, also the ones that had no switch before (Silent, Mic mute, Keep awake, AI agents, single GitHub widgets). The Alerts page is gone - its thresholds moved to AI Agents and Batteries & Devices.
- Calendar bubble redrawn: the day as a calendar leaf, the next event with the time left to it ("in 2h 15m"), the rest as a list.
- Animations: bubble content blurs from one icon's to the next, icons squeeze and spring back on a click, limit figures roll to their new value, the menu bar window fades in and out, and Reduce Motion in macOS turns every strip animation into a short ease.

## 0.1.9 - 2026-12-15

### Added
- Haptic feedback on a Force Touch trackpad (Settings > General, on by default): a light tap when a strip opens, the pointer moves to another icon, a card or the tray scrolls, and a file is dragged over or dropped on a strip. Agents tap too, felt when a finger rests on the trackpad: two taps when one asks, one when it finishes, three when it stops on an error (own switch).
- State colours (Settings > Agents): the default set, a colour-blind friendly set (purple, blue, orange, yellow) or four colours of your own for an agent waiting, finished, stopped on an error and a renewed limit. The error colour also marks limit and battery alerts, the finished colour also marks charging. A switch shows the state as a symbol in place of the logo (? ✓ ✕ ↻), so it reads without colour; it starts on when macOS has "Differentiate without colour" on.
- Demo mode for screenshots and recordings: launched with `-demo YES`, the app shows fixed sample data in place of real limits, sessions, statistics, devices, clipboard and snippets, and saves nothing.

### Fixed
- Menu bar window: no darker square corners around the rounded glass.
- Clipboard history window in Semi Glass: the same brightness as the strips, where it used to come out much darker.

## 0.1.8 - 2026-12-13

### Added
- Snippets (Settings > Snippets): type a shortcut such as `:sig` in any app and it is replaced by its text. Keys are watched only while at least one snippet exists; nothing typed is stored.
- Clipboard history (Settings > Clipboard, off by default): text and images you copy are kept for 7 days on this Mac; ⌘⇧V shows the last 15 with search, Return pastes. Copies marked as secret by password managers and copied files are skipped.
- Strip look (Settings > General): Black as before, Semi Glass (dark glass that lets the background show through) and an experimental Liquid Glass.
- Polish translation; the app follows the system language. Other languages are welcome as pull requests to `Sources/Localizable.xcstrings`.
- Hidden in apps (Settings > General): while a chosen app is in front, both strips stay hidden and the volume and brightness keys show the system display.

## 0.1.7 - 2026-12-13 (security)

- Security: the Claude Code hook now records only the event name, session id, working folder and notification type. Earlier versions stored the whole hook input (prompts, tool input and output) in `claude-events.jsonl` until the next launch. Hooks installed by an earlier version are replaced at launch.
- The events file and kept screenshots are removed when BsideNotch quits; the hook writes nothing while the app is not running
- The update notice opens only a GitHub page of this repository
- Device names no longer appear in the system log

## 0.1.6 - 2026-12-10

### Fixed
- Keep awake now keeps the display on too; before, only the Mac stayed awake and the screen still turned off and locked.

## 0.1.5 - 2026-12-09

### Added
- A dot on an agent's ring marks how much of the 5-hour window has passed: the arc short of the dot has room, past it you are ahead of the clock.
- AirPlay for the Music app: while Music is running, an AirPlay icon joins the music controls; hover it and click a speaker (HomePod, Apple TV) to play there or stop playing there.

### Changed
- Tray files are larger thumbnails of a fixed size; they no longer grow under the pointer.
- The tray's drawer shows five files at a time; scroll over it to reach the rest. A fade marks the side where more wait.
- Files leave the tray after 30 minutes. Settings > Extras lets you pick 10 minutes, 1 hour or until the app quits.

### Fixed
- A tray with many files no longer runs off the strip's window.

## 0.1.4 - 2026-12-08

### Added
- Screenshots on the frozen screen can be marked up before they are taken: arrows, boxes and blurred areas in a small toolbar under the selection, with undo; Return or the tick takes the shot.
- Statistics: time the agents worked - total, per active day, longest and average session, and per day on hover.
- Settings > Screenshots: mark-up can be turned off, so a frozen shot is taken as soon as the area is picked.
- An agent's ring breathes while the agent is in the middle of a turn.
- Mic mute on the left strip.
- Settings > General: labels of simple controls ("Silent off") can be turned off; labels with information stay.
- Clicking an agent's icon brings the app its session runs in (terminal, editor) to the front - the session that waits for an answer first.

### Changed
- Statistics read the newest logs first: today's figures appear within seconds and a progress bar shows the rest of the 30 days being counted.

### Fixed
- Headphones that are already linked to the Mac are announced when you put them on (when they take over the sound), not only on a new Bluetooth connection; one connection is no longer announced twice.
- A retracting label no longer leaves a small piece hanging next to a strip that has already collapsed.

## 0.1.3 - 2026-12-08

### Fixed
- A crash when the agent label was wider than the strip's window (several sessions or a per-model limit): the label is now capped to the room it has, and the window is no longer sized by its content.

### Changed
- Limits of single models sit on their own compact line under the 5-hour and weekly figures.

## 0.1.2 - 2026-12-08

### Added
- Screenshots with ⌘⇧2 (off by default, Settings > Right Edge): the system area picker, then a drawer at the right edge with Copy, Save and a close button. Left alone, the shot is copied after 8 seconds. Every shot lands in the tray, and the save folder can be chosen.
- Screenshots can freeze the screen while the area is selected (Settings > Right Edge, needs Screen Recording): a slid-out strip, an open menu or a tooltip stays in the shot. Esc or a right click cancels.
- Tray files show Quick Look previews; the hovered file grows into a large preview and has a close button.
- Statistics: summary tiles, a 30-day activity row with streaks, values under the pointer on the charts, day-by-day bars per model and a table of models; 30-day range.
- Claude Code limits of single models (such as the weekly Fable limit) next to the 5-hour and weekly ones.
- Menu bar window: agent status, sessions and today's tokens and value.
- Daily update check against GitHub releases: a dot on the menu bar icon and a Download row (Settings > General to turn it off).

### Changed
- The strip and whatever grows out of it (labels, tray, audio outputs, camera mirror) are drawn as one outline. Labels and drawers slide out of the strip, morph from one icon to the next and slide back in, with their content cut to the outline.
- Alert colours (low battery, agent limit, agent status) glow around that whole outline, open label or drawer included.
- The camera mirror gives way to the label of another icon as soon as the pointer is on it.

- The agent label shows its limits as large figures with reset times.
- The menu bar window is a glass panel that hangs off the menu bar.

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
