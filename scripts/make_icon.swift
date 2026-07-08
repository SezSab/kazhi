// Рисува иконата на Kazhi: тъмен градиент + червена waveform.
// Използва се от bundle.sh: swift make_icon.swift <изход.png>
import AppKit

let size = CGFloat(1024)
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

let ctx = NSGraphicsContext.current!.cgContext

// Заоблен квадрат (macOS icon shape)
let inset = size * 0.08
let rect = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let path = CGPath(roundedRect: rect, cornerWidth: size * 0.21, cornerHeight: size * 0.21, transform: nil)
ctx.addPath(path)
ctx.clip()

// Градиент фон
let colors = [
    NSColor(calibratedRed: 0.10, green: 0.10, blue: 0.14, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.16, green: 0.13, blue: 0.22, alpha: 1).cgColor
] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
ctx.drawLinearGradient(gradient,
                       start: CGPoint(x: 0, y: size),
                       end: CGPoint(x: size, y: 0),
                       options: [])

// Waveform барове
let barHeights: [CGFloat] = [0.18, 0.34, 0.58, 0.82, 0.58, 0.34, 0.18]
let barWidth = size * 0.055
let gap = size * 0.045
let totalW = CGFloat(barHeights.count) * barWidth + CGFloat(barHeights.count - 1) * gap
var x = (size - totalW) / 2
for h in barHeights {
    let barH = size * 0.6 * h
    let barRect = CGRect(x: x, y: (size - barH) / 2, width: barWidth, height: barH)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
    ctx.addPath(barPath)
    ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.27, blue: 0.31, alpha: 1).cgColor)
    ctx.fillPath()
    x += barWidth + gap
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("PNG render failed")
}
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
