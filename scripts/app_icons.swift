// Draws the icon files that flutter_launcher_icons cannot make. Run it through
// scripts/generate_app_icons.sh, from the repository root.
//
// The two sources in assets/branding/ are 1024px pictures on a dark background.
// Wherever a picture sits on a larger surface (Android adaptive icon, web
// maskable icon, splash) its edges fade into one flat colour, so no square
// border shows.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let sourceSize = 1024

/// Radii, in source pixels, between which the picture fades into the flat
/// colour. The notes, the hat and the sparkles all stay inside 440.
let fadeFrom = 452.0
let fadeTo = 506.0

/// Width of the picture as a share of the 108dp Android layer: the art then
/// reaches 32dp from the centre, inside the 33dp safe zone.
let adaptiveScale = 0.70

/// The same for web maskable icons, whose safe zone is 80% of the width.
let maskableScale = 0.90

struct Variant {
  let source: String
  let androidName: String
}

let lime = Variant(source: "assets/branding/icon-lime.jpg", androidName: "launcher_icon")
let mint = Variant(source: "assets/branding/icon-mint.jpg", androidName: "launcher_icon_mint")

let densities: [(name: String, scale: Double)] = [
  ("mdpi", 1), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4),
]

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data((message + "\n").utf8))
  exit(2)
}

func makeContext(_ size: Int, opaque: Bool) -> CGContext {
  let alpha: CGImageAlphaInfo = opaque ? .noneSkipLast : .premultipliedLast
  guard
    let context = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
      space: sRGB, bitmapInfo: alpha.rawValue)
  else { fail("Non riesco a preparare un'immagine di \(size) px.") }
  context.interpolationQuality = .high
  return context
}

struct Art {
  /// The picture as delivered, opaque.
  let full: CGImage
  /// The same picture with transparent, faded edges.
  let faded: CGImage
  let background: [Int]

  var hex: String { "#" + background.map { String(format: "%02X", $0) }.joined() }
  var color: CGColor {
    CGColor(colorSpace: sRGB, components: background.map { CGFloat($0) / 255 } + [1])!
  }
}

func load(_ variant: Variant) -> Art {
  guard
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: variant.source) as CFURL, nil),
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
    image.width == sourceSize, image.height == sourceSize
  else { fail("\(variant.source) manca o non è un'immagine \(sourceSize)×\(sourceSize).") }

  let context = makeContext(sourceSize, opaque: false)
  context.draw(image, in: CGRect(x: 0, y: 0, width: sourceSize, height: sourceSize))
  let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
  let centre = Double(sourceSize - 1) / 2

  // The flat colour is the median of a ring just outside the art.
  var ring: [[UInt8]] = [[], [], []]
  for step in 0..<720 {
    let angle = Double(step) * .pi / 360
    let x = Int(centre + cos(angle) * 490)
    let y = Int(centre + sin(angle) * 490)
    for channel in 0..<3 { ring[channel].append(pixels[(y * sourceSize + x) * 4 + channel]) }
  }
  let background = ring.map { Int($0.sorted()[$0.count / 2]) }

  for y in 0..<sourceSize {
    for x in 0..<sourceSize {
      let radius = hypot(Double(x) - centre, Double(y) - centre)
      let t = min(max((radius - fadeFrom) / (fadeTo - fadeFrom), 0), 1)
      let alpha = 1 - t * t * (3 - 2 * t)
      // Premultiplied: the four channels scale together.
      for channel in 0..<4 {
        let index = (y * sourceSize + x) * 4 + channel
        pixels[index] = UInt8((Double(pixels[index]) * alpha).rounded())
      }
    }
  }
  return Art(full: image, faded: context.makeImage()!, background: background)
}

func createFolder(for path: String) -> URL {
  let url = URL(fileURLWithPath: path)
  do {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
  } catch {
    fail("Non riesco a creare la cartella di \(path).")
  }
  return url
}

