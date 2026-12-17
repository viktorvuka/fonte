import SwiftUI
import AppKit
import CoreText
import UniformTypeIdentifiers

@main
struct FonteApp: App {
    @StateObject private var biblio = Bibliotheque()
    @StateObject private var catalogue = Catalogue()

    init() { _ = MisesAJour.partagees }

    var body: some Scene {
        Window("Fonte", id: "principale") {
            Principale()
                .environmentObject(biblio)
                .environmentObject(catalogue)
                .frame(minWidth: 1100, minHeight: 640)
        }
        .defaultSize(width: 1480, height: 900)
        .commands {
            CommandGroup(after: .appInfo) {
                if MisesAJour.partagees.disponibles {
                    Button("Rechercher les mises à jour…") { MisesAJour.partagees.verifier() }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Ajouter un dossier…") { biblio.ajouterDossier() }.keyboardShortcut("o")
                Button("Relire les dossiers") { biblio.reindexer() }.keyboardShortcut("r")
                Button("Relire les projets") { biblio.relireProjets() }
                Button("Activer les polices d'un document…") { biblio.verifierDocument() }.keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
        MenuBarExtra {
            FenetreMenu().environmentObject(biblio)
        } label: {
            Image(systemName: "textformat")
        }
        .menuBarExtraStyle(.window)
        Settings {
            Reglages().environmentObject(biblio)
        }
    }
}

private struct BoutonOuvrir: View {
    @Environment(\.openWindow) private var ouvrir
    var body: some View {
        Button("Ouvrir Fonte") { ouvrir(id: "principale"); NSApp.activate(ignoringOtherApps: true) }
    }
}

// MARK: - Fenêtre principale

enum Vue: String { case liste, grille }

extension Bibliotheque {
    var decouverte: Decouverte? { if case .decouvrir(let d) = rubrique { return d }; return nil }
}

struct Principale: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @State private var depot = false

    var body: some View {
        let t = Theme.table
        NavigationSplitView {
            Barre()
                .navigationSplitViewColumnWidth(min: 190, ideal: 220)
        } content: {
            Liste()
            .overlay { accueil }
            .navigationSplitViewColumnWidth(min: 420, ideal: 640)
        } detail: {
            Inspecteur()
                .navigationSplitViewColumnWidth(min: 340, ideal: 460)
        }
        .tint(t.accent)
        .searchable(text: $b.recherche, placement: .toolbar, prompt: "Rechercher")
        // Comme Raycast : la première famille est choisie pendant la frappe, ↩ l'active (ou la désactive).
        .onChange(of: b.recherche) {
            guard !b.recherche.isEmpty, b.decouverte == nil, let f = b.visibles.first else { return }
            if !b.choix.contains(f.nom) { b.choix = [f.nom] }
        }
        .onSubmit(of: .search) {
            if b.decouverte != nil { b.focusListe += 1; return }
            let fs = b.choisies
            if !fs.isEmpty { b.regler(fs, actives: !fs.allSatisfy(b.estActive)) }
            b.focusListe += 1
        }
        .navigationSubtitle(b.indexation ? "" : b.decouverte != nil ? L("%d familles libres", cat.libres.count) : b.rubrique == .accords ? L("%d accords", b.accords.count) : L("%d familles", b.visibles.count))
        .toolbar {
            ToolbarItem(placement: .status) {
                if b.indexation || cat.chargement { ProgressView().controlSize(.small) }
            }
        }
        .task {
            cat.charger()
        }
        .onDrop(of: [.fileURL], isTargeted: $depot) { fournis in
            for f in fournis {
                _ = f.loadObject(ofClass: URL.self) { u, _ in
                    guard let u, (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return }
                    DispatchQueue.main.async { b.ajouter(chemins: [u.path]) }
                }
            }
            return true
        }
        .overlay { if depot { Rectangle().strokeBorder(t.accent, lineWidth: 2).ignoresSafeArea().allowsHitTesting(false) } }
        .alert("Fonte", isPresented: Binding(get: { b.erreur != nil || cat.erreur != nil },
                                             set: { if !$0 { b.erreur = nil; cat.erreur = nil } })) {
            Button("OK") { b.erreur = nil; cat.erreur = nil }
        } message: { Text(b.erreur ?? cat.erreur ?? "") }
    }

    /// Premier lancement : deux portes. Pendant la première indexation, la progression.
    @ViewBuilder private var accueil: some View {
        if b.familles.isEmpty && b.decouverte == nil && b.rubrique != .accords {
            if b.indexation {
                ProgressView().controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.table.fond)
            } else if b.etat.dossiers.isEmpty {
                ContentUnavailableView {
                    Label("Fonte", systemImage: "textformat")
                } actions: {
                    Button("Ajouter un dossier…") { b.ajouterDossier() }.buttonStyle(StylePlein())
                    Button("Découvrir les polices libres") { b.rubrique = .decouvrir(.suggestions) }
                        .buttonStyle(StyleLien(couleur: Theme.table.accent))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.table.fond)
            }
        }
    }
}

/// La colonne de droite : la fiche de la famille choisie (ou de la famille libre), sinon ce que la sélection permet.
struct Inspecteur: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @State private var cible = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $b.voletPlateau) {
                Text("Fiche").tag(false)
                Text(b.plateau.isEmpty ? L("Plateau") : L("Plateau %d", b.plateau.count)).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
            .padding(.top, Espace.s3).padding(.bottom, Espace.s2)
            if b.voletPlateau { Plateau() } else { fiche }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.table.fond)
        .overlay { if cible { Rectangle().strokeBorder(Theme.table.accent, lineWidth: 2).allowsHitTesting(false) } }
        .onDrop(of: [.plainText], isTargeted: $cible) { fournis in
            for f in fournis {
                _ = f.loadObject(ofClass: NSString.self) { o, _ in
                    if let id = o as? String { DispatchQueue.main.async { if !b.estPose(id) { b.poser([id]) } } }
                }
            }
            return true
        }
        // Choisir une famille montre sa fiche ; poser montre le plateau.
        .onChange(of: b.choix) { b.voletPlateau = false }
        .onChange(of: cat.choisi) { b.voletPlateau = false }
    }

    @ViewBuilder private var fiche: some View {
        Group {
            if b.decouverte != nil {
                if let l = cat.libre { FicheLibre(libre: l) } else { vide }
            } else if b.choix.count > 1 {
                let fs = b.choisies
                ContentUnavailableView {
                    Label("\(fs.count) familles", systemImage: "square.on.square")
                } actions: {
                    Button("Poser sur le plateau") { b.poser(fs.map { "f:" + $0.nom }) }.buttonStyle(StylePlein())
                    Button(fs.allSatisfy(b.estActive) ? L("Désactiver les %d", fs.count) : L("Activer les %d", fs.count)) {
                        b.regler(fs, actives: !fs.allSatisfy(b.estActive))
                    }
                    .buttonStyle(StyleLien(couleur: Theme.table.accent))
                }
            } else if let f = b.famille {
                Fiche(famille: f)
            } else { vide }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var vide: some View {
        ContentUnavailableView { Label("Aucune famille choisie", systemImage: "textformat") }
    }
}


// MARK: - Barre latérale

struct Barre: View {
    @EnvironmentObject var b: Bibliotheque
    @State private var nouvelle = ""
    @State private var saisie = false
    @AppStorage("ouvert.decouvrir") private var ouvertDecouvrir = true
    @AppStorage("ouvert.projets") private var ouvertProjets = true
    @AppStorage("ouvert.collections") private var ouvertCollections = true
    @AppStorage("ouvert.classes") private var ouvertClasses = true

    var body: some View {
        let projets = b.projets.compactMap { p -> (Projet, Int)? in
            let n = b.famillesDe(p).count
            return n > 0 || b.rubrique == .projet(p.id) ? (p, n) : nil
        }
        List(selection: Binding(get: { b.rubrique }, set: { if let r = $0 { b.rubrique = r } })) {
            Section {
                ligne(L("Toutes"), "textformat", b.familles.count, .toutes)
                vue(L("Actives"), "checkmark.circle", b.etat.actives.count + b.auto.count, .actives)
                vue(L("Étoiles"), "star", b.etat.etoiles.count, .etoiles)
                vue(L("Automatiques"), "bolt", b.auto.count, .auto)
                vue(L("Habituelles"), "repeat", b.habituelles.count, .habituelles)
                vue(L("Accords"), "link", b.accords.count, .accords)
            }
            Section("Découvrir", isExpanded: $ouvertDecouvrir) {
                ForEach(Decouverte.allCases) { d in ligne(d.nom, d.icone, nil, .decouvrir(d)) }
            }
            if !projets.isEmpty || b.releveEnCours {
                Section(isExpanded: $ouvertProjets) {
                    ForEach(projets, id: \.0.id) { e in
                        let (p, n) = e
                        ligne(p.nom, "doc.richtext", n, .projet(p.id))
                            .help((p.racine as NSString).lastPathComponent)
                            .contextMenu { Button("Activer ses polices") { b.activerProjet(p) } }
                    }
                } header: {
                    HStack {
                        Text("Projets")
                        Spacer()
                        if b.releveEnCours { ProgressView().controlSize(.mini) }
                    }
                }
            }
            Section(isExpanded: $ouvertCollections) {
                ForEach(b.nomsCollections, id: \.self) { c in
                    ligne(c, "folder", b.etat.collections[c]?.count ?? 0, .collection(c))
                        .contextMenu { Button("Supprimer la collection") { b.supprimerCollection(c) } }
                }
                if saisie {
                    TextField("Nom", text: $nouvelle)
                        .onSubmit { if b.creerCollection(nouvelle) { nouvelle = ""; saisie = false } }
                        .onExitCommand { nouvelle = ""; saisie = false }
                }
            } header: {
                HStack {
                    Text("Collections")
                    Spacer()
                    Button { ouvertCollections = true; saisie = true } label: { Image(systemName: "plus") }
                        .buttonStyle(StyleTouche(forme: .cercle)).help("Nouvelle collection")
                }
            }
            Section("Classes", isExpanded: $ouvertClasses) {
                ForEach(Classe.allCases) { k in
                    vue(k.nom, icone(k), b.compte(k), .classe(k))
                }
            }
        }
        .listStyle(.sidebar)
        .environment(\.sidebarRowSize, .large)
    }

    /// Une vue qui n'a rien à montrer disparaît, sauf si c'est celle qu'on regarde.
    @ViewBuilder private func vue(_ t: String, _ i: String, _ n: Int, _ r: Rubrique) -> some View {
        if n > 0 || b.rubrique == r { ligne(t, i, n, r) }
    }

    private func ligne(_ t: String, _ i: String, _ n: Int?, _ r: Rubrique) -> some View {
        Label {
            HStack {
                Text(t).lineLimit(1)
                Spacer()
                if let n { Text("\(n)").font(.secondaire).foregroundStyle(Color.texteDiscret).monospacedDigit() }
            }
        } icon: { Image(systemName: i).foregroundStyle(Color.texteDiscret) }
        .padding(.vertical, 2)
        .tag(r)
    }

    private func icone(_ k: Classe) -> String {
        switch k {
        case .serif: "textformat.abc"
        case .mecane: "rectangle.split.3x1"
        case .sans: "textformat"
        case .script: "signature"
        case .mono: "chevron.left.forwardslash.chevron.right"
        case .decorative: "sparkles"
        case .symboles: "star.square"
        case .ecritures: "globe"
        case .inconnue: "questionmark.square.dashed"
        }
    }
}

// MARK: - Liste et grille

struct Liste: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @AppStorage("apparence") private var apparence: Apparence = .table
    @AppStorage("liste.taille") private var taille: Double = 26
    @AppStorage("liste.vue") private var vue: Vue = .liste
    @FocusState private var focus: Bool

    var body: some View {
        let t = apparence.theme
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Espace.s2) {
                Text(titreVue).font(t.titre(t.affiche ? 22 : 26)).foregroundStyle(t.encre)
                    .lineLimit(1).minimumScaleFactor(0.6)
                if b.decouverte == nil {
                    Text("\(b.rubrique == .accords ? b.accords.count : b.visibles.count)").font(t.titre(t.affiche ? 22 : 26)).monospacedDigit().foregroundStyle(t.discret)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Espace.s4).padding(.top, Espace.s3).padding(.bottom, Espace.s1)
            if let e = cat.bandeau {
                HStack(spacing: Espace.s3) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.signal)
                    Text(e.message).font(.secondaire).lineLimit(2)
                    Spacer(minLength: 0)
                    Button("Réessayer") { e.reprise() }.buttonStyle(StyleLien(couleur: t.accent)).fixedSize()
                    Button { cat.bandeau = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                        .buttonStyle(StyleTouche(forme: .cercle)).foregroundStyle(t.discret).help("Fermer")
                }
                .padding(.horizontal, Espace.s4).padding(.vertical, Espace.s2)
                .background(Color.fondSignal)
            }
            if b.rubrique == .accords {
                ListeAccords(taille: taille)
            } else if let d = b.decouverte {
                ListeLibres(decouverte: d, taille: taille, vue: vue)
            } else {
                let familles = b.visibles
                if familles.isEmpty && !b.recherche.isEmpty {
                    ContentUnavailableView.search(text: b.recherche).frame(maxHeight: .infinity)
                } else if vue == .grille {
                    GrilleFamilles(familles: familles, taille: taille)
                        .focusable().focused($focus).focusEffectDisabled()
                        .onKeyPress(.space) { poser(); return .handled }
                        .onKeyPress(.return) { activer(); return .handled }
                        .onKeyPress(.rightArrow) { deplacer(familles, 1); return .handled }
                        .onKeyPress(.leftArrow) { deplacer(familles, -1); return .handled }
                        .onKeyPress(.downArrow) { deplacer(familles, colonnes); return .handled }
                        .onKeyPress(.upArrow) { deplacer(familles, -colonnes); return .handled }
                        .background(GeometryReader { g in Color.clear.onAppear { largeur = g.size.width }.onChange(of: g.size.width) { largeur = g.size.width } })
                } else {
                    ScrollViewReader { defil in
                    List(familles, selection: $b.choix) { f in
                        LigneFamille(famille: f, taille: taille)
                            .tag(f.nom)
                            .listRowSeparatorTint(t.filet)
                            .listRowBackground(FondPose(id: "f:" + f.nom))
                            .onDrag { NSItemProvider(object: ("f:" + f.nom) as NSString) }
                            .contextMenu { MenuFamille(familles: b.choix.contains(f.nom) && b.choix.count > 1 ? b.choisies : [f]) }
                    }
                    .listStyle(.inset)
                    .scrollContentBackground(.hidden)
                    .focused($focus)
                    .onKeyPress(.space) { poser(); return .handled }
                    .onKeyPress(.return) { activer(); return .handled }
                    .onChange(of: b.choix) {
                        guard b.choix.count == 1, let n = b.choix.first else { return }
                        defil.scrollTo(n)
                    }
                    }
                }
                pied(familles)
            }
        }
        .background(t.fond)
        .onChange(of: b.focusListe) { focus = true }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                TextField("Texte d'aperçu", text: Binding(get: { b.texteApercu }, set: { b.texteApercu = $0 }))
                    .textFieldStyle(.roundedBorder).frame(minWidth: 140, idealWidth: 220, maxWidth: 280)
                Slider(value: $taille, in: 12...72).frame(width: 90).help("\(Int(taille)) pt")
                Picker("Vue", selection: $vue) {
                    Image(systemName: "list.bullet").tag(Vue.liste).help("Liste")
                    Image(systemName: "square.grid.2x2").tag(Vue.grille).help("Grille")
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
        }
    }

    @State private var largeur: CGFloat = 800
    private var colonnes: Int { max(1, Int((largeur - 32) / max(140, taille * 5))) }

    /// Espace : pose les familles choisies sur le plateau (ou les retire).
    private func poser() { b.poser(b.choisies.map { "f:" + $0.nom }) }
    /// Retour : active ou désactive les familles choisies.
    private func activer() {
        let fs = b.choisies
        guard !fs.isEmpty else { return }
        b.regler(fs, actives: !fs.allSatisfy(b.estActive))
    }
    private func deplacer(_ fs: [Famille], _ pas: Int) {
        guard !fs.isEmpty else { return }
        let i = b.choix.first.flatMap { n in fs.firstIndex { $0.nom == n } } ?? -1
        let j = min(max(i + pas, 0), fs.count - 1)
        b.choix = [fs[j].nom]
    }

    private var titreVue: String {
        switch b.rubrique {
        case .toutes: L("Toutes")
        case .actives: L("Actives")
        case .etoiles: L("Étoiles")
        case .auto: L("Automatiques")
        case .habituelles: L("Habituelles")
        case .projet(let id): b.projets.first { $0.id == id }?.nom ?? L("Projet")
        case .collection(let c): c
        case .classe(let k): k.nom
        case .decouvrir(let d): d.nom
        case .accords: L("Accords")
        }
    }

    @ViewBuilder private func pied(_ familles: [Famille]) -> some View {
        let projet: Projet? = { if case .projet(let id) = b.rubrique { return b.projets.first { $0.id == id } }; return nil }()
        if let p = projet {
            let manquantes = b.introuvables(p)
            Divider()
            HStack {
                if !manquantes.isEmpty {
                    Text(L("Introuvables : %@", manquantes.joined(separator: ", ")))
                        .font(.secondaire).foregroundStyle(Color.signal).lineLimit(1).help(manquantes.joined(separator: "\n"))
                }
                Spacer()
                Button("Activer ses polices") { b.activerProjet(p) }.buttonStyle(StyleLien())
            }
            .padding(.horizontal, Espace.s3).padding(.vertical, Espace.s2)
        } else if b.rubrique == .auto {
            Divider()
            HStack { Spacer(); Button("Tout désactiver") { b.desactiverAuto() }.buttonStyle(StyleLien()) }
                .padding(.horizontal, Espace.s3).padding(.vertical, Espace.s2)
        }
    }
}

