import SwiftUI
import AppKit
import UniformTypeIdentifiers

// La table et le plateau (design/interface/DIRECTIONS.md, D2) : on pose des candidates sur le plateau,
// qui les compose toutes avec le texte du projet ; on garde l'accord, on active, on retire.

/// Une candidate du plateau : une famille de la bibliothèque ou une famille du catalogue libre.
struct Candidate: Identifiable {
    let id: String
    let nom: String
    let style: Style?
    let famille: Famille?
    let libre: Libre?
}

extension Bibliotheque {
    func candidates(_ cat: Catalogue) -> [Candidate] {
        plateau.compactMap { id in
            if id.hasPrefix("f:") {
                let nom = String(id.dropFirst(2))
                guard let f = familles.first(where: { $0.nom == nom }) else { return nil }
                return Candidate(id: id, nom: f.nom, style: f.representant, famille: f, libre: nil)
            }
            let lid = String(id.dropFirst(2))
            guard let l = cat.libres.first(where: { $0.id == lid }) else { return nil }
            let locale = familles.first { $0.nom.lowercased() == l.nom.lowercased() }
            return Candidate(id: id, nom: l.nom, style: cat.apercus[l.id] ?? locale?.representant, famille: locale, libre: l)
        }
    }
}

struct Plateau: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @AppStorage("plateau.texte") private var texte = ""
    @AppStorage("plateau.taille") private var taille: Double = 30
    @State private var cible = false

    var body: some View {
        let t = Theme.table
        let cs = b.candidates(cat)
        let locales = cs.compactMap(\.famille)
        let phrase = texte.isEmpty ? (b.texteApercu.isEmpty ? phraseFiche : b.texteApercu) : texte
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Espace.s2) {
                TextField("Texte du projet", text: $texte).textFieldStyle(.roundedBorder)
                HStack(spacing: Espace.s2) {
                    Image(systemName: "textformat.size.smaller").foregroundStyle(t.discret)
                    Slider(value: $taille, in: 14...96)
                    Image(systemName: "textformat.size.larger").foregroundStyle(t.discret)
                }
                .help("\(Int(taille)) pt")
            }
            .padding(.horizontal, Espace.s4).padding(.bottom, Espace.s3)
            Rectangle().fill(t.filet).frame(height: 0.5)
            if cs.isEmpty {
                ContentUnavailableView { Label("Plateau vide", systemImage: "rectangle.stack") }
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(cs) { c in
                            ligne(c, phrase)
                            Rectangle().fill(t.filet).frame(height: 0.5)
                        }
                    }
                    .padding(.horizontal, Espace.s4)
                }
                Rectangle().fill(t.filet).frame(height: 0.5)
                HStack(spacing: Espace.s3) {
                    Button("Vider") { b.plateau = [] }.buttonStyle(StyleLien(couleur: t.discret)).fixedSize()
                    if locales.count == 2 {
                        Button(b.estGarde(locales) ? L("Accord gardé") : L("Garder l'accord")) { b.garderAccord(locales) }
                            .buttonStyle(StyleLien(couleur: t.accent)).fixedSize()
                    }
                    Spacer(minLength: 0)
                    if !locales.isEmpty {
                        let toutes = locales.allSatisfy(b.estActive)
                        Button(toutes ? (locales.count > 1 ? L("Désactiver les %d", locales.count) : L("Désactiver"))
                                      : (locales.count > 1 ? L("Activer les %d", locales.count) : L("Activer"))) {
                            b.regler(locales, actives: !toutes)
                        }
                        .buttonStyle(StylePlein()).fixedSize()
                    }
                }
                .padding(.horizontal, Espace.s4).padding(.vertical, Espace.s3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(mouvement(.easeOut(duration: 0.18)), value: cs.count)
    }

    /// Une candidate : son nom et ses gestes sur une ligne, puis le texte du projet composé dans sa police.
    private func ligne(_ c: Candidate, _ phrase: String) -> some View {
        let t = Theme.table
        let active = c.famille.map(b.estActive) ?? false
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Espace.s2) {
                Button {
                    if let f = c.famille, c.libre == nil { b.choix = [f.nom] } else if let l = c.libre { cat.choisi = l.id }
                } label: {
                    Text(c.nom).font(.secondaire).foregroundStyle(t.discret).lineLimit(1).truncationMode(.middle)
                }
                .buttonStyle(.plain).help("Voir la fiche")
                if active { Circle().fill(t.accent).frame(width: 6, height: 6).help("Active") }
                Spacer(minLength: 0)
                if let l = c.libre, c.famille == nil {
                    if cat.ajouts.contains(l.id) { ProgressView().controlSize(.small) }
                    else { Button("Ajouter") { cat.ajouter(l, dans: b) }.buttonStyle(StyleLien(couleur: t.accent)).font(.secondaire.weight(.semibold)) }
                } else if let f = c.famille {
                    Button(active ? L("Désactiver") : L("Activer")) { b.basculer(f) }
                        .buttonStyle(StyleLien(couleur: t.accent)).font(.secondaire.weight(.semibold))
                }
                Button { b.poser([c.id]) } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                    .buttonStyle(StyleTouche(forme: .cercle)).foregroundStyle(t.discret).help("Retirer du plateau")
            }
            Group {
                if let s = c.style, let p = Apercus.partage.police(s, taille: taille), dessine(p, phrase) {
                    Text(phrase).font(Font(p)).lineLimit(3).minimumScaleFactor(0.5)
                } else {
                    Text(phrase).font(.system(size: taille)).foregroundStyle(t.discret).lineLimit(2)
                }
            }
            .foregroundStyle(t.encre)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
        }
        .padding(.vertical, Espace.s3)
        .onAppear { if let l = c.libre { cat.apercu(l) } }
    }
}

