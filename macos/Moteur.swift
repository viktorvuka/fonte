import Foundation
import CoreText
import AppKit

// Le moteur de Fonte : lit des dossiers de polices sans rien déplacer, classe chaque style,
// active ou désactive une famille pour la session, garde l'état dans Application Support.

// MARK: - Données

struct Style: Codable, Hashable, Identifiable {
    var id: String { chemin + "#" + postscript }
    let chemin: String
    let postscript: String
    let famille: String
    let nom: String          // « Bold Italic »
    let poids: Double        // -1…1 (CoreText)
    let italique: Bool
    let classe: Classe
    let variable: Bool
}

enum Classe: String, Codable, CaseIterable, Identifiable {
    case serif, mecane, sans, script, mono, decorative, symboles, ecritures, inconnue
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .serif: L("Serif")
        case .mecane: L("Mécane")
        case .sans: L("Sans serif")
        case .script: L("Script")
        case .mono: L("Mono")
        case .decorative: L("Décorative")
        case .symboles: L("Symboles")
        case .ecritures: L("Autres écritures")
        case .inconnue: L("Non classée")
        }
    }
}

struct Famille: Identifiable, Hashable {
    var id: String { nom }
    let nom: String
    let styles: [Style]
    let classe: Classe
    /// Le style qui sert d'aperçu : le plus proche du romain normal.
    var representant: Style {
        styles.min { a, b in
            (a.italique ? 1 : 0, abs(a.poids)) < (b.italique ? 1 : 0, abs(b.poids))
        }!
    }
}

struct Etat: Codable {
    var dossiers: [String] = []
    var actives: Set<String> = []
    var collections: [String: [String]] = [:]
    var etoiles: Set<String> = []
    var texteApercu: String = ""
    var autoActivation: Bool = true
    var racinesProjets: [String] = []
    var intermediaires: [String] = []
    /// Familles qu'un logiciel pose d'office (police par défaut d'InDesign) : hors des relevés de projets.
    var ignorees: [String] = ["Minion Pro"]
    /// Accords gardés à la main : paires de noms de familles.
    var accords: [[String]] = []

    init() {}
    // Les états écrits par une version précédente n'ont pas toutes les clés.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        dossiers = try c.decodeIfPresent([String].self, forKey: .dossiers) ?? []
        actives = try c.decodeIfPresent(Set<String>.self, forKey: .actives) ?? []
        collections = try c.decodeIfPresent([String: [String]].self, forKey: .collections) ?? [:]
        etoiles = try c.decodeIfPresent(Set<String>.self, forKey: .etoiles) ?? []
        texteApercu = try c.decodeIfPresent(String.self, forKey: .texteApercu) ?? ""
        autoActivation = try c.decodeIfPresent(Bool.self, forKey: .autoActivation) ?? true
        racinesProjets = try c.decodeIfPresent([String].self, forKey: .racinesProjets) ?? []
        accords = try c.decodeIfPresent([[String]].self, forKey: .accords) ?? []
        intermediaires = try c.decodeIfPresent([String].self, forKey: .intermediaires) ?? []
        ignorees = try c.decodeIfPresent([String].self, forKey: .ignorees) ?? ["Minion Pro"]
    }
}

// MARK: - Fichiers

enum Lieux {
    static let dossier: URL = {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(ProcessInfo.processInfo.environment["FONTE_DEMO"] == "1" ? "Fonte/demo" : "Fonte")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    static let etat = dossier.appendingPathComponent("etat.json")
    static let index = dossier.appendingPathComponent("index.json")
}

// MARK: - Index

enum Indexeur {
    static let extensions: Set<String> = ["otf", "ttf", "ttc", "otc", "dfont"]
    nonisolated(unsafe) static var formeActive = true

