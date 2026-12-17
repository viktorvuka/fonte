import SwiftUI
import AppKit
import CoreText

// Le catalogue libre : Google Fonts, les familles de Fontsource qui n'en viennent pas, et les fonderies
// libres relevées sur GitHub (fonderies.json, figé sur un commit). Rien n'est livré avec l'app :
// la liste se lit en ligne et se garde une semaine, chaque police se télécharge quand on la regarde,
// « Ajouter » la range dans Libres/, que Fonte indexe comme les autres dossiers.

enum Source: String, Codable { case google, fontsource, fonderie }

struct Fichier: Codable, Hashable { let style: String; let url: String }

struct Libre: Identifiable, Hashable {
    let id: String
    let nom: String
    let source: Source
    let auteurs: [String]
    let fonderie: String?
    var classe: Classe
    let licence: String
    let styles: Int
    let ajout: Date?
    let rang: Int?           // popularité chez Google, 1 = la plus employée
    let tendance: Int?
    var epaisseur: Double?   // échelle Google : 1 (filaire) à 10 (noire)
    var chasse: Double?      // échelle Google : 1 (étroite) à 10 (large)
    let page: URL?
    let fichiers: [Fichier]  // fonderies seulement ; Google et Fontsource se résolvent au téléchargement
    let cle: String          // nom Google ou identifiant Fontsource
    let latin: Bool

    var signe: String { fonderie ?? auteurs.prefix(2).joined(separator: ", ") }
    var origine: String {
        switch source {
        case .google: "Google Fonts"
        case .fontsource: "Fontsource"
        case .fonderie: fonderie ?? "GitHub"
        }
    }
}

enum Decouverte: String, CaseIterable, Identifiable, Hashable {
    case suggestions, nouveautes, tendances, pepites, fonderies, catalogue
    var id: String { rawValue }
    var nom: String {
        switch self {
        case .suggestions: L("Pour toi")
        case .nouveautes: L("Nouveautés")
        case .tendances: L("Tendances")
        case .pepites: L("Pépites")
        case .fonderies: L("Fonderies libres")
        case .catalogue: L("Tout le catalogue")
        }
    }
    var icone: String {
        switch self {
        case .suggestions: "sparkles"
        case .nouveautes: "calendar.badge.plus"
        case .tendances: "chart.line.uptrend.xyaxis"
        case .pepites: "diamond"
        case .fonderies: "building.columns"
        case .catalogue: "books.vertical"
        }
    }
}

/// Ce que la bibliothèque dit d'un goût : le poids de chaque classe et le dessin moyen (épaisseur, chasse) dans chacune.
struct Gout {
    var classes: [Classe: Double] = [:]
    var centres: [Classe: (Double, Double)] = [:]
    var vide: Bool { classes.isEmpty }
}

@MainActor
final class Catalogue: ObservableObject {
    @Published private(set) var libres: [Libre] = []
    @Published private(set) var chargement = false
    @Published private(set) var apercus: [String: Style] = [:]
    @Published private(set) var ajouts: Set<String> = []
    @Published var choisi: String?
    @Published var filtre: Classe?
    @Published var erreur: String?
    /// Ce qui a échoué mais se reprend : affiché en bandeau, avec « Réessayer ».
    @Published var bandeau: (message: String, reprise: () -> Void)?
    /// Les polices qui ont une fiche sur Typewolf (lues dans son sitemap, une fois par semaine) : on n'y renvoie que si elle existe.
    @Published private(set) var typewolf: Set<String> = []

    private var parNom: [String: Int] = [:]
    private var demandes: Set<String> = []
    private var file: [Libre] = []
    private var actifs = 0
    private var signatures: [String: (Double, Double)] = [:]

    nonisolated static let dossier: URL = {
        let u = Lieux.dossier.appendingPathComponent("catalogue")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()
    nonisolated static let libresDossier = Lieux.dossier.appendingPathComponent("Libres")

    var libre: Libre? { choisi.flatMap { id in libres.first { $0.id == id } } }
    static func slug(_ nom: String) -> String {
        nom.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: "-")
    }

