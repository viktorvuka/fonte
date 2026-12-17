import Foundation
import AppKit
import CoreText
import Network
import ApplicationServices

// L'auto-activation : Fonte regarde quel document est au premier plan, lit dans ses métadonnées XMP
// les polices qu'il emploie et active celles qui manquent. Pour Affinity, qui n'écrit pas de XMP lisible,
// un script lancé depuis Affinity envoie la liste des manquantes au petit serveur local de Fonte.

// MARK: - Lecture XMP

enum XMP {
    static let extensions: Set<String> = ["indd", "indt", "ai", "eps", "psd", "psb", "pdf", "tif", "tiff"]
    private static let SF_DATALESS: UInt32 = 0x40000000

    /// Noms PostScript (et familles) déclarés dans le paquet XMP du fichier. Ne lit jamais un fichier
    /// « en ligne seulement » (Dropbox, iCloud) : on le téléchargerait.
    static func polices(_ chemin: String) -> [String]? { lire(chemin, motif) }
    /// Les seules familles déclarées (pour le relevé des projets).
    static func familles(_ chemin: String) -> [String]? { lire(chemin, motifFamille) }

    private static func lire(_ chemin: String, _ motif: NSRegularExpression) -> [String]? {
        var st = stat()
        guard stat(chemin, &st) == 0, (st.st_flags & SF_DATALESS) == 0 else { return nil }
        guard let h = FileHandle(forReadingAtPath: chemin) else { return nil }
        defer { try? h.close() }
        let taille = UInt64(st.st_size)
        // Le paquet principal est au début (InDesign, Illustrator, Photoshop) ; à défaut, on regarde la fin.
        let debut = (try? h.read(upToCount: Int(min(taille, 48 << 20)))) ?? Data()
        if let r = extraire(debut, motif) { return r }
        if taille > 48 << 20 {
            try? h.seek(toOffset: taille - min(taille, 8 << 20))
            if let fin = try? h.readToEnd(), let r = extraire(fin, motif) { return r }
        }
        return []
    }

    private static let ouverture = Data("<x:xmpmeta".utf8), fermeture = Data("</x:xmpmeta>".utf8)
    private static let motif = try! NSRegularExpression(pattern: "<stFnt:(fontName|fontFamily)>([^<]+)</stFnt:\\1>")
    private static let motifFamille = try! NSRegularExpression(pattern: "<stFnt:(fontFamily)>([^<]+)</stFnt:\\1>")

    /// Retire ce qu'un logiciel laisse parfois autour d'un nom (octets d'un autre codage, entités XML).
    static func nettoyer(_ n: String) -> String? {
        var t = n.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
        t = String(String.UnicodeScalarView(t.unicodeScalars.filter {
            $0 != "\u{FFFD}" && $0 != "\u{FEFF}" && !CharacterSet.controlCharacters.contains($0)
        }))
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func extraire(_ d: Data, _ motif: NSRegularExpression) -> [String]? {
        var depart = d.startIndex
        while let o = d.range(of: ouverture, in: depart..<d.endIndex),
              let f = d.range(of: fermeture, in: o.upperBound..<d.endIndex) {
            let texte = String(decoding: d[o.lowerBound..<f.upperBound], as: UTF8.self)
            if texte.contains("xmpTPg:Fonts") {
                var noms: [String] = []
                for m in motif.matches(in: texte, range: NSRange(texte.startIndex..., in: texte)) {
                    if let r = Range(m.range(at: 2), in: texte), let n = nettoyer(String(texte[r])) { noms.append(n) }
                }
                return noms
            }
            depart = f.upperBound
        }
        return nil
    }
}

// MARK: - Document au premier plan

@MainActor
final class Veilleur {
    private var minuterie: Timer?
    private var dernier = ""
    private let rappel: (String) -> Void

    init(rappel: @escaping (String) -> Void) { self.rappel = rappel }

    static var autorise: Bool { AXIsProcessTrusted() }
    static func demanderAcces() {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    func demarrer() {
        guard minuterie == nil else { return }
        minuterie = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.regarder() }
        }
    }

    func arreter() { minuterie?.invalidate(); minuterie = nil; dernier = "" }

