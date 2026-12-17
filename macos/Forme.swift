import Foundation
import CoreText
import CoreGraphics

// Classer une police par la forme de ses lettres, quand le fichier ne dit rien de lui-même.
// On coupe les contours du I et du l par des lignes horizontales et on mesure l'encre :
// un pied plus large que le fût, c'est un empattement ; un empattement épais, une mécane ;
// deux traits au milieu du fût, un dessin éclairé, ombré ou au pochoir (décorative) ;
// un I et un m de même chasse, une mono.

enum Forme {
    static func classer(_ f: CTFont) -> Classe? {
        let f = CTFontCreateCopyWithAttributes(f, 1000, nil, nil)
        guard let I = glyphe(f, "I"), let m = glyphe(f, "m"), let i = glyphe(f, "i") else {
            // Pas de latin : une autre écriture si la police déclare des langues, sinon des symboles.
            let langues = (CTFontCopySupportedLanguages(f) as? [String]) ?? []
            return langues.isEmpty ? .symboles : .ecritures
        }
        // Chasse fixe
        let ai = avance(f, i), am = avance(f, m)
        if ai > 0, abs(ai - am) / am < 0.02 { return .mono }

        // Script liée : les minuscules touchent les bords de leur chasse (ou les dépassent) pour se joindre.
        let lettres = ["n", "m", "u", "a"].compactMap { glyphe(f, $0) }
        if lettres.count >= 3 {
            var g = lettres, r = [CGRect](repeating: .zero, count: g.count)
            CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, &r, g.count)
            let marges = zip(lettres, r).map { gl, rect -> CGFloat in
                let av = avance(f, gl); return av > 0 ? (rect.minX + (av - rect.maxX)) / av : 1 }
            if marges.reduce(0, +) / CGFloat(marges.count) < 0.02 { return .script }
        }

