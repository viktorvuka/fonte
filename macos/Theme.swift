import SwiftUI
import AppKit

// Le système de la table lumineuse (design/interface/DESIGN.md) : fonds et textes natifs, un seul accent,
// l'orange de l'icône, réservé à l'action. Les polices sont seules à avoir du caractère.
// Une seule apparence : `Apparence` ne garde qu'un cas pour que les réglages enregistrés restent lisibles.

enum Apparence: String, CaseIterable, Identifiable {
    case table
    var id: String { rawValue }
    var theme: Theme { .table }
}

private func teinte(_ clair: UInt32, _ sombre: UInt32) -> Color {
    Color(nsColor: NSColor(name: nil) { a in
        let h = a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? sombre : clair
        return NSColor(srgbRed: CGFloat(h >> 16 & 0xff) / 255, green: CGFloat(h >> 8 & 0xff) / 255,
                       blue: CGFloat(h & 0xff) / 255, alpha: 1)
    })
}

struct Theme {
    let fond = Color(nsColor: .textBackgroundColor)
    let surface = Color.primary.opacity(0.045)
    let encre = Color(nsColor: .labelColor)
    let discret = Color.texteDiscret
    let filet = Color(nsColor: .separatorColor)
    /// L'orange de l'icône Braise : bouton plein, lien, point d'état, sélection, étoile.
    let accent = teinte(0xc4441f, 0xeb6a40)
    /// Aperçu d'une famille inactive : atténuée, comme dans le Livre des polices.
    let inactif = Color(nsColor: .labelColor).opacity(0.5)   // 3:1 au moins en clair et en sombre (grand texte, AA)
    let affiche = false
    let schema: ColorScheme? = nil

    func titre(_ t: CGFloat) -> Font { .system(size: t, weight: .semibold) }
    func surtitre(_ t: CGFloat = 11) -> Font { .system(size: t) }
    func couleur(_ k: Classe) -> Color { accent }

    static let table = Theme()
}

extension Text {
    /// Ligne d'information discrète (classe, styles, licence). Pas de capitales décoratives.
    func capitales(_ theme: Theme, _ t: CGFloat = 11) -> some View {
        self.font(.system(size: max(t, 10)))
    }
}

/// Une section de la fiche : un titre, un filet fin, le contenu. Pas de numéro.
struct Bloc<Contenu: View>: View {
    let numero: Int
    let titre: String
    var detail: String? = nil
    var couleur: Color? = nil
    @ViewBuilder let contenu: () -> Contenu

    var body: some View {
        let t = Theme.table
        VStack(alignment: .leading, spacing: Espace.s3) {
            Rectangle().fill(t.filet).frame(height: 0.5)
            HStack(alignment: .firstTextBaseline, spacing: Espace.s2) {
                Text(titre).font(.corpsFort).foregroundStyle(t.encre)
                if let d = detail { Text(d).font(.secondaire).foregroundStyle(t.discret) }
            }
            contenu()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
