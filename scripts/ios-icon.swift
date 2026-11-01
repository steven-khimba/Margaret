import AppKit
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2,
  let bitmap = CGContext(
    data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 4096,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else {
  fatalError("Pass the destination PNG path")
}
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(cgContext: bitmap, flipped: false)
NSColor(calibratedRed: 0.12, green: 0.25, blue: 0.20, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
let font = NSFont(name: "Georgia", size: 640) ?? NSFont.boldSystemFont(ofSize: 640)
let attributes: [NSAttributedString.Key: Any] = [
  .font: font,
  .foregroundColor: NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.88, alpha: 1),
]
let letter = "M" as NSString
let size = letter.size(withAttributes: attributes)
letter.draw(
  at: NSPoint(x: (1024 - size.width) / 2, y: (1024 - size.height) / 2 + 18),
  withAttributes: attributes)
NSGraphicsContext.restoreGraphicsState()
guard let image = bitmap.makeImage(),
  let destination = CGImageDestinationCreateWithURL(
    URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, UTType.png.identifier as CFString, 1,
    nil)
else { fatalError("Could not encode icon") }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not save icon") }
