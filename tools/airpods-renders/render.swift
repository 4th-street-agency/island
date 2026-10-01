// Renders Island's own AirPods spin loops and writes them as small H.264 MP4s named the way `AccessoryVideo.name`
// returns them. Every part is modeled here as a signed distance field in millimetres from public AirPods
// proportions (smooth blends between a few rounded solids), turned into a smooth triangle mesh with surface nets,
// shaded with ambient occlusion baked from the same fields, and lit by a procedural studio on pure black.
//
//   swift -O tools/airpods-renders/render.swift Resources/AccessoryVideos       render every file
//   swift -O tools/airpods-renders/render.swift Resources/AccessoryVideos pro   only names containing "pro"
//   swift -O tools/airpods-renders/render.swift --sheet build/snaps/better-airpods Resources/AccessoryVideos [filter]
//                                     contact sheet: 6 frames per file at 4x, read back from the encoded MP4s
//   swift -O tools/airpods-renders/render.swift --stills build/snaps/better-airpods [filter]
//                                     one 512 px still per model, for checking detail
//
// Nothing here comes from another app: every shape, colour and light is defined below. `-O` matters: meshing
// evaluates the fields a few million times per part.

import AppKit
import AVFoundation
import SceneKit
import simd

// MARK: Output format

/// 96 x 96 px like the island expects (drawn at 2x, so 48 pt), one turn in 6 s at 30 fps, drawn at 2x and
/// downsampled for clean edges.
let pixels = 96
let supersample = 2
let fps: Int32 = 30
let frameCount = 180
let bitRate = 130_000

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

// MARK: Distance fields

typealias V3 = SIMD3<Float>
typealias V2 = SIMD2<Float>
typealias Field = (V3) -> Float

func sdEllipsoid(_ p: V3, _ r: V3) -> Float {
    let k0 = simd_length(p / r), k1 = simd_length(p / (r * r))
    return k1 > 0 ? k0 * (k0 - 1) / k1 : -r.min()
}

func sdCapsule(_ p: V3, _ a: V3, _ b: V3, _ r: Float) -> Float {
    let pa = p - a, ba = b - a
    let h = simd_clamp(simd_dot(pa, ba) / simd_dot(ba, ba), 0, 1)
    return simd_length(pa - ba * h) - r
}

func sdRoundRect(_ p: V2, _ half: V2, _ r: Float) -> Float {
    let q = simd_abs(p) - half + r
    return simd_length(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - r
}

/// A 2D section `d2` extruded across `-half...half` of `h`, its edges rounded by `r`.
func extrude(_ d2: Float, _ h: Float, _ half: Float, _ r: Float) -> Float {
    let w = V2(d2 + r, abs(h) - half + r)
    return min(max(w.x, w.y), 0) + simd_length(simd_max(w, .zero)) - r
}

/// Polynomial smooth minimum: a fillet of about `k` where two solids meet.
func smin(_ a: Float, _ b: Float, _ k: Float) -> Float {
    let h = max(k - abs(a - b), 0) / k
    return min(a, b) - h * h * k * 0.25
}

func smax(_ a: Float, _ b: Float, _ k: Float) -> Float { -smin(-a, -b, k) }

/// `p` turned by `angle` in the yz plane, for slanting a feature on a bud's side.
func tilted(_ p: V3, _ angle: Float) -> V3 {
    V3(p.x, p.y * cos(angle) - p.z * sin(angle), p.y * sin(angle) + p.z * cos(angle))
}

func rotation(_ axis: V3, _ angle: Float) -> simd_float3x3 { simd_float3x3(simd_quatf(angle: angle, axis: simd_normalize(axis))) }

/// Where a part sits in the model: `local` maps a model point into the part's own frame (mirrored for the left bud).
struct Pose {
    var rotation = matrix_identity_float3x3
    var offset = V3.zero
    var mirrored = false

    func local(_ p: V3) -> V3 {
        var q = rotation.transpose * (p - offset)
        if mirrored { q.x = -q.x }
        return q
    }

    func model(_ q: V3) -> V3 {
        var q = q
        if mirrored { q.x = -q.x }
        return rotation * q + offset
    }

    /// The model-space box around a local box.
    func bounds(_ lo: V3, _ hi: V3) -> (V3, V3) {
        var a = V3(repeating: .infinity), b = V3(repeating: -.infinity)
        for i in 0..<8 {
            let corner = V3(i & 1 == 0 ? lo.x : hi.x, i & 2 == 0 ? lo.y : hi.y, i & 4 == 0 ? lo.z : hi.z)
            let p = model(corner)
            a = simd_min(a, p); b = simd_max(b, p)
        }
        return (a, b)
    }
}

/// One mesh of the model: its field in model space, the box it lives in, and which material each spot gets.
struct Part {
    let field: Field
    let lo: V3, hi: V3
    let cell: Float
    /// How far occlusion looks: about the size of the gaps where this part meets others.
    let reach: Float
    let materials: [SCNMaterial]
    /// Patches of other materials: where a field is negative the surface takes that material (an index into
    /// `materials`). The mesh is cut exactly along each patch's edge, so the edges stay clean.
    var patches: [(Field, Int)] = []
}

// MARK: Materials

func material(_ color: NSColor, roughness: CGFloat, metalness: CGFloat = 0, clearCoat: CGFloat = 0,
              clearCoatRoughness: CGFloat = 0.06) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .physicallyBased
    m.diffuse.contents = color
    m.roughness.contents = roughness
    m.metalness.contents = metalness
    if clearCoat > 0 {
        m.clearCoat.contents = clearCoat
        m.clearCoatRoughness.contents = clearCoatRoughness
    }
    return m
}