/// Une ligne de liste : le nom (ou le texte d'aperçu) composé dans la police, la classe en couleur sur l'affiche.
struct LigneVisuelle<Fin: View>: View {
    @AppStorage("apparence") private var apparence: Apparence = .table
    let style: Style?
    let nom: String
    let classe: Classe
    let texte: String
    let taille: CGFloat
    var actif = true
    @ViewBuilder let fin: (Bool) -> Fin
    @State private var survol = false

    var body: some View {
        let t = apparence.theme
        let avecNom = !texte.isEmpty
        HStack(alignment: .center, spacing: Espace.s3) {
            if t.affiche {
                Circle().fill(t.couleur(classe)).frame(width: 7, height: 7)
            }
            VStack(alignment: .leading, spacing: 1) {
                if avecNom { Text(nom).capitales(t, 9).foregroundStyle(t.discret).lineLimit(1) }
                if let style {
                    Apercu(style: style, texte: avecNom ? texte : nom, taille: taille).foregroundStyle(actif ? t.encre : t.inactif)
                } else {
                    Text(avecNom ? texte : nom).font(.system(size: taille)).foregroundStyle(t.discret).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            fin(survol)
        }
        .frame(height: taille * 1.3 + (avecNom ? 15 : 0) + 6)
        .contentShape(Rectangle())
        .onHover { survol = $0 }
    }
}

struct LigneFamille: View {
    @EnvironmentObject var b: Bibliotheque
    let famille: Famille
    let taille: CGFloat

    var body: some View {
        LigneVisuelle(style: famille.representant, nom: famille.nom, classe: famille.classe, texte: b.texteApercu, taille: taille,
                      actif: b.estActive(famille)) { survol in
            Reperes(famille: famille)
            PointEtat(famille: famille, survol: survol)
        }
    }
}

/// Ce qu'on sait d'une famille en un coup d'œil : styles, étoile, emplois dans le projet, activation pour un document.
/// Posée sur le plateau : un fond orangé léger derrière la ligne (la sélection garde son propre surlignage).
struct FondPose: View {
    @EnvironmentObject var b: Bibliotheque
    let id: String
    var body: some View {
        if b.estPose(id) {
            RoundedRectangle(cornerRadius: Rayon.moyen).fill(Theme.table.accent.opacity(0.14)).padding(.horizontal, 6)
        } else {
            Color.clear
        }
    }
}

struct Reperes: View {
    @EnvironmentObject var b: Bibliotheque
    let famille: Famille
    var couleur: Color = .texteDiscret
    var etoile: Color = .signal
    var body: some View {
        HStack(spacing: Espace.s1) {
            if b.estAuto(famille) { Image(systemName: "bolt.fill").help("Activée pour un document") }
            if let n = b.usage(famille) { Text("× \(n)").monospacedDigit() }
            if b.aEtoile(famille) { Image(systemName: "star.fill").foregroundStyle(etoile) }
            if famille.styles.count > 1 { Text("\(famille.styles.count)").monospacedDigit().help(L("%d styles", famille.styles.count)) }
        }
        .font(.secondaire).foregroundStyle(couleur)
    }
}

/// Active : un point. Au survol, l'interrupteur.
struct PointEtat: View {
    @EnvironmentObject var b: Bibliotheque
    let famille: Famille
    let survol: Bool
    var couleur: Color = .accentColor
    var body: some View {
        let active = b.estActive(famille)
        ZStack {
            if survol {
                Toggle("", isOn: Binding(get: { active }, set: { _ in b.basculer(famille) }))
                    .toggleStyle(.switch).controlSize(.mini).labelsHidden()
                    .help(active ? L("Désactiver") : L("Activer"))
            } else if active {
                Circle().fill(couleur).frame(width: 7, height: 7)
            }
        }
        .frame(width: 30)
        .animation(mouvement(.easeOut(duration: 0.12)), value: survol)
    }
}

/// Clic : une seule. Cmd : ajoute ou retire. Maj : toute la plage depuis la dernière choisie.
func choisirDans<ID: Hashable>(_ ids: [ID], _ id: ID, choix: inout Set<ID>, ancre: inout ID?) {
    let mods = NSEvent.modifierFlags
    if mods.contains(.command) {
        if choix.contains(id) { choix.remove(id) } else { choix.insert(id) }
        ancre = id
    } else if mods.contains(.shift), let a = ancre, let i = ids.firstIndex(of: a), let j = ids.firstIndex(of: id) {
        choix.formUnion(ids[min(i, j)...max(i, j)])
    } else {
        choix = [id]; ancre = id
    }
}

struct GrilleFamilles: View {
    @EnvironmentObject var b: Bibliotheque
    @AppStorage("apparence") private var apparence: Apparence = .table
    let familles: [Famille]
    let taille: CGFloat
    @State private var ancre: String?

    var body: some View {
        let t = apparence.theme
        ScrollViewReader { defil in
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(140, taille * 5)), spacing: t.affiche ? Espace.s2 : -0.5)],
                      spacing: t.affiche ? Espace.s2 : -0.5) {
                ForEach(familles) { f in
                    CarteVisuelle(style: f.representant, nom: f.nom, classe: f.classe, texte: b.texteApercu,
                                  taille: taille, choisie: b.choix.contains(f.nom), actif: b.estActive(f),
                                  pose: b.estPose("f:" + f.nom)) { survol in
                        Reperes(famille: f, couleur: t.discret, etoile: t.accent)
                        PointEtat(famille: f, survol: survol, couleur: t.accent).frame(width: survol ? 30 : 10)
                    }
                    .onTapGesture { choisirDans(familles.map(\.nom), f.nom, choix: &b.choix, ancre: &ancre) }
                    .onDrag { NSItemProvider(object: ("f:" + f.nom) as NSString) }
                    .contextMenu { MenuFamille(familles: b.choix.contains(f.nom) && b.choix.count > 1 ? b.choisies : [f]) }
                }
            }
            .padding(t.affiche ? Espace.s3 : Espace.s4)
        }
        // La case choisie au clavier reste en vue.
        .onChange(of: b.choix) {
            guard b.choix.count == 1, let n = b.choix.first else { return }
            withAnimation(mouvement(.easeOut(duration: 0.15))) { defil.scrollTo(n) }
        }
        }
    }
}

