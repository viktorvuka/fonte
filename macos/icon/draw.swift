// Dessine l'icône de Fonte à toutes les tailles d'un .iconset : un caractère en plomb en perspective
// isométrique, le F en relief sur l'œil, le cran en orange. Faces en dégradés de métal, arêtes éclairées.
// Fonds : FOND=braise (défaut : orange qui s'embrase vers le bas, caractère bordeaux et prune qui rougit au pied,
// lettre bordeaux, aucun noir ni gris), FOND=fusion ( papier qui chauffe vers le bas, caractère d'encre chaude qui rougit au pied,
// dégradés du fond et de la forme en sens opposés), FOND=coulee (nuit, pied rougi comme sortant du moule),
// FOND=papier (le papier de Temps), FOND=orange (aplat chaud, métal clair).
import AppKit
import CoreText

let sortie = CommandLine.arguments[1]
let fond = ProcessInfo.processInfo.environment["FOND"] ?? "braise"
let tailles: [(String, Int)] = [
    ("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64),
    ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512),
    ("512x512", 512), ("512x512@2x", 1024),
]

func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a).cgColor
}
func degrade(_ cs: [CGColor], _ pos: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: cs as CFArray, locations: pos)!
}

struct Palette {
    let fond: CGGradient; let fondRadial: Bool
    let dessus: [CGColor]; let gauche: [CGColor]; let droite: [CGColor]
    let lettre: [CGColor]; let flanc: CGColor
    let lueur: CGColor?          // la chaleur au pied du caractère
    let arete: CGColor
    var cran: [CGColor] = [c(0xff8a4c), c(0xd2502d), c(0x8f2a14)]
    var cranCote: [CGColor] = [c(0xd2502d), c(0x7a2210)]
    var ombre: CGFloat = 0
}
let palette: Palette = {
    switch fond {
    case "papier":
        return Palette(fond: degrade([c(0xfbf9f4), c(0xe6e1d7)]), fondRadial: false,
                       dessus: [c(0xdcd8d0), c(0xb3aea5)], gauche: [c(0x9c978f), c(0x6b665f)], droite: [c(0x77726b), c(0x47433e)],
                       lettre: [c(0x2a2825), c(0x111010)], flanc: c(0x4d4944), lueur: nil, arete: c(0xffffff, 0.55))
    case "orange":
        return Palette(fond: degrade([c(0xf58a4a), c(0xd94a22), c(0xa8301a)], [0, 0.6, 1]), fondRadial: false,
                       dessus: [c(0xf3f0ea), c(0xc9c4bb)], gauche: [c(0xb9b3a9), c(0x7d776e)], droite: [c(0x8e877d), c(0x55504a)],
                       lettre: [c(0x2a2825), c(0x111010)], flanc: c(0x5b5650), lueur: nil, arete: c(0xffffff, 0.7))
    case "coulee":
        return Palette(fond: degrade([c(0x3a302b), c(0x1a1614), c(0x0e0c0b)], [0, 0.55, 1]), fondRadial: true,
                       dessus: [c(0xe6e1d8), c(0xa8a298)], gauche: [c(0x8a847b), c(0x5a3a2c), c(0xd2502d)], droite: [c(0x625c55), c(0x3a2620), c(0xb8401f)],
                       lettre: [c(0x2a2522), c(0x0f0d0c)], flanc: c(0x4a3f38), lueur: c(0xff6a24), arete: c(0xfff6ea, 0.75))
    case "braise":
        var pal = Palette(fond: degrade([c(0xffd08a), c(0xf7843f), c(0xd9452a), c(0xa8261e)], [0, 0.4, 0.78, 1]), fondRadial: false,
                          dessus: [c(0xffc98f), c(0xfff4dc)],
                          gauche: [c(0x6e1f3e), c(0xb3332c), c(0xff8a3c), c(0xffcf6a)],
                          droite: [c(0x4c1636), c(0x8f2630), c(0xe0582a), c(0xffa54a)],
                          lettre: [c(0x9a2430), c(0x521238)], flanc: c(0xc4482c), lueur: c(0xffd166), arete: c(0xfff4e2, 0.9))
        pal.cran = [c(0xfff4e2), c(0xffd9a8), c(0xe89a5c)]
        pal.cranCote = [c(0xffcf9a), c(0xc06a3a)]
        pal.ombre = 0.3
        return pal
    default:
        // Le fond s'assombrit et se réchauffe vers le bas ; la forme fait l'inverse : sombre en haut, incandescente au pied.
        // L'œil, clair, va du fond vers l'avant à rebours du fond. Le cran devient une rainure de papier.
        var pal = Palette(fond: degrade([c(0xfbf6ec), c(0xf1e2cc), c(0xe7b98e)], [0, 0.55, 1]), fondRadial: false,
                          dessus: [c(0xe9cfa8), c(0xfff8ec)],
                          gauche: [c(0x2c1d18), c(0x6e2c18), c(0xe0582a), c(0xffa04f)],
                          droite: [c(0x1b120f), c(0x4a1e12), c(0xa8361a), c(0xe86a2e)],
                          lettre: [c(0x3a2219), c(0x120b09)], flanc: c(0x6a3a26), lueur: c(0xff7a2e), arete: c(0xfff4e2, 0.9))
        pal.cran = [c(0xfff4e2), c(0xf0d6b2), c(0xc99a6c)]
        pal.cranCote = [c(0xe8c49a), c(0x9a6a44)]
        pal.ombre = 0.35
        return pal
    }
}()