    private func regarder() {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        guard let chemin = Veilleur.document(app), chemin != dernier else { return }
        dernier = chemin
        rappel(chemin)
    }

    /// Le fichier de la fenêtre au premier plan : par l'accessibilité (AXDocument), sinon, pour les apps
    /// Adobe qui ne l'exposent pas, en le leur demandant par AppleScript.
    static func document(_ app: NSRunningApplication) -> String? {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        var fen: CFTypeRef?
        if AXUIElementCopyAttributeValue(el, kAXFocusedWindowAttribute as CFString, &fen) == .success, let fen {
            var doc: CFTypeRef?
            if AXUIElementCopyAttributeValue(fen as! AXUIElement, kAXDocumentAttribute as CFString, &doc) == .success,
               let s = doc as? String, let u = URL(string: s), u.isFileURL {
                return u.path
            }
        }
        guard let b = app.bundleIdentifier, b.hasPrefix("com.adobe.") else { return nil }
        let demande: String
        switch b {
        case let x where x.hasPrefix("com.adobe.InDesign"): demande = "full name of active document"
        case let x where x.hasPrefix("com.adobe.illustrator"), let x where x.hasPrefix("com.adobe.Photoshop"):
            demande = "file path of current document"
        default: return nil
        }
        let script = "tell application id \"\(b)\"\nif (count of documents) > 0 then return POSIX path of (\(demande) as alias)\nend tell\nreturn \"\""
        var err: NSDictionary?
        let r = NSAppleScript(source: script)?.executeAndReturnError(&err).stringValue ?? ""
        return r.isEmpty ? nil : r
    }
}

// MARK: - Serveur local (script Affinity)

/// GET http://127.0.0.1:8231/activer?document=…&polices=nom1%0Anom2 → {"activees":[…],"introuvables":[…]}
final class Serveur: @unchecked Sendable {
    static let port: UInt16 = 8231
    private var ecoute: NWListener?
    private let traiter: @Sendable (String, [String]) async -> ([String], [String])

    init(traiter: @escaping @Sendable (String, [String]) async -> ([String], [String])) { self.traiter = traiter }

    func demarrer() {
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Serveur.port)!)
        guard let l = try? NWListener(using: p) else { return }
        l.newConnectionHandler = { [weak self] c in self?.servir(c) }
        l.start(queue: .global(qos: .userInitiated))
        ecoute = l
    }

    private func servir(_ c: NWConnection) {
        c.start(queue: .global(qos: .userInitiated))
        c.receive(minimumIncompleteLength: 1, maximumLength: 256 << 10) { [weak self] data, _, _, _ in
            guard let self, let data, let req = String(data: data, encoding: .utf8),
                  let ligne = req.split(separator: "\r\n").first else { c.cancel(); return }
            let parts = ligne.split(separator: " ")
            guard parts.count >= 2, let u = URLComponents(string: "http://x" + parts[1]), u.path == "/activer" else {
                self.repondre(c, 404, ["erreur": "Chemin inconnu."]); return
            }
            let q = Dictionary((u.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
            let noms = (q["polices"] ?? "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            let doc = q["document"] ?? ""
            Task {
                let (a, i) = await self.traiter(doc, noms)
                self.repondre(c, 200, ["activees": a, "introuvables": i])
            }
        }
    }

    private func repondre(_ c: NWConnection, _ code: Int, _ corps: [String: Any]) {
        let json = (try? JSONSerialization.data(withJSONObject: corps)) ?? Data()
        var r = Data("HTTP/1.1 \(code) OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(json.count)\r\nConnection: close\r\n\r\n".utf8)
        r.append(json)
        c.send(content: r, completion: .contentProcessed { _ in c.cancel() })
    }
}

// MARK: - Disponibilité dans le système

enum Disponibilite {
    /// Vrai si une police de ce nom PostScript (ou de cette famille) est déjà utilisable par les apps.
    static func dispose(_ nom: String) -> Bool {
        let f = CTFontCreateWithName(nom as CFString, 12, nil)
        if (CTFontCopyPostScriptName(f) as String) == nom { return true }
        let familles = (CTFontManagerCopyAvailableFontFamilyNames() as? [String]) ?? []
        return familles.contains(nom)
    }
}