/// Une case de la table : la classe en petit, l'aperçu en grand, le nom et les repères ; filets fins qui se rejoignent,
/// la case choisie cerclée d'orange, l'inactive atténuée.
struct CarteVisuelle<Pied: View>: View {
    let style: Style?
    let nom: String
    let classe: Classe
    let texte: String
    let taille: CGFloat
    let choisie: Bool
    var actif = true
    var pose = false
    @ViewBuilder let pied: (Bool) -> Pied
    @State private var survol = false

    var body: some View {
        let t = Theme.table
        VStack(alignment: .leading, spacing: Espace.s2) {
            Text(classe.nom).font(.legende).foregroundStyle(t.discret)
            Group {
                if let style {
                    Apercu(style: style, texte: texte.isEmpty ? "Aa" : texte, taille: taille * 2)
                } else {
                    Text(texte.isEmpty ? "Aa" : texte).font(.system(size: taille * 2)).foregroundStyle(t.discret).lineLimit(1)
                }
            }
            .foregroundStyle(actif ? t.encre : t.inactif)
            .minimumScaleFactor(0.4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            HStack(spacing: Espace.s1) {
                Text(nom).font(.secondaire).foregroundStyle(t.encre).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                pied(survol)
            }
            .frame(height: 16)
        }
        .padding(Espace.s3)
        .frame(height: taille * 2 * 1.3 + 64)
        .background(pose ? AnyShapeStyle(t.accent.opacity(0.14)) : AnyShapeStyle(survol ? t.surface : .clear))
        .overlay(Rectangle().strokeBorder(choisie ? AnyShapeStyle(.tint) : AnyShapeStyle(t.filet), lineWidth: choisie ? 1.5 : 0.5))
        .zIndex(choisie ? 1 : 0)
        .contentShape(Rectangle())
        .onHover { survol = $0 }
        .help(nom)
    }
}

/// Une ligne de texte composée dans le fichier de police lui-même, sans l'activer.
struct Apercu: View {
    let style: Style
    let texte: String
    let taille: CGFloat

