'use strict';

// Fonte : envoie à Fonte les polices manquantes du document Affinity ouvert, qui les active.
// À lancer depuis Fenêtre > Exécution de scripts. Fonte doit être ouvert.

const { Document } = require('/document.js');
const { HttpRequest, RequestMethod } = require('/network.js');
const { EnumerationResult } = require('affinity:common');

const doc = Document.current;
if (!doc) {
    alert("Aucun document ouvert.");
} else {
    const manquantes = [];
    doc.enumerateFontNames((nom, installee) => {
        if (!installee) manquantes.push(nom);
        return EnumerationResult.Continue;
    });
    if (manquantes.length === 0) {
        alert("Toutes les polices du document sont là.");
    } else {
        const url = "http://127.0.0.1:8231/activer?document=" + encodeURIComponent(doc.title || "")
            + "&polices=" + encodeURIComponent(manquantes.join("\n"));
        let r;
        try {
            r = HttpRequest.create(url, RequestMethod.Get).do();
        } catch (e) {
            alert("Fonte ne répond pas. Ouvrez Fonte, puis relancez le script.");
        }
        if (r) {
            const c = r.response.content;
            const texte = (typeof c === 'string') ? c : new TextDecoder().decode(c.buffer ? c : new Uint8Array(c));
            const res = JSON.parse(texte);
            let m = "";
            if (res.activees.length) m += "Activées : " + res.activees.join(", ") + "\n";
            if (res.introuvables.length) m += "Introuvables : " + res.introuvables.join(", ");
            alert(m || "Rien à activer.");
        }
    }
}
