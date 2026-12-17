# Fonte

[English](README.md) · **Français**

Fonte est un gestionnaire de polices pour macOS. Tes polices restent dans le dossier de ton choix, hors du système, et Fonte active celles dont un document a besoin au moment où tu l'ouvres dans InDesign, Illustrator, Photoshop ou Affinity. Il n'y a pas de plugin à installer : il lit les polices inscrites dans le fichier lui-même.

![La bibliothèque en grille](captures/grille.jpg)

Je l'ai fait pour remplacer mon gestionnaire de polices, comme graphiste et dessinateur de caractères. Je voulais un Mac léger, des fichiers clients qui s'ouvrent sans la fenêtre des polices manquantes, et un outil qui se souvient des polices de chaque projet.

## Ce qu'il fait

- **L'auto-activation.** Le document au premier plan est lu toutes les 1,5 seconde, dans ses métadonnées XMP, et ses polices s'activent pour la session. InDesign, Illustrator et Photoshop directement, Affinity avec le script fourni dans `affinity/` (Fenêtre > Exécution de scripts). Un fichier « en ligne seulement » (Dropbox, iCloud) n'est jamais téléchargé pour l'occasion.
- **La mémoire des projets.** Fonte relève les polices de chaque dossier de projet. Les familles que tu reprends souvent remontent d'elles-mêmes, et « Activer ses polices » remet un vieux projet en place d'un geste.
- **La fiche d'une famille.** Chaque famille est composée dans sa propre police : les styles, une cascade de 12 à 96 points, un paragraphe, et la planche des glyphes, où un clic copie le caractère.

![La fiche d'une famille](captures/cascade.jpg)

- **La comparaison.** Plusieurs familles sur la même ligne de base, en lignes ou superposées, et un plateau pour essayer un accord sur le texte du projet.
- **Le catalogue libre.** Google Fonts, Fontsource et des fonderies libres (Velvetyne, Collletttivo, The League, Omnibus) : un aperçu sans rien installer, puis « Ajouter » range la famille avec sa licence.
- **Le classement.** Quand les métadonnées se taisent, Fonte classe une famille par la forme de ses lettres (empattements, chasse).

![Les filtres du catalogue](captures/filtres.jpg)

Pour l'ordre de grandeur, 12 444 polices s'indexent en 2 à 5 secondes, et les 58 polices d'un fichier InDesign se lisent en 0,02 seconde. Fonte ne copie ni ne modifie aucun fichier de police : il les lit là où ils sont.

## Installation

Fonte demande un Mac avec puce Apple et macOS 14 ou plus récent. L'interface est en français.

### Le plus simple : l'app toute prête

Une version signée et notarisée par Apple, qui s’installe en un glisser-déposer, mises à jour 1.x comprises, est en vente sur [tools.vuka.fr/fonte](https://tools.vuka.fr/fonte/). Elle finance le temps passé à la corriger.

### Compiler soi-même

Il faut les outils en ligne de commande de Xcode (`xcode-select --install`).

```sh
git clone https://github.com/viktorvuka/fonte.git
cd fonte
./macos/build.sh
open Fonte.app
```

L'app se compile à côté du dossier `macos/`, avec une signature locale. Pour ta propre version, change l'identifiant : `FONTE_ID=com.example.fonte ./macos/build.sh`.

### Au premier lancement

1. Indique le dossier où vivent tes polices : Fonte l'indexe, sans rien installer.
2. Indique tes dossiers de projets, pour que Fonte relève leurs polices.
3. À la première ouverture d'un fichier InDesign, Illustrator ou Photoshop, macOS demande l'autorisation de piloter l'app : accepte, c'est ce qui permet de lire le fichier ouvert.

## Mode démo

`FONTE_DEMO=1 open Fonte.app` lance Fonte sur un état séparé (`~/Library/Application Support/Fonte/demo/`), pratique pour essayer sans toucher à sa bibliothèque.

## Confidentialité

Tout reste sur ton Mac. Fonte ne se connecte qu'au catalogue libre (Google Fonts, Fontsource, GitHub), quand tu l'ouvres, et son petit serveur local (127.0.0.1:8231) ne répond qu'à ta machine.

## Licence

GPL v3. Voir [LICENSE](LICENSE).