func dessiner(_ n: Int) -> Data {
    let s = CGFloat(n)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // Gabarit macOS : 824/1024 de côté, coins arrondis à 185/1024.
    let marge = s * 100 / 1024, cote = s * 824 / 1024
    let cadre = CGRect(x: marge, y: marge, width: cote, height: cote)
    let forme = CGPath(roundedRect: cadre, cornerWidth: s * 185 / 1024, cornerHeight: s * 185 / 1024, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 24 / 1024, color: c(0x000000, 0.35))
    ctx.addPath(forme); ctx.setFillColor(c(0x000000)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(forme); ctx.clip()
    if palette.fondRadial {
        ctx.drawRadialGradient(palette.fond, startCenter: CGPoint(x: s * 0.5, y: s * 0.62), startRadius: 0,
                               endCenter: CGPoint(x: s * 0.5, y: s * 0.5), endRadius: cote * 0.75, options: .drawsAfterEndLocation)
    } else {
        ctx.drawLinearGradient(palette.fond, start: CGPoint(x: s / 2, y: cadre.maxY), end: CGPoint(x: s / 2, y: cadre.minY), options: [])
    }
    // Liseré de lumière en haut du gabarit.
    ctx.drawLinearGradient(degrade([c(0xffffff, 0.18), c(0xffffff, 0)]), start: CGPoint(x: s / 2, y: cadre.maxY),
                           end: CGPoint(x: s / 2, y: cadre.maxY - s * 0.12), options: [])

    // Isométrie : A vers la droite et le bas, B vers la gauche et le bas, Z vers le haut.
    let L = s * 228 / 1024
    let cx = cos(CGFloat.pi / 6) * L, sy = sin(CGFloat.pi / 6) * L
    let A = CGVector(dx: cx, dy: -sy), B = CGVector(dx: -cx, dy: -sy)
    let w: CGFloat = 1.0, d: CGFloat = 1.15, h: CGFloat = 1.65
    let hauteur = (h + (w + d) * 0.5) * L
    let haut = CGPoint(x: s / 2 + (d * cx - w * cx) / 2, y: s / 2 + hauteur / 2 + s * 0.01)
    func p(_ a: CGFloat, _ b: CGFloat, _ z: CGFloat) -> CGPoint {
        CGPoint(x: haut.x + A.dx * a + B.dx * b, y: haut.y + A.dy * a + B.dy * b - (h - z) * L)
    }
    func chemin(_ pts: [CGPoint]) -> CGPath {
        let m = CGMutablePath(); m.addLines(between: pts); m.closeSubpath(); return m
    }
    func face(_ pts: [CGPoint], _ cs: [CGColor], de: CGPoint, a: CGPoint) {
        ctx.saveGState(); ctx.addPath(chemin(pts)); ctx.clip()
        ctx.drawLinearGradient(degrade(cs), start: de, end: a, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    // La chaleur sous le caractère (coulée) : une flaque de lumière orange.
    if palette.ombre > 0 {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 18 / 1024), blur: s * 40 / 1024, color: c(0x5a1e0c, palette.ombre))
        ctx.addPath(chemin([p(0, 0, h), p(w, 0, h), p(w, 0, 0), p(w, d, 0), p(0, d, 0), p(0, d, h)]))
        ctx.setFillColor(c(0x000000)); ctx.fillPath()
        ctx.restoreGState()
    }
    if let lueur = palette.lueur {
        let centre = p(w / 2, d / 2, 0)
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: 0.55);
        let cc = CGPoint(x: centre.x, y: centre.y / 0.55)
        ctx.drawRadialGradient(degrade([lueur.copy(alpha: 0.85)!, lueur.copy(alpha: 0.25)!, lueur.copy(alpha: 0)!], [0, 0.45, 1]),
                               startCenter: cc, startRadius: 0, endCenter: cc, endRadius: L * 2.1, options: [])
        ctx.restoreGState()
    } else {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 16 / 1024), blur: s * 34 / 1024, color: c(0x000000, 0.35))
        ctx.addPath(chemin([p(0, 0, h), p(w, 0, h), p(w, 0, 0), p(w, d, 0), p(0, d, 0), p(0, d, h)]))
        ctx.setFillColor(c(0x000000)); ctx.fillPath()
        ctx.restoreGState()
    }

    // Faces : avant gauche, avant droite, puis l'œil.
    face([p(0, d, h), p(w, d, h), p(w, d, 0), p(0, d, 0)], palette.gauche, de: p(0, d, h), a: p(0, d, 0))
    face([p(w, 0, h), p(w, d, h), p(w, d, 0), p(w, 0, 0)], palette.droite, de: p(w, 0, h), a: p(w, 0, 0))
    if fond == "fusion" || fond == "braise" {
        face([p(w, 0, h), p(w, d, h), p(w, d, 0), p(w, 0, 0)], [c(0x3a0f2a, 0.35), c(0x3a0f2a, 0)], de: p(w, 0, h * 0.5), a: p(w, d, h * 0.5))
        face([p(0, d, h), p(w, d, h), p(w, d, 0), p(0, d, 0)], [c(0xffd9a0, 0), c(0xffd9a0, 0.22)], de: p(0, d, h * 0.5), a: p(w, d, h * 0.5))
    }
    face([p(0, 0, h), p(w, 0, h), p(w, d, h), p(0, d, h)], palette.dessus, de: p(0, 0, h), a: p(w, d, h))

    // Le cran : une rainure orange en dégradé, avec son ombre en dessous.
    if n >= 32 {
        let zc = h * 0.30, e: CGFloat = n >= 128 ? 0.05 : 0.09
        face([p(0, d, zc + e), p(w, d, zc + e), p(w, d, zc - e), p(0, d, zc - e)], palette.cran,
             de: p(0, d, zc + e), a: p(0, d, zc - e))
        face([p(w, 0, zc + e), p(w, d, zc + e), p(w, d, zc - e), p(w, 0, zc - e)], palette.cranCote,
             de: p(w, 0, zc + e), a: p(w, 0, zc - e))
    }

    // Arêtes éclairées : le bord avant de l'œil et l'arête verticale du coin.
    if n >= 64 {
        ctx.setLineCap(.round)
        ctx.setLineWidth(max(1, s * 3 / 1024))
        ctx.setStrokeColor(palette.arete)
        ctx.move(to: p(0, d, h)); ctx.addLine(to: p(w, d, h)); ctx.addLine(to: p(w, 0, h)); ctx.strokePath()
        ctx.saveGState()
        ctx.addPath(chemin([p(w, d, h), p(w, d, 0), p(w + 0.001, d, 0)]))
        ctx.setLineWidth(max(1, s * 2 / 1024))
        ctx.move(to: p(w, d, h)); ctx.addLine(to: p(w, d, 0))
        ctx.replacePathWithStrokedPath(); ctx.clip()
        ctx.drawLinearGradient(degrade([palette.arete, palette.arete.copy(alpha: 0)!]), start: p(w, d, h), end: p(w, d, h * 0.2), options: [])
        ctx.restoreGState()
    }

    // Le F lisible sur l'œil, en relief : son flanc, puis sa face en dégradé.
    let police = (NSFont(name: "Baskerville-Bold", size: 1000) ?? NSFont.boldSystemFont(ofSize: 1000)) as CTFont
    var g = CGGlyph(0), u: UniChar = 0x46
    CTFontGetGlyphsForCharacters(police, &u, &g, 1)
    if let contour = CTFontCreatePathForGlyph(police, g, nil) {
        let r = contour.boundingBoxOfPath
        let m: CGFloat = 0.1
        let e2 = min((d - 2 * m) / r.width, (w - 2 * m) / r.height)
        let ox2 = (d - r.width * e2) / 2, oy2 = (w - r.height * e2) / 2
        func surOeil(_ z: CGFloat) -> CGAffineTransform {
            let b0 = d - ox2 + r.minX * e2, a0 = w - oy2 + r.minY * e2
            let o = p(a0, b0, z)
            return CGAffineTransform(a: -e2 * B.dx, b: -e2 * B.dy, c: -e2 * A.dx, d: -e2 * A.dy, tx: o.x, ty: o.y)
        }
        let relief: CGFloat = 0.1
        let pas = max(2, Int(relief * L) + 1)
        for i in 0..<pas {
            var t = surOeil(h + relief * CGFloat(i) / CGFloat(pas))
            if let cp = contour.copy(using: &t) { ctx.addPath(cp); ctx.setFillColor(palette.flanc); ctx.fillPath() }
        }
        var t = surOeil(h + relief)
        if let cp = contour.copy(using: &t) {
            ctx.saveGState(); ctx.addPath(cp); ctx.clip()
            let bb = cp.boundingBoxOfPath
            ctx.drawLinearGradient(degrade(palette.lettre), start: CGPoint(x: bb.minX, y: bb.maxY), end: CGPoint(x: bb.maxX, y: bb.minY), options: [])
            ctx.restoreGState()
        }
    }
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(atPath: sortie, withIntermediateDirectories: true)
for (nom, n) in tailles {
    try dessiner(n).write(to: URL(fileURLWithPath: "\(sortie)/icon_\(nom).png"))
}
