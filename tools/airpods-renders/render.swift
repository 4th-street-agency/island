// Renders Island's own AirPods spin loops: stylized models built from SceneKit primitives, lit on pure black, turned
// once around the vertical axis and written as small H.264 MP4s named the way `AccessoryVideo.name` returns them.
//
//   swift tools/airpods-renders/render.swift Resources/AccessoryVideos         render every file
//   swift tools/airpods-renders/render.swift Resources/AccessoryVideos pro     only names containing "pro"
//   swift tools/airpods-renders/render.swift --sheet build/snaps/own-airpods Resources/AccessoryVideos
//                                                                              contact sheet: 6 frames per file,
//                                                                              read back from the encoded MP4s
//
// Nothing here comes from another app: every shape, colour and light is defined below.

import AppKit
import AVFoundation
import SceneKit

// MARK: Output format

/// 96 x 96 px like the island expects (drawn at 2x, so 48 pt), one turn in 6 s at 30 fps.
let pixels = 96
let supersample = 4
let fps: Int32 = 30
let frameCount = 180
let bitRate = 70_000

// MARK: Models

enum Model {
    case pro, regular
    case max(name: String, color: NSColor)
}

func hex(_ value: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255, alpha: 1)
}

/// Every file the app can ask for (`AccessoryVideo.name`); the Pro and regular generations share one model each.
let maxColors: [(String, NSColor)] = [
    ("midnight", hex(0x2D3039)), ("starlight", hex(0xE2DACB)), ("blue", hex(0x6F87AA)),
    ("purple", hex(0xA493BE)), ("orange", hex(0xE39A6A)), ("space-gray", hex(0x5C5D61)),
    ("silver", hex(0xD9DADC)), ("sky-blue", hex(0xA3BFD3)), ("green", hex(0xAFC3A0)), ("red", hex(0xB3363E)),
]
let outputs: [(String, Model)] = [
    ("airpods-pro", .pro), ("airpods-pro-2", .pro), ("airpods-pro-3", .pro),
    ("airpods-3", .regular), ("airpods-4", .regular),
] + maxColors.map { ("airpods-max-\($0.0)", Model.max(name: $0.0, color: $0.1)) }

func material(_ color: NSColor, roughness: CGFloat, metalness: CGFloat = 0, clearCoat: CGFloat = 0) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = color
    m.roughness.contents = roughness
    m.metalness.contents = metalness
    if clearCoat > 0 {
        m.clearCoat.contents = clearCoat
        m.clearCoatRoughness.contents = 0.08
    }
    return m
}

let whitePlastic = material(hex(0xE6E6E3), roughness: 0.3, clearCoat: 0.7)
let darkMesh = material(hex(0x2A2B2E), roughness: 0.85)
let blackGloss = material(hex(0x050506), roughness: 0.15, clearCoat: 1)
let silicone = material(hex(0xDCDCD9), roughness: 0.65)
let steel = material(hex(0xC9CBCE), roughness: 0.22, metalness: 1)

func node(_ geometry: SCNGeometry, _ m: SCNMaterial, at position: SCNVector3 = SCNVector3Zero,
          scale: SCNVector3 = SCNVector3(1, 1, 1), euler: SCNVector3 = SCNVector3Zero) -> SCNNode {
    geometry.materials = [m]
    let n = SCNNode(geometry: geometry)
    n.position = position
    n.scale = scale
    n.eulerAngles = euler
    return n
}

func sphere(_ r: CGFloat) -> SCNSphere {
    let s = SCNSphere(radius: r)
    s.segmentCount = 96
    return s
}