/// Glossy white plastic: a slightly warm white under a clear coat, so it takes broad soft highlights.
let whitePlastic = material(hex(0xEFEEEA), roughness: 0.32, clearCoat: 1, clearCoatRoughness: 0.12)
/// The ear tip: soft silicone, a touch greyer and matte.
let silicone = material(hex(0xDADBDC), roughness: 0.58)
/// The mesh in the tip's opening.
let tipMesh = material(hex(0x5A5C60), roughness: 0.85)
/// Speaker and microphone meshes.
let darkMesh = material(hex(0x232427), roughness: 0.8)
/// The skin sensor's glossy window.
let blackGloss = material(hex(0x0B0B0C), roughness: 0.18, clearCoat: 1)
let steel = material(hex(0xD2D4D7), roughness: 0.2, metalness: 1)

func shade(_ color: NSColor, _ amount: CGFloat) -> NSColor {
    let c = color.usingColorSpace(.sRGB)!
    func mix(_ v: CGFloat) -> CGFloat { amount >= 0 ? v + (1 - v) * amount : v * (1 + amount) }
    return NSColor(srgbRed: mix(c.redComponent), green: mix(c.greenComponent), blue: mix(c.blueComponent), alpha: 1)
}

// MARK: Earbuds

/// One earbud in its own frame, in millimetres: y up, the stem down along -y, x toward the ear (where the tip or
/// speaker points), z forward. The head is an asymmetric teardrop: a full bulb at the back and top, a smaller one
/// low at the front that flows into the stem.
struct Bud {
    let pro: Bool

    // The nozzle the ear tip sits on (Pro) or the speaker housing (open ear): inward and forward, about 30 degrees
    // off the head's axis.
    var nozzleStart: V3 { pro ? V3(1.6, 1.0, 0.6) : V3(1.6, 0.4, 1.0) }
    var nozzleEnd: V3 { pro ? V3(5.2, 0.7, 2.7) : V3(5.0, 0.1, 3.2) }
    var nozzleRadius: Float { pro ? 2.7 : 4.3 }
    var axis: V3 { simd_normalize(nozzleEnd - nozzleStart) }

    // The stem: a flattened rounded section, straight down from the head's front half, a little forward at the end.
    var stemTop: Float { -3 }
    var stemBottom: Float { pro ? -21.0 : -19.6 }
    var stemTopCenter: V2 { pro ? V2(0.3, 4.1) : V2(0.4, 2.8) }
    var stemBottomCenter: V2 { pro ? V2(0.3, 4.6) : V2(0.4, 3.6) }
    var stemHalf: V2 { pro ? V2(1.45, 1.9) : V2(1.85, 2.2) }

    func stemCenter(_ y: Float) -> V2 {
        let t = simd_clamp((y - stemBottom) / (stemTop - stemBottom), 0, 1)
        return simd_mix(stemBottomCenter, stemTopCenter, V2(repeating: t))
    }

    func stem(_ p: V3) -> Float {
        let c = stemCenter(p.y)
        let section = sdRoundRect(V2(p.x - c.x, p.z - c.y), stemHalf, 1.3)
        let mid = (stemTop + stemBottom) / 2, half = (stemTop - stemBottom) / 2
        return extrude(section, p.y - mid, half, 0.9)
    }

    func body(_ p: V3) -> Float {
        let bulb = pro ? sdEllipsoid(p - V3(0, 1.2, -0.5), V3(5.2, 6.4, 6.6))
                       : sdEllipsoid(p - V3(0, 0.5, -0.9), V3(5.8, 7.2, 7.6))
        let front = pro ? sdEllipsoid(p - V3(0.3, -2.2, 2.8), V3(3.8, 4.2, 3.3))
                        : sdEllipsoid(p - V3(0.4, -3.2, 2.5), V3(4.6, 4.9, 5.0))
        var d = smin(bulb, front, 3.2)
        var nozzle = sdCapsule(p, nozzleStart, nozzleEnd, nozzleRadius)
        if !pro {
            // The open-ear speaker ends in a flat oval face that carries the grille.
            nozzle = smax(nozzle, simd_dot(p - nozzleEnd, axis) - nozzleRadius * 0.72, 1.2)
        }
        d = smin(d, nozzle, pro ? 2.4 : 3.0)
        d = smin(d, stem(p), 2.6)
        // The force sensor: a shallow flat pressed into the stem's outer side.
        let c = stemCenter(-11.5)
        let sensor = extrude(sdRoundRect(V2(p.y + 11.5, p.z - c.y), V2(3.4, 1.25), 1.2), p.x - (c.x - stemHalf.x - 0.38),
                             0.5, 0.2)
        if pro { d = smax(d, -sensor, 0.6) }
        // The microphone slot, slightly sunk into the flat bottom of the stem.
        let b = stemCenter(stemBottom)
        let slot = extrude(sdRoundRect(V2(p.x - b.x, p.z - b.y), V2(0.75, 1.9), 0.74), p.y - stemBottom, 0.35, 0.1)
        d = smax(d, -slot, 0.2)
        return d
    }

