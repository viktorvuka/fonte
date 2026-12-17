import Foundation

// La mémoire des choix par projet : Fonte parcourt les dossiers projets, lit les polices déclarées
// par chaque document (XMP) et retient, projet par projet, les familles employées.
// Un projet, c'est le premier dossier sous une racine, en sautant les dossiers intermédiaires.

struct Releve: Codable {
    let date: Double            // date de modification du fichier
    let familles: [String]
}

struct Projet: Identifiable, Hashable {
    var id: String { racine + "/" + nom }
    let nom: String
    let racine: String
    let fichiers: Int
    let dernier: Date
    /// Famille déclarée → nombre de documents du projet qui l'emploient.
    let usages: [String: Int]
}

enum Releveur {
    static let cache = Lieux.dossier.appendingPathComponent("projets.json")

    /// Parcourt les racines et rend les projets. Les fichiers déjà lus et inchangés viennent du cache ;
    /// les fichiers « en ligne seulement » ne sont jamais ouverts.
    /// Rend aussi les paires de familles employées ensemble dans un même document (« A\tB », A < B) et leur nombre.
    static func relever(racines: [String], intermediaires: Set<String>) -> ([Projet], [String: Int]) {
        var memo: [String: Releve] = [:]
        if let d = try? Data(contentsOf: cache), let m = try? JSONDecoder().decode([String: Releve].self, from: d) { memo = m }
        var nouveau: [String: Releve] = [:]
        var parProjet: [String: (racine: String, nom: String, fichiers: Int, dernier: Double, usages: [String: Int])] = [:]
        var paires: [String: Int] = [:]
        let fm = FileManager.default
        for r in racines {
            let base = URL(fileURLWithPath: r).standardizedFileURL
            guard let e = fm.enumerator(at: base, includingPropertiesForKeys: [.contentModificationDateKey],
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in e where XMP.extensions.contains(u.pathExtension.lowercased()) {
                let rel = u.standardizedFileURL.path.dropFirst(base.path.count + 1).split(separator: "/").map(String.init)
                guard let nom = rel.dropLast().first(where: { !intermediaires.contains($0) }) else { continue }
                let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?.timeIntervalSince1970 ?? 0
                let releve: Releve
                if let m = memo[u.path], m.date == date { releve = m }
                else if let f = XMP.familles(u.path) { releve = Releve(date: date, familles: Array(Set(f))) }
                else { continue }   // en ligne seulement
                nouveau[u.path] = releve
                let cle = r + "/" + nom
                var p = parProjet[cle] ?? (r, nom, 0, 0, [:])
                p.fichiers += 1
                p.dernier = max(p.dernier, date)
                let fs = Set(releve.familles.compactMap(XMP.nettoyer)).sorted()
                for f in fs { p.usages[f, default: 0] += 1 }
                for i in fs.indices { for j in fs.indices where j > i { paires[fs[i] + "\t" + fs[j], default: 0] += 1 } }
                parProjet[cle] = p
            }
        }
        if let d = try? JSONEncoder().encode(nouveau) { try? d.write(to: cache, options: .atomic) }
        let projets = parProjet.values
            .filter { !$0.usages.isEmpty }
            .map { Projet(nom: $0.nom, racine: $0.racine, fichiers: $0.fichiers, dernier: Date(timeIntervalSince1970: $0.dernier), usages: $0.usages) }
            .sorted { $0.dernier > $1.dernier }
        return (projets, paires)
    }

    /// Le projet d'un chemin, s'il est sous une des racines.
    static func projet(de chemin: String, racines: [String], intermediaires: Set<String>) -> (racine: String, nom: String)? {
        let p = URL(fileURLWithPath: chemin).standardizedFileURL.path
        for r in racines {
            let base = URL(fileURLWithPath: r).standardizedFileURL.path
            guard p.hasPrefix(base + "/") else { continue }
            let rel = p.dropFirst(base.count + 1).split(separator: "/").map(String.init)
            if let nom = rel.dropLast().first(where: { !intermediaires.contains($0) }) { return (r, nom) }
        }
        return nil
    }
}