/// Writes a square PNG of `size` px with `image` centred at `scale` of the
/// width over `fill`; without `fill` the rest stays transparent.
func writeImage(_ image: CGImage, to path: String, size: Int, scale: Double = 1, fill: CGColor?) {
  let context = makeContext(size, opaque: fill != nil)
  if let fill {
    context.setFillColor(fill)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
  }
  let side = Double(size) * scale
  let inset = (Double(size) - side) / 2
  context.draw(image, in: CGRect(x: inset, y: inset, width: side, height: side))

  guard
    let file = CGImageDestinationCreateWithURL(
      createFolder(for: path) as CFURL, UTType.png.identifier as CFString, 1, nil)
  else { fail("Non riesco a scrivere \(path).") }
  CGImageDestinationAddImage(file, context.makeImage()!, nil)
  if !CGImageDestinationFinalize(file) { fail("Non riesco a scrivere \(path).") }
}

func writeText(_ text: String, to path: String) {
  do {
    try text.write(to: createFolder(for: path), atomically: true, encoding: .utf8)
  } catch {
    fail("Non riesco a scrivere \(path).")
  }
}

func writeAndroid(_ art: Art, _ name: String) {
  let res = "android/app/src/main/res"
  for density in densities {
    writeImage(
      art.faded, to: "\(res)/drawable-\(density.name)/\(name)_foreground.png",
      size: Int(108 * density.scale), scale: adaptiveScale, fill: nil)
    // Android 7 and older have no adaptive icons.
    writeImage(
      art.full, to: "\(res)/mipmap-\(density.name)/\(name).png",
      size: Int(48 * density.scale), fill: art.color)
  }
  writeText(
    """
    <?xml version="1.0" encoding="utf-8"?>
    <adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
        <background android:drawable="@color/\(name)_background"/>
        <foreground android:drawable="@drawable/\(name)_foreground"/>
    </adaptive-icon>

    """, to: "\(res)/mipmap-anydpi-v26/\(name).xml")
  print("Android: \(name), fondo \(art.hex)")
}

func writeSources() {
  let limeArt = load(lime)
  let mintArt = load(mint)

  writeAndroid(limeArt, lime.androidName)
  writeAndroid(mintArt, mint.androidName)
  writeText(
    """
    <?xml version="1.0" encoding="utf-8"?>
    <resources>
        <color name="\(lime.androidName)_background">\(limeArt.hex)</color>
        <color name="\(mint.androidName)_background">\(mintArt.hex)</color>
    </resources>

    """, to: "android/app/src/main/res/values/launcher_icon_colors.xml")

  let iconSet = "ios/Runner/Assets.xcassets/AppIconMint.appiconset"
  writeImage(
    mintArt.full, to: "\(iconSet)/AppIconMint.png", size: sourceSize, fill: mintArt.color)
  writeText(
    """
    {
      "images" : [
        {
          "filename" : "AppIconMint.png",
          "idiom" : "universal",
          "platform" : "ios",
          "size" : "1024x1024"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }

    """, to: "\(iconSet)/Contents.json")
  print("iOS: AppIconMint")

  writeImage(
    limeArt.faded, to: "assets/branding/splash-lime.png", size: sourceSize, fill: limeArt.color)
  print("Splash: assets/branding/splash-lime.png, fondo \(limeArt.hex)")

  // pubspec.yaml repeats the colour by hand, for the splash and the web.
  let pubspec = (try? String(contentsOfFile: "pubspec.yaml", encoding: .utf8)) ?? ""
  if !pubspec.contains("  color: \"\(limeArt.hex)\"") {
    fail("In pubspec.yaml il fondo dello splash deve essere \(limeArt.hex).")
  }
}

func writeMaskable() {
  let art = load(lime)
  for size in [192, 512] {
    writeImage(
      art.faded, to: "web/icons/Icon-maskable-\(size).png", size: size, scale: maskableScale,
      fill: art.color)
  }
  print("Web: icone maskable")
}

switch CommandLine.arguments.dropFirst().first {
case "sources": writeSources()
case "maskable": writeMaskable()
default: fail("Uso: swift scripts/app_icons.swift sources|maskable")
}