/// One earbud. `side` is -1 for the left bud and +1 for the right; the speaker faces the other bud (toward -side).
func bud(side: CGFloat, pro: Bool) -> SCNNode {
    let root = SCNNode()
    let inward = -side
    // The head: a rounded bean, a little longer front to back.
    root.addChildNode(node(sphere(0.95), whitePlastic, scale: SCNVector3(1.0, 0.95, 1.15)))
    // The stem, short and thick on the Pro, longer on the regular ones, dropping from the head's outer half.
    let stemLength: CGFloat = pro ? 1.75 : 2.45
    let stemRadius: CGFloat = pro ? 0.36 : 0.31
    let stemTop: CGFloat = -0.35
    let stemX = 0.18 * side
    let stem = SCNCapsule(capRadius: stemRadius, height: stemLength + stemRadius)
    stem.radialSegmentCount = 64
    root.addChildNode(node(stem, whitePlastic, at: SCNVector3(stemX, stemTop - stemLength / 2, -0.05)))
    // A dark microphone cap at the end of the stem.
    root.addChildNode(node(SCNCylinder(radius: stemRadius * 0.7, height: 0.03), darkMesh,
                           at: SCNVector3(stemX, stemTop - stemLength - stemRadius / 2 + 0.005, -0.05)))
    if pro {
        // The silicone ear tip on a short nozzle, pointing in toward the other bud and a little forward, with the
        // dark mesh on its end.
        let tip = SCNNode()
        tip.position = SCNVector3(0.62 * inward, 0.05, 0.3)
        tip.eulerAngles = SCNVector3(0, inward * 1.0, 0)
        tip.addChildNode(node(sphere(0.6), silicone, at: SCNVector3(0, 0, 0.32), scale: SCNVector3(1, 1, 0.72)))
        tip.addChildNode(node(SCNCylinder(radius: 0.27, height: 0.05), darkMesh, at: SCNVector3(0, 0, 0.75),
                              euler: SCNVector3(CGFloat.pi / 2, 0, 0)))
        root.addChildNode(tip)
        // The skin sensor: a small black oval on the inner face.
        root.addChildNode(node(sphere(0.13), blackGloss, at: SCNVector3(0.62 * inward, -0.38, -0.5),
                               scale: SCNVector3(0.5, 1, 1.3)))
    } else {
        // The speaker grille on the inner face, and the sensor beside it.
        root.addChildNode(node(sphere(0.45), darkMesh, at: SCNVector3(0.83 * inward, 0.08, 0.3),
                               scale: SCNVector3(0.3, 0.8, 1), euler: SCNVector3(0, inward * 0.55, 0)))
        root.addChildNode(node(sphere(0.11), blackGloss, at: SCNVector3(0.72 * inward, -0.36, -0.45),
                               scale: SCNVector3(0.5, 1, 1.3)))
    }
    // The microphone mesh on top of the head.
    root.addChildNode(node(sphere(0.2), darkMesh, at: SCNVector3(0.35 * side, 0.83, -0.3), scale: SCNVector3(1, 0.3, 1.4)))
    // Angled toward each other, as a pair sits in a case.
    root.eulerAngles = SCNVector3(0, side * 0.42, side * -0.05)
    root.position = SCNVector3(side * 1.2, 0, 0)
    return root
}

func buds(pro: Bool) -> SCNNode {
    let pair = SCNNode()
    pair.addChildNode(bud(side: -1, pro: pro))
    pair.addChildNode(bud(side: 1, pro: pro))
    return pair
}

func shade(_ color: NSColor, _ amount: CGFloat) -> NSColor {
    let c = color.usingColorSpace(.sRGB)!
    func mix(_ v: CGFloat) -> CGFloat { amount >= 0 ? v + (1 - v) * amount : v * (1 + amount) }
    return NSColor(srgbRed: mix(c.redComponent), green: mix(c.greenComponent), blue: mix(c.blueComponent), alpha: 1)
}

/// A band shaped like the top half of a ring, in the XY plane, `depth` deep along z.
func arch(outer: CGFloat, inner: CGFloat, depth: CGFloat, chamfer: CGFloat) -> SCNShape {
    let path = NSBezierPath()
    path.appendArc(withCenter: .zero, radius: outer, startAngle: 0, endAngle: 180)
    path.appendArc(withCenter: .zero, radius: inner, startAngle: 180, endAngle: 0, clockwise: true)
    path.close()
    path.flatness = 0.002
    let shape = SCNShape(path: path, extrusionDepth: depth)
    shape.chamferRadius = chamfer
    return shape
}

/// A rounded rectangle in the YZ plane (width along z, height along y), extruded `depth` along x.
func roundedSlab(width: CGFloat, height: CGFloat, radius: CGFloat, depth: CGFloat, chamfer: CGFloat) -> SCNNode {
    let path = NSBezierPath(roundedRect: NSRect(x: -width / 2, y: -height / 2, width: width, height: height),
                            xRadius: radius, yRadius: radius)
    path.flatness = 0.002
    let shape = SCNShape(path: path, extrusionDepth: depth)
    shape.chamferRadius = chamfer
    let holder = SCNNode()
    let n = SCNNode(geometry: shape)
    // SCNShape extrudes along z; turned a quarter about y, its face looks along x.
    n.eulerAngles = SCNVector3(0, CGFloat.pi / 2, 0)
    holder.addChildNode(n)
    return holder
}

