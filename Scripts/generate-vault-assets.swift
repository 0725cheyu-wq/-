import AppKit
import Foundation

let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()
let bounds = NSRect(origin: .zero, size: size)
NSGradient(colors: [NSColor(calibratedRed: 0.025, green: 0.045, blue: 0.075, alpha: 1), NSColor(calibratedRed: 0.008, green: 0.015, blue: 0.03, alpha: 1)])!.draw(in: bounds, angle: -90)

let outer = NSBezierPath(roundedRect: NSRect(x: 170, y: 150, width: 684, height: 724), xRadius: 74, yRadius: 74)
NSGradient(colors: [NSColor(calibratedRed: 0.30, green: 0.34, blue: 0.39, alpha: 1), NSColor(calibratedRed: 0.055, green: 0.075, blue: 0.10, alpha: 1), NSColor(calibratedRed: 0.20, green: 0.23, blue: 0.27, alpha: 1)])!.draw(in: outer, angle: 0)
NSColor(calibratedRed: 0.70, green: 0.57, blue: 0.32, alpha: 1).setStroke()
outer.lineWidth = 12
outer.stroke()

let door = NSBezierPath(roundedRect: NSRect(x: 225, y: 205, width: 574, height: 574), xRadius: 52, yRadius: 52)
NSColor(calibratedRed: 0.035, green: 0.055, blue: 0.078, alpha: 1).setFill()
door.fill()
NSColor(calibratedRed: 0.48, green: 0.40, blue: 0.25, alpha: 1).setStroke()
door.lineWidth = 7
door.stroke()

for y: CGFloat in [315, 665] {
    let hinge = NSBezierPath(roundedRect: NSRect(x: 810, y: y, width: 36, height: 105), xRadius: 12, yRadius: 12)
    NSColor(calibratedRed: 0.78, green: 0.65, blue: 0.38, alpha: 1).setFill()
    hinge.fill()
}
let center = NSPoint(x: 512, y: 492)
let ring = NSBezierPath(ovalIn: NSRect(x: 345, y: 325, width: 334, height: 334))
NSColor(calibratedRed: 0.72, green: 0.60, blue: 0.36, alpha: 1).setStroke()
ring.lineWidth = 23
ring.stroke()
let inner = NSBezierPath(ovalIn: NSRect(x: 435, y: 415, width: 154, height: 154))
NSGradient(colors: [NSColor(calibratedRed: 0.82, green: 0.71, blue: 0.48, alpha: 1), NSColor(calibratedRed: 0.37, green: 0.29, blue: 0.15, alpha: 1)])!.draw(in: inner, angle: -45)
for i in 0..<6 {
    let a = CGFloat(i) * .pi / 3
    let p = NSBezierPath()
    p.move(to: center)
    p.line(to: NSPoint(x: center.x + cos(a) * 205, y: center.y + sin(a) * 205))
    p.lineWidth = 20
    p.lineCapStyle = .round
    NSColor(calibratedRed: 0.78, green: 0.66, blue: 0.42, alpha: 1).setStroke()
    p.stroke()
    let knob = NSBezierPath(ovalIn: NSRect(x: center.x + cos(a) * 205 - 23, y: center.y + sin(a) * 205 - 23, width: 46, height: 46))
    NSColor(calibratedRed: 0.82, green: 0.71, blue: 0.48, alpha: 1).setFill()
    knob.fill()
}
let hub = NSBezierPath(ovalIn: NSRect(x: 470, y: 450, width: 84, height: 84))
NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.16, alpha: 1).setFill()
hub.fill()
NSColor(calibratedRed: 0.88, green: 0.76, blue: 0.52, alpha: 1).setStroke()
hub.lineWidth = 9
hub.stroke()
image.unlockFocus()

guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { fatalError("PNG export failed") }
let root = URL(fileURLWithPath: "Sources/Assets.xcassets", isDirectory: true)
let icon = root.appendingPathComponent("AppIcon.appiconset", isDirectory: true)
let launch = root.appendingPathComponent("LaunchVault.imageset", isDirectory: true)
try FileManager.default.createDirectory(at: icon, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: launch, withIntermediateDirectories: true)
try png.write(to: icon.appendingPathComponent("AppIcon.png"))
try png.write(to: launch.appendingPathComponent("LaunchVault.png"))