    var body: some View {
        if let p = Apercus.partage.police(style, taille: taille), dessine(p, texte) {
            Text(texte).font(Font(p)).lineLimit(1).truncationMode(.tail)
        } else {
            Text(texte).font(.system(size: taille)).foregroundStyle(Color.texteDiscret).lineLimit(1)
        }
    }
}

/// Vrai si la police dessine les lettres du texte (une police de pictogrammes ne dessine pas son propre nom).
func dessine(_ p: NSFont, _ texte: String) -> Bool {
    var u = Array(texte.filter { !$0.isWhitespace }.prefix(12).utf16)
    guard !u.isEmpty else { return true }
    var g = [CGGlyph](repeating: 0, count: u.count)
    guard CTFontGetGlyphsForCharacters(p as CTFont, &u, &g, u.count) else { return false }
    // Des glyphes présents mais vides (lettres laissées blanches dans une police de pictogrammes) ne comptent pas.
    return !CTFontGetBoundingRectsForGlyphs(p as CTFont, .horizontal, &g, nil, g.count).isEmpty
}

struct MenuFamille: View {
    @EnvironmentObject var b: Bibliotheque
    let familles: [Famille]

    var body: some View {
        let ids = familles.map { "f:" + $0.nom }
        Button(ids.allSatisfy(b.estPose) ? L("Retirer du plateau") : L("Poser sur le plateau")) { b.poser(ids) }
        Divider()
        if familles.count > 1 {
            Button("Activer les \(familles.count)") { b.regler(familles, actives: true) }
            Button("Désactiver les \(familles.count)") { b.regler(familles, actives: false) }
            if !b.nomsCollections.isEmpty {
                Menu("Ajouter à la collection") {
                    ForEach(b.nomsCollections, id: \.self) { c in
                        Button(c) { for f in familles where !b.dans(f, c) { b.basculer(f, dans: c) } }
                    }
                }
            }
        } else if let f = familles.first {
            Button(b.estActive(f) ? L("Désactiver") : L("Activer")) { b.basculer(f) }
            if b.estAuto(f) { Button("Garder active") { b.garder(f) } }
            Button(b.aEtoile(f) ? L("Retirer l'étoile") : L("Étoile")) { b.etoile(f) }
            if !b.nomsCollections.isEmpty {
                Menu("Collections") {
                    ForEach(b.nomsCollections, id: \.self) { c in
                        Toggle(c, isOn: Binding(get: { b.dans(f, c) }, set: { _ in b.basculer(f, dans: c) }))
                    }
                }
            }
            Divider()
            Button("Afficher dans le Finder") {
                NSWorkspace.shared.activateFileViewerSelecting(f.styles.map { URL(fileURLWithPath: $0.chemin) })
            }
        }
        if familles.count > 1 || b.visibles.count > 1 {
            Divider()
            let toutes = b.visibles
            Button("Activer toute la vue (\(toutes.count))") { b.regler(toutes, actives: true) }
            Button("Désactiver toute la vue") { b.regler(toutes, actives: false) }
        }
    }
}

// MARK: - Fiche d'une famille

let phraseFiche = L("Portez ce vieux whisky au juge blond qui fume")
private let paragrapheFiche = L("Une lettre ne se lit jamais seule. Elle prend sa voix au contact des autres, dans le rythme d'un mot, la couleur d'une ligne, le gris d'un paragraphe. Choisir une police, c'est fixer ce ton avant même que le texte ne parle. Les chiffres 0123456789, les capitales ÉCRITES et la ponctuation (« », ; : ! ?) comptent autant que le reste.")

/// Bouton plein de l'affiche : noir sur la couleur de la classe.
struct StyleNoir: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .padding(.vertical, 7).padding(.horizontal, 16)
            .background(Capsule().fill(Color.black.opacity(configuration.isPressed ? 0.7 : 1)))
            .contentShape(Capsule())
    }
}