    /// Dark meshes (material 1) and the sensor window (material 2) on the body, in the bud's own frame.
    var bodyPatches: [(Field, Int)] {
        let b = stemCenter(stemBottom), bottom = stemBottom
        // The microphone slot in the flat bottom of the stem.
        var patches: [(Field, Int)] = [({ p in
            max(simd_length(V2((p.x - b.x) / 0.85, (p.z - b.y) / 2.0)) - 1, p.y - bottom - 0.45)
        }, 1)]
        if pro {
            // The outer microphone, high and to the back, and the vent at the top of the stem.
            patches.append(({ p in max(sdEllipsoid(tilted(p - V3(-4.9, 4.4, -2.0), 0.5), V3(3.0, 0.9, 2.3)), p.x + 2.5) }, 1))
            patches.append(({ p in max(sdEllipsoid(p - V3(-3.2, -4.4, 4.2), V3(3.0, 1.6, 0.66)), p.x + 1.0) }, 1))
            // The skin sensor on the inner side, behind the tip.
            patches.append(({ p in max(sdEllipsoid(p - V3(4.8, -0.2, -4.2), V3(3.0, 1.25, 0.9)), 2.5 - p.x) }, 2))
        } else {
            // The speaker grille on the flat face, the outer microphone, and the sensor.
            let end = nozzleEnd, axis = axis, reach = nozzleRadius * 0.6
            patches.append(({ p in reach - simd_dot(p - end, axis) }, 1))
            patches.append(({ p in max(sdEllipsoid(p - V3(-5.3, 4.3, -2.9), V3(3.0, 1.05, 2.2)), p.x + 2.5) }, 1))
            patches.append(({ p in max(sdEllipsoid(p - V3(5.0, -0.8, -4.2), V3(3.0, 1.2, 0.9)), 2.5 - p.x) }, 2))
        }
        return patches
    }

    // The ear tip: a soft bell around the nozzle's end, open at the front over the dark mesh.
    func tipFrame(_ p: V3) -> (u: Float, r: Float) {
        let q = p - nozzleEnd
        let u = simd_dot(q, axis)
        return (u, simd_length(q - axis * u))
    }

    func tip(_ p: V3) -> Float {
        let (u, r) = tipFrame(p)
        let q = V3(r, u - 1.1, 0)
        var d = sdEllipsoid(q, V3(4.5, 3.8, 4.5))
        // A softly flattened front.
        d = smax(d, u - 4.2, 1.3)
        // The opening: a shallow round well with the mesh at its floor.
        let well = extrude(r - 1.75, u - 4.2, 0.5, 0.25)
        return smax(d, -well, 0.35)
    }

    /// The mesh in the opening (material 1).
    func tipPatch(_ p: V3) -> Float {
        let (u, r) = tipFrame(p)
        return max(r - 1.9, 3.1 - u)
    }

    func parts(_ pose: Pose) -> [Part] {
        let (lo, hi) = pose.bounds(V3(-7, stemBottom - 0.5, -10.2), V3(pro ? 10 : 10.5, 8.7, 8.5))
        var parts = [Part(field: { body(pose.local($0)) }, lo: lo, hi: hi, cell: 0.13, reach: 2.4,
                          materials: [whitePlastic, darkMesh, blackGloss],
                          patches: bodyPatches.map { patch, m in ({ patch(pose.local($0)) }, m) })]
        if pro {
            let (tlo, thi) = pose.bounds(V3(3, -6.5, -3.5), V3(16, 7, 11))
            parts.append(Part(field: { tip(pose.local($0)) }, lo: tlo, hi: thi, cell: 0.11, reach: 2.4,
                              materials: [silicone, tipMesh], patches: [({ tipPatch(pose.local($0)) }, 1)]))
        }
        return parts
    }
}

/// The pair posed like a product shot: tips facing in, one bud a little ahead of the other, both leaning forward,
/// stems angled slightly toward each other.
func buds(pro: Bool) -> [Part] {
    let bud = Bud(pro: pro)
    let lean: Float = 0.08, toe: Float = 0.015, yaw: Float = 0.25
    // The open-ear heads are wider without a tip, so they sit further apart.
    let apart: Float = pro ? 8.8 : 10.4
    let left = Pose(rotation: rotation(V3(1, 0, 0), lean) * rotation(V3(0, 0, 1), toe) * rotation(V3(0, 1, 0), -yaw),
                    offset: V3(-apart, 0, -2.2))
    let right = Pose(rotation: rotation(V3(1, 0, 0), lean) * rotation(V3(0, 0, 1), -toe) * rotation(V3(0, 1, 0), yaw),
                     offset: V3(apart, 0, 2.2), mirrored: true)
    return bud.parts(left) + bud.parts(right)
}

// MARK: Headphones