func headphones(color: NSColor) -> SCNNode {
    let root = SCNNode()
    let aluminium = material(color, roughness: 0.42, metalness: 0.7)
    let cushion = material(shade(color, 0.3), roughness: 0.95)
    let canopy = material(shade(color, -0.2), roughness: 0.85)
    for side in [CGFloat(-1), 1] {
        // The cup: a deep rounded rectangle, taller than it is wide, the cushion on its inner face.
        let cup = roundedSlab(width: 2.0, height: 2.5, radius: 0.85, depth: 1.0, chamfer: 0.32)
        cup.childNodes[0].geometry?.materials = [aluminium]
        cup.position = SCNVector3(side * 1.95, -0.85, 0)
        root.addChildNode(cup)
        let pad = roundedSlab(width: 1.9, height: 2.4, radius: 0.8, depth: 0.7, chamfer: 0.3)
        pad.childNodes[0].geometry?.materials = [cushion]
        pad.position = SCNVector3(side * 1.2, -0.85, 0)
        root.addChildNode(pad)
        // The steel arm from the headband down into the cup.
        root.addChildNode(node(SCNCylinder(radius: 0.06, height: 0.9), steel, at: SCNVector3(side * 2.05, 0.7, 0)))
    }
    // The steel frame over the top, and the mesh canopy hanging just under it.
    root.addChildNode(node(arch(outer: 2.12, inner: 2.0, depth: 0.2, chamfer: 0.05), steel, at: SCNVector3(0, 1.1, 0)))
    root.addChildNode(node(arch(outer: 1.92, inner: 1.76, depth: 1.0, chamfer: 0.08), canopy, at: SCNVector3(0, 1.0, 0)))
    return root
}

func model(_ m: Model) -> SCNNode {
    switch m {
    case .pro: return buds(pro: true)
    case .regular: return buds(pro: false)
    case let .max(_, color): return headphones(color: color)
    }
}

// MARK: Scene

/// A soft studio for reflections: a dark room with two large softboxes and a strip light, drawn here as an
/// equirectangular image.
func studio() -> NSImage {
    let size = NSSize(width: 1024, height: 512)
    return NSImage(size: size, flipped: false) { rect in
        NSColor(white: 0.04, alpha: 1).setFill(); rect.fill()
        let boxes: [(NSRect, CGFloat)] = [
            (NSRect(x: 140, y: 250, width: 220, height: 170), 1.0),   // key, front left, high
            (NSRect(x: 640, y: 230, width: 180, height: 140), 0.55),  // fill, right
            (NSRect(x: 420, y: 420, width: 260, height: 50), 0.8),    // overhead strip
        ]
        for (box, level) in boxes {
            let gradient = NSGradient(colors: [NSColor(white: level, alpha: 1), NSColor(white: level * 0.35, alpha: 1)])
            gradient?.draw(in: NSBezierPath(roundedRect: box, xRadius: 30, yRadius: 30), relativeCenterPosition: .zero)
        }
        return true
    }
}

func light(_ type: SCNLight.LightType, intensity: CGFloat, euler: SCNVector3) -> SCNNode {
    let l = SCNLight()
    l.type = type
    l.intensity = intensity
    l.color = NSColor.white
    let n = SCNNode()
    n.light = l
    n.eulerAngles = euler
    return n
}

