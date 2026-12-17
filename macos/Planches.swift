import SwiftUI
import AppKit
import CoreText

// Les aperçus poussés : la planche de glyphes d'un style, la comparaison et la superposition de familles.

// MARK: - Planche de glyphes

enum Caracteres {
    private static var cache: [String: [UnicodeScalar]] = [:]
    private static let verrou = NSLock()

    /// Les caractères qu'un style dessine, dans l'ordre Unicode (blancs et caractères de contrôle exclus).
    static func de(_ s: Style) -> [UnicodeScalar] {
        verrou.lock(); if let c = cache[s.id] { verrou.unlock(); return c }; verrou.unlock()
        guard let f = Apercus.partage.police(s, taille: 12) else { return [] }
        let jeu = CTFontCopyCharacterSet(f as CTFont)
        var r: [UnicodeScalar] = []
        for plan in 0..<17 where CFCharacterSetHasMemberInPlane(jeu, CFIndex(plan)) {
            let debut = UInt32(plan) << 16
            for v in debut..<(debut + 0x10000) where CFCharacterSetIsLongCharacterMember(jeu, v) {
                guard let u = UnicodeScalar(v), !CharacterSet.whitespacesAndNewlines.contains(u),
                      !CharacterSet.controlCharacters.contains(u), u.properties.generalCategory != .format else { continue }
                r.append(u)
            }
        }
        verrou.lock(); cache[s.id] = r; verrou.unlock()
        return r
    }

    static func nom(_ u: UnicodeScalar) -> String {
        u.properties.name?.capitalized ?? ""
    }
}

struct PlancheGlyphes: View {
    let famille: Famille
    @State private var indexStyle = 0
    @State private var choisi: UnicodeScalar?
    @State private var copie = false

    var body: some View {
        let style = famille.styles[min(indexStyle, famille.styles.count - 1)]
        let caracteres = Caracteres.de(style)
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: Espace.s4) {
                Picker("", selection: $indexStyle) {
                    ForEach(famille.styles.indices, id: \.self) { i in Text(famille.styles[i].nom).tag(i) }
                }
                .labelsHidden().fixedSize()
                Text(L("%d caractères", caracteres.count)).font(.legende).foregroundStyle(Color.texteDiscret)
                Spacer()
                if let u = choisi {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(String(format: "U+%04X", u.value)).font(.corpsFort).monospacedDigit()
                        Text(copie ? L("Copié") : Caracteres.nom(u)).font(.legende).foregroundStyle(Color.texteDiscret).lineLimit(1)
                    }
                    if let p = Apercus.partage.police(style, taille: 64) {
                        Text(String(Character(u))).font(Font(p)).frame(minWidth: 72, minHeight: 72)
                    }
                }
            }
            .padding(.horizontal, Espace.s4).padding(.vertical, Espace.s2)
            .frame(minHeight: 88)
            Divider()
            ScrollView {
                if let p = Apercus.partage.police(style, taille: 26) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48, maximum: 64), spacing: 1)], spacing: 1) {
                        ForEach(caracteres, id: \.value) { u in
                            Text(String(Character(u)))
                                .font(Font(p))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(choisi == u ? Color.selection : Color.voile)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    choisi = u
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(String(Character(u)), forType: .string)
                                    copie = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copie = false }
                                }
                                .help(String(format: "U+%04X  ", u.value) + Caracteres.nom(u))
                        }
                    }
                    .padding(Espace.s4)
                }
            }
        }
        .onChange(of: famille.nom) { indexStyle = 0; choisi = nil }
    }
}

// MARK: - Comparaison

/// Les couleurs de la superposition : distinctes entre elles, lisibles en clair comme en sombre.
private let teintes: [Color] = [.accentColor, Color(nsColor: .systemOrange), Color(nsColor: .systemGreen),
                                 Color(nsColor: .systemPink), Color(nsColor: .systemPurple), Color(nsColor: .systemTeal)]

struct Comparaison: View {
    @EnvironmentObject var b: Bibliotheque
    let familles: [Famille]
    @AppStorage("apparence") private var apparence: Apparence = .table
    @State private var superposer = false
    @State private var taille: CGFloat = 72

    var body: some View {
        let texte = b.texteApercu.isEmpty ? (superposer ? "Rag" : "Hamburgefonstiv") : b.texteApercu
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Espace.s3) {
                Text(L("%d familles", familles.count)).font(.titre).lineLimit(1).layoutPriority(-1)
                Spacer()
                Picker("", selection: $superposer) {
                    Text("Lignes").tag(false)
                    Text("Superposition").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if familles.count == 2 {
                    Button(b.estGarde(familles) ? L("Accord gardé") : L("Garder l'accord")) { b.garderAccord(familles) }
                        .buttonStyle(StyleLien(couleur: apparence.theme.accent)).fixedSize()
                }
                Button(familles.allSatisfy(b.estActive) ? L("Tout désactiver") : L("Tout activer")) {
                    b.regler(familles, actives: !familles.allSatisfy(b.estActive))
                }
                .buttonStyle(StylePlein()).fixedSize()
            }
            .padding(Espace.s4)
            .onChange(of: superposer) { taille = superposer ? max(taille, 220) : min(taille, 96) }
            HStack {
                Slider(value: $taille, in: 18...400)
                Text("\(Int(taille)) pt").font(.legende).monospacedDigit().foregroundStyle(Color.texteDiscret).frame(width: 44)
            }
            .padding(.horizontal, Espace.s4)
            Divider().padding(.top, Espace.s2)
            ScrollView([.vertical, .horizontal]) {
                if superposer {
                    VStack(alignment: .leading, spacing: Espace.s3) {
                        ZStack(alignment: Alignment(horizontal: .leading, vertical: .lastTextBaseline)) {
                            ForEach(Array(familles.enumerated()), id: \.element.id) { i, f in
                                if let p = Apercus.partage.police(f.representant, taille: taille) {
                                    Text(texte).font(Font(p)).foregroundStyle(teintes[i % teintes.count].opacity(0.6))
                                        .fixedSize()
                                }
                            }
                        }
                        // Légende : la couleur de chaque famille.
                        HStack(spacing: Espace.s3) {
                            ForEach(Array(familles.enumerated()), id: \.element.id) { i, f in
                                HStack(spacing: Espace.s1) {
                                    Circle().fill(teintes[i % teintes.count]).frame(width: 8, height: 8)
                                    Text(f.nom).font(.secondaire)
                                }
                            }
                        }
                    }
                    .padding(Espace.s4)
                } else {
                    VStack(alignment: .leading, spacing: Espace.s4) {
                        ForEach(familles) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: Espace.s2) {
                                    Text(f.nom).font(.secondaire).foregroundStyle(Color.texteDiscret)
                                    Text(f.classe.nom).font(.legende).foregroundStyle(Color.texteDiscret)
                                }
                                if let p = Apercus.partage.police(f.representant, taille: taille) {
                                    Text(texte).font(Font(p)).fixedSize().textSelection(.enabled)
                                }
                            }
                        }
                    }
                    .padding(Espace.s4)
                }
            }
        }
    }
}