    /// Parcourt les dossiers et décrit chaque style. Ne charge aucune police dans le système.
    static func indexer(_ dossiers: [String]) -> [Style] {
        var fichiers: [URL] = []
        let fm = FileManager.default
        for d in dossiers {
            guard let e = fm.enumerator(at: URL(fileURLWithPath: d), includingPropertiesForKeys: nil,
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in e where extensions.contains(u.pathExtension.lowercased()) { fichiers.append(u) }
        }
        // Lecture en parallèle : le coût est dans CoreText, pas dans l'assemblage.
        var parFichier = [[Style]](repeating: [], count: fichiers.count)
        let verrou = NSLock()
        DispatchQueue.concurrentPerform(iterations: fichiers.count) { i in
            let s = decrire(fichiers[i])
            verrou.lock(); parFichier[i] = s; verrou.unlock()
        }
        return parFichier.flatMap { $0 }
    }

    static func decrire(_ u: URL) -> [Style] {
        guard let ds = CTFontManagerCreateFontDescriptorsFromURL(u as CFURL) as? [CTFontDescriptor] else { return [] }
        return ds.compactMap { d in
            let f = CTFontCreateWithFontDescriptor(d, 12, nil)
            let famille = CTFontCopyFamilyName(f) as String
            guard !famille.isEmpty, !famille.hasPrefix(".") else { return nil }
            let ps = CTFontCopyPostScriptName(f) as String
            let nom = (CTFontCopyName(f, kCTFontStyleNameKey) as String?) ?? "Regular"
            let traits = CTFontCopyTraits(f) as NSDictionary
            let poids = (traits[kCTFontWeightTrait] as? NSNumber)?.doubleValue ?? 0
            let sym = CTFontGetSymbolicTraits(f)
            let variable = (CTFontCopyVariationAxes(f) as? [Any])?.isEmpty == false
            return Style(chemin: u.path, postscript: ps, famille: famille, nom: nom, poids: poids,
                         italique: sym.contains(.traitItalic), classe: classer(f, famille: famille), variable: variable)
        }
    }

    /// Classe d'après la table OS/2 (classe de famille IBM et Panose), puis d'après le nom.
    static func classer(_ f: CTFont, famille: String) -> Classe {
        let sym = CTFontGetSymbolicTraits(f)
        if sym.contains(.traitMonoSpace) { return .mono }
        if let os2 = CTFontCopyTable(f, CTFontTableTag(kCTFontTableOS2), []) as Data?, os2.count >= 42 {
            let classeIBM = Int(os2[30])
            let panose = Array(os2[32..<42])
            switch panose[0] {
            case 3: return .script
            case 4: return .decorative
            case 5: return .symboles
            case 2 where panose[3] == 9: return .mono
            default: break
            }
            switch classeIBM {
            case 1, 2, 3, 4, 7: return .serif
            case 5: return .mecane
            case 8: return .sans
            case 9: return .decorative
            case 10: return .script
            case 12: return .symboles
            default: break
            }
            // Panose « lettres latines » : forme de l'empattement
            if panose[0] == 2 {
                switch panose[1] {
                case 11, 12, 13, 14, 15: return .sans
                case 2...10: return .serif
                default: break
                }
            }
        }
        // Indices dans le nom, mot par mot (« Encode » n'est pas « Code »).
        let mots = Set(famille.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init))
        let a = { (l: [String]) in !mots.isDisjoint(with: l) }
        if a(["mono", "code", "typewriter"]) || mots.contains(where: { $0.hasSuffix("mono") }) { return .mono }
        if a(["slab"]) { return .mecane }
        if a(["sans", "grotesk", "grotesque", "gothic"]) { return .sans }
        if a(["serif", "roman"]) { return .serif }
        if a(["script", "hand", "handwriting"]) { return .script }
        return formeActive ? (Forme.classer(f) ?? .inconnue) : .inconnue
    }

    static func familles(_ styles: [Style]) -> [Famille] {
        Dictionary(grouping: styles, by: \.famille).map { nom, ss in
            // La classe de la famille : celle de la majorité de ses styles, hors « non classée ».
            let comptes = Dictionary(grouping: ss.map(\.classe).filter { $0 != .inconnue }, by: { $0 }).mapValues(\.count)
            let classe = comptes.max { $0.value < $1.value }?.key ?? .inconnue
            let tries = ss.sorted { ($0.italique ? 1 : 0, $0.poids, $0.nom) < ($1.italique ? 1 : 0, $1.poids, $1.nom) }
            // Un même style présent dans plusieurs fichiers (doublons) ne compte qu'une fois.
            var vus = Set<String>()
            return Famille(nom: nom, styles: tries.filter { vus.insert($0.postscript).inserted }, classe: classe)
        }.sorted { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
    }
}

// MARK: - Activation

enum Activateur {
    /// Active les fichiers d'une ou plusieurs familles pour la session. Rend le nombre d'échecs
    /// (un style déjà présent dans le système compte comme échec et n'empêche rien).
    @discardableResult
    static func activer(_ chemins: [String]) -> Int { enregistrer(chemins, oui: true) }
    @discardableResult
    static func desactiver(_ chemins: [String]) -> Int { enregistrer(chemins, oui: false) }

    private static func enregistrer(_ chemins: [String], oui: Bool) -> Int {
        let urls = Array(Set(chemins)).map { URL(fileURLWithPath: $0) } as CFArray
        guard CFArrayGetCount(urls) > 0 else { return 0 }
        var echecs = 0
        let fin = DispatchSemaphore(value: 0)
        let rappel: (CFArray, Bool) -> Bool = { erreurs, fini in
            echecs += CFArrayGetCount(erreurs)
            if fini { fin.signal() }
            return true
        }
        if oui { CTFontManagerRegisterFontURLs(urls, .session, false, rappel) }
        else { CTFontManagerUnregisterFontURLs(urls, .session, rappel) }
        fin.wait()
        return echecs
    }
}

// MARK: - Aperçu

/// Polices d'aperçu créées depuis le fichier, sans activation : seul Fonte les voit.
final class Apercus {
    static let partage = Apercus()
    private var cache: [String: NSFont] = [:]
    private let verrou = NSLock()

    func police(_ s: Style, taille: CGFloat) -> NSFont? {
        let cle = s.id + "@\(taille)"
        verrou.lock(); defer { verrou.unlock() }
        if let p = cache[cle] { return p }
        guard let ds = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: s.chemin) as CFURL) as? [CTFontDescriptor],
              let d = ds.first(where: { (CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String) == s.postscript }) ?? ds.first
        else { return nil }
        let p = CTFontCreateWithFontDescriptor(d, taille, nil) as NSFont
        cache[cle] = p
        return p
    }
}

import SwiftUI
extension Color {
    /// Liens et boutons texte (repris de Temps) : l'accent, éclairci en sombre, assombri en clair (AA).
    static let lien = Color(nsColor: NSColor(name: nil) { a in
        let c = NSColor.controlAccentColor
        guard a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua else { return c.blended(withFraction: 0.25, of: .black) ?? c }
        return c.blended(withFraction: 0.25, of: .white) ?? c
    })
}