/// En-tête commun aux fiches : surtitre, nom composé en grand, ligne d'informations, actions.
/// Imprimerie : sur le papier, sous un filet épais. Affiche : un bandeau de la couleur de la classe.
struct EnTete<Actions: View, Bas: View>: View {
    let style: Style?
    let nom: String
    let classe: Classe
    let surtitre: [String]
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let bas: () -> Bas

    var body: some View {
        let t = Theme.table
        VStack(alignment: .leading, spacing: Espace.s3) {
            HStack(alignment: .center) {
                Text(surtitre.joined(separator: " · ")).font(.secondaire).foregroundStyle(t.discret).lineLimit(2)
                Spacer(minLength: Espace.s3)
                actions()
            }
            Group {
                if let style { Apercu(style: style, texte: nom, taille: 52) }
                else { Text(nom).font(.system(size: 40)).foregroundStyle(t.discret) }
            }
            .foregroundStyle(t.encre)
            .minimumScaleFactor(0.4)
            .textSelection(.enabled)
            bas()
        }
        .padding(.horizontal, Espace.s6).padding(.top, Espace.s4).padding(.bottom, Espace.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) { Rectangle().fill(t.filet).frame(height: 0.5) }
    }
}

struct Fiche: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @AppStorage("apparence") private var apparence: Apparence = .table
    let famille: Famille
    @State private var glyphes = false
    @State private var styleChoisi: String?

    var body: some View {
        let t = apparence.theme
        let style = famille.styles.first { $0.id == styleChoisi } ?? famille.representant
        VStack(alignment: .leading, spacing: 0) {
            EnTete(style: famille.representant, nom: famille.nom, classe: famille.classe, surtitre: surtitre) {
                actions
            } bas: {
                let ps = b.projetsDe(famille)
                if !ps.isEmpty {
                    HStack(spacing: Espace.s1) {
                        Text("Utilisée dans").font(.secondaire).foregroundStyle(t.discret)
                        ForEach(ps.prefix(6)) { p in
                            Button(p.nom) { b.rubrique = .projet(p.id) }
                                .buttonStyle(StyleLien(couleur: t.accent)).font(.secondaire.weight(.semibold))
                        }
                        if ps.count > 6 { Text("+ \(ps.count - 6)").font(.secondaire).foregroundStyle(t.discret) }
                    }
                }
                LiensUsages(nom: famille.nom)
                Picker("", selection: $glyphes) {
                    Text("Texte").tag(false)
                    Text("Glyphes").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if glyphes { PlancheGlyphes(famille: famille) } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Espace.s8) {
                        Alphabet(style: style, classe: famille.classe)
                        let n = famille.styles.count > 1 ? 2 : 1
                        if famille.styles.count > 1 {
                            Bloc(numero: 1, titre: L("Styles"), couleur: nil) {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(famille.styles) { s in
                                        Button { styleChoisi = s.id } label: {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(s.nom).capitales(t, 9).foregroundStyle(t.discret)
                                                Apercu(style: s, texte: b.texteApercu.isEmpty ? phraseFiche : b.texteApercu, taille: 26)
                                                    .foregroundStyle(t.encre)
                                            }
                                        }
                                        .buttonStyle(StyleLigne(choisie: s.id == style.id))
                                    }
                                }
                            }
                        }
                        Specimen(style: style, debut: n, detail: famille.styles.count > 1 ? style.nom : nil,
                                 couleur: nil)
                        let accords = b.accords(de: famille)
                        if !accords.isEmpty {
                            Bloc(numero: n + 2, titre: L("Tes accords")) {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(accords) { a in
                                        let autre = a.autre(famille)
                                        Button { b.choix = [famille.nom, autre.nom] } label: {
                                            HStack(alignment: .firstTextBaseline) {
                                                Apercu(style: autre.representant, texte: autre.nom, taille: 24).foregroundStyle(t.encre)
                                                Spacer(minLength: Espace.s3)
                                                if a.garde { Image(systemName: "star.fill").foregroundStyle(t.accent) }
                                                if a.documents > 0 { Text(L("%d doc.", a.documents)).font(.secondaire).monospacedDigit().foregroundStyle(t.discret) }
                                            }
                                        }
                                        .buttonStyle(StyleLigne())
                                    }
                                }
                            }
                        }
                        DansLeCatalogue(numero: n + (accords.isEmpty ? 2 : 3), nom: famille.nom, classe: famille.classe,
                                        mesure: cat.mesure(famille), couleur: nil)
                    }
                    .padding(Espace.s6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(t.fond)
        .id(famille.nom)
        .transition(.opacity)
        .onChange(of: famille.nom) { styleChoisi = nil }
    }

    private var surtitre: [String] {
        var s = [famille.classe.nom, famille.styles.count > 1 ? L("%d styles", famille.styles.count) : L("1 style")]
        if famille.styles.contains(where: \.variable) { s.append(L("Variable")) }
        if b.estActive(famille) { s.append(b.estAuto(famille) ? L("Active pour un document") : L("Active")) }
        return s
    }

    private var actions: some View {
        let t = apparence.theme
        return HStack(spacing: Espace.s2) {
            Button { b.etoile(famille) } label: {
                Image(systemName: b.aEtoile(famille) ? "star.fill" : "star")
                    .foregroundStyle(b.aEtoile(famille) ? t.accent : t.discret)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(StyleTouche(forme: .cercle)).help(b.aEtoile(famille) ? L("Retirer l'étoile") : L("Étoile"))
            Button { b.poser(["f:" + famille.nom]) } label: {
                Image(systemName: b.estPose("f:" + famille.nom) ? "rectangle.stack.fill" : "rectangle.stack")
                    .foregroundStyle(b.estPose("f:" + famille.nom) ? t.accent : t.discret).frame(width: 26, height: 26)
            }
            .buttonStyle(StyleTouche(forme: .cercle)).help(b.estPose("f:" + famille.nom) ? L("Retirer du plateau") : L("Poser sur le plateau"))
            if !b.nomsCollections.isEmpty {
                Menu {
                    ForEach(b.nomsCollections, id: \.self) { c in
                        Toggle(c, isOn: Binding(get: { b.dans(famille, c) }, set: { _ in b.basculer(famille, dans: c) }))
                    }
                } label: { Image(systemName: "folder") }
                .menuStyle(.borderlessButton).tint(t.accent).menuIndicator(.hidden).fixedSize().help("Collections")
            }
            if b.estAuto(famille) { Button("Garder active") { b.garder(famille) }.buttonStyle(StyleLien(couleur: t.accent)) }
            principal(b.estActive(famille) ? L("Désactiver") : L("Activer")) { b.basculer(famille) }
        }
    }

    @ViewBuilder private func principal(_ titre: String, _ action: @escaping () -> Void) -> some View {
        if apparence.theme.affiche {
            Button(titre, action: action).buttonStyle(StylePlein()).keyboardShortcut(.return, modifiers: []).fixedSize()
        } else {
            Button(titre, action: action).buttonStyle(StylePlein()).keyboardShortcut(.return, modifiers: []).fixedSize()
        }
    }
}