/// AirPods Max in millimetres, the cups hanging below the headband, y up, x across, z forward.
func headphones(color: NSColor) -> [Part] {
    let aluminium = material(color, roughness: 0.34, metalness: 0.85)
    let knit = material(shade(color, 0.22), roughness: 0.95)
    let canopyKnit = material(shade(color, 0.1), roughness: 0.95)
    var parts: [Part] = []
    let cupY: Float = 46, armX: Float = 66
    for side: Float in [-1, 1] {
        // The cup: a deep rounded rectangle of aluminium, a chamfer round its outer face.
        let cup: Field = { p in
            let x = p.x * side
            let section = sdRoundRect(V2(p.z, p.y - cupY), V2(35.5, 45.5), 29)
            var d = extrude(section, x - 66.5, 17.5, 3)
            d = smax(d, (section + (x - 84) + 4.5) * 0.7071, 1.2)
            if side > 0 {
                // The Digital Crown at the front of the top, and the noise control button behind it.
                let crown = extrude(simd_length(V2(x - 66.5, p.z - 17)) - 5.6, p.y - 92.5, 3.4, 0.8)
                let button = extrude(sdRoundRect(V2(x - 66.5, p.z + 8), V2(2.4, 6.5), 2.3), p.y - 91, 1.6, 0.8)
                d = min(d, min(crown, button))
            }
            return d
        }
        parts.append(Part(field: cup, lo: V3(side > 0 ? 47 : -86, -2, -39), hi: V3(side > 0 ? 86 : -47, 98, 39),
                          cell: 0.5, reach: 12, materials: [aluminium]))
        // The cushion: a soft knit pillow on the inner face with a deep fabric well in its middle.
        let cushion: Field = { p in
            let x = p.x * side
            let section = sdRoundRect(V2(p.z, p.y - cupY), V2(33.5, 43.5), 27)
            let d = extrude(section, x - 37, 12, 9)
            let well = extrude(sdRoundRect(V2(p.z, p.y - cupY), V2(19, 28), 16), x - 24, 6, 4)
            return smax(d, -well, 4)
        }
        parts.append(Part(field: cushion, lo: V3(side > 0 ? 23 : -51, 0, -36), hi: V3(side > 0 ? 51 : -23, 92, 36),
                          cell: 0.5, reach: 12, materials: [knit]))
        // The stainless arm from the cup's top up into the headband's sleeve.
        let arm: Field = { p in
            let x = p.x * side
            let rod = sdCapsule(V3(x, p.y, p.z), V3(armX, 89, 0), V3(armX, 126, 0), 2.3)
            let sleeve = sdCapsule(V3(x, p.y, p.z), V3(armX, 119, 0), V3(armX, 132, 0), 3.4)
            let hinge = sdEllipsoid(V3(x - armX, p.y - 92.5, p.z), V3(4.2, 3.5, 6.2))
            return min(min(rod, sleeve), hinge)
        }
        parts.append(Part(field: arm, lo: V3(side > 0 ? 60 : -72, 86, -8), hi: V3(side > 0 ? 72 : -60, 136, 8),
                          cell: 0.3, reach: 6, materials: [steel]))
    }
    // The steel frame over the top, and the mesh canopy hanging just under it.
    let center = V2(0, 125)
    let frame: Field = { p in
        let radial = simd_length(V2(p.x, p.y) - center) - armX
        let d = sdRoundRect(V2(radial, p.z), V2(1.7, 4.8), 1.6)
        return smax(d, center.y + 4 - p.y, 2)
    }
    parts.append(Part(field: frame, lo: V3(-71, 126, -7), hi: V3(71, 194, 7), cell: 0.35, reach: 6, materials: [steel]))
    let canopy: Field = { p in
        let radial = simd_length(V2(p.x, p.y) - center) - (armX - 7)
        let d = sdRoundRect(V2(radial, p.z), V2(1.5, 19), 1.4)
        return smax(d, center.y + 6 - p.y, 3)
    }
    parts.append(Part(field: canopy, lo: V3(-64, 128, -21), hi: V3(64, 187, 21), cell: 0.4, reach: 8, materials: [canopyKnit]))
    return parts
}

func parts(_ m: Model) -> [Part] {
    switch m {
    case .pro: return buds(pro: true)
    case .regular: return buds(pro: false)
    case let .max(_, color): return headphones(color: color)
    }
}

// MARK: Meshing

/// A smooth mesh of a part, with baked occlusion in the vertex colours, triangles grouped by material.
struct Mesh {
    var positions: [V3] = []
    var normals: [V3] = []
    var colors: [V3] = []
    /// Three vertex indices and a material index per triangle.
    var triangles: [(SIMD3<UInt32>, Int)] = []