    /// Où voir la police à l'œuvre : Fonts In Use par sa recherche, Typewolf quand il a une fiche.
    func usages(_ nom: String) -> [(String, URL)] {
        var r: [(String, URL)] = []
        var c = URLComponents(string: "https://fontsinuse.com/search")!
        c.queryItems = [URLQueryItem(name: "terms", value: nom)]
        if let u = c.url { r.append(("Fonts In Use", u)) }
        let sl = Self.slug(nom)
        if typewolf.contains(sl), let u = URL(string: "https://www.typewolf.com/" + sl) { r.append(("Typewolf", u)) }
        return r
    }

    func twin(_ nom: String) -> Libre? { parNom[nom.lowercased()].map { libres[$0] } }

    // MARK: Chargement

    func charger() {
        guard libres.isEmpty, !chargement else { return }
        chargement = true
        Task {
            async let g = Self.lire("google.json", URL(string: "https://fonts.google.com/metadata/fonts")!, prefixe: false)
            async let f = Self.lire("fontsource.json", URL(string: "https://api.fontsource.org/v1/fonts?type=other")!, prefixe: false)
            async let tw = Self.lire("typewolf.xml", URL(string: "https://www.typewolf.com/sitemap.xml")!, prefixe: false)
            let (dg, df) = await (g, f)
            if let d = await tw, let x = String(data: d, encoding: .utf8) {
                typewolf = Set(x.components(separatedBy: "<loc>https://www.typewolf.com/").dropFirst()
                    .compactMap { $0.components(separatedBy: "</loc>").first }.filter { !$0.contains("/") && !$0.isEmpty })
            }
            let fonderies: [[String: Any]] = Bundle.main.url(forResource: "fonderies", withExtension: "json")
                .flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
            let tout = await Task.detached { Self.assembler(google: dg, fontsource: df, fonderies: fonderies) }.value
            libres = tout
            parNom = Dictionary(tout.enumerated().map { ($0.element.nom.lowercased(), $0.offset) }, uniquingKeysWith: { a, _ in a })
            chargement = false
            if tout.isEmpty {
                bandeau = (L("Le catalogue libre ne répond pas. Vérifiez la connexion."), { [weak self] in self?.bandeau = nil; self?.charger() })
            }
        }
    }

    /// Une source lue en ligne au plus une fois par semaine ; hors ligne, la dernière copie.
    nonisolated private static func lire(_ nom: String, _ url: URL, prefixe: Bool) async -> Data? {
        let local = dossier.appendingPathComponent(nom)
        let age = (try? local.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate).map { -$0.timeIntervalSinceNow }
        if let age, age < 7 * 86400, let d = try? Data(contentsOf: local) { return d }
        var req = URLRequest(url: url)
        req.setValue("Fonte (macOS)", forHTTPHeaderField: "User-Agent")
        if let (d, r) = try? await URLSession.shared.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200 {
            try? d.write(to: local, options: .atomic)
            return d
        }
        return try? Data(contentsOf: local)
    }

