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