    /// Cuts every triangle the patch's edge crosses along the edge (where `g` is zero, found linearly between
    /// vertices), and gives the triangles inside material `m`.
    mutating func cut(_ g: Field, material m: Int) {
        var values = positions.map(g)
        var edgeVertex: [UInt64: UInt32] = [:]
        func crossing(_ a: UInt32, _ b: UInt32) -> UInt32 {
            let key = UInt64(min(a, b)) << 32 | UInt64(max(a, b))
            if let v = edgeVertex[key] { return v }
            let ga = values[Int(a)], gb = values[Int(b)]
            let t = ga / (ga - gb)
            let v = UInt32(positions.count)
            positions.append(simd_mix(positions[Int(a)], positions[Int(b)], V3(repeating: t)))
            normals.append(simd_normalize(simd_mix(normals[Int(a)], normals[Int(b)], V3(repeating: t))))
            colors.append(simd_mix(colors[Int(a)], colors[Int(b)], V3(repeating: t)))
            values.append(0)
            edgeVertex[key] = v
            return v
        }
        var result: [(SIMD3<UInt32>, Int)] = []
        result.reserveCapacity(triangles.count)
        for (t, material) in triangles {
            let inside = (0..<3).map { values[Int(t[$0])] < 0 }
            let count = inside.filter { $0 }.count
            if count == 0 { result.append((t, material)); continue }
            if count == 3 { result.append((t, m)); continue }
            // The vertex alone on its side first, keeping the winding.
            let lone: Int = inside[1] == inside[2] ? 0 : (inside[0] == inside[2] ? 1 : 2)
            let i = t[lone], j = t[(lone + 1) % 3], k = t[(lone + 2) % 3]
            let a = crossing(i, j), b = crossing(i, k)
            let loneMaterial = inside[lone] ? m : material, otherMaterial = inside[lone] ? material : m
            result.append((SIMD3(i, a, b), loneMaterial))
            result.append((SIMD3(a, j, k), otherMaterial))
            result.append((SIMD3(a, k, b), otherMaterial))
        }
        triangles = result
    }
}

func gradient(_ f: Field, _ p: V3, _ e: Float) -> V3 {
    V3(f(p + V3(e, 0, 0)) - f(p - V3(e, 0, 0)), f(p + V3(0, e, 0)) - f(p - V3(0, e, 0)),
       f(p + V3(0, 0, e)) - f(p - V3(0, 0, e))) / (2 * e)
}

/// Naive surface nets: one vertex per grid cell the surface crosses, pulled onto the surface along the field's
/// gradient, and a quad across every crossed grid edge. Normals come from the field, so the shading is smooth.
func polygonize(_ part: Part, scene: Field) -> Mesh {
    let f = part.field, cell = part.cell
    let lo = part.lo - cell, size = part.hi - part.lo + 2 * cell
    let nx = Int((size.x / cell).rounded(.up)) + 1, ny = Int((size.y / cell).rounded(.up)) + 1
    let nz = Int((size.z / cell).rounded(.up)) + 1
    var values = [Float](repeating: 0, count: nx * ny * nz)
    values.withUnsafeMutableBufferPointer { v in
        DispatchQueue.concurrentPerform(iterations: nz) { k in
            for j in 0..<ny {
                for i in 0..<nx {
                    v[i + nx * (j + ny * k)] = f(lo + V3(Float(i), Float(j), Float(k)) * cell)
                }
            }
        }
    }
    func value(_ i: Int, _ j: Int, _ k: Int) -> Float { values[i + nx * (j + ny * k)] }
    let cx = nx - 1, cy = ny - 1
    var vertexOf = [Int32](repeating: -1, count: cx * cy * (nz - 1))
    var mesh = Mesh()
    let corners: [(Int, Int, Int)] = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)]
    let edges: [(Int, Int)] = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
    for k in 0..<(nz - 1) {
        for j in 0..<cy {
            for i in 0..<cx {
                var c = [Float](repeating: 0, count: 8)
                var inside = 0
                for (n, o) in corners.enumerated() {
                    c[n] = value(i + o.0, j + o.1, k + o.2)
                    if c[n] < 0 { inside += 1 }
                }
                guard inside > 0, inside < 8 else { continue }
                var sum = V3.zero, count: Float = 0
                for (a, b) in edges where (c[a] < 0) != (c[b] < 0) {
                    let t = c[a] / (c[a] - c[b])
                    let pa = V3(Float(corners[a].0), Float(corners[a].1), Float(corners[a].2))
                    let pb = V3(Float(corners[b].0), Float(corners[b].1), Float(corners[b].2))
                    sum += pa + (pb - pa) * t
                    count += 1
                }
                let start = lo + (V3(Float(i), Float(j), Float(k)) + sum / count) * cell
                var p = start
                for _ in 0..<3 {
                    let g = gradient(f, p, cell * 0.3)
                    let gg = simd_dot(g, g)
                    guard gg > 1e-8 else { break }
                    p -= g * (f(p) / gg)
                }
                if simd_length(p - start) > cell * 1.5 { p = start }
                vertexOf[i + cx * (j + cy * k)] = Int32(mesh.positions.count)
                mesh.positions.append(p)
            }
        }
    }
    // Normals, then occlusion against everything in the model, darkening into a slightly warm shadow the way
    // light scatters a little inside white plastic.
    mesh.normals = [V3](repeating: .zero, count: mesh.positions.count)
    mesh.colors = [V3](repeating: .zero, count: mesh.positions.count)
    let scale = part.reach
    mesh.positions.withUnsafeBufferPointer { positions in
        mesh.normals.withUnsafeMutableBufferPointer { normals in
            mesh.colors.withUnsafeMutableBufferPointer { colors in
                DispatchQueue.concurrentPerform(iterations: positions.count) { n in
                    let p = positions[n]
                    let normal = simd_normalize(gradient(f, p, cell * 0.5))
                    normals[n] = normal
                    var occlusion: Float = 0, weight: Float = 1
                    for s in 1...6 {
                        let h = scale * Float(s) / 6
                        occlusion += (h - scene(p + normal * h)) / scale * weight
                        weight *= 0.7
                    }
                    let ao = simd_clamp(1 - 0.75 * occlusion, 0, 1)
                    colors[n] = simd_mix(V3(0.62, 0.58, 0.55), V3(1, 1, 1), V3(repeating: ao))
                }
            }
        }
    }
    // Quads across crossed edges, wound to face along the outward normal.
    func cellIndex(_ i: Int, _ j: Int, _ k: Int) -> Int32 {
        guard i >= 0, j >= 0, k >= 0, i < cx, j < cy, k < nz - 1 else { return -1 }
        return vertexOf[i + cx * (j + cy * k)]
    }
    func emit(_ q: [Int32]) {
        guard q.allSatisfy({ $0 >= 0 }) else { return }
        let v = q.map { Int($0) }
        let p0 = mesh.positions[v[0]], p1 = mesh.positions[v[1]], p2 = mesh.positions[v[2]], p3 = mesh.positions[v[3]]
        let face = simd_cross(p1 - p0, p2 - p0) + simd_cross(p2 - p0, p3 - p0)
        let normal = mesh.normals[v[0]] + mesh.normals[v[1]] + mesh.normals[v[2]] + mesh.normals[v[3]]
        let u = v.map { UInt32($0) }
        if simd_dot(face, normal) >= 0 {
            mesh.triangles.append((SIMD3(u[0], u[1], u[2]), 0)); mesh.triangles.append((SIMD3(u[0], u[2], u[3]), 0))
        } else {
            mesh.triangles.append((SIMD3(u[0], u[2], u[1]), 0)); mesh.triangles.append((SIMD3(u[0], u[3], u[2]), 0))
        }
    }
    for k in 0..<nz {
        for j in 0..<ny {
            for i in 0..<nx {
                let here = value(i, j, k) < 0
                if i + 1 < nx, here != (value(i + 1, j, k) < 0) {
                    emit([cellIndex(i, j - 1, k - 1), cellIndex(i, j, k - 1), cellIndex(i, j, k), cellIndex(i, j - 1, k)])
                }
                if j + 1 < ny, here != (value(i, j + 1, k) < 0) {
                    emit([cellIndex(i - 1, j, k - 1), cellIndex(i, j, k - 1), cellIndex(i, j, k), cellIndex(i - 1, j, k)])
                }
                if k + 1 < nz, here != (value(i, j, k + 1) < 0) {
                    emit([cellIndex(i - 1, j - 1, k), cellIndex(i, j - 1, k), cellIndex(i, j, k), cellIndex(i - 1, j, k)])
                }
            }
        }
    }
    for (g, m) in part.patches { mesh.cut(g, material: m) }
    return mesh
}

