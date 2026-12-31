// Writes a picture for every fifth of a second of a video: frames.swift <video> <folder>
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let generator = AVAssetImageGenerator(asset: asset)
generator.requestedTimeToleranceBefore = .zero
generator.requestedTimeToleranceAfter = .zero
generator.maximumSize = CGSize(width: 0, height: 1400)
for step in 0..<Int(asset.duration.seconds * 5) {
    let time = CMTime(value: CMTimeValue(step), timescale: 5)
    guard let image = try? generator.copyCGImage(at: time, actualTime: nil) else { continue }
    let url = URL(fileURLWithPath: CommandLine.arguments[2] + String(format: "/video%04d.jpg", step))
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { continue }
    CGImageDestinationAddImage(file, image, nil)
    CGImageDestinationFinalize(file)
}
