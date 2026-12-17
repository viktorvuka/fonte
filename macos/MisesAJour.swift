// Mises à jour automatiques (Sparkle), seulement dans la version signée : elle est compilée avec
// Sparkle.framework et porte une adresse SUFeedURL. Compilée sans, l'app n'a ni bouton ni vérification.
import Foundation
#if canImport(Sparkle)
import Sparkle
#endif

/// Traduction : la clé est la phrase française, l'anglais vit dans en.lproj/Localizable.strings.
func L(_ cle: String, _ args: CVarArg...) -> String {
    let s = NSLocalizedString(cle, comment: "")
    return args.isEmpty ? s : String(format: s, arguments: args)
}

final class MisesAJour {
    static let partagees = MisesAJour()
    let disponibles: Bool
    #if canImport(Sparkle)
    private let controleur: SPUStandardUpdaterController?
    #endif

    private init() {
        #if canImport(Sparkle)
        if Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil {
            controleur = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
            disponibles = true
        } else {
            controleur = nil
            disponibles = false
        }
        #else
        disponibles = false
        #endif
    }

    func verifier() {
        #if canImport(Sparkle)
        controleur?.checkForUpdates(nil)
        #endif
    }
}
