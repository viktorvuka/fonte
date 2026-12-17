import SwiftUI
import AppKit

// L'état vivant de Fonte : l'index, ce qui est actif, les collections, ce que l'on regarde.

enum Rubrique: Hashable {
    case toutes, actives, etoiles, auto, habituelles
    case projet(String)
    case collection(String)
    case classe(Classe)
    case decouvrir(Decouverte)
    case accords
}

@MainActor
final class Bibliotheque: ObservableObject {
    @Published private(set) var familles: [Famille] = [] { didSet { indexer() } }
    /// Familles activées pour un document pendant cette session (ni retenues ni enregistrées).
    @Published private(set) var auto: Set<String> = []
    /// Dernier document traité : son nom, ce qui a été activé, ce qui reste introuvable.
    @Published private(set) var dernier: (document: String, activees: [String], introuvables: [String])?
    private var parNom: [String: Famille] = [:]
    @Published private(set) var projets: [Projet] = []
    @Published private(set) var releveEnCours = false
    /// Paires de familles relevées dans un même document, avec leur nombre de documents.
    @Published private(set) var paires: [String: Int] = [:]
    /// Le projet du dernier document passé au premier plan.
    @Published private(set) var projetCourant: Projet?
    private var veilleur: Veilleur?
    private var serveur: Serveur?
    @Published private(set) var etat = Etat()
    @Published private(set) var indexation = false
    @Published var rubrique: Rubrique = .toutes
    @Published var recherche = ""
    @Published var choix: Set<String> = []
    @Published var erreur: String?
    /// Le plateau : les candidates posées pour le projet en cours (« f:famille » ou « l:id du catalogue »).
    @Published var plateau: [String] = UserDefaults.standard.stringArray(forKey: "plateau") ?? [] {
        didSet { UserDefaults.standard.set(plateau, forKey: "plateau") }
    }
    /// La colonne de droite : la fiche de la famille choisie, ou le plateau.
    @Published var voletPlateau = false
    /// Incrémenté pour rendre le focus à la liste (après une recherche validée).
    @Published var focusListe = 0

    init() {
        if let d = try? Data(contentsOf: Lieux.etat), let e = try? JSONDecoder().decode(Etat.self, from: d) { etat = e }
        if let d = try? Data(contentsOf: Lieux.index), let s = try? JSONDecoder().decode([Style].self, from: d) {
            familles = Indexeur.familles(s)
        }
        activerAuLancement()
        reindexer()
        if etat.autoActivation { lancerAuto() }
        relireProjets()
        let s = Serveur { doc, noms in await self.activerPour(noms, document: doc) }
        s.demarrer()
        serveur = s
    }

    // MARK: Lecture

    var visibles: [Famille] {
        let q = recherche.trimmingCharacters(in: .whitespaces)
        let base: [Famille]
        switch rubrique {
        case .toutes: base = familles
        case .actives: base = familles.filter { etat.actives.contains($0.nom) }
        case .etoiles: base = familles.filter { etat.etoiles.contains($0.nom) }
        case .auto: base = familles.filter { auto.contains($0.nom) }
        case .habituelles: base = habituelles.map(\.0)
        case .projet(let id): base = projets.first { $0.id == id }.map { famillesDe($0).map(\.0) } ?? []
        case .collection(let c):
            let noms = Set(etat.collections[c] ?? [])
            base = familles.filter { noms.contains($0.nom) }
        case .classe(let k): base = familles.filter { $0.classe == k }
        case .decouvrir, .accords: return []
        }
        return q.isEmpty ? base : base.filter { $0.nom.localizedCaseInsensitiveContains(q) }
    }