    nonisolated private static func assembler(google: Data?, fontsource: Data?, fonderies: [[String: Any]]) -> [Libre] {
        var r: [Libre] = []
        let jour = DateFormatter(); jour.dateFormat = "yyyy-MM-dd"; jour.locale = Locale(identifier: "en_US_POSIX")
        let nomsFonderies = Set(fonderies.compactMap { ($0["nom"] as? String)?.lowercased() })
        for g in fonderies {
            guard let nom = g["nom"] as? String, let fs = g["fichiers"] as? [[String: String]] else { continue }
            let fichiers = fs.compactMap { f in f["url"].map { Fichier(style: f["style"] ?? "Regular", url: $0) } }
            r.append(Libre(id: "f:" + nom, nom: nom, source: .fonderie, auteurs: [], fonderie: g["fonderie"] as? String,
                           classe: .inconnue, licence: g["licence"] as? String ?? "OFL-1.1", styles: fichiers.count,
                           ajout: nil, rang: nil, tendance: nil, epaisseur: nil, chasse: nil,
                           page: (g["page"] as? String).flatMap(URL.init(string:)), fichiers: fichiers, cle: nom, latin: true))
        }
        if let google, let d = try? JSONSerialization.jsonObject(with: google) as? [String: Any],
           let liste = d["familyMetadataList"] as? [[String: Any]] {
            for g in liste {
                guard let nom = g["family"] as? String, g["isOpenSource"] as? Bool != false else { continue }
                let fonts = g["fonts"] as? [String: [String: Any]] ?? [:]
                let normal = fonts["400"] ?? fonts.first { !$0.key.hasSuffix("i") }?.value
                let script = g["primaryScript"] as? String ?? ""
                r.append(Libre(id: "g:" + nom, nom: nom, source: .google, auteurs: g["designers"] as? [String] ?? [],
                               fonderie: nil, classe: classe(google: g["category"] as? String, trait: g["stroke"] as? String),
                               licence: "OFL-1.1", styles: max(fonts.count, 1),
                               ajout: (g["dateAdded"] as? String).flatMap(jour.date(from:)),
                               rang: g["popularity"] as? Int, tendance: g["trending"] as? Int,
                               epaisseur: (normal?["thickness"] as? NSNumber)?.doubleValue,
                               chasse: (normal?["width"] as? NSNumber)?.doubleValue,
                               page: URL(string: "https://fonts.google.com/specimen/" + nom.replacingOccurrences(of: " ", with: "+")),
                               fichiers: [], cle: nom, latin: script.isEmpty || script == "Latn"))
            }
        }
        let googles = Set(r.filter { $0.source == .google }.map { $0.nom.lowercased() })
        if let fontsource, let liste = try? JSONSerialization.jsonObject(with: fontsource) as? [[String: Any]] {
            for f in liste {
                guard let nom = f["family"] as? String, let id = f["id"] as? String,
                      !googles.contains(nom.lowercased()), !nomsFonderies.contains(nom.lowercased()) else { continue }
                let licence = f["license"] as? String ?? ""
                let poids = (f["weights"] as? [Int])?.count ?? 1, styles = (f["styles"] as? [String])?.count ?? 1
                r.append(Libre(id: "s:" + id, nom: nom, source: .fontsource, auteurs: [], fonderie: nil,
                               classe: classe(google: f["category"] as? String, trait: nil), licence: licence,
                               styles: poids * styles, ajout: nil, rang: nil, tendance: nil, epaisseur: nil, chasse: nil,
                               page: URL(string: "https://fontsource.org/fonts/" + id), fichiers: [], cle: id,
                               latin: (f["subsets"] as? [String])?.contains("latin") ?? true))
            }
        }
        return r
    }

    nonisolated private static func classe(google c: String?, trait: String?) -> Classe {
        switch c?.lowercased() {
        case "serif": return trait == "Slab Serif" ? .mecane : .serif
        case "sans serif", "sans-serif": return .sans
        case "monospace": return .mono
        case "handwriting": return .script
        case "display": return .decorative
        default: return .inconnue
        }
    }

    // MARK: Vues