func scene(for m: Model) -> (SCNScene, SCNNode) {
    let scene = SCNScene()
    scene.background.contents = NSColor.black
    scene.lightingEnvironment.contents = studio()
    scene.lightingEnvironment.intensity = 1.0
    // Key from the upper left front, fill from the right, a rim from behind.
    scene.rootNode.addChildNode(light(.directional, intensity: 850, euler: SCNVector3(-0.7, -0.6, 0)))
    scene.rootNode.addChildNode(light(.directional, intensity: 380, euler: SCNVector3(-0.2, 0.9, 0)))
    scene.rootNode.addChildNode(light(.directional, intensity: 600, euler: SCNVector3(-0.5, CGFloat.pi, 0)))
    let ambient = SCNLight()
    ambient.type = .ambient
    ambient.intensity = 60
    let ambientNode = SCNNode()
    ambientNode.light = ambient
    scene.rootNode.addChildNode(ambientNode)

    let turntable = SCNNode()
    let object = model(m)
    // Center the model on the turntable's axis.
    let (minB, maxB) = object.boundingBox
    object.position = SCNVector3(-(minB.x + maxB.x) / 2, -(minB.y + maxB.y) / 2, -(minB.z + maxB.z) / 2)
    turntable.addChildNode(object)
    scene.rootNode.addChildNode(turntable)

    // Frame the turning model: the widest it gets (twice its farthest point from the axis) or its height, whichever
    // is larger, fills about 78% of the frame. The headphones' near cup dips lower under the raised camera, so they
    // take 72% to keep the bottom edge black.
    let height = maxB.y - minB.y, depth = maxB.z - minB.z
    let extent = max(2 * turningRadius(of: object, in: turntable), height)
    let camera = SCNCamera()
    camera.fieldOfView = 16
    camera.zNear = 1
    camera.zFar = 200
    camera.wantsHDR = false
    let cameraNode = SCNNode()
    cameraNode.camera = camera
    var fill: CGFloat = 0.78
    if case .max = m { fill = 0.72 }
    let distance = (extent / 2 / fill) / tan(8 * CGFloat.pi / 180) + depth / 2
    let elevation: CGFloat = 0.14
    cameraNode.position = SCNVector3(0, distance * sin(elevation), distance * cos(elevation))
    cameraNode.look(at: SCNVector3Zero)
    scene.rootNode.addChildNode(cameraNode)
    return (scene, turntable)
}

/// The farthest any vertex gets from the turntable's vertical axis.
func turningRadius(of root: SCNNode, in space: SCNNode) -> CGFloat {
    var radius: CGFloat = 0
    root.enumerateHierarchy { node, _ in
        guard let source = node.geometry?.sources(for: .vertex).first else { return }
        let stride = source.dataStride, offset = source.dataOffset
        source.data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for i in 0..<source.vectorCount {
                let base = i * stride + offset
                let x = raw.load(fromByteOffset: base, as: Float.self)
                let y = raw.load(fromByteOffset: base + 4, as: Float.self)
                let z = raw.load(fromByteOffset: base + 8, as: Float.self)
                let p = node.convertPosition(SCNVector3(CGFloat(x), CGFloat(y), CGFloat(z)), to: space)
                radius = max(radius, (p.x * p.x + p.z * p.z).squareRoot())
            }
        }
    }
    return radius
}

// MARK: Rendering and encoding

func frames(for m: Model, device: MTLDevice) -> [CGImage] {
    let (scene, turntable) = scene(for: m)
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = scene.rootNode.childNodes.first { $0.camera != nil }
    let big = CGSize(width: pixels * supersample, height: pixels * supersample)
    var images: [CGImage] = []
    for i in 0..<frameCount {
        // Frame `frameCount` would be frame 0 again, so the loop never repeats or skips a step.
        turntable.eulerAngles = SCNVector3(0, CGFloat(i) / CGFloat(frameCount) * 2 * CGFloat.pi, 0)
        let image = renderer.snapshot(atTime: 0, with: big, antialiasingMode: .multisampling4X)
        images.append(downscale(image.cgImage(forProposedRect: nil, context: nil, hints: nil)!))
    }
    return images
}

func downscale(_ image: CGImage) -> CGImage {
    let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.setFillColor(NSColor.black.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    return context.makeImage()!
}

func encode(_ images: [CGImage], to url: URL) throws {
    try? FileManager.default.removeItem(at: url)
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: pixels, AVVideoHeightKey: pixels,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitRate,
                                          AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                                          AVVideoMaxKeyFrameIntervalKey: frameCount,
                                          AVVideoAllowFrameReorderingKey: false],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: pixels, kCVPixelBufferHeightKey as String: pixels])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    for (i, image) in images.enumerated() {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        guard let buffer else { throw CocoaError(.fileWriteUnknown) }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: pixels, height: pixels,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
    }
    input.markAsFinished()
    let done = DispatchSemaphore(value: 0)
    writer.endSession(atSourceTime: CMTime(value: CMTimeValue(images.count), timescale: fps))
    writer.finishWriting { done.signal() }
    done.wait()
    if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
}

// MARK: Contact sheet