    var famille: Famille? { choix.count == 1 ? familles.first { $0.nom == choix.first } : nil }
    /// Les familles choisies, dans l'ordre de la liste.
    var choisies: [Famille] {
        let v = visibles.filter { choix.contains($0.nom) }
        return v.count == choix.count ? v : familles.filter { choix.contains($0.nom) }
    }
    var nomsCollections: [String] { etat.collections.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
    func estActive(_ f: Famille) -> Bool { etat.actives.contains(f.nom) || auto.contains(f.nom) }
    func estAuto(_ f: Famille) -> Bool { auto.contains(f.nom) && !etat.actives.contains(f.nom) }
    func aEtoile(_ f: Famille) -> Bool { etat.etoiles.contains(f.nom) }
    func compte(_ k: Classe) -> Int { familles.reduce(0) { $0 + ($1.classe == k ? 1 : 0) } }
    var nombreStyles: Int { familles.reduce(0) { $0 + $1.styles.count } }

    // MARK: Index

    func reindexer() {
        let dossiers = etat.dossiers
        guard !dossiers.isEmpty else { return }
        indexation = true
        Task.detached(priority: .userInitiated) {
            let styles = Indexeur.indexer(dossiers)
            let familles = Indexeur.familles(styles)
            if let d = try? JSONEncoder().encode(styles) { try? d.write(to: Lieux.index, options: .atomic) }
            await MainActor.run {
                let avant = Set(self.familles.map(\.nom))
                self.familles = familles
                self.indexation = false
                // Une famille active dont les fichiers viennent d'apparaître est activée sans attendre.
                let nouvelles = familles.filter { !avant.contains($0.nom) && self.etat.actives.contains($0.nom) }
                if !nouvelles.isEmpty { Activateur.activer(nouvelles.flatMap { $0.styles.map(\.chemin) }) }
            }
        }
    }

    func ajouterDossier() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.allowsMultipleSelection = true
        p.prompt = L("Ajouter")
        guard p.runModal() == .OK else { return }
        for u in p.urls where !etat.dossiers.contains(u.path) { etat.dossiers.append(u.path) }
        enregistrer()
        reindexer()
    }

    /// Une famille arrivée du catalogue libre : son dossier rejoint la bibliothèque, elle est active dès qu'indexée.
    func ajouterLibre(dossier: String, famille: String) {
        if !etat.dossiers.contains(dossier) { etat.dossiers.append(dossier) }
        etat.actives.insert(famille)
        enregistrer()
        reindexer()
    }

    /// Dossiers déposés sur la fenêtre.
    func ajouter(chemins: [String]) {
        var nouveau = false
        for c in chemins where !etat.dossiers.contains(c) { etat.dossiers.append(c); nouveau = true }
        guard nouveau else { return }
        enregistrer()
        reindexer()
    }

    func estPose(_ id: String) -> Bool { plateau.contains(id) }

    /// Pose ou retire ; un plateau garde six candidates au plus (la plus ancienne part).
    func poser(_ ids: [String]) {
        if ids.allSatisfy(plateau.contains) { plateau.removeAll { ids.contains($0) }; return }
        for id in ids where !plateau.contains(id) { plateau.append(id) }
        if plateau.count > 6 { plateau.removeFirst(plateau.count - 6) }
        voletPlateau = true
    }

    func retirerDossier(_ d: String) {
        etat.dossiers.removeAll { $0 == d }
        enregistrer()
        familles = familles.filter { f in f.styles.contains { s in etat.dossiers.contains { s.chemin.hasPrefix($0 + "/") } } }
        reindexer()
    }

    // MARK: Activation

    private func activerAuLancement() {
        let chemins = familles.filter { etat.actives.contains($0.nom) }.flatMap { $0.styles.map(\.chemin) }
        Task.detached(priority: .utility) { Activateur.activer(chemins) }
    }

    func basculer(_ f: Famille) { regler([f], actives: !estActive(f)) }

    /// Une famille activée pour un document passe dans les actives permanentes.
    func garder(_ f: Famille) {
        auto.remove(f.nom)
        etat.actives.insert(f.nom)
        enregistrer()
    }