func geometry(_ mesh: Mesh, materials: [SCNMaterial]) -> SCNGeometry {
    func source(_ values: [V3], _ semantic: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        let packed = values.flatMap { [$0.x, $0.y, $0.z] }
        let data = packed.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometrySource(data: data, semantic: semantic, vectorCount: values.count, usesFloatComponents: true,
                                 componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
    }
    var elements: [SCNGeometryElement] = [], used: [SCNMaterial] = []
    for (n, m) in materials.enumerated() {
        let group = mesh.triangles.filter { $0.1 == n }.flatMap { [$0.0.x, $0.0.y, $0.0.z] }
        guard !group.isEmpty else { continue }
        elements.append(SCNGeometryElement(indices: group, primitiveType: .triangles))
        used.append(m)
    }
    let g = SCNGeometry(sources: [source(mesh.positions, .vertex), source(mesh.normals, .normal),
                                  source(mesh.colors, .color)], elements: elements)
    g.materials = used
    return g
}

/// The whole model as one node, plus every vertex (for framing).
func build(_ m: Model) -> (SCNNode, [V3]) {
    let all = parts(m)
    let scene: Field = { p in all.reduce(Float.infinity) { min($0, $1.field(p)) } }
    let root = SCNNode()
    var points: [V3] = []
    for part in all {
        let mesh = polygonize(part, scene: scene)
        root.addChildNode(SCNNode(geometry: geometry(mesh, materials: part.materials)))
        points += mesh.positions
    }
    return (root, points)
}

// MARK: Scene

/// A soft studio around the model as a cube map, brightness by direction: a dark room a little lighter overhead,
/// a large softbox high on the left in front, a smaller one on the right, a strip overhead and a rim panel
/// behind. The camera looks along -z, so "in front" is +z.
func studioBrightness(_ d: V3) -> Float {
    var v: Float = 0.012 + 0.05 * max(0, d.y) * max(0, d.y)
    func softbox(_ center: V3, _ up: V3, _ half: V2, _ soft: Float, _ level: Float) {
        let c = simd_normalize(center)
        let facing = simd_dot(d, c)
        guard facing > 0 else { return }
        let right = simd_normalize(simd_cross(up, c)), top = simd_cross(c, right)
        let q = V2(simd_dot(d, right), simd_dot(d, top)) / facing
        let edge = sdRoundRect(q, half, min(half.x, half.y) * 0.5)
        let t = simd_clamp(0.5 - edge / soft, 0, 1)
        v += level * t * t * (3 - 2 * t)
    }
    softbox(V3(-0.75, 0.7, 0.75), V3(0, 1, 0), V2(0.42, 0.34), 0.22, 1.0)
    softbox(V3(0.95, 0.2, 0.5), V3(0, 1, 0), V2(0.26, 0.4), 0.2, 0.42)
    softbox(V3(0, 1, -0.15), V3(0, 0, -1), V2(0.9, 0.12), 0.1, 0.55)
    softbox(V3(0.35, 0.3, -1), V3(0, 1, 0), V2(0.5, 0.3), 0.2, 0.5)
    return v
}

func studio(size: Int = 256) -> [NSImage] {
    // Faces in SceneKit's order (+x, -x, +y, -y, +z, -z), each pixel's direction by the usual cube map layout.
    let faces: [(Float, Float) -> V3] = [
        { u, v in V3(1, -v, -u) }, { u, v in V3(-1, -v, u) }, { u, v in V3(u, 1, v) },
        { u, v in V3(u, -1, -v) }, { u, v in V3(u, -v, 1) }, { u, v in V3(-u, -v, -1) },
    ]
    return faces.map { direction in
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                   samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: size * 3, bitsPerPixel: 24)!
        let data = rep.bitmapData!
        for y in 0..<size {
            for x in 0..<size {
                let u = 2 * (Float(x) + 0.5) / Float(size) - 1, v = 2 * (Float(y) + 0.5) / Float(size) - 1
                let level = UInt8(min(255, (studioBrightness(simd_normalize(direction(u, v))) * 255).rounded()))
                let o = (y * size + x) * 3
                data[o] = level; data[o + 1] = level; data[o + 2] = level
            }
        }
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        return image
    }
}