/// L'alphabet en tête de fiche.
struct Alphabet: View {
    @AppStorage("apparence") private var apparence: Apparence = .table
    let style: Style
    var classe: Classe = .inconnue
    var body: some View {
        let t = apparence.theme
        if let p = Apercus.partage.police(style, taille: t.affiche ? 26 : 34) {
            let alphabet = Text("ABCDEFGHIJKLMNOPQRSTUVWXYZ\nabcdefghijklmnopqrstuvwxyz\n0123456789 & @ ? ! « » ( ) €")
                .font(Font(p)).lineSpacing(t.affiche ? 6 : 8).foregroundStyle(t.encre).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if false, let g = Apercus.partage.police(style, taille: 200) {
                let grand = Text("Aa").font(Font(g)).foregroundStyle(t.couleur(classe)).lineLimit(1).fixedSize()
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: Espace.s6) { grand; alphabet }
                    VStack(alignment: .leading, spacing: Espace.s4) { grand; alphabet }
                }
            } else {
                alphabet
            }
        }
    }
}

/// Cascade et paragraphe d'un style.
struct Specimen: View {
    @EnvironmentObject var b: Bibliotheque
    @AppStorage("apparence") private var apparence: Apparence = .table
    let style: Style
    let debut: Int
    var detail: String? = nil
    var couleur: Color? = nil