    func regler(_ fs: [Famille], actives oui: Bool) {
        let cibles = fs.filter { estActive($0) != oui }
        guard !cibles.isEmpty else { return }
        for f in cibles {
            if oui { etat.actives.insert(f.nom) } else { etat.actives.remove(f.nom); auto.remove(f.nom) }
        }
        enregistrer()
        let chemins = cibles.flatMap { $0.styles.map(\.chemin) }
        Task.detached(priority: .userInitiated) {
            if oui { Activateur.activer(chemins) } else { Activateur.desactiver(chemins) }
        }
    }

    // MARK: Auto-activation

    private func indexer() {
        var d: [String: Famille] = [:]
        for f in familles {
            d[f.nom.lowercased()] = f
            for s in f.styles {
                d[s.postscript.lowercased()] = f
                d["\(f.nom) \(s.nom)".lowercased()] = f
            }
        }
        parNom = d
    }

    var autoActivation: Bool {
        get { etat.autoActivation }
        set {
            etat.autoActivation = newValue
            enregistrer()
            if newValue { lancerAuto() } else { veilleur?.arreter() }
        }
    }

    private func lancerAuto() {
        if !Veilleur.autorise { Veilleur.demanderAcces() }
        if veilleur == nil { veilleur = Veilleur { [weak self] chemin in self?.documentOuvert(chemin) } }
        veilleur?.demarrer()
    }

    private func documentOuvert(_ chemin: String) {
        if let (r, n) = Releveur.projet(de: chemin, racines: etat.racinesProjets, intermediaires: Set(etat.intermediaires)) {
            projetCourant = projets.first { $0.racine == r && $0.nom == n }
        }
        guard XMP.extensions.contains((chemin as NSString).pathExtension.lowercased()) else { return }
        Task.detached(priority: .userInitiated) {
            guard let noms = XMP.polices(chemin), !noms.isEmpty else { return }
            _ = await self.activerPour(noms, document: (chemin as NSString).lastPathComponent)
        }
    }

    /// Active les familles qui manquent pour ces noms (PostScript, famille ou « Famille Style »).
    /// Rend les familles activées et les noms que ni le système ni la bibliothèque ne connaissent.
    func activerPour(_ noms: [String], document: String) -> ([String], [String]) {
        var aActiver: [Famille] = [], introuvables: [String] = []
        for n in Set(noms) {
            if let f = parNom[n.lowercased()] {
                if !estActive(f) && !aActiver.contains(f) && !Disponibilite.dispose(n) { aActiver.append(f) }
            } else if !Disponibilite.dispose(n) {
                introuvables.append(n)
            }
        }
        for f in aActiver { auto.insert(f.nom) }
        if !aActiver.isEmpty {
            let chemins = aActiver.flatMap { $0.styles.map(\.chemin) }
            Task.detached(priority: .userInitiated) { Activateur.activer(chemins) }
        }
        let activees = aActiver.map(\.nom).sorted()
        if !activees.isEmpty || !introuvables.isEmpty {
            dernier = (document, activees, introuvables.sorted())
        }
        return (activees, introuvables.sorted())
    }

    func desactiverAuto() {
        let fs = familles.filter { estAuto($0) }
        auto.removeAll()
        let chemins = fs.flatMap { $0.styles.map(\.chemin) }
        Task.detached(priority: .userInitiated) { Activateur.desactiver(chemins) }
    }

    /// Choisir un fichier et activer ses polices, sans attendre qu'il passe au premier plan.
    func verifierDocument() {
        let p = NSOpenPanel()
        p.allowedContentTypes = []
        p.allowsOtherFileTypes = true
        p.prompt = L("Activer ses polices")
        guard p.runModal() == .OK, let u = p.url else { return }
        guard let noms = XMP.polices(u.path) else {
            erreur = L("« %@ » n'est pas sur ce Mac (fichier en ligne seulement) : téléchargez-le d'abord.", u.lastPathComponent)
            return
        }
        guard !noms.isEmpty else {
            erreur = L("« %@ » ne déclare aucune police (texte vectorisé, ou fichier sans métadonnées XMP).", u.lastPathComponent)
            return
        }
        let (a, i) = activerPour(noms, document: u.lastPathComponent)
        if a.isEmpty && i.isEmpty { dernier = (u.lastPathComponent, [], []) }
    }

