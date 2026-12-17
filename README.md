# Fonte

**English** · [Français](README.fr.md)

Fonte is a font manager for macOS. Your fonts stay in the folder of your choice, outside the system, and Fonte activates the ones a document needs the moment you open it in InDesign, Illustrator, Photoshop or Affinity. There is no plugin to install: it reads the fonts listed in the file itself.

![The library grid](captures/grille.jpg)

I built it to replace my own font manager, as a graphic and type designer. I wanted a light Mac, client files that open without the missing-fonts dialog, and a tool that remembers the fonts of each project.

## What it does

- **Auto-activation.** The document in front is read every 1.5 seconds, from its XMP metadata, and its fonts are activated for the session. InDesign, Illustrator and Photoshop directly, Affinity with the script in `affinity/` (Window > Script Runner). An online-only file (Dropbox, iCloud) is never downloaded for this.
- **Project memory.** Fonte records the fonts of each project folder. The families you reuse often come up by themselves, and "Activate its fonts" brings an old project back in one click.
- **Family sheet.** Each family is set in its own typeface: styles, a 12 to 96 pt waterfall, a paragraph, and the glyph chart, where a click copies the character.

![A family sheet](captures/cascade.jpg)

- **Comparison.** Several families on the same baseline, in rows or overlaid, and a tray to try a pairing on the project's own text.
- **Free catalogue.** Google Fonts, Fontsource and libre foundries (Velvetyne, Collletttivo, The League, Omnibus): preview without installing, then "Add" files the family with its licence.
- **Classification.** When the metadata says nothing, Fonte classifies a family by the shape of its letters (serifs, width).

![Catalogue filters](captures/filtres.jpg)

For scale, 12,444 fonts are indexed in 2 to 5 seconds, and the 58 fonts of an InDesign file are read in 0.02 seconds. Fonte never copies or modifies a font file: it reads them where they are.

## Installation

Fonte needs an Apple silicon Mac and macOS 14 or later. The interface is in French for now.

### The easy way: the ready-made app

A version signed and notarised by Apple, which installs with a drag and drop, all 1.x updates included, is for sale at [tools.vuka.fr/fonte](https://tools.vuka.fr/fonte/en/). It pays for the time spent fixing it.

### Build it yourself

You need the Xcode command line tools (`xcode-select --install`).

```sh
git clone https://github.com/viktorvuka/fonte.git
cd fonte
./macos/build.sh
open Fonte.app
```

The app is built next to the `macos/` folder, with a local signature. For your own version, change the identifier: `FONTE_ID=com.example.fonte ./macos/build.sh`.

### First launch

1. Point Fonte to the folder where your fonts live: it indexes them, without installing anything.
2. Point it to your project folders, so it can record their fonts.
3. The first time you open an InDesign, Illustrator or Photoshop file, macOS asks for permission to control that app: accept, this is what lets Fonte read the open file.

## Demo mode

`FONTE_DEMO=1 open Fonte.app` runs Fonte on a separate state (`~/Library/Application Support/Fonte/demo/`), handy to try it without touching your library.

## Privacy

Everything stays on your Mac. Fonte only connects to the free catalogue (Google Fonts, Fontsource, GitHub) when you open it, and its small local server (127.0.0.1:8231) only answers your own machine.

## Licence

GPL v3. See [LICENSE](LICENSE).