let studioFaces = studio()

func light(_ type: SCNLight.LightType, intensity: CGFloat, from position: SCNVector3, shadows: Bool = false,
           extent: CGFloat = 0) -> SCNNode {
    let l = SCNLight()
    l.type = type
    l.intensity = intensity
    l.color = NSColor.white
    if shadows {
        l.castsShadow = true
        l.shadowMapSize = CGSize(width: 2048, height: 2048)
        l.shadowSampleCount = 16
        l.shadowRadius = 6
        l.shadowMode = .deferred
        l.shadowColor = NSColor(white: 0, alpha: 0.55)
        l.orthographicScale = extent
        l.zNear = 0.1
        l.zFar = extent * 8
    }
    let n = SCNNode()
    n.light = l
    n.position = position
    n.look(at: SCNVector3Zero)
    return n
}

/// Where the camera sits so that, over a whole turn, the model is at most 70% of the frame tall and leaves a 4%
/// margin left and right, with its turning height centered: the camera's distance and the height it looks at.
func framing(_ points: [V3], elevation: Float, fieldOfView: Float) -> (distance: Float, target: Float) {
    let tanHalf = tan(fieldOfView / 2 * .pi / 180)
    var radius: Float = 1
    for p in points { radius = max(radius, simd_length(p)) }
    var distance = radius * 6, target: Float = 0
    for _ in 0..<6 {
        let camera = V3(0, target + distance * sin(elevation), distance * cos(elevation))
        let forward = simd_normalize(V3(0, target, 0) - camera)
        let right = simd_normalize(simd_cross(forward, V3(0, 1, 0))), up = simd_cross(right, forward)
        var wide: Float = 0, low = Float.infinity, high = -Float.infinity
        for step in 0..<72 {
            let turn = rotation(V3(0, 1, 0), Float(step) / 72 * 2 * .pi)
            for p in points {
                let v = turn * p - camera
                let depth = simd_dot(v, forward)
                wide = max(wide, abs(simd_dot(v, right)) / depth / tanHalf)
                let y = simd_dot(v, up) / depth / tanHalf
                low = min(low, y); high = max(high, y)
            }
        }
        // Projected sizes shrink about in proportion to distance; recentre on the turning height.
        distance *= max(wide / 0.92, (high - low) / 2 / 0.7)
        target += (high + low) / 2 * tanHalf * distance
    }
    return (distance, target)
}

/// The pair turns about the vertical axis; frame `startAngle` is where the loop begins.
func startAngle(_ m: Model) -> CGFloat {
    if case .max = m { return -0.6 }
    return 0.9
}

