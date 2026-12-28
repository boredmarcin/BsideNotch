// Self-checks for pure logic; built and run by verify.sh with the files they test.
import CoreGraphics
import Foundation

let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
let size = CGSize(width: 300, height: 380)

let left = panelFrame(edge: .left, size: size, screen: screen)
let right = panelFrame(edge: .right, size: size, screen: screen)
assert(left == CGRect(x: 0, y: 301, width: 300, height: 380))
assert(right == CGRect(x: 1212, y: 301, width: 300, height: 380))

assert(touchesEdge(CGPoint(x: 0, y: 491), edge: .left, panel: left, screen: screen))
assert(!touchesEdge(CGPoint(x: 8, y: 491), edge: .left, panel: left, screen: screen))
assert(!touchesEdge(CGPoint(x: 0, y: 100), edge: .left, panel: left, screen: screen))
assert(touchesEdge(CGPoint(x: 1511.5, y: 491), edge: .right, panel: right, screen: screen))
assert(!touchesEdge(CGPoint(x: 0, y: 491), edge: .right, panel: right, screen: screen))

// Secondary screen to the left of the primary (negative origin).
let other = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
let otherLeft = panelFrame(edge: .left, size: size, screen: other)
assert(touchesEdge(CGPoint(x: -1920, y: 540), edge: .left, panel: otherLeft, screen: other))

print("EdgeGeometry OK")

// MediaKeyLogic
assert(mediaKey(data1: 0x0000_0A00)! == (.volumeUp, true))
assert(mediaKey(data1: 0x0001_0B00)! == (.volumeDown, false))
assert(mediaKey(data1: 0x0007_0A00)!.key == .mute)
assert(mediaKey(data1: 0x0003_0A00)!.key == .brightnessDown)
assert(mediaKey(data1: 0x0010_0A00) == nil) // play/pause is not ours
func remap(_ from: UInt64, _ to: UInt64) -> [String: UInt64] { ["HIDKeyboardModifierMappingSrc": from, "HIDKeyboardModifierMappingDst": to] }
assert(remapsMediaKeys([remap(30064771200, 30064771181)]))        // volume up -> F18, as BetterDisplay does
assert(remapsMediaKeys([remap(280379760050208, 30064771178)]))    // Apple brightness up -> F15
assert(!remapsMediaKeys([]) && !remapsMediaKeys([remap(0x7_0000_0039, 0x7_0000_00E0)])) // Caps Lock -> Control
assert(!remapsMediaKeys([remap(0xC_0000_00E9, 0xC_0000_00EA)]))   // still a volume key
assert(stepped(0.5, up: true, fine: false) == 0.5625)
assert(stepped(0.51, up: false, fine: false) == 0.4375)
assert(stepped(1, up: true, fine: false) == 1)
assert(stepped(0, up: false, fine: true) == 0)
assert(stepped(0.5, up: true, fine: true) == 0.5 + 1 / 64)
print("MediaKeyLogic OK")

// UsageParsing
let now = Date(timeIntervalSince1970: 1_796_640_000)
let codexLog = """
{"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":10.0,"window_minutes":300,"resets_at":1796648809}}}}
{"type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"limit_id":"codex","primary":{"used_percent":34.0,"window_minutes":300,"resets_at":1796648809},"secondary":{"used_percent":9.0,"window_minutes":10080,"resets_at":1796000000}}}}
{"type":"response_item","payload":{}}
{"partial line without end
"""
let codex = codexUsage(jsonl: codexLog, now: now)!
assert(codex.map(\.label) == ["5h", "Week"])
assert(codex[0].percent == 34)          // newest entry wins
assert(codex[1].percent == 0)           // reset time already passed
assert(codexUsage(jsonl: "{}\n", now: now) == nil)
assert(windowLabel(minutes: 1440) == "1d")

let claudeJSON = #"{"five_hour":{"utilization":62.5,"resets_at":"2026-12-07T12:00:00.123+00:00"},"seven_day":{"utilization":18,"resets_at":"2026-12-10T08:00:00Z"},"seven_day_opus":null}"#
let claude = claudeUsage(json: Data(claudeJSON.utf8), now: Date(timeIntervalSince1970: 0))!
assert(claude.map(\.label) == ["5h", "Week"] && claude[0].percent == 62.5 && claude[1].percent == 18)
assert(claude[0].resetsAt != nil && claude[1].resetsAt != nil)
assert(claudeUsage(json: Data("{}".utf8), now: now) == nil)
print("UsageParsing OK")

