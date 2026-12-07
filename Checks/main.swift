// Self-check for EdgeGeometry: swiftc Sources/EdgeGeometry.swift Checks/main.swift
import CoreGraphics

let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
let size = CGSize(width: 300, height: 380)

let left = panelFrame(edge: .left, size: size, screen: screen)
let right = panelFrame(edge: .right, size: size, screen: screen)
assert(left == CGRect(x: 0, y: 301, width: 300, height: 380))
assert(right == CGRect(x: 1212, y: 301, width: 300, height: 380))

assert(touchesEdge(CGPoint(x: 0, y: 491), edge: .left, panel: left, screen: screen))
assert(!touchesEdge(CGPoint(x: 5, y: 491), edge: .left, panel: left, screen: screen))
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
assert(stepped(0.5, up: true, fine: false) == 0.5625)
assert(stepped(0.51, up: false, fine: false) == 0.4375)
assert(stepped(1, up: true, fine: false) == 1)
assert(stepped(0, up: false, fine: true) == 0)
assert(stepped(0.5, up: true, fine: true) == 0.5 + 1 / 64)
print("MediaKeyLogic OK")