    // MARK: Projets

    func relireProjets() {
        let racines = etat.racinesProjets, inter = Set(etat.intermediaires)
        guard !racines.isEmpty else { projets = []; return }
        releveEnCours = true
        Task.detached(priority: .utility) {
            let (ps, paires) = Releveur.relever(racines: racines, intermediaires: inter)
            await MainActor.run { self.projets = ps; self.paires = paires; self.releveEnCours = false }
        }
    }

    func ajouterRacineProjets() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
        p.prompt = L("Ajouter")
        guard p.runModal() == .OK else { return }
        for u in p.urls where !etat.racinesProjets.contains(u.path) { etat.racinesProjets.append(u.path) }
        enregistrer(); relireProjets()
    }

    func retirerRacineProjets(_ r: String) {
        etat.racinesProjets.removeAll { $0 == r }
        enregistrer(); relireProjets()
    }

    private var ignorees: Set<String> { Set(etat.ignorees.map { $0.lowercased() }) }

    /// Familles de la bibliothèque employées par un projet, de la plus utilisée à la moins utilisée.
    func famillesDe(_ p: Projet) -> [(Famille, Int)] {
        var d: [String: (Famille, Int)] = [:]
        for (nom, n) in p.usages where !ignorees.contains(nom.lowercased()) {
            if let f = parNom[nom.lowercased()] { d[f.nom] = (f, (d[f.nom]?.1 ?? 0) + n) }
        }
        return d.values.sorted { ($1.1, $0.0.nom) < ($0.1, $1.0.nom) }
    }

    /// Familles d'un projet que ni la bibliothèque ni le système ne connaissent.
    func introuvables(_ p: Projet) -> [String] {
        p.usages.keys.filter { !ignorees.contains($0.lowercased()) && parNom[$0.lowercased()] == nil && !Disponibilite.dispose($0) }.sorted()
    }

    // MARK: Accords

    struct Accord: Identifiable, Hashable {
        var id: String { a.nom + "\t" + b.nom }
        let a: Famille
        let b: Famille
        let documents: Int
        let garde: Bool
        func autre(_ f: Famille) -> Famille { a.nom == f.nom ? b : a }
    }

    /// Tes accords : ceux que tu as gardés, puis les paires employées ensemble dans au moins deux documents.
    var accords: [Accord] {
        var n: [String: (Famille, Famille, Int)] = [:]
        for (cle, k) in paires {
            let ab = cle.split(separator: "\t").map(String.init)
            guard ab.count == 2, !ignorees.contains(ab[0].lowercased()), !ignorees.contains(ab[1].lowercased()),
                  let fa = parNom[ab[0].lowercased()], let fb = parNom[ab[1].lowercased()], fa.nom != fb.nom,
                  fa.classe != .symboles, fb.classe != .symboles else { continue }
            let (x, y) = fa.nom < fb.nom ? (fa, fb) : (fb, fa)
            let c = x.nom + "\t" + y.nom
            n[c] = (x, y, (n[c]?.2 ?? 0) + k)
        }
        let gardes = Set(etat.accords.filter { $0.count == 2 }.map { $0.sorted().joined(separator: "\t") })
        var r: [Accord] = []
        for g in gardes {
            let ab = g.split(separator: "\t").map(String.init)
            if let x = familles.first(where: { $0.nom == ab[0] }), let y = familles.first(where: { $0.nom == ab[1] }) {
                r.append(Accord(a: x, b: y, documents: n[g]?.2 ?? 0, garde: true))
            }
        }
        r += n.filter { !gardes.contains($0.key) && $0.value.2 >= 2 }.values.map { Accord(a: $0.0, b: $0.1, documents: $0.2, garde: false) }
        return r.sorted { ($0.garde ? 1 : 0, $0.documents, $1.id) > ($1.garde ? 1 : 0, $1.documents, $0.id) }
    }

    func accords(de f: Famille) -> [Accord] { accords.filter { $0.a.nom == f.nom || $0.b.nom == f.nom } }

    func estGarde(_ fs: [Famille]) -> Bool {
        fs.count == 2 && etat.accords.contains { Set($0) == Set(fs.map(\.nom)) }
    }

    func garderAccord(_ fs: [Famille]) {
        guard fs.count == 2 else { return }
        if estGarde(fs) { etat.accords.removeAll { Set($0) == Set(fs.map(\.nom)) } }
        else { etat.accords.append(fs.map(\.nom).sorted()) }
        enregistrer()
    }

    /// Familles employées dans au moins trois projets, de la plus fréquente à la moins fréquente.
    var habituelles: [(Famille, Int)] {
        var n: [String: (Famille, Int)] = [:]
        for p in projets { for (f, _) in famillesDe(p) { n[f.nom] = (f, (n[f.nom]?.1 ?? 0) + 1) } }
        return n.values.filter { $0.1 >= 3 }.sorted { ($1.1, $0.0.nom) < ($0.1, $1.0.nom) }
    }

    func projetsDe(_ f: Famille) -> [Projet] {
        projets.filter { p in famillesDe(p).contains { $0.0.nom == f.nom } }
    }

    func usage(_ f: Famille) -> Int? {
        switch rubrique {
        case .projet(let id): return projets.first { $0.id == id }.flatMap { p in famillesDe(p).first { $0.0.nom == f.nom }?.1 }
        case .habituelles: return habituelles.first { $0.0.nom == f.nom }?.1
        default: return nil
        }
    }

    /// Active, pour la session, les familles employées par un projet.
    func activerProjet(_ p: Projet) {
        let fs = famillesDe(p).map(\.0).filter { !estActive($0) }
        guard !fs.isEmpty else { return }
        for f in fs { auto.insert(f.nom) }
        let chemins = fs.flatMap { $0.styles.map(\.chemin) }
        Task.detached(priority: .userInitiated) { Activateur.activer(chemins) }
    }

    // MARK: Collections et étoiles

    func etoile(_ f: Famille) {
        if aEtoile(f) { etat.etoiles.remove(f.nom) } else { etat.etoiles.insert(f.nom) }
        enregistrer()
    }

    func creerCollection(_ nom: String) -> Bool {
        let n = nom.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return false }
        guard etat.collections[n] == nil else { erreur = L("« %@ » existe déjà.", n); return false }
        etat.collections[n] = []
        enregistrer()
        rubrique = .collection(n)
        return true
    }

    func supprimerCollection(_ nom: String) {
        etat.collections[nom] = nil
        if rubrique == .collection(nom) { rubrique = .toutes }
        enregistrer()
    }

    func dans(_ f: Famille, _ c: String) -> Bool { etat.collections[c]?.contains(f.nom) == true }

    func basculer(_ f: Famille, dans c: String) {
        var l = etat.collections[c] ?? []
        if let i = l.firstIndex(of: f.nom) { l.remove(at: i) } else { l.append(f.nom) }
        etat.collections[c] = l
        enregistrer()
    }

    var texteApercu: String {
        get { etat.texteApercu }
        set { etat.texteApercu = newValue; enregistrer() }
    }

    private func enregistrer() {
        do {
            let e = JSONEncoder()
            e.outputFormatting = [.prettyPrinted, .sortedKeys]
            try e.encode(etat).write(to: Lieux.etat, options: .atomic)
        } catch {
            erreur = L("Impossible d'écrire %@ : %@", Lieux.etat.path, error.localizedDescription)
        }
    }
}