    var body: some View {
        let t = apparence.theme
        let texte = b.texteApercu.isEmpty ? phraseFiche : b.texteApercu
        Bloc(numero: debut, titre: L("Cascade"), detail: detail, couleur: couleur) {
            VStack(alignment: .leading, spacing: Espace.s2) {
                ForEach([12, 18, 24, 36, 48, 72, 96], id: \.self) { n in
                    HStack(alignment: .firstTextBaseline, spacing: Espace.s3) {
                        Text("\(n)").font(.legende).monospacedDigit().foregroundStyle(t.discret)
                            .frame(width: 22, alignment: .trailing)
                        Apercu(style: style, texte: texte, taille: CGFloat(n)).foregroundStyle(t.encre)
                    }
                }
            }
        }
        Bloc(numero: debut + 1, titre: L("Paragraphe"), detail: detail, couleur: couleur) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Espace.s6) { paragraphe(16, 520); paragraphe(11, 340) }
                VStack(alignment: .leading, spacing: Espace.s4) { paragraphe(16, 520); paragraphe(11, 340) }
            }
        }
    }

    @ViewBuilder private func paragraphe(_ taille: CGFloat, _ mesure: CGFloat) -> some View {
        if let p = Apercus.partage.police(style, taille: taille) {
            Text(paragrapheFiche).font(Font(p)).lineSpacing(taille * 0.35).foregroundStyle(apparence.theme.encre)
                .frame(maxWidth: mesure, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

// MARK: - Découvrir

struct ListeLibres: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @AppStorage("apparence") private var apparence: Apparence = .table
    let decouverte: Decouverte
    let taille: CGFloat
    let vue: Vue
    @State private var gout = Gout()

    var body: some View {
        let t = apparence.theme
        let locales = Set(b.familles.map { $0.nom.lowercased() })
        let liste = cat.liste(decouverte, locales: locales, gout: gout, recherche: b.recherche)
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Espace.s1) {
                    if t.affiche {
                        Button("Toutes") { cat.filtre = nil }.buttonStyle(StyleFiltre(couleur: t.encre, choisi: cat.filtre == nil))
                        ForEach([Classe.serif, .sans, .mecane, .script, .mono, .decorative]) { k in
                            Button(k.nom) { cat.filtre = cat.filtre == k ? nil : k }
                                .buttonStyle(StyleFiltre(couleur: t.couleur(k), choisi: cat.filtre == k))
                        }
                    } else {
                        Button("Toutes") { cat.filtre = nil }.buttonStyle(StylePastille(choisie: cat.filtre == nil))
                        ForEach([Classe.serif, .sans, .mecane, .script, .mono, .decorative]) { k in
                            Button(k.nom) { cat.filtre = cat.filtre == k ? nil : k }.buttonStyle(StylePastille(choisie: cat.filtre == k))
                        }
                    }
                }
                .padding(.horizontal, Espace.s4).padding(.vertical, Espace.s2)
            }
            if cat.libres.isEmpty {
                VStack { Spacer(); if cat.chargement { ProgressView() }; Spacer() }.frame(maxWidth: .infinity)
            } else if vue == .grille {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: max(140, taille * 5)), spacing: t.affiche ? Espace.s2 : -0.5)],
                              spacing: t.affiche ? Espace.s2 : -0.5) {
                        ForEach(liste) { l in
                            CarteVisuelle(style: cat.apercus[l.id], nom: l.nom, classe: l.classe, texte: b.texteApercu,
                                          taille: taille, choisie: cat.choisi == l.id, pose: b.estPose("l:" + l.id)) { _ in
                                if locales.contains(l.nom.lowercased()) {
                                    Image(systemName: "checkmark").font(.secondaire.weight(.bold))
                                        .foregroundStyle(t.accent).help("Dans ta bibliothèque")
                                }
                            }
                            .onTapGesture { cat.choisi = l.id }
                            .onDrag { NSItemProvider(object: ("l:" + l.id) as NSString) }
                            .onAppear { cat.apercu(l) }
                        }
                    }
                    .padding(t.affiche ? Espace.s3 : Espace.s4)
                }
            } else {
                List(liste, selection: $cat.choisi) { l in
                    LigneVisuelle(style: cat.apercus[l.id], nom: l.nom, classe: l.classe, texte: b.texteApercu, taille: taille) { _ in
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(l.signe).font(.secondaire).foregroundStyle(t.discret).lineLimit(1)
                            HStack(spacing: Espace.s1) {
                                if locales.contains(l.nom.lowercased()) { Image(systemName: "checkmark").help("Dans ta bibliothèque") }
                                Text(l.classe.nom).capitales(t, 8.5)
                            }
                            .font(.system(size: 8.5, weight: .bold)).foregroundStyle(t.affiche ? t.discret : t.accent)
                        }
                        .frame(maxWidth: 160, alignment: .trailing)
                    }
                    .tag(l.id)
                    .listRowSeparatorTint(t.filet)
                    .listRowBackground(FondPose(id: "l:" + l.id))
                    .onDrag { NSItemProvider(object: ("l:" + l.id) as NSString) }
                    .onAppear { cat.apercu(l) }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .onKeyPress(.space) { if let id = cat.choisi { b.poser(["l:" + id]) }; return .handled }
            }
        }
        .onAppear { gout = cat.gout(b); if cat.choisi == nil { cat.choisi = liste.first?.id } }
        .onChange(of: cat.libres.count) {
            gout = cat.gout(b)
            if cat.choisi == nil { cat.choisi = cat.liste(decouverte, locales: locales, gout: gout, recherche: b.recherche).first?.id }
        }
    }
}