func decode(_ url: URL) -> [CGImage] {
    let asset = AVURLAsset(url: url)
    guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else { return [] }
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    reader.add(output)
    reader.startReading()
    let context = CIContext()
    var images: [CGImage] = []
    while let sample = output.copyNextSampleBuffer() {
        guard let buffer = CMSampleBufferGetImageBuffer(sample),
              let image = context.createCGImage(CIImage(cvPixelBuffer: buffer), from: CGRect(
                x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))) else { continue }
        images.append(image)
    }
    return images
}

/// Six frames per file, from the first to the last, at 2x; a label column on the left. Also reports, per file, the
/// brightest pixel on the frame's edge (0 means nothing is clipped) and how far apart the last and first frames are.
func sheet(folder: URL, into out: URL) throws {
    let files = outputs.map { folder.appendingPathComponent("\($0.0).mp4") }
    let cell = pixels * 2, label = 190, gap = 4
    let width = label + 6 * (cell + gap), height = files.count * (cell + gap) + gap
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .none
    NSColor(white: 0.18, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: width, height: height).fill()
    for (row, file) in files.enumerated() {
        let images = decode(file)
        let y = height - (row + 1) * (cell + gap)
        let size = ((try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0) ?? 0
        let edge = images.map(edgeMax).max() ?? -1
        let loopGap = images.count > 1 ? difference(images[images.count - 1], images[0]) : -1
        let step = images.count > 2 ? difference(images[1], images[0]) : -1
        let text = "\(file.deletingPathExtension().lastPathComponent)\n\(images.count) frames, \(size / 1024) KB\nedge max \(edge)\nlast to first \(loopGap)\none step \(step)"
        (text as NSString).draw(in: NSRect(x: 8, y: y, width: label - 12, height: cell - 8), withAttributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: NSColor.white])
        guard !images.isEmpty else { continue }
        let n = images.count
        for (column, index) in [0, n / 5, 2 * n / 5, 3 * n / 5, 4 * n / 5, n - 1].enumerated() {
            NSImage(cgImage: images[index], size: .zero)
                .draw(in: NSRect(x: label + column * (cell + gap), y: y, width: cell, height: cell))
        }
        print(file.lastPathComponent, n, "frames", size, "bytes", "edge", edge, "loop", loopGap, "step", step)
    }
    NSGraphicsContext.restoreGraphicsState()
    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    try rep.representation(using: .png, properties: [:])!.write(to: out)
}

func pixelsOf(_ image: CGImage) -> [UInt8] {
    var data = [UInt8](repeating: 0, count: pixels * pixels * 4)
    let context = CGContext(data: &data, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    return data
}

/// The brightest channel anywhere on the outermost ring of pixels.
func edgeMax(_ image: CGImage) -> Int {
    let data = pixelsOf(image)
    var best = 0
    for i in 0..<pixels {
        for (x, y) in [(i, 0), (i, pixels - 1), (0, i), (pixels - 1, i)] {
            let o = (y * pixels + x) * 4
            best = max(best, Int(data[o]), Int(data[o + 1]), Int(data[o + 2]))
        }
    }
    return best
}

/// Mean absolute difference per channel, 0 to 255.
func difference(_ a: CGImage, _ b: CGImage) -> Double {
    let pa = pixelsOf(a), pb = pixelsOf(b)
    var total = 0
    for i in stride(from: 0, to: pa.count, by: 4) {
        total += abs(Int(pa[i]) - Int(pb[i])) + abs(Int(pa[i + 1]) - Int(pb[i + 1])) + abs(Int(pa[i + 2]) - Int(pb[i + 2]))
    }
    return (Double(total) / Double(pixels * pixels * 3) * 100).rounded() / 100
}

// MARK: Main

var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.first == "--sheet", arguments.count >= 3 {
    let out = URL(fileURLWithPath: arguments[1]).appendingPathComponent("contact-sheet.png")
    try sheet(folder: URL(fileURLWithPath: arguments[2]), into: out)
    print(out.path)
    exit(0)
}
guard let folderPath = arguments.first else {
    print("usage: render.swift <output folder> [name filter] | --sheet <snaps folder> <videos folder>")
    exit(2)
}
let folder = URL(fileURLWithPath: folderPath)
let filter = arguments.count > 1 ? arguments[1] : nil
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
guard let device = MTLCreateSystemDefaultDevice() else { print("no Metal device"); exit(1) }
for (name, m) in outputs where filter.map({ name.contains($0) }) ?? true {
    let url = folder.appendingPathComponent("\(name).mp4")
    try encode(frames(for: m, device: device), to: url)
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print(name, size ?? 0, "bytes")
}
