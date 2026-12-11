// Renders an SVG to an exact-size PNG using AppKit's native SVG support.
// Usage: swift render_icon.swift <input.svg> <output.png> <pixels>
import AppKit
let args = CommandLine.arguments
guard args.count == 4, let px = Int(args[3]) else { fputs("usage: in.svg out.png px\n", stderr); exit(2) }
guard let img = NSImage(contentsOfFile: args[1]) else { fputs("cannot load svg\n", stderr); exit(1) }
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: px, height: px)
NSGraphicsContext.saveGraphicsState()
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
ctx.imageInterpolation = .high
NSGraphicsContext.current = ctx
NSColor.clear.set()
NSRect(x: 0, y: 0, width: px, height: px).fill()
img.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .sourceOver, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()
let srgb = rep.converting(to: .sRGB, renderingIntent: .default) ?? rep
guard let data = srgb.representation(using: .png, properties: [:]) else { exit(1) }
try! data.write(to: URL(fileURLWithPath: args[2]))