        guard let I = mesurer(f, I) else { return nil }
        if I.traits > 1 { return .decorative }          // éclairé, ombré, pochoir, ornement
        let l = glyphe(f, "l").flatMap { mesurer(f, $0) }
        if I.pied < 1.25 {
            if l?.boucle == true { return .script }
            return .sans
        }
        // Le I a un pied. Le l doit le confirmer, sinon c'est un I de fantaisie (script, capitales ornées).
        if let l, l.pied < 1.15 { return l.boucle ? .script : .sans }
        // Une mécane porte un empattement épais et sans congé, sur le I comme sur le l.
        if I.dalle > 0.9 && I.pied > 1.6 && (l?.dalle ?? 1) > 0.85 { return .mecane }
        return .serif
    }

    /// La signature d'un dessin, pour le rapprocher d'un autre : épaisseur du fût du l (ou du I) et chasse
    /// moyenne des minuscules, en millièmes de cadratin.
    static func signature(_ f: CTFont) -> (fut: CGFloat, chasse: CGFloat)? {
        let f = CTFontCreateCopyWithAttributes(f, 1000, nil, nil)
        guard let g = glyphe(f, "l") ?? glyphe(f, "I"), let chemin = CTFontCreatePathForGlyph(f, g, nil) else { return nil }
        let poly = polygones(chemin)
        let ys = poly.flatMap { $0 }.map(\.y)
        guard let haut = ys.max(), let bas = ys.min(), haut - bas > 100,
              let fut = segments(poly, bas + (haut - bas) * 0.5).map({ $0.1 - $0.0 }).max() else { return nil }
        let avances = "abcdefghijklmnopqrstuvwxyz".compactMap { glyphe(f, String($0)) }.map { avance(f, $0) }
        guard avances.count > 20 else { return nil }
        return (fut, avances.reduce(0, +) / CGFloat(avances.count))
    }

    /// Ce qu'on lit d'une lettre à fût : nombre de traits à mi-hauteur, largeur du pied rapportée au fût,
    /// persistance du pied à une demi-épaisseur au-dessus (1 = dalle, moins = congé), boucle haute.
    private struct Mesure { let traits: Int; let pied: CGFloat; let dalle: CGFloat; let boucle: Bool }

    private static func mesurer(_ f: CTFont, _ g: CGGlyph) -> Mesure? {
        guard let chemin = CTFontCreatePathForGlyph(f, g, nil) else { return nil }
        let poly = polygones(chemin)
        let ys = poly.flatMap { $0 }.map(\.y)
        guard let haut = ys.max(), let bas = ys.min(), haut - bas > 100 else { return nil }
        let traits = segments(poly, bas + (haut - bas) * 0.5)
        guard let fut = traits.max(by: { $0.1 - $0.0 < $1.1 - $1.0 }) else { return nil }
        let e = fut.1 - fut.0
        guard e > 1 else { return nil }
        let pied = largeur(segments(poly, bas + (haut - bas) * 0.03))
        let dessus = largeur(segments(poly, bas + e * 0.5))
        let boucle = [0.6, 0.7, 0.8, 0.9].contains { segments(poly, bas + (haut - bas) * $0).count > 1 }
        return Mesure(traits: traits.count, pied: pied / e, dalle: pied > 0 ? dessus / pied : 0, boucle: boucle)
    }

    // MARK: Outils

    private static func glyphe(_ f: CTFont, _ c: String) -> CGGlyph? {
        var u = Array(c.utf16), g = [CGGlyph](repeating: 0, count: u.count)
        guard CTFontGetGlyphsForCharacters(f, &u, &g, u.count), g[0] != 0 else { return nil }
        return g[0]
    }

    private static func avance(_ f: CTFont, _ g: CGGlyph) -> CGFloat {
        var g = g; var a = CGSize.zero
        CTFontGetAdvancesForGlyphs(f, .horizontal, &g, &a, 1)
        return a.width
    }

    /// Contours aplatis en polygones (les courbes échantillonnées en 8 points).
    private static func polygones(_ p: CGPath) -> [[CGPoint]] {
        var tous: [[CGPoint]] = [], cour: [CGPoint] = [], dernier = CGPoint.zero
        p.applyWithBlock { e in
            let el = e.pointee, pts = el.points
            switch el.type {
            case .moveToPoint:
                if cour.count > 2 { tous.append(cour) }
                cour = [pts[0]]; dernier = pts[0]
            case .addLineToPoint:
                cour.append(pts[0]); dernier = pts[0]
            case .addQuadCurveToPoint:
                for k in 1...8 {
                    let t = CGFloat(k) / 8, u = 1 - t
                    cour.append(CGPoint(x: u*u*dernier.x + 2*u*t*pts[0].x + t*t*pts[1].x,
                                        y: u*u*dernier.y + 2*u*t*pts[0].y + t*t*pts[1].y))
                }
                dernier = pts[1]
            case .addCurveToPoint:
                for k in 1...8 {
                    let t = CGFloat(k) / 8, u = 1 - t
                    let a = u*u*u, b = 3*u*u*t, c = 3*u*t*t, d = t*t*t
                    cour.append(CGPoint(x: a*dernier.x + b*pts[0].x + c*pts[1].x + d*pts[2].x,
                                        y: a*dernier.y + b*pts[0].y + c*pts[1].y + d*pts[2].y))
                }
                dernier = pts[2]
            case .closeSubpath:
                if cour.count > 2 { tous.append(cour) }
                cour = []
            @unknown default: break
            }
        }
        if cour.count > 2 { tous.append(cour) }
        return tous
    }

    /// Les segments d'encre coupés par la ligne horizontale y, selon la règle d'enroulement non nul
    /// (celle des polices) : deux contours qui se chevauchent comptent pour un seul trait.
    private static func segments(_ polys: [[CGPoint]], _ y: CGFloat) -> [(CGFloat, CGFloat)] {
        var coupes: [(x: CGFloat, sens: Int)] = []
        for p in polys {
            for k in 0..<p.count {
                let a = p[k], b = p[(k + 1) % p.count]
                if (a.y <= y && b.y > y) || (b.y <= y && a.y > y) {
                    coupes.append((a.x + (y - a.y) / (b.y - a.y) * (b.x - a.x), b.y > a.y ? 1 : -1))
                }
            }
        }
        coupes.sort { $0.x < $1.x }
        var res: [(CGFloat, CGFloat)] = [], tour = 0, debut: CGFloat = 0
        for c in coupes {
            let avant = tour
            tour += c.sens
            if avant == 0 && tour != 0 { debut = c.x }
            if avant != 0 && tour == 0 { res.append((debut, c.x)) }
        }
        // Deux morceaux séparés de moins d'une unité sont un seul trait.
        var fusion: [(CGFloat, CGFloat)] = []
        for s in res {
            if let d = fusion.last, s.0 - d.1 < 1 { fusion[fusion.count - 1].1 = s.1 } else { fusion.append(s) }
        }
        return fusion.filter { $0.1 - $0.0 > 0.5 }
    }

    private static func largeur(_ s: [(CGFloat, CGFloat)]) -> CGFloat {
        guard let a = s.map(\.0).min(), let b = s.map(\.1).max() else { return 0 }
        return b - a
    }
}