/// La fenêtre de la barre des menus : chercher une famille et l'activer sans ouvrir Fonte.
struct FenetreMenu: View {
    @EnvironmentObject var b: Bibliotheque
    @Environment(\.openWindow) private var ouvrir
    @State private var q = ""
    @State private var index = 0
    @FocusState private var champ: Bool

    var body: some View {
        let t = Theme.table
        let res = resultats
        VStack(alignment: .leading, spacing: 0) {
            TextField("Rechercher une famille", text: $q)
                .textFieldStyle(.plain).font(.system(size: 15))
                .padding(Espace.s3)
                .focused($champ)
                .onSubmit { if res.indices.contains(index) { b.basculer(res[index]) } }
                .onKeyPress(.downArrow) { index = min(index + 1, max(res.count - 1, 0)); return .handled }
                .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                .onChange(of: q) { index = 0 }
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(res.enumerated()), id: \.element.id) { i, f in
                        Button { b.basculer(f) } label: {
                            HStack {
                                Apercu(style: f.representant, texte: f.nom, taille: 18)
                                    .foregroundStyle(b.estActive(f) ? t.encre : t.inactif)
                                Spacer(minLength: 0)
                                if b.estActive(f) { Circle().fill(t.accent).frame(width: 7, height: 7) }
                            }
                            .padding(.horizontal, Espace.s3).padding(.vertical, 6)
                            .background(i == index ? AnyShapeStyle(.tint.opacity(0.16)) : AnyShapeStyle(.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 300)
            Divider()
            VStack(alignment: .leading, spacing: Espace.s2) {
                if let p = b.projetCourant {
                    Button(L("Activer les polices de %@", p.nom)) { b.activerProjet(p) }.buttonStyle(StyleLien(couleur: t.accent))
                }
                Toggle("Activation automatique", isOn: Binding(get: { b.autoActivation }, set: { b.autoActivation = $0 }))
                    .toggleStyle(.switch).controlSize(.small)
                HStack {
                    Button("Ouvrir Fonte") { ouvrir(id: "principale"); NSApp.activate(ignoringOtherApps: true) }
                        .buttonStyle(StyleLien(couleur: t.encre))
                    Spacer()
                    Button("Quitter") { NSApp.terminate(nil) }.buttonStyle(StyleLien(couleur: t.discret))
                }
            }
            .font(.secondaire)
            .padding(Espace.s3)
        }
        .frame(width: 340)
        .tint(t.accent)
        .onAppear { champ = true }
    }

    /// Sans saisie : les polices du dernier document, puis les étoiles, puis les actives.
    private var resultats: [Famille] {
        let s = q.trimmingCharacters(in: .whitespaces)
        if !s.isEmpty {
            let tout = b.familles.filter { $0.nom.localizedCaseInsensitiveContains(s) }
            let debut = tout.filter { $0.nom.lowercased().hasPrefix(s.lowercased()) }
            return Array((debut + tout.filter { !debut.contains($0) }).prefix(30))
        }
        var vus = Set<String>(), r: [Famille] = []
        let doc = (b.dernier?.activees ?? [])
        for n in doc + b.etat.etoiles.sorted() + b.etat.actives.sorted() where !vus.contains(n) {
            vus.insert(n)
            if let f = b.familles.first(where: { $0.nom == n }) { r.append(f) }
            if r.count >= 30 { break }
        }
        return r
    }
}