struct FicheLibre: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    @AppStorage("apparence") private var apparence: Apparence = .table
    let libre: Libre

    var body: some View {
        let t = apparence.theme
        let locale = b.familles.first { $0.nom.lowercased() == libre.nom.lowercased() }
        let style = cat.apercus[libre.id] ?? locale?.representant
        let annee = libre.ajout.map { Calendar.current.component(.year, from: $0) }
        VStack(alignment: .leading, spacing: 0) {
            EnTete(style: style, nom: libre.nom, classe: libre.classe,
                   surtitre: [libre.classe.nom, libre.styles > 1 ? L("%d styles", libre.styles) : L("1 style"), libre.licence, libre.origine]) {
                HStack(spacing: Espace.s2) {
                    Button { b.poser(["l:" + libre.id]) } label: {
                        Image(systemName: b.estPose("l:" + libre.id) ? "rectangle.stack.fill" : "rectangle.stack")
                            .foregroundStyle(b.estPose("l:" + libre.id) ? t.accent : t.discret).frame(width: 26, height: 26)
                    }
                    .buttonStyle(StyleTouche(forme: .cercle)).help(b.estPose("l:" + libre.id) ? L("Retirer du plateau") : L("Poser sur le plateau"))
                    if let p = libre.page {
                        Button("Page") { NSWorkspace.shared.open(p) }.buttonStyle(StyleLien(couleur: t.accent)).fixedSize()
                    }
                    if let f = locale {
                        principal(L("Dans la bibliothèque")) { b.rubrique = .toutes; b.choix = [f.nom] }
                    } else if cat.ajouts.contains(libre.id) {
                        ProgressView().controlSize(.small).padding(.horizontal, Espace.s4)
                    } else {
                        principal(L("Ajouter")) { cat.ajouter(libre, dans: b) }
                    }
                }
            } bas: {
                let qui = [libre.auteurs.isEmpty ? nil : L("Dessin %@", libre.auteurs.joined(separator: ", ")),
                           annee.map { L("publiée en %@", "\($0)") }].compactMap { $0 }
                if !qui.isEmpty {
                    Text(qui.joined(separator: ", ")).font(.secondaire).foregroundStyle(t.discret)
                }
                LiensUsages(nom: libre.nom)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: Espace.s8) {
                    if let style {
                        Alphabet(style: style, classe: libre.classe)
                        Specimen(style: style, debut: 1, couleur: nil)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                    DansLeCatalogue(numero: 3, nom: libre.nom, classe: libre.classe, mesure: mesure(style),
                                    couleur: nil)
                }
                .padding(Espace.s6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(t.fond)
        .id(libre.id)
        .transition(.opacity)
        .task(id: libre.id) { cat.apercu(libre) }
    }

    private func mesure(_ s: Style?) -> (Double, Double)? {
        if let e = libre.epaisseur, let w = libre.chasse { return (e, w) }
        guard let s else { return nil }
        return cat.mesure(Famille(nom: libre.nom, styles: [s], classe: s.classe))
    }

    @ViewBuilder private func principal(_ titre: String, _ action: @escaping () -> Void) -> some View {
        if apparence.theme.affiche {
            Button(titre, action: action).buttonStyle(StylePlein()).keyboardShortcut(.return, modifiers: []).fixedSize()
        } else {
            Button(titre, action: action).buttonStyle(StylePlein()).keyboardShortcut(.return, modifiers: []).fixedSize()
        }
    }
}

/// Deux rangées tirées du catalogue libre : les dessins proches, et de quoi l'accompagner.
struct DansLeCatalogue: View {
    @EnvironmentObject var b: Bibliotheque
    @EnvironmentObject var cat: Catalogue
    let numero: Int
    let nom: String
    let classe: Classe
    let mesure: (Double, Double)?
    var couleur: Color? = nil

    var body: some View {
        let proches = cat.proches(classe: classe, epaisseur: mesure?.0, chasse: mesure?.1, sauf: nom)
        let accords = [.symboles, .ecritures, .inconnue].contains(classe) ? [] : cat.accords(classe: classe, epaisseur: mesure?.0, chasse: mesure?.1)
        if !proches.isEmpty || !accords.isEmpty {
            Bloc(numero: numero, titre: L("Dans le catalogue libre"), couleur: couleur) {
                VStack(alignment: .leading, spacing: Espace.s4) {
                    if !proches.isEmpty { rangee(L("Proches"), proches) }
                    if !accords.isEmpty { rangee(L("Pour l'accompagner"), accords) }
                }
            }
        }
    }

    @AppStorage("apparence") private var apparence: Apparence = .table

    private func rangee(_ titre: String, _ libres: [Libre]) -> some View {
        let t = apparence.theme
        return VStack(alignment: .leading, spacing: Espace.s2) {
            Text(titre).capitales(t).foregroundStyle(t.discret)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Espace.s2) {
                    ForEach(libres) { l in
                        CarteVisuelle(style: cat.apercus[l.id], nom: l.nom, classe: l.classe, texte: "", taille: 20,
                                      choisie: false) { _ in EmptyView() }
                            .frame(width: 170)
                            .onTapGesture { cat.filtre = nil; cat.choisi = l.id; b.rubrique = .decouvrir(.catalogue) }
                            .onAppear { cat.apercu(l) }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

// MARK: - Réglages

struct Reglages: View {
    @EnvironmentObject var b: Bibliotheque
    @AppStorage("apparence") private var apparence: Apparence = .table
    var body: some View {
        Form {
            Section("Dossiers") {
                ForEach(b.etat.dossiers, id: \.self) { d in
                    HStack {
                        Text(d).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Retirer") { b.retirerDossier(d) }.buttonStyle(StyleLien())
                    }
                }
                Button("Ajouter un dossier…") { b.ajouterDossier() }
            }
            Section("Dossiers projets") {
                ForEach(b.etat.racinesProjets, id: \.self) { d in
                    HStack {
                        Text(d).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Retirer") { b.retirerRacineProjets(d) }.buttonStyle(StyleLien())
                    }
                }
                Button("Ajouter un dossier projets…") { b.ajouterRacineProjets() }
            }
            Section("Activation automatique") {
                Toggle("Activer les polices du document au premier plan", isOn: Binding(get: { b.autoActivation }, set: { b.autoActivation = $0 }))
                if b.autoActivation && !Veilleur.autorise {
                    Button("Autoriser Fonte dans Accessibilité…") {
                        Veilleur.demanderAcces()
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
                Button("Afficher le script Affinity") {
                    if let u = Bundle.main.url(forResource: "Fonte - polices manquantes", withExtension: "js") {
                        NSWorkspace.shared.activateFileViewerSelecting([u])
                    }
                }
            }
            Section {
                LabeledContent("Familles", value: "\(b.familles.count)")
                LabeledContent("Styles", value: "\(b.nombreStyles)")
            }
        }
        .formStyle(.grouped)
        .frame(width: 600, height: 620)
    }
}


/// Filtre de l'affiche : contour de la couleur de la classe, plein quand il est choisi.
struct StyleFiltre: ButtonStyle {
    let couleur: Color
    let choisi: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(choisi ? Color.black.opacity(0.85) : Color.primary.opacity(0.8))
            .padding(.vertical, 5).padding(.horizontal, 10)
            .background(Capsule().fill(choisi ? couleur : .clear))
            .overlay(Capsule().strokeBorder(couleur.opacity(choisi ? 0 : 0.6), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
    }
}


/// « Vue à l'œuvre » : la police dans Fonts In Use et Typewolf, ouverte dans le navigateur.
struct LiensUsages: View {
    @EnvironmentObject var cat: Catalogue
    @AppStorage("apparence") private var apparence: Apparence = .table
    let nom: String
    var body: some View {
        let t = apparence.theme
        HStack(spacing: Espace.s1) {
            Text("À l'œuvre").font(.secondaire).foregroundStyle(t.discret)
            ForEach(cat.usages(nom), id: \.0) { titre, u in
                Button(titre) { NSWorkspace.shared.open(u) }
                    .buttonStyle(StyleLien(couleur: t.accent)).font(.secondaire.weight(.semibold))
            }
        }
    }
}


/// Tes accords : deux familles par ligne, chacune composée dans sa police. Choisir une ligne ouvre la comparaison.
struct ListeAccords: View {
    @EnvironmentObject var b: Bibliotheque
    @AppStorage("apparence") private var apparence: Apparence = .table
    let taille: CGFloat

    var body: some View {
        let t = apparence.theme
        let accords = b.accords
        List(accords, selection: Binding(
            get: { accords.first { Set(["f:" + $0.a.nom, "f:" + $0.b.nom]) == Set(b.plateau) }?.id },
            set: { id in if let a = accords.first(where: { $0.id == id }) { b.choix = [a.a.nom]; b.plateau = ["f:" + a.a.nom, "f:" + a.b.nom] } })) { a in
            HStack(alignment: .center, spacing: Espace.s3) {
                VStack(alignment: .leading, spacing: 2) {
                    Apercu(style: a.a.representant, texte: a.a.nom, taille: taille * 0.85).foregroundStyle(t.encre)
                    Apercu(style: a.b.representant, texte: a.b.nom, taille: taille * 0.85).foregroundStyle(t.encre)
                }
                Spacer(minLength: 0)
                if a.garde { Image(systemName: "star.fill").font(.secondaire).foregroundStyle(t.accent).help("Accord gardé") }
                if a.documents > 0 {
                    Text(L("%d doc.", a.documents)).font(.secondaire).monospacedDigit().foregroundStyle(t.discret)
                        .help(L("Employées ensemble dans %d documents", a.documents))
                }
            }
            .padding(.vertical, 4)
            .tag(a.id)
            .listRowSeparatorTint(t.filet)
            .contextMenu {
                Button(a.garde ? L("Ne plus garder l'accord") : L("Garder l'accord")) { b.garderAccord([a.a, a.b]) }
                Button("Activer les deux") { b.regler([a.a, a.b], actives: true) }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }
}