func scene(for m: Model) -> (SCNScene, SCNNode, SCNNode) {
    let scene = SCNScene()
    scene.background.contents = NSColor.black
    scene.lightingEnvironment.contents = studioFaces
    scene.lightingEnvironment.intensity = 1.6

    let turntable = SCNNode()
    let (object, points) = build(m)
    // Center the model on the turntable's axis and vertically.
    var lo = V3(repeating: .infinity), hi = V3(repeating: -.infinity)
    for p in points { lo = simd_min(lo, p); hi = simd_max(hi, p) }
    let mid = (lo + hi) / 2
    object.position = SCNVector3(CGFloat(-mid.x), CGFloat(-mid.y), CGFloat(-mid.z))
    turntable.addChildNode(object)
    scene.rootNode.addChildNode(turntable)
    let size = CGFloat(max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z))
    let centered = stride(from: 0, to: points.count, by: 7).map { points[$0] - mid }
    let view = framing(centered, elevation: 0.13, fieldOfView: 14)
    // Key from the upper left front with soft shadows, fill from the right, a rim from behind, a little ambient.
    let k = size * 3
    scene.rootNode.addChildNode(light(.directional, intensity: 900, from: SCNVector3(-k, k * 1.1, k), shadows: true,
                                      extent: size * 0.8))
    scene.rootNode.addChildNode(light(.directional, intensity: 300, from: SCNVector3(k * 1.2, k * 0.2, k * 0.6)))
    scene.rootNode.addChildNode(light(.directional, intensity: 700, from: SCNVector3(k * 0.4, k * 0.6, -k)))
    let ambient = SCNLight()
    ambient.type = .ambient
    ambient.intensity = 40
    let ambientNode = SCNNode()
    ambientNode.light = ambient
    scene.rootNode.addChildNode(ambientNode)

    let camera = SCNCamera()
    camera.fieldOfView = 14
    camera.zNear = Double(size) * 0.5
    camera.zFar = Double(size) * 40
    camera.wantsHDR = true
    camera.wantsExposureAdaptation = false
    camera.exposureOffset = 0
    camera.whitePoint = 1.15
    camera.bloomIntensity = 0
    camera.screenSpaceAmbientOcclusionIntensity = 0.6
    camera.screenSpaceAmbientOcclusionRadius = size * 0.04
    let cameraNode = SCNNode()
    cameraNode.camera = camera
    cameraNode.position = SCNVector3(0, CGFloat(view.target + view.distance * sin(0.13)), CGFloat(view.distance * cos(0.13)))
    cameraNode.look(at: SCNVector3(0, CGFloat(view.target), 0))
    scene.rootNode.addChildNode(cameraNode)
    return (scene, turntable, cameraNode)
}

// MARK: Rendering and encoding

func render(_ m: Model, device: MTLDevice, size: Int, angles: [CGFloat]) -> [CGImage] {
    let (scene, turntable, camera) = scene(for: m)
    let renderer = SCNRenderer(device: device, options: nil)
    renderer.scene = scene
    renderer.pointOfView = camera
    let big = CGSize(width: size * supersample, height: size * supersample)
    return angles.map { angle in
        turntable.eulerAngles = SCNVector3(0, startAngle(m) + angle, 0)
        let image = renderer.snapshot(atTime: 0, with: big, antialiasingMode: .multisampling4X)
        return downscale(image.cgImage(forProposedRect: nil, context: nil, hints: nil)!, to: size)
    }
}

/// One turn: frame `frameCount` would be frame 0 again, so the loop never repeats or skips a step.
func frames(for m: Model, device: MTLDevice) -> [CGImage] {
    render(m, device: device, size: pixels, angles: (0..<frameCount).map { CGFloat($0) / CGFloat(frameCount) * 2 * .pi })
}

func downscale(_ image: CGImage, to size: Int) -> CGImage {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    context.setFillColor(NSColor.black.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: size, height: size))
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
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

func writePNG(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url)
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

/// Six frames per file, from the first to the last, at 4x; a label column on the left. Also reports, per file, the
/// brightest pixel on the frame's edge (0 means nothing is clipped) and how far apart the last and first frames are.
func sheet(folder: URL, into out: URL, filter: String?, zoom: Int = 4) throws {
    let files = outputs.filter { name, _ in filter.map { name.contains($0) } ?? true }
        .map { folder.appendingPathComponent("\($0.0).mp4") }
    let cell = pixels * zoom, label = 190, gap = 4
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
guard let device = MTLCreateSystemDefaultDevice() else { print("no Metal device"); exit(1) }
if arguments.first == "--sheet", arguments.count >= 3 {
    let out = URL(fileURLWithPath: arguments[1]).appendingPathComponent("contact-sheet.png")
    try sheet(folder: URL(fileURLWithPath: arguments[2]), into: out, filter: arguments.count > 3 ? arguments[3] : nil)
    print(out.path)
    exit(0)
}
if arguments.first == "--stills", arguments.count >= 2 {
    // One still per distinct model (the Max in two colours), at a three-quarter turn.
    let folder = URL(fileURLWithPath: arguments[1])
    let filter = arguments.count > 2 ? arguments[2] : nil
    let models: [(String, Model)] = [("airpods-pro", .pro), ("airpods-4", .regular),
                                     ("airpods-max-midnight", .max(name: "midnight", color: maxColors[0].1)),
                                     ("airpods-max-sky-blue", .max(name: "sky-blue", color: maxColors[7].1))]
    for (name, m) in models where filter.map({ name.contains($0) }) ?? true {
        let url = folder.appendingPathComponent("still-\(name).png")
        try writePNG(render(m, device: device, size: 512, angles: [0])[0], to: url)
        print(url.path)
    }
    exit(0)
}
guard let folderPath = arguments.first else {
    print("usage: render.swift <output folder> [name filter] | --sheet <snaps folder> <videos folder> | --stills <folder> [filter]")
    exit(2)
}
let folder = URL(fileURLWithPath: folderPath)
let filter = arguments.count > 1 ? arguments[1] : nil
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (name, m) in outputs where filter.map({ name.contains($0) }) ?? true {
    let url = folder.appendingPathComponent("\(name).mp4")
    try encode(frames(for: m, device: device), to: url)
    let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
    print(name, size ?? 0, "bytes")
}