    func liste(_ d: Decouverte, locales: Set<String>, gout: Gout, recherche: String) -> [Libre] {
        let q = recherche.trimmingCharacters(in: .whitespaces)
        var base = libres
        if let k = filtre { base = base.filter { $0.classe == k } }
        if !q.isEmpty { base = base.filter { $0.nom.localizedCaseInsensitiveContains(q) || $0.signe.localizedCaseInsensitiveContains(q) } }
        let neuves = base.filter { $0.latin && !locales.contains($0.nom.lowercased()) }
        switch d {
        case .suggestions:
            return melanger(neuves.map { ($0, score($0, gout)) }.sorted { $0.1 > $1.1 }, gout)
        case .nouveautes:
            return Array(neuves.filter { $0.ajout != nil }.sorted { $0.ajout! > $1.ajout! }.prefix(200))
        case .tendances:
            return Array(neuves.filter { $0.tendance != nil }.sorted { $0.tendance! < $1.tendance! }.prefix(200))
        case .pepites:
            // Peu employées mais qui montent, assez récentes, de vraies familles.
            let seuil = Date().addingTimeInterval(-5 * 365 * 86400)
            return neuves.filter { l in
                guard let r = l.rang, let t = l.tendance, let a = l.ajout else { return false }
                return r > 400 && a > seuil && l.styles >= 2 && t < r
            }
            .sorted { Double($0.rang!) / Double($0.tendance!) > Double($1.rang!) / Double($1.tendance!) }
        case .fonderies:
            return base.filter { $0.source != .google }.sorted { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
        case .catalogue:
            return base.sorted { ($0.rang ?? .max, $0.nom) < ($1.rang ?? .max, $1.nom) }
        }
    }

    /// Les meilleures de chaque classe, alternées au prorata du goût, sans qu'aucune classe employée ne disparaisse
    /// (chacune garde au moins une place sur dix).
    private func melanger(_ triees: [(Libre, Double)], _ g: Gout, n: Int = 120) -> [Libre] {
        var files = Dictionary(grouping: triees, by: { $0.0.classe }).mapValues { $0.map(\.0) }
        var pris: [Classe: Int] = [:], r: [Libre] = []
        while r.count < n {
            guard let k = files.filter({ !$0.value.isEmpty }).keys.max(by: { a, b in
                ((g.classes[a] ?? 0.02) + 0.1) / Double(pris[a, default: 0] + 1) < ((g.classes[b] ?? 0.02) + 0.1) / Double(pris[b, default: 0] + 1)
            }) else { break }
            r.append(files[k]!.removeFirst())
            pris[k, default: 0] += 1
        }
        return r
    }

    /// Une suggestion : la classe qu'on emploie, un dessin proche de ce qu'on emploie dans cette classe,
    /// un peu de fraîcheur, pas les plus connues, et un tirage du jour pour que la liste bouge.
    private func score(_ l: Libre, _ g: Gout) -> Double {
        var s = g.vide ? 0.2 : (g.classes[l.classe] ?? 0.01)
        if let c = g.centres[l.classe], let e = l.epaisseur, let w = l.chasse {
            s *= exp(-hypot((e - c.0) / 2.5, (w - c.1) / 2.5))
        } else { s *= 0.35 }
        if let a = l.ajout, a > Date().addingTimeInterval(-3 * 365 * 86400) { s *= 1.35 }
        if let r = l.rang { s *= r < 80 ? 0.5 : r < 300 ? 0.85 : 1 }
        if l.styles >= 4 { s *= 1.15 }
        return s * (0.8 + 0.4 * tirage(l.id))
    }

    private func tirage(_ id: String) -> Double {
        let jour = Int(Date().timeIntervalSince1970 / 86400)
        var h: UInt64 = 1469598103934665603 &+ UInt64(jour)
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        return Double(h % 10000) / 10000
    }

    /// Les plus proches d'un dessin, dans la même classe.
    func proches(classe: Classe, epaisseur: Double?, chasse: Double?, sauf nom: String, n: Int = 8) -> [Libre] {
        guard let e = epaisseur, let w = chasse else { return [] }
        return libres.filter { $0.classe == classe && $0.latin && $0.nom.lowercased() != nom.lowercased() && $0.epaisseur != nil }
            .map { ($0, hypot($0.epaisseur! - e, $0.chasse! - w) + (($0.rang ?? 2000) > 1500 ? 0.4 : 0)) }
            .sorted { $0.1 < $1.1 }.prefix(n).map(\.0)
    }

    /// Pour l'accompagner : une classe qui contraste, une couleur de texte et une chasse voisines, une vraie famille de texte.
    func accords(classe: Classe, epaisseur: Double?, chasse: Double?, n: Int = 6) -> [Libre] {
        let contraste: Classe = [.sans, .mono, .decorative, .script].contains(classe) ? .serif : .sans
        let e = epaisseur ?? 4, w = chasse ?? 6
        return libres.filter { $0.classe == contraste && $0.latin && $0.styles >= 4 && ($0.rang ?? 9999) < 900 && $0.epaisseur != nil }
            .map { ($0, hypot($0.epaisseur! - e, ($0.chasse! - w) * 0.6)) }
            .sorted { $0.1 < $1.1 }.prefix(n).map(\.0)
    }

    /// Épaisseur et chasse d'une famille de la bibliothèque : celles de Google si elle en vient,
    /// sinon mesurées sur ses lettres et ramenées à l'échelle de Google (étalonnée sur 684 familles, r = 0,88 et 0,75).
    func mesure(_ f: Famille) -> (Double, Double)? {
        if let t = twin(f.nom), let e = t.epaisseur, let w = t.chasse { return (e, w) }
        if let m = signatures[f.nom] { return m }
        guard let p = Apercus.partage.police(f.representant, taille: 100), let s = Forme.signature(p as CTFont) else { return nil }
        let m = (min(10, max(1, 0.02517 * Double(s.fut) + 2.524)), min(10, max(1, 0.0095 * Double(s.chasse) + 1.795)))
        signatures[f.nom] = m
        return m
    }

    func gout(_ b: Bibliotheque) -> Gout {
        var poids: [String: Double] = [:]
        for n in b.etat.etoiles { poids[n, default: 0] += 3 }
        for (f, k) in b.habituelles { poids[f.nom, default: 0] += min(3, Double(k) / 3) }
        for n in b.etat.actives { poids[n, default: 0] += 1 }
        for (_, noms) in b.etat.collections { for n in noms { poids[n, default: 0] += 0.5 } }
        let familles = Dictionary(b.familles.map { ($0.nom, $0) }, uniquingKeysWith: { a, _ in a })
        var g = Gout(), sommes: [Classe: (Double, Double, Double)] = [:]
        for (nom, p) in poids {
            guard let f = familles[nom], ![.inconnue, .symboles, .ecritures].contains(f.classe) else { continue }
            g.classes[f.classe, default: 0] += p
            if let m = mesure(f) {
                let s = sommes[f.classe] ?? (0, 0, 0)
                sommes[f.classe] = (s.0 + m.0 * p, s.1 + m.1 * p, s.2 + p)
            }
        }
        let total = g.classes.values.reduce(0, +)
        if total > 0 { g.classes = g.classes.mapValues { $0 / total } }
        for (k, s) in sommes where s.2 > 0 { g.centres[k] = (s.0 / s.2, s.1 / s.2) }
        return g
    }

    // MARK: Aperçus

    /// Demande l'aperçu d'une famille : le fichier du romain, téléchargé une fois et gardé.
    func apercu(_ l: Libre) {
        guard apercus[l.id] == nil, !demandes.contains(l.id) else { return }
        demandes.insert(l.id)
        file.append(l)
        pomper()
    }

    private func pomper() {
        while actifs < 6, !file.isEmpty {
            let l = file.removeLast()   // le dernier demandé est celui qu'on regarde
            actifs += 1
            Task {
                let style = await Self.telechargerApercu(l)
                actifs -= 1
                if let style {
                    apercus[l.id] = style
                    if let i = libres.firstIndex(where: { $0.id == l.id }), libres[i].classe == .inconnue {
                        libres[i].classe = style.classe
                    }
                }
                pomper()
            }
        }
    }

    nonisolated private static func nomSur(_ s: String) -> String {
        s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    nonisolated private static func telechargerApercu(_ l: Libre) async -> Style? {
        let dossier = Self.dossier.appendingPathComponent("apercus").appendingPathComponent(nomSur(l.id))
        if let deja = (try? FileManager.default.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil))?.first,
           let s = Indexeur.decrire(deja).first { return s }
        guard let fichiers = await resoudre(l), let f = romain(fichiers), let u = URL(string: f.url),
              let (d, r) = try? await URLSession.shared.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        let cible = dossier.appendingPathComponent(nomSur(u.lastPathComponent))
        try? d.write(to: cible, options: .atomic)
        return Indexeur.decrire(cible).first
    }

    /// Le style qui sert d'aperçu : le romain droit, sinon le premier droit, sinon le premier.
    nonisolated private static func romain(_ fs: [Fichier]) -> Fichier? {
        let droits = fs.filter { !$0.style.localizedCaseInsensitiveContains("italic") && !$0.url.localizedCaseInsensitiveContains("italic") }
        return droits.first { ["regular", "400", "book", "roman"].contains(where: $0.style.lowercased().contains) } ?? droits.first ?? fs.first
    }

    /// Les fichiers d'une famille. Google : la liste de téléchargement (les variables seules quand il y en a).
    /// Fontsource : un fichier par graisse et par style, pour le jeu de caractères par défaut.
    nonisolated private static func resoudre(_ l: Libre) async -> [Fichier]? {
        switch l.source {
        case .fonderie:
            return l.fichiers
        case .google:
            var c = URLComponents(string: "https://fonts.google.com/download/list")!
            c.queryItems = [URLQueryItem(name: "family", value: l.cle)]
            guard let (d, _) = try? await URLSession.shared.data(from: c.url!),
                  let texte = String(data: d, encoding: .utf8),
                  let json = texte.firstIndex(of: "{").map({ String(texte[$0...]) })?.data(using: .utf8),
                  let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
                  let m = o["manifest"] as? [String: Any], let refs = m["fileRefs"] as? [[String: Any]] else { return nil }
            let tous = refs.compactMap { r -> Fichier? in
                guard let n = r["filename"] as? String, let u = r["url"] as? String, n.hasSuffix(".ttf") || n.hasSuffix(".otf") else { return nil }
                return Fichier(style: (n as NSString).lastPathComponent, url: u)
            }
            let variables = refs.compactMap { $0["filename"] as? String }.filter { !$0.contains("/") }
            return variables.isEmpty ? tous : tous.filter { f in variables.contains { $0.hasSuffix(f.style) } }
        case .fontsource:
            guard let (d, _) = try? await URLSession.shared.data(from: URL(string: "https://api.fontsource.org/v1/fonts/" + l.cle)!),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let variantes = o["variants"] as? [String: [String: [String: Any]]] else { return nil }
            let sous = o["defSubset"] as? String ?? "latin"
            return variantes.sorted { $0.key < $1.key }.flatMap { poids, styles in
                styles.sorted { $0.key > $1.key }.compactMap { style, jeux -> Fichier? in
                    guard let j = jeux[sous] as? [String: Any], let u = j["url"] as? [String: String], let ttf = u["ttf"] else { return nil }
                    return Fichier(style: style == "normal" ? poids : poids + " italic", url: ttf)
                }
            }
        }
    }

    // MARK: Ajout

    /// Télécharge toute la famille dans Libres/<famille>/, avec sa licence, puis l'indexe et l'active.
    func ajouter(_ l: Libre, dans b: Bibliotheque) {
        guard !ajouts.contains(l.id) else { return }
        ajouts.insert(l.id)
        Task {
            let resultat = await Self.telechargerTout(l)
            ajouts.remove(l.id)
            switch resultat {
            case .success(let famille): b.ajouterLibre(dossier: Self.libresDossier.path, famille: famille)
            case .failure(let e): bandeau = (e.message, { [weak self] in self?.bandeau = nil; self?.ajouter(l, dans: b) })
            }
        }
    }

    struct Echec: Error { let message: String }

    nonisolated private static func telechargerTout(_ l: Libre) async -> Result<String, Echec> {
        guard let fichiers = await resoudre(l), !fichiers.isEmpty else {
            return .failure(Echec(message: L("%@ : la liste des fichiers ne répond pas (%@). Réessayez dans un moment.", l.nom, l.origine)))
        }
        let dossier = libresDossier.appendingPathComponent(nomSur(l.nom))
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        var famille: String?
        for f in fichiers {
            guard let u = URL(string: f.url), let (d, r) = try? await URLSession.shared.data(from: u),
                  (r as? HTTPURLResponse)?.statusCode == 200 else {
                return .failure(Echec(message: L("%@ : un fichier n'a pas pu être téléchargé (%@).", l.nom, f.url)))
            }
            var nom = nomSur(u.lastPathComponent)
            if l.source == .fontsource { nom = nomSur(l.nom) + "-" + f.style.replacingOccurrences(of: " ", with: "-") + ".ttf" }
            let cible = dossier.appendingPathComponent(nom)
            do { try d.write(to: cible, options: .atomic) } catch {
                return .failure(Echec(message: L("%@ : écriture impossible dans %@ (%@).", l.nom, dossier.path, error.localizedDescription)))
            }
            if famille == nil { famille = Indexeur.decrire(cible).first?.famille }
        }
        let licence = "\(l.nom) — \(l.licence)\nSource : \(l.origine)\(l.page.map { " — " + $0.absoluteString } ?? "")\n" +
            (l.licence.hasPrefix("OFL") ? "SIL Open Font License 1.1 : https://openfontlicense.org\n" : "")
        try? licence.write(to: dossier.appendingPathComponent("LICENCE.txt"), atomically: true, encoding: .utf8)
        guard let famille else { return .failure(Echec(message: L("%@ : les fichiers reçus ne se lisent pas comme des polices.", l.nom))) }
        return .success(famille)
    }
}
