// swift infra/qa/compare-mobile.swift <capture directory> [exported XCTest attachments]
// Expects reference-<screen>.png from iOS and android-<screen>.png from Android.
import AppKit
import Foundation
import ImageIO

let width = 400
let tile = 8

struct Raster {
    let height: Int
    let pixels: [UInt8]

    init(_ url: URL) throws {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw NSError(domain: "Unreadable screenshot: \(url.lastPathComponent)", code: 1)
        }
        height = Int((Double(image.height * width) / Double(image.width)).rounded())
        var data = [UInt8](repeating: 255, count: width * height)
        let imageHeight = height
        try data.withUnsafeMutableBytes { bytes in
            guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: imageHeight,
                bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
                throw NSError(domain: "Could not normalize screenshot", code: 2)
            }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: imageHeight))
        }
        pixels = data
    }
}

// Mean local structural similarity, using nonoverlapping tiles and 8-bit luminance.
func similarity(_ a: Raster, _ b: Raster) -> Double {
    let bottom = min(a.height, b.height) - 24
    let n = Double(tile * tile)
    var total = 0.0
    var count = 0
    for y in stride(from: 48, through: bottom - tile, by: tile) {
        for x in stride(from: 0, through: width - tile, by: tile) {
            var sx = 0.0, sy = 0.0, sxx = 0.0, syy = 0.0, sxy = 0.0
            for j in y..<(y + tile) {
                for i in x..<(x + tile) {
                    let p = Double(a.pixels[j * width + i]), q = Double(b.pixels[j * width + i])
                    sx += p; sy += q; sxx += p * p; syy += q * q; sxy += p * q
                }
            }
            let mx = sx / n, my = sy / n
            let covariance = sxy / n - mx * my
            let variance = (sxx + syy) / n - mx * mx - my * my
            total += (2 * mx * my + 6.5025) * (2 * covariance + 58.5225)
                / ((mx * mx + my * my + 6.5025) * (variance + 58.5225))
            count += 1
        }
    }
    return total / Double(count)
}

guard (2...3).contains(CommandLine.arguments.count) else {
    fatalError("Usage: swift infra/qa/compare-mobile.swift <capture directory> [exported XCTest attachments]")
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
if CommandLine.arguments.count == 3 {
    struct Attachment: Decodable {
        let suggestedHumanReadableName: String
        let exportedFileName: String
    }
    struct Test: Decodable { let attachments: [Attachment] }
    let exported = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let manifest = try Data(contentsOf: exported.appendingPathComponent("manifest.json"))
    for test in try JSONDecoder().decode([Test].self, from: manifest) {
        for attachment in test.attachments where attachment.suggestedHumanReadableName.hasPrefix("reference-") {
            let name = attachment.suggestedHumanReadableName.prefix { $0 != "_" }
            let data = try Data(contentsOf: exported.appendingPathComponent(attachment.exportedFileName))
            try data.write(to: directory.appendingPathComponent(String(name) + ".png"), options: .atomic)
        }
    }
}
let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    .filter { $0.hasPrefix("reference-") && $0.hasSuffix(".png") }.sorted()
guard !names.isEmpty else { fatalError("No iOS references in capture directory") }
for file in names {
    let screen = String(file.dropFirst("reference-".count).dropLast(4))
    let ios = try Raster(directory.appendingPathComponent(file))
    let android = try Raster(directory.appendingPathComponent("android-\(screen).png"))
    print("\(screen)\t" + String(format: "%.3f", similarity(ios, android)))
}