let cliOutput = """
{"type":"system","subtype":"init"}
{"type":"control_response","response":{"subtype":"success","request_id":"initialize","response":{}}}
{"type":"control_response","response":{"subtype":"success","request_id":"usage","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":10,"resets_at":"2026-12-07T12:40:00.420202+00:00"},"seven_day":{"utilization":74,"resets_at":"2026-12-07T13:00:00.420223+00:00"},"seven_day_opus":null}}}}
"""
let fromCLI = claudeUsage(cliOutput: Data(cliOutput.utf8), now: Date(timeIntervalSince1970: 0))!
assert(fromCLI.map(\.percent) == [10, 74] && fromCLI[0].resetsAt != nil)
assert(claudeUsage(cliOutput: Data(#"{"type":"control_response","response":{"subtype":"error","request_id":"usage"}}"#.utf8), now: now) == nil)
print("Claude CLI parsing OK")

// Cards
assert(nextCard(0, count: 2, delta: -20) == 1)
assert(nextCard(1, count: 2, delta: -20) == 1)
assert(nextCard(1, count: 2, delta: 20) == 0)
assert(nextCard(0, count: 1, delta: -20) == 0)

// BatteryParsing
let bt = #"{"SPBluetoothDataType":[{"device_connected":[{"AirPods Max (M)":{"device_minorType":"Headphones"}},{"Ulanzi Dial":{"device_batteryLevelMain":"100%","device_minorType":"Keyboard"}},{"AirPods Pro":{"device_batteryLevelLeft":"80%","device_batteryLevelRight":"65%","device_batteryLevelCase":"20%"}}],"device_not_connected":[{"KOSS":{"device_batteryLevelMain":"50%"}}]}]}"#
let batteries = bluetoothBatteries(json: Data(bt.utf8))
assert(batteries.map(\.name) == ["Ulanzi Dial", "AirPods Pro"])
assert(batteries[1].percent == 65 && batteries[1].symbol == "airpods.pro")
assert(batterySymbol(name: "Magic Trackpad (M)", kind: "") == "rectangle.and.hand.point.up.left.fill")
assert(batterySymbol(name: "Thing", kind: "") == "battery.75percent")
print("Cards and BatteryParsing OK")

let accessories: [[String: Any]] = [
    ["Type": "InternalBattery", "Name": "InternalBattery-0", "Current Capacity": 80, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "AirPods Max (M)", "Accessory Category": "Headset", "Current Capacity": 71, "Max Capacity": 100, "Part Identifier": "Single", "Group Identifier": "G1", "Is Present": true],
    ["Type": "Accessory Source", "Name": "AirPods Pro", "Part Identifier": "Left", "Group Identifier": "G2", "Current Capacity": 60, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "AirPods Pro", "Part Identifier": "Right", "Group Identifier": "G2", "Current Capacity": 55, "Max Capacity": 100, "Is Charging": true],
    ["Type": "Accessory Source", "Name": "AirPods Pro", "Part Identifier": "Case", "Group Identifier": "G2", "Current Capacity": 10, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "Ulanzi Dial", "Accessory Category": "Mouse", "Current Capacity": 100, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "Gone", "Current Capacity": 5, "Max Capacity": 100, "Is Present": false],
]
let acc = accessoryBatteries(accessories)
assert(acc.map(\.name) == ["AirPods Max (M)", "AirPods Pro", "Ulanzi Dial"])
assert(acc[0].percent == 71 && acc[0].symbol == "airpods.max")
assert(acc[1].percent == 55 && acc[1].charging && acc[1].symbol == "airpods.pro") // lower bud, case ignored
assert(acc[2].symbol == "dial.medium.fill")
print("AccessoryBatteries OK")

let lowCheck = accessoryBatteries([
    ["Type": "Accessory Source", "Name": "Max", "Current Capacity": 14, "Max Capacity": 100, "Low Warn Level": 15],
    ["Type": "Accessory Source", "Name": "Pad", "Current Capacity": 11, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "Dial", "Current Capacity": 10, "Max Capacity": 100],
    ["Type": "Accessory Source", "Name": "Pods", "Current Capacity": 5, "Max Capacity": 100, "Is Charging": true],
])
assert(lowCheck.map(\.low) == [true, false, true, false]) // own warn level 15; default 10; charging never low
print("Low battery OK")
let withIDs = accessoryBatteries([
    ["Type": "Accessory Source", "Name": "Pad", "Current Capacity": 50, "Max Capacity": 100, "Power Source ID": 1368326144],
    ["Type": "Accessory Source", "Name": "Buds", "Part Identifier": "Left", "Group Identifier": "G", "Current Capacity": 50, "Max Capacity": 100, "Power Source ID": 9],
    ["Type": "Accessory Source", "Name": "Buds", "Part Identifier": "Right", "Group Identifier": "G", "Current Capacity": 50, "Max Capacity": 100, "Power Source ID": 7],
])
assert(withIDs.map(\.connection) == ["1368326144", "7"])
print("Connection keys OK")

assert(nearLimit([UsageWindow(label: "5h", percent: 40, resetsAt: nil), UsageWindow(label: "Week", percent: 90, resetsAt: nil)]))
assert(!nearLimit([UsageWindow(label: "5h", percent: 89.9, resetsAt: nil)]))
func fresh(readAfter: Double, shownAfter: Double) -> Bool {   // minutes since the app wrote the file
    widgetDataFresh(written: now, read: now.addingTimeInterval(readAfter * 60), shown: now.addingTimeInterval(shownAfter * 60))
}
assert(fresh(readAfter: 0, shownAfter: 0) && fresh(readAfter: 6, shownAfter: 66))   // app runs, next read is an hour later
assert(fresh(readAfter: 6, shownAfter: 89) && !fresh(readAfter: 6, shownAfter: 90))   // no new read: the entry runs out by itself
assert(fresh(readAfter: 14, shownAfter: 14) && !fresh(readAfter: 15, shownAfter: 15))   // app gone or the Mac slept
assert(!fresh(readAfter: -60, shownAfter: -60))   // clock set back
print("Agent limit OK")

// itemIndex: 3 items of 28 with 10 gaps centred in a strip whose midY is 500 -> content 104 tall, top at 552
let strip = CGRect(x: 0, y: 300, width: 38, height: 400)
assert(itemIndex(at: CGPoint(x: 5, y: 552), strip: strip, count: 3, item: 28, spacing: 10) == 0)
assert(itemIndex(at: CGPoint(x: 5, y: 520), strip: strip, count: 3, item: 28, spacing: 10) == 0) // in the gap, upper half
assert(itemIndex(at: CGPoint(x: 5, y: 500), strip: strip, count: 3, item: 28, spacing: 10) == 1) // middle item
assert(itemIndex(at: CGPoint(x: 5, y: 449), strip: strip, count: 3, item: 28, spacing: 10) == 2)
assert(itemIndex(at: CGPoint(x: 5, y: 600), strip: strip, count: 3, item: 28, spacing: 10) == nil)
assert(itemIndex(at: CGPoint(x: 60, y: 500), strip: strip, count: 3, item: 28, spacing: 10) == nil)
print("Hover index OK")

// Settings-driven helpers
let w5 = UsageWindow(label: "5h", percent: 40, resetsAt: nil), wk = UsageWindow(label: "Week", percent: 80, resetsAt: nil)
assert(nearLimit([w5, wk], limit5h: 90, limitWeek: 75))
assert(!nearLimit([w5, wk], limit5h: 90, limitWeek: 85))
assert(ringOrder([w5, wk], mode: "Week").first == wk)
assert(ringOrder([w5, wk], mode: "max").first == wk)
assert(ringOrder([w5, wk], mode: "5h").first == w5)
var ext = DeviceBattery(name: "Mac", percent: 5, symbol: "laptopcomputer"); ext.external = true
assert(!isLow(ext, fallback: 10, useDeviceLevel: true))
var pods = DeviceBattery(name: "AirPods", percent: 12, symbol: "airpods"); pods.warnAt = 15
assert(isLow(pods, fallback: 10, useDeviceLevel: true))
assert(!isLow(pods, fallback: 10, useDeviceLevel: false))
let screen2 = CGRect(x: 0, y: 0, width: 1000, height: 1000)
assert(panelFrame(edge: .left, size: CGSize(width: 10, height: 100), screen: screen2, position: "upper").midY == 700)
assert(panelFrame(edge: .left, size: CGSize(width: 10, height: 100), screen: screen2, position: "lower").midY == 300)
let t0 = Date(timeIntervalSince1970: 1_000_000)
let rising = [(at: t0, percent: 40.0), (at: t0.addingTimeInterval(1800), percent: 50.0)]
let eta = limitForecast(rising, resetsAt: nil, lookback: 3600, now: t0.addingTimeInterval(1800))!
assert(abs(eta.timeIntervalSince(t0.addingTimeInterval(1800)) - 9000) < 1) // 50% left at 10% per 30 min = 2.5 h
assert(limitForecast(rising, resetsAt: t0.addingTimeInterval(3600), lookback: 3600, now: t0.addingTimeInterval(1800)) == nil)
assert(limitForecast([(at: t0, percent: 80), (at: t0.addingTimeInterval(1200), percent: 5), (at: t0.addingTimeInterval(1700), percent: 6)],
                     resetsAt: nil, lookback: 3600, now: t0.addingTimeInterval(1800)) == nil) // reset in between, too short since
print("Settings helpers OK")

// Token parsing
let claudeLine = Data(#"{"type":"assistant","timestamp":"2026-12-07T09:19:41.356Z","message":{"id":"msg_1","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":100,"output_tokens":5}}}"#.utf8)
let ct = claudeTokens(line: claudeLine)!
assert(ct.id == "msg_1" && ct.tokens == TokenCount(total: 117, output: 5))
assert(claudeTokens(line: Data(#"{"type":"user","timestamp":"2026-12-07T09:19:41Z"}"#.utf8)) == nil)
assert(logProject(line: Data(#"{"type":"user","cwd":"/Users/x/Code/my-app"}"#.utf8)) == "my-app")
assert(logProject(line: Data(#"{"type":"session_meta","payload":{"cwd":"/tmp/demo/"}}"#.utf8)) == "demo")
assert(logProject(line: Data(#"{"type":"user"}"#.utf8)) == nil)
let tokenEntries = [
    TokenEntry(day: "2026-12-07", agent: "Claude Code", model: "a", project: "p1", session: "s1", count: TokenCount(total: 10, output: 1, cost: 1)),
    TokenEntry(day: "2026-12-08", agent: "Claude Code", model: "a", project: "p2", session: "s2", count: TokenCount(total: 5, output: 1, cost: 0.5)),
    TokenEntry(day: "2026-12-08", agent: "Codex", model: "b", project: "p1", session: "s3", count: TokenCount(total: 100, output: 2, cost: 2)),
]
let byModel = tokenTotals(tokenEntries) { $0.model }
assert(byModel.map(\.key) == ["b", "a"] && byModel[1].count == TokenCount(total: 15, output: 2, cost: 1.5))
assert(tokenTotals(tokenEntries) { $0.project }.first?.count.total == 110)
assert(dayStreaks([true, false, true, true, true]) == (3, 3))
assert(dayStreaks([true, true, true, false, true, false]) == (1, 3))
assert(dayStreaks([false, false]) == (0, 0) && dayStreaks([]) == (0, 0))
let scopedJSON = Data(#"{"five_hour":{"utilization":94,"resets_at":"2026-12-09T00:00:00Z"},"seven_day":{"utilization":13,"resets_at":"2026-12-14T00:00:00Z"},"limits":[{"kind":"session","percent":94},{"kind":"weekly_all","percent":13},{"kind":"weekly_scoped","percent":9,"percent_precise":9.4,"resets_at":"2026-12-14T00:00:00Z","scope":{"model":{"display_name":"Fable","id":null}}}]}"#.utf8)
let scopedWindows = claudeUsage(json: scopedJSON, now: parseISO8601("2026-12-08T00:00:00Z")!)!
assert(scopedWindows.map(\.label) == ["5h", "Week", "Fable"] && scopedWindows[2].percent == 9.4 && scopedWindows[2].model)
assert(nearLimit([scopedWindows[2]], limit5h: 5, limitWeek: 90) == false && nearLimit([scopedWindows[2]], limit5h: 90, limitWeek: 9))
let w0 = Date(timeIntervalSince1970: 1_000_000)
assert(workGap(from: nil, to: w0) == 0 && workGap(from: w0, to: w0.addingTimeInterval(90)) == 90)
assert(workGap(from: w0, to: w0.addingTimeInterval(301)) == 0 && workGap(from: w0, to: w0.addingTimeInterval(-5)) == 0)
var worked = TokenCount(total: 1, output: 1, cost: 0, seconds: 60)
worked.add(TokenCount(total: 1, output: 0, cost: 0, seconds: 3600))
assert(worked.seconds == 3660 && workTime(worked.seconds) == "1h 01m" && workTime(125) == "2m" && workTime(20) == "<1m")
print("Token totals OK")
let codexLine = Data(#"{"timestamp":"2026-12-07T09:00:00.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":43407,"output_tokens":622}}}}"#.utf8)
assert(codexTokens(line: codexLine)?.cumulative == TokenCount(total: 43407, output: 622))
assert(codexTokens(line: Data(#"{"timestamp":"2026-12-07T09:00:00Z","payload":{"type":"token_count","info":null}}"#.utf8)) == nil)
var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
assert(dayKey(ct.at, calendar: utc) == "2026-12-07")
print("Token parsing OK")

// Several displays: strips go to the outer edges of the desktop
let builtIn = CGRect(x: 0, y: 0, width: 1800, height: 1169), sidecar = CGRect(x: -1600, y: -31, width: 1600, height: 1200)
assert(outerScreen([builtIn, sidecar], edge: .left) == sidecar)
assert(outerScreen([builtIn, sidecar], edge: .right) == builtIn)
assert(outerScreen([builtIn], edge: .left) == builtIn)
let bandStrip = CGRect(x: 0, y: 400, width: 38, height: 300)
assert(approach(CGPoint(x: 0, y: 500), edge: .left, strip: bandStrip, screen: builtIn) == 1)
assert(approach(CGPoint(x: 20, y: 500), edge: .left, strip: bandStrip, screen: builtIn) == 0.5)
assert(approach(CGPoint(x: 100, y: 500), edge: .left, strip: bandStrip, screen: builtIn) == 0)
assert(approach(CGPoint(x: 0, y: 900), edge: .left, strip: bandStrip, screen: builtIn) == 0)
assert(!touchesEdge(CGPoint(x: -5, y: 500), edge: .left, panel: bandStrip, screen: builtIn)) // on the other display
print("Multi-display OK")

// Agent activity
var tracker = ActivityTracker()
assert(tracker.apply(agent: "Claude Code", session: "a", event: "UserPromptSubmit") == nil && tracker.waitingAgents().isEmpty)
_ = tracker.apply(agent: "Claude Code", session: "a", event: "PreToolUse")
_ = tracker.apply(agent: "Claude Code", session: "a", event: "PermissionRequest")
assert(!tracker.waitingAgents().isEmpty)
_ = tracker.apply(agent: "Claude Code", session: "b", event: "Notification", detail: "idle_prompt")
_ = tracker.apply(agent: "Claude Code", session: "a", event: "PostToolUse")
assert(tracker.waitingAgents().isEmpty)
_ = tracker.apply(agent: "Claude Code", session: "a", event: "Notification", detail: "permission_prompt")
assert(!tracker.waitingAgents().isEmpty)
assert(tracker.apply(agent: "Claude Code", session: "a", event: "Stop") == .done && tracker.waitingAgents().isEmpty)
assert(tracker.apply(agent: "Codex", session: "f", event: "turn_aborted") == .failed)
let hook = claudeHookEvent(line: Data(#"{"hook_event_name":"Notification","session_id":"s1","notification_type":"permission_prompt"}"#.utf8))!
assert(hook.event == "Notification" && hook.session == "s1" && hook.detail == "permission_prompt")
assert(codexActivityEvent(line: Data(#"{"type":"event_msg","payload":{"type":"task_complete"}}"#.utf8)) == "task_complete")
assert(codexActivityEvent(line: Data(#"{"type":"event_msg","payload":{"type":"token_count"}}"#.utf8)) == nil)
// Hook install keeps other tools' hooks, is idempotent and removes cleanly
let cmd = "jq >> BsideNotch/claude-events.jsonl"
let otherTools: [String: Any] = ["model": "opus", "hooks": ["Stop": [["hooks": [["type": "command", "command": "say done"]]]]]]
let on = claudeSettings(otherTools, hookCommand: cmd, install: true)
let stopGroups = (on["hooks"] as! [String: Any])["Stop"] as! [[String: Any]]
assert(stopGroups.count == 2 && on["model"] as? String == "opus")
assert(claudeSettings(on, hookCommand: cmd, install: true) as NSDictionary == on as NSDictionary)
assert(((on["hooks"] as! [String: Any])["Notification"] as! [[String: Any]])[0]["matcher"] as? String == "permission_prompt|elicitation_dialog")
assert(claudeSettings(on, hookCommand: cmd, install: false) as NSDictionary == otherTools as NSDictionary)
assert(claudeSettings([:], hookCommand: cmd, install: false).isEmpty)
let oldHook: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": #"{ cat; echo; } >> "$HOME/Library/Application Support/BsideNotch/claude-events.jsonl" 2>/dev/null || true"#]]]]]]
assert(claudeSettings(oldHook, hookCommand: cmd, install: false).isEmpty)
assert(isReleasePage(URL(string: "https://github.com/boredmarcin/BsideNotch/releases/tag/v0.1.7")!))
assert(!isReleasePage(URL(string: "https://github.com.evil.io/boredmarcin/BsideNotch/")!))
assert(!isReleasePage(URL(string: "file:///boredmarcin/BsideNotch/x")!))
print("Agent activity OK")

// Scrolling: one card per trackpad gesture, momentum ignored
var gate = ScrollGate()
let t = Date()
var steps = 0
gate.reset()   // .began
if gate.feed(delta: -4, inGesture: true, momentum: false, now: t) != nil { steps += 1 }
for i in 1...30 { if gate.feed(delta: -6, inGesture: true, momentum: false, now: t.addingTimeInterval(Double(i) * 0.05)) != nil { steps += 1 } }
for i in 1...30 { if gate.feed(delta: -8, inGesture: false, momentum: true, now: t.addingTimeInterval(1.5 + Double(i) * 0.05)) != nil { steps += 1 } }
assert(steps == 1)
gate.reset()   // next gesture
assert(gate.feed(delta: -20, inGesture: true, momentum: false, now: t.addingTimeInterval(4)) != nil)
// Mouse wheel with line deltas: one notch is enough, a fast burst is one step, after the lock another
var wheel = ScrollGate()
assert(wheel.feed(delta: -1, precise: false, inGesture: false, momentum: false, now: t) != nil)
assert(wheel.feed(delta: -1, precise: false, inGesture: false, momentum: false, now: t.addingTimeInterval(0.1)) == nil)
assert(wheel.feed(delta: -1, precise: false, inGesture: false, momentum: false, now: t.addingTimeInterval(0.5)) != nil)
// A partial precise burst expires instead of finishing later
var partial = ScrollGate()
assert(partial.feed(delta: -8, inGesture: false, momentum: false, now: t) == nil)
assert(partial.feed(delta: -8, inGesture: false, momentum: false, now: t.addingTimeInterval(5)) == nil)
print("Scroll gate OK")

// Easy to hit: right edge exactly at maxX counts, a few points in and a bit above the strip too
let hitStrip = CGRect(x: 1762, y: 450, width: 38, height: 260)
assert(touchesEdge(CGPoint(x: 1800, y: 500), edge: .right, panel: hitStrip, screen: builtIn))
assert(touchesEdge(CGPoint(x: 1795, y: 500), edge: .right, panel: hitStrip, screen: builtIn))
assert(!touchesEdge(CGPoint(x: 1799, y: 700), edge: .right, panel: hitStrip, screen: builtIn))   // thin end: not yet
assert(touchesEdge(CGPoint(x: 1799, y: 680), edge: .right, panel: hitStrip, screen: builtIn))
assert(!touchesEdge(CGPoint(x: 1790, y: 500), edge: .right, panel: hitStrip, screen: builtIn))
assert(!touchesEdge(CGPoint(x: 1800, y: 800), edge: .right, panel: hitStrip, screen: builtIn))
print("Edge hit OK")

// Which agents wait
var who = ActivityTracker()
_ = who.apply(agent: "Claude Code", session: "x", event: "PermissionRequest")
_ = who.apply(agent: "Claude Code", session: "y", event: "PermissionRequest")
assert(who.waitingAgents() == ["Claude Code"])
_ = who.apply(agent: "Claude Code", session: "x", event: "PostToolUse")
assert(who.waitingAgents() == ["Claude Code"])   // session y still waits
_ = who.apply(agent: "Claude Code", session: "y", event: "Stop")
assert(who.waitingAgents().isEmpty)
let asked = Date(timeIntervalSince1970: 1_000_000)
_ = who.apply(agent: "Codex", session: "z", event: "PermissionRequest", now: asked)
assert(who.waitingAgents(now: asked + 1700) == ["Codex"] && who.waitingAgents(now: asked + 1900).isEmpty)   // terminal closed on a question
var busy = ActivityTracker()
let b0 = Date(timeIntervalSince1970: 2_000_000)
_ = busy.apply(agent: "Claude Code", session: "x", event: "UserPromptSubmit", now: b0)
_ = busy.apply(agent: "Codex", session: "y", event: "task_started", now: b0)
assert(busy.workingAgents(now: b0) == ["Claude Code", "Codex"])
_ = busy.apply(agent: "Claude Code", session: "x", event: "PermissionRequest", now: b0)   // waits, so it does not work
_ = busy.apply(agent: "Codex", session: "y", event: "task_complete", now: b0)
assert(busy.workingAgents(now: b0).isEmpty)
_ = busy.apply(agent: "Claude Code", session: "x", event: "PostToolUse", now: b0)
assert(busy.workingAgents(now: b0) == ["Claude Code"] && busy.workingAgents(now: b0.addingTimeInterval(601)).isEmpty)   // silent session
print("Waiting agents OK")

// Limit renewal: a real drop counts, a tiny one or a rise does not
let before = [UsageWindow(label: "5h", percent: 3, resetsAt: nil), UsageWindow(label: "Week", percent: 74, resetsAt: nil)]
assert(limitRenewed(old: before, new: [UsageWindow(label: "5h", percent: 0, resetsAt: nil), UsageWindow(label: "Week", percent: 0, resetsAt: nil)]))
assert(!limitRenewed(old: before, new: [UsageWindow(label: "5h", percent: 0, resetsAt: nil), UsageWindow(label: "Week", percent: 75, resetsAt: nil)]))
print("Limit renewal OK")

// Audio output symbols
assert(outputSymbol(name: "AirPods Max (Marcin)", kind: "bluetooth") == "airpods.max")
assert(outputSymbol(name: "MacBook Pro Speakers", kind: "builtin") == "laptopcomputer")
assert(outputSymbol(name: "LG UltraFine", kind: "display") == "display")
assert(outputSymbol(name: "JBL Flip", kind: "bluetooth") == "headphones")
print("Output symbols OK")

// Output drawer: row 0 of 2 on a left strip, three devices
let dStrip = CGRect(x: 0, y: 400, width: 38, height: 256)   // midY 528
let drawerRect = sideDrawerFrame(strip: dStrip, edge: .left, row: 0, rows: 2, count: 3, item: 28, spacing: 10, pad: 6)
assert(drawerRect == CGRect(x: 38, y: 527, width: 116, height: 40))   // row 0 centre = 528 + 19
assert(drawerIndex(at: CGPoint(x: 50, y: 530), drawer: drawerRect, count: 3, item: 28, spacing: 10, pad: 6) == 0)
assert(drawerIndex(at: CGPoint(x: 100, y: 530), drawer: drawerRect, count: 3, item: 28, spacing: 10, pad: 6) == 1)
assert(drawerIndex(at: CGPoint(x: 150, y: 530), drawer: drawerRect, count: 3, item: 28, spacing: 10, pad: 6) == 2)
let badgeScreen = CGRect(x: 0, y: 0, width: 1000, height: 800)
assert(badgeFrame(at: CGPoint(x: 100, y: 400), size: CGSize(width: 130, height: 34), screen: badgeScreen) == CGRect(x: 116, y: 350, width: 130, height: 34))
assert(badgeFrame(at: CGPoint(x: 990, y: 5), size: CGSize(width: 130, height: 34), screen: badgeScreen) == CGRect(x: 844, y: 21, width: 130, height: 34))
let pickRect = sideDrawerFrame(strip: dStrip, edge: .left, row: 0, rows: 2, count: 1, item: 20, spacing: 6, pad: 6, header: 40, minWidth: 120, rowPitch: 38)
assert(pickRect == CGRect(x: 38, y: 511, width: 120, height: 72))   // header grows it around the same centre, never narrower than 120
assert(drawerIndex(at: CGPoint(x: 100, y: 600), drawer: drawerRect, count: 3, item: 28, spacing: 10, pad: 6) == nil)
let rDrawer = sideDrawerFrame(strip: CGRect(x: 1762, y: 400, width: 38, height: 256), edge: .right, row: 0, rows: 2, count: 3, item: 28, spacing: 10, pad: 6)
assert(rDrawer.maxX == 1762)
print("Output drawer OK")

// Calendar summary: past events dropped, all-day first, dot while something is left
let noon = Date(timeIntervalSince1970: 1_800_000_000)
let evs = [TodayEvent(title: "Past", start: noon - 7200, end: noon - 3600, allDay: false),
           TodayEvent(title: "Call", start: noon + 3600, end: noon + 5400, allDay: false),
           TodayEvent(title: "Holiday", start: noon - 40000, end: noon + 40000, allDay: true),
           TodayEvent(title: "Standup", start: noon - 600, end: noon + 600, allDay: false)]
let cal = calendarSummary(evs, now: noon)
assert(cal.dot && cal.lines.count == 3)
assert(cal.lines[0] == "All day  Holiday" && cal.lines[1] == "Now  Standup" && cal.lines[2].hasSuffix("Call"))
assert(calendarSummary([evs[0]], now: noon) == CalendarSummary(dot: false, lines: ["Nothing more today"]))
assert(cal.events.map(\.title) == ["Holiday", "Standup", "Call"] && cal.more == 0)
assert(calendarUntil(evs[1], now: noon).contains("1") && calendarUntil(evs[3], now: noon) == "Now" && calendarUntil(evs[2], now: noon) == "All day")
assert(meetingLink([nil, "Room 4", "Join: https://meet.google.com/abc-defg-hij?authuser=0 or dial in"])?.host() == "meet.google.com")
assert(meetingLink(["https://us02web.zoom.us/j/123"])?.host() == "us02web.zoom.us")
assert(meetingLink(["https://notzoom.us/j/1", "http://meet.google.com/x", "https://example.com"]) == nil)
let call = TodayEvent(title: "Sync", start: noon + 300, end: noon + 2100, allDay: false, link: URL(string: "https://meet.google.com/a"))
assert(joinableEvent([evs[1], call], now: noon)?.title == "Sync")
let longCall = TodayEvent(title: "All morning", start: noon - 3 * 3600, end: noon + 3600, allDay: false, link: call.link)
assert(joinableEvent([longCall, call], now: noon)?.title == "Sync" && joinableEvent([longCall, call], now: noon - 900)?.title == "All morning")
assert(joinableEvent([call], now: noon - 900) == nil && joinableEvent([call], now: noon + 2100) == nil)
print("Calendar OK")

let forecastJSON = Data(#"{"current":{"temperature_2m":3.4,"weather_code":71,"is_day":0}}"#.utf8)
assert(weatherNow(forecastJSON) == WeatherNow(temperature: 3.4, symbol: "cloud.snow.fill"))
let dailyJSON = Data(#"{"current":{"temperature_2m":3.4,"weather_code":3,"is_day":1},"daily":{"temperature_2m_max":[5.5],"temperature_2m_min":[-1.2]}}"#.utf8)
assert(weatherNow(dailyJSON) == WeatherNow(temperature: 3.4, symbol: "cloud.fill", high: 5.5, low: -1.2))
assert(weatherSymbol(code: 0, day: false) == "moon.stars.fill" && weatherNow(Data("{}".utf8)) == nil)
let placeJSON = Data(#"{"results":[{"name":"Warsaw","latitude":52.23,"longitude":21.01}]}"#.utf8)
assert(weatherPlace(placeJSON)?.latitude == 52.23 && weatherPlace(Data(#"{"results":[]}"#.utf8)) == nil)
print("Weather OK")
assert(splitPage([[1, 2, 3, 4], [5], [6], [7], [8]], max: 6) == [[1, 2, 3, 4, 5, 6], [7, 8]])
assert(splitPage([[1, 2, 3, 4], [5, 6, 7]], max: 6) == [[1, 2, 3, 4], [5, 6, 7]])   // a module is not torn apart
assert(splitPage([[1, 2, 3, 4, 5, 6, 7], [], [8]], max: 6) == [[1, 2, 3, 4, 5, 6], [7, 8]] && splitPage([[Int]](), max: 6).isEmpty)
assert(tokenPrice(model: "claude-opus-5-6")?.read == 0.20 && tokenPrice(model: "claude-sonnet-5-6")?.output == 10)

// Strip layout: parse, defaults, moves between pages, empty pages vanish
let lay = parseLayout("music:1\nbogus:2\nsilent:2", defaults: Layouts.left)
assert(layoutPages(lay) == [["music", "privacy", "output", "mic", "awake", "pomodoro"], ["silent", "mirror"], ["batteries", "cpu", "ram", "net", "picker"]])   // missing modules join their default pages
assert(layoutPages(parseLayout("", defaults: Layouts.left)) == [["privacy", "output", "silent", "mic", "awake", "pomodoro"], ["music", "mirror"], ["batteries", "cpu", "ram", "net", "picker"]])
var def = parseLayout("", defaults: Layouts.left)
def = moveModule(def, "music", toPage: 1, before: "silent")
def = moveModule(def, "mirror", toPage: 3)
assert(layoutPages(def) == [["privacy", "output", "music", "silent", "mic", "awake", "pomodoro"], ["batteries", "cpu", "ram", "net", "picker", "mirror"]])   // page 2 emptied and gone
def = moveModule(def, "pomodoro", toPage: 3)   // past the last page = new page
assert(layoutPages(def) == [["privacy", "output", "music", "silent", "mic", "awake"], ["batteries", "cpu", "ram", "net", "picker", "mirror"], ["pomodoro"]])
assert(parseLayout(layoutText(def), defaults: Layouts.left) == def)
print("Layout OK")

// Agent sessions in the bubble
var st = ActivityTracker()
let s0 = Date(timeIntervalSince1970: 1_000_000)
_ = st.apply(agent: "Claude Code", session: "a", event: "UserPromptSubmit", cwd: "/Users/x/vault", now: s0)
_ = st.apply(agent: "Claude Code", session: "b", event: "PermissionRequest", cwd: "/Users/x/⚡ Developing/bsidenotch", now: s0)
_ = st.apply(agent: "Codex", session: "c", event: "context", cwd: "/tmp/proj", now: s0)
assert(st.sessionText(agent: "Claude Code", now: s0) == "2 sessions: bsidenotch (asks), vault")
assert(st.sessionText(agent: "Codex", now: s0) == "Session: proj")
assert(st.liveSessions(agent: "Claude Code", now: s0).map { "\($0.project) \($0.asks) \($0.working)" } == ["bsidenotch true false", "vault false true"])
_ = st.apply(agent: "Claude Code", session: "a", event: "Stop", now: s0)   // no cwd keeps the project
assert(st.sessionText(agent: "Claude Code", now: s0) == "2 sessions: bsidenotch (asks), vault")
_ = st.apply(agent: "Claude Code", session: "b", event: "SessionEnd", now: s0)
assert(st.sessionText(agent: "Claude Code", now: s0) == "Session: vault")
assert(st.sessionText(agent: "Claude Code", now: s0.addingTimeInterval(ActivityTracker.idle + 1)) == nil)
assert(codexCwd(line: Data(#"{"type":"turn_context","payload":{"cwd":"/a/b"}}"#.utf8)) == "/a/b")
assert(claudeHookEvent(line: Data(#"{"hook_event_name":"Stop","session_id":"s","cwd":"/a/c"}"#.utf8))?.cwd == "/a/c")
var jump = ActivityTracker()
_ = jump.apply(agent: "Claude Code", session: "a", event: "UserPromptSubmit", cwd: "/Users/x/vault", now: s0)
_ = jump.apply(agent: "Claude Code", session: "b", event: "PermissionRequest", cwd: "/Users/x/app", now: s0)
_ = jump.apply(agent: "Codex", session: "c", event: "context", cwd: "/tmp/proj", now: s0)
assert(jump.jumpTarget(agent: "Claude Code", now: s0) == "/Users/x/app")   // the one that asks
_ = jump.apply(agent: "Claude Code", session: "b", event: "PostToolUse", now: s0)
_ = jump.apply(agent: "Claude Code", session: "a", event: "PreToolUse", now: s0.addingTimeInterval(5))
assert(jump.jumpTarget(agent: "Claude Code", now: s0.addingTimeInterval(6)) == "/Users/x/vault")   // else the latest
assert(jump.jumpTarget(agent: "Codex", now: s0) == "/tmp/proj" && jump.jumpTarget(agent: "Codex", now: s0.addingTimeInterval(3 * 3600)) == nil)
print("Agent sessions OK")

// Cost at API list prices
let opusLine = Data(#"{"type":"assistant","timestamp":"2026-12-07T09:00:00Z","message":{"id":"m","model":"claude-opus-5-5","usage":{"input_tokens":1000000,"cache_creation_input_tokens":1000000,"cache_read_input_tokens":1000000,"output_tokens":1000000,"cache_creation":{"ephemeral_1h_input_tokens":0}}}}"#.utf8)
assert(abs(claudeTokens(line: opusLine)!.tokens.cost - (4 + 5 + 0.20 + 20)) < 1e-9)
let hourLine = Data(#"{"type":"assistant","timestamp":"2026-12-07T09:00:00Z","message":{"model":"claude-opus-5-5[1m]","usage":{"cache_creation_input_tokens":1000000,"cache_creation":{"ephemeral_1h_input_tokens":1000000}}}}"#.utf8)
assert(abs(claudeTokens(line: hourLine)!.tokens.cost - 8) < 1e-9)
let unknown = Data(#"{"type":"assistant","timestamp":"2026-12-07T09:00:00Z","message":{"model":"<synthetic>","usage":{"output_tokens":5}}}"#.utf8)
assert(claudeTokens(line: unknown)!.tokens.cost == 0)
let solLine = Data(#"{"timestamp":"2026-12-07T09:00:00Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":2000000,"cached_input_tokens":1000000,"output_tokens":1000000,"total_tokens":3000000}}}}"#.utf8)
assert(abs(codexTokens(line: solLine, model: "gpt-6.2-sol")!.cumulative.cost - (2 + 0.10 + 10)) < 1e-9)
assert(codexModel(line: Data(#"{"type":"turn_context","payload":{"model":"gpt-6.1-sol"}}"#.utf8)) == "gpt-6.1-sol")
print("Token cost OK")

assert(trackText("Radiohead - Reckoner\n") == "Radiohead - Reckoner")
assert(trackText(" - ") == nil)
assert(airPlayDevices("Computer\tcomputer\ttrue\nKitchen\tHomePod\tfalse\n\nbroken\n") == [AirPlayDevice(name: "Computer", symbol: "laptopcomputer", selected: true), AirPlayDevice(name: "Kitchen", symbol: "homepod.fill", selected: false)])
assert(appleScriptString("Marcin\'s \"Pod\" \\") == "\"Marcin\'s \\\"Pod\\\" \\\\\"")
assert(trackText("") == nil)
assert(trackText("- Episode 12") == "Episode 12")
assert(currentTrack(["paused\tA - Old", "playing\tB - Now"]) == "B - Now")
assert(currentTrack(["paused\tA - Old", "paused\tB - Older"]) == "A - Old" && currentTrack(["", "playing\t - "]) == nil)
print("Track text OK")

let zeroAccessory: [[String: Any]] = [["Type": "Accessory Source", "Name": "Magic Trackpad", "Current Capacity": 0, "Max Capacity": 100]]
assert(accessoryBatteries(zeroAccessory).isEmpty)
print("Zero battery reading OK")

assert(isNewer("v0.1.2", than: "0.1.1"))
assert(isNewer("0.1.10", than: "0.1.9"))
assert(isNewer("1.0", than: "0.9.9"))
assert(!isNewer("v0.1.1", than: "0.1.1"))
assert(!isNewer("0.1.0", than: "0.1.1"))
assert(!isNewer("0.1", than: "0.1.0"))
print("Update version OK")

// Hovered tray preview: 3 icons of 28, the middle one 64; the drawer grows and hit areas follow.
let bigDrawer = sideDrawerFrame(strip: dStrip, edge: .left, row: 0, rows: 2, count: 3, item: 28, spacing: 10, pad: 6, big: (1, 64))
assert(bigDrawer.width == drawerRect.width + 36 && bigDrawer.height == drawerRect.height + 36)
assert(drawerIndex(at: CGPoint(x: bigDrawer.minX + 6 + 28 + 4, y: bigDrawer.midY), drawer: bigDrawer, count: 3, item: 28, spacing: 10, pad: 6, big: (1, 64)) == 0)
assert(drawerIndex(at: CGPoint(x: bigDrawer.minX + 6 + 38 + 60, y: bigDrawer.midY), drawer: bigDrawer, count: 3, item: 28, spacing: 10, pad: 6, big: (1, 64)) == 1)
assert(drawerIndex(at: CGPoint(x: bigDrawer.maxX - 10, y: bigDrawer.midY), drawer: bigDrawer, count: 3, item: 28, spacing: 10, pad: 6, big: (1, 64)) == 2)
print("Big drawer item OK")

assert(drawerShift(-60, half: 50, straight: 136) == -18)   // pulled back onto the straight side
assert(drawerShift(-10, half: 20, straight: 136) == -10)   // already fits
assert(drawerShift(30, half: 80, straight: 136) == 0)      // taller than the straight side: centred
// Screenshot marks
let head = arrowHead(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 100, y: 0), size: 10)
assert(head[0] == CGPoint(x: 100, y: 0) && head[1] == CGPoint(x: 90, y: 5) && head[2] == CGPoint(x: 90, y: -5))
let desk = CGRect(x: 0, y: 0, width: 1800, height: 1169), bar = CGSize(width: 180, height: 36)
assert(toolbarOrigin(selection: CGRect(x: 400, y: 400, width: 300, height: 200), bounds: desk, size: bar) == CGPoint(x: 460, y: 356))   // under
assert(toolbarOrigin(selection: CGRect(x: 400, y: 10, width: 300, height: 200), bounds: desk, size: bar).y == 218)   // no room below: above
assert(toolbarOrigin(selection: desk, bounds: desk, size: bar).y == 8)   // whole screen: inside the bottom edge
assert(toolbarOrigin(selection: CGRect(x: 1750, y: 400, width: 40, height: 200), bounds: desk, size: bar).x == 1612)   // kept on screen
print("Screenshot marks OK")
let ringNow = Date(timeIntervalSince1970: 1_000_000)
assert(abs(windowElapsed(UsageWindow(label: "5h", percent: 8, resetsAt: ringNow.addingTimeInterval(4 * 3600)), now: ringNow)! - 0.2) < 0.001)
assert(windowElapsed(UsageWindow(label: "5h", percent: 8, resetsAt: nil), now: ringNow) == nil && windowElapsed(UsageWindow(label: "5h", percent: 8, resetsAt: ringNow.addingTimeInterval(-60)), now: ringNow) == nil)
assert(windowElapsed(UsageWindow(label: "Battery", percent: 80, resetsAt: ringNow.addingTimeInterval(60)), now: ringNow) == nil)
assert(trayWindow(count: 5, offset: 0, visible: 7).range == 0..<5 && trayWindow(count: 20, offset: 0, visible: 7).range == 13..<20)
assert(trayWindow(count: 20, offset: 6, visible: 7).range == 7..<14 && trayWindow(count: 20, offset: 99, visible: 7) == (0..<7, 13))
assert(trayWindow(count: 8, offset: -3, visible: 7).offset == 0)
assert(trayExpired(added: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 1800), minutes: 30))
assert(!trayExpired(added: Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 1799), minutes: 30) && !trayExpired(added: .distantPast, now: Date(), minutes: 0))
assert(sameDevice("AirPods Max", "AirPods Max (Marcin)") && sameDevice("Magic Trackpad", "Magic Trackpad") && !sameDevice("AirPods Max", "AirPods Pro"))
assert(pixelCrop(CGRect(x: 10, y: 20, width: 100, height: 50), view: CGSize(width: 1800, height: 1169), image: CGSize(width: 3600, height: 2338))
       == CGRect(x: 20, y: 2198, width: 200, height: 100))
assert(pixelCrop(CGRect(x: 1750, y: 1100, width: 100, height: 100), view: CGSize(width: 1800, height: 1169), image: CGSize(width: 3600, height: 2338))
       == CGRect(x: 3500, y: 0, width: 100, height: 138))
print("Drawer shift OK")

// ClipboardLogic
let clipNow = Date(timeIntervalSince1970: 1_800_000_000)
let clipOld = ClipEntry(date: clipNow.addingTimeInterval(-8 * 24 * 3600), text: "old")
let clipA = ClipEntry(date: clipNow.addingTimeInterval(-60), text: "Hello")
let clipImage = ClipEntry(date: clipNow.addingTimeInterval(-30), digest: "abc", width: 10, height: 10)
var clips = clipHistory([clipImage, clipA, clipOld], now: clipNow)
assert(clips == [clipImage, clipA])   // older than a week is dropped
clips = clipHistory(clips, adding: ClipEntry(date: clipNow, text: "Hello"), now: clipNow)
assert(clips.count == 2 && clips[0].text == "Hello" && clips[0].date == clipNow)   // same text moves to the top
clips = clipHistory(clips, adding: ClipEntry(date: clipNow, digest: "abc"), now: clipNow)
assert(clips.count == 2 && clips[0].digest == "abc")   // same image too
clips = clipHistory(clips, adding: ClipEntry(date: clipNow, text: "world"), now: clipNow)
assert(clipMatches(clips, query: "", limit: 2).count == 2)
assert(clipMatches(clips, query: " hel ", limit: 15).map(\.text) == ["Hello"])   // any case, images never match a query
assert(clipMatches(clips, query: "zzz", limit: 15).isEmpty)
let clipNote = ClipEntry(date: clipNow - 30 * 86_400, text: "Hello", note: true)
clips = clipHistory(clips + [clipNote], adding: ClipEntry(date: clipNow, text: "Hello"), now: clipNow)
assert(clips.contains(clipNote))   // a month old and the same text as a fresh copy: the note stays
assert(clipMatches(clips, query: "", limit: 15, notes: true) == [clipNote] && !clipMatches(clips, query: "", limit: 15, notes: false).contains(clipNote))
assert(clipHistory(clips, adding: ClipEntry(date: clipNow, text: "Hello", note: true), now: clipNow).filter(\.isNote).count == 1)
// Pinned copies: never expire, list first, keep the pin when copied again
let pinOld = ClipEntry(date: clipNow - 30 * 24 * 3600, text: "keep me", pinned: true)
var pins = clipHistory([pinOld, ClipEntry(date: clipNow - 60, text: "new")], now: clipNow)
assert(pins.count == 2 && clipMatches(pins, query: "", limit: 15, notes: false).first == pinOld)
pins = clipHistory(pins, adding: ClipEntry(date: clipNow, text: "keep me"), now: clipNow)
assert(pins.count == 2 && pins[0].isPinned && pins[0].date == clipNow)
let pinRows = clipCopies([ClipEntry(date: clipNow, text: "newest"), ClipEntry(date: clipNow - 5, text: "older"), pinOld, clipNote], query: "", limit: 3, lastNote: true)
assert(pinRows.map(\.text) == ["Hello", "newest", "keep me"])   // the newest copy stays above the pinned ones
let copiesTab = clipCopies(clips, query: "", limit: 15, lastNote: true)
assert(clipShortcut(0, noteFirst: true) == 0 && clipShortcut(1, noteFirst: true) == 1 && clipShortcut(9, noteFirst: true) == 9 && clipShortcut(10, noteFirst: true) == nil)
assert(clipShortcut(0, noteFirst: false) == 1 && clipShortcut(9, noteFirst: false) == nil)
assert(clipIndex(digit: 0, noteFirst: true) == 0 && clipIndex(digit: 1, noteFirst: true) == 1 && clipIndex(digit: 0, noteFirst: false) == nil && clipIndex(digit: 1, noteFirst: false) == 0)
assert(copiesTab.first == clipNote && copiesTab.filter { $0.text == "Hello" }.count == 1)   // the note leads and its copy is not repeated
assert(!clipCopies(clips, query: "", limit: 15, lastNote: false).contains(clipNote))   // the same note again replaces it
assert(noteHTML("a < b & c\nd") == "<div>a &lt; b &amp; c<br>d</div>")
let noteScript = notesAppendScript(title: "My \"notes\"", text: "say \"hi\"\\")
assert(noteScript.contains("whose name is \"My \\\"notes\\\"\""))                       // quotes cannot end the AppleScript string
assert(noteScript.contains("<div><h1>My \\\"notes\\\"</h1></div><div>say \\\"hi\\\"\\\\</div>"))
assert(hasFormatting(["public.html", "public.utf8-plain-text"]) && !hasFormatting(["public.utf8-plain-text"]))
assert(!hasFormatting(["public.rtf", "public.tiff", "public.utf8-plain-text"]))   // cells and drawings stay whole
assert(cleanLink("https://a.pl/x?utm_source=n&id=5&fbclid=Q#s?utm_a=1") == "https://a.pl/x?id=5#s?utm_a=1")
assert(cleanLink(" https://a.pl/x?UTM_Medium=n\n") == "https://a.pl/x" && cleanLink("https://a.pl/ż?q=a%20b&gclid=1") == "https://a.pl/ż?q=a%20b")
assert(cleanLink("https://youtu.be/abc?si=x&t=10") == "https://youtu.be/abc?t=10" && cleanLink("https://shop.pl/?si=x") == nil)
assert(cleanLink("https://a.pl/x?id=5") == nil && cleanLink("see https://a.pl/?utm_source=n") == nil && cleanLink("utm_source=1") == nil)
let joined = [ClipEntry(date: clipNow, text: "one"), ClipEntry(date: clipNow, text: "two"), ClipEntry(date: clipNow, digest: "d")]
assert(clipMerged(joined, marked: [joined[1].id, joined[2].id, joined[0].id]) == "two\none" && clipMerged(joined, marked: [UUID()]) == nil)
print("ClipboardLogic OK")

// SnippetLogic
var typedTail = ""
for key in ["a", " ", ":", "m", "d", "x"] { typedTail = snippetTyped(typedTail, characters: key, deleting: false) }
typedTail = snippetTyped(typedTail, characters: "\u{7F}", deleting: true)   // Delete takes the "x" back
typedTail = snippetTyped(typedTail, characters: "m", deleting: false)
assert(typedTail == "a :mdm")
let snips = [Snippet(trigger: ":mdm", text: "site"), Snippet(trigger: ":kmdm", text: "long"), Snippet(trigger: "", text: "x"), Snippet(trigger: "m", text: "")]
assert(snippetMatch(typedTail, snips)?.text == "site")
assert(snippetMatch("ok :kmdm", snips)?.text == "long")   // the longest trigger wins
assert(snippetMatch(":md", snips) == nil)
assert(snippetTyped(":md", characters: "\r", deleting: false) == "")   // Return starts over
assert(snippetTyped(":md", characters: "\u{F700}", deleting: false) == "")   // so does an arrow key
assert(snippetTyped(String(repeating: "a", count: 40), characters: "b", deleting: false).count == snippetMemory)
assert(decodeSnippets(encodeSnippets(snips)) == snips && decodeSnippets("junk").isEmpty)
print("SnippetLogic OK")

assert(hexRGB("#FF8000").map { rgbHex($0.r, $0.g, $0.b) } == "#FF8000")
assert(rgbHex(0, 0.02, 2) == "#0005FF")   // leading zeros kept, values clamped
assert(hexRGB("#12345") == nil && hexRGB("nothex") == nil)
assert(rgbHex(1, 0.5, 0) == "#FF8000" && rgbHex(-1, 2, 0.2) == "#00FF33")
assert(recentColors(["#A", "#B", "#C"], adding: "#B") == ["#B", "#A", "#C"])
assert(recentColors(["#1", "#2", "#3", "#4", "#5"], adding: "#6") == ["#6", "#1", "#2", "#3", "#4"])
print("ColorLogic OK")

let gitHubJSON = Data(#"""
{"data":{"viewer":{"login":"octo","year":{"contributionCalendar":{"totalContributions":9,"weeks":[{"contributionDays":[{"contributionCount":0},{"contributionCount":4}]},{"contributionDays":[{"contributionCount":5},{"contributionCount":0}]}]}},
"today":{"totalCommitContributions":3,"commitContributionsByRepository":[{"repository":{"name":"app"},"contributions":{"totalCount":3}}]}},
"reviews":{"issueCount":7,"nodes":[{"title":"Fix zoom","number":12,"reviewDecision":"REVIEW_REQUIRED","repository":{"nameWithOwner":"a/b"},"commits":{"nodes":[{"commit":{"statusCheckRollup":{"state":"SUCCESS"}}}]}}]},
"mine":{"issueCount":1,"nodes":[{"title":"Add x","number":3,"reviewDecision":null,"repository":{"nameWithOwner":"a/c"},"commits":{"nodes":[{"commit":{"statusCheckRollup":null}}]}}]}}}
"""#.utf8)
let gitHub = gitHubSummary(gitHubJSON)!
assert(gitHub.login == "octo" && gitHub.reviewCount == 7 && gitHub.reviews == [GitHubPull(title: "Fix zoom", repo: "a/b", number: 12, checks: "SUCCESS", review: "REVIEW_REQUIRED")])
assert(gitHub.mine == [GitHubPull(title: "Add x", repo: "a/c", number: 3, checks: nil, review: nil)])
assert(gitHub.commitsToday == 3 && gitHub.commitRepos == ["app 3"] && gitHub.yearTotal == 9 && gitHub.days == [0, 4, 5, 0])
assert(gitHub.streak == 2)   // today still empty: the two days before count
assert(gitHubSummary(Data(#"{"message":"Bad credentials"}"#.utf8)) == nil)
assert(gitHubRefused(status: 401, Data()) && gitHubRefused(status: 200, Data(#"{"errors":[{"type":"INSUFFICIENT_SCOPES"}]}"#.utf8)))
assert(!gitHubRefused(status: 502, Data("<html>".utf8)) && !gitHubRefused(status: 200, Data(#"{"errors":[{"type":"RATE_LIMITED"}]}"#.utf8)))
print("GitHub OK")

assert(cpuLoad(from: [100, 50, 800, 0], to: [130, 60, 860, 0]) == 40)   // 40 of 100 ticks were not idle
assert(cpuLoad(from: [1, 1, 1, 1], to: [1, 1, 1, 1]) == nil && cpuLoad(from: [UInt32.max, 0, 0, 0], to: [9, 0, 10, 0]) == 50)   // counter wrapped
assert(memoryUsed(internalPages: 100, purgeable: 20, wired: 30, compressed: 10, pageSize: 4) == 480)
let netOld = ["en0": NetBytes(down: 4_294_967_000, up: 100), "en1": NetBytes(down: 5, up: 5), "utun3": NetBytes(down: 0, up: 0)]
let netNew = ["en0": NetBytes(down: 704, up: 2100), "en7": NetBytes(down: 9_000, up: 9_000), "utun3": NetBytes(down: 900, up: 900)]
assert(networkRate(from: netOld, to: netNew, seconds: 2).map { $0.down == 500 && $0.up == 1000 } == true)   // wrapped counter, new interface and VPN tunnel skipped
assert(networkRate(from: netOld, to: netNew, seconds: 0) == nil && networkRate(from: netOld, to: netNew, seconds: 0.01) == nil)
assert(shortRate(0) == "0K" && shortRate(850_000) == "850K" && shortRate(1_240_000) == "1.2M" && shortRate(12_400_000) == "12M")
print("SystemLoad OK")
