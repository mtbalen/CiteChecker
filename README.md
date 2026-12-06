<p align="center"><img src="docs/icon.png" alt="CiteChecker's icon: the scales of justice" width="160"></p>

<h1 align="center">CiteChecker</h1>

<p align="center"><b>Checks the authorities in a skeleton argument against Find Case Law, and makes court bundles.</b></p>

## Download

<p align="center"><a href="https://github.com/mtbalen/CiteChecker/releases/latest/download/CiteChecker.dmg"><b>⬇︎&nbsp;&nbsp;Download CiteChecker for Mac</b></a></p>

For any Mac from the last few years (macOS 14 Sonoma or later; Apple silicon or Intel).

The latest version is **0.1.1** ([CiteChecker-0.1.1.dmg](https://github.com/mtbalen/CiteChecker/releases/download/v0.1.1/CiteChecker-0.1.1.dmg),
6 December 2026). It reads every paragraph of judgments that 0.1.0 cut short, so pinpoints there are no longer marked
✗ wrongly. Those are judgments whose later paragraphs come after a heading, such as *Sealion v Valiant* [2012] EWHC 50
(Comm), and older ones that number some paragraphs only in the text, such as *Try v Eton* [2003] EWHC 60 (TCC).

1. Click **Download CiteChecker for Mac** above. A file called `CiteChecker.dmg` arrives in your Downloads folder.
2. Open it (double-click it in Downloads). A window opens with CiteChecker's scales and an Applications folder.
3. Drag the scales onto the Applications folder.
4. Open CiteChecker from your Applications folder (or press ⌘Space, type *CiteChecker*, and press Return).

The first time, your Mac asks whether you want to open an app downloaded from the internet: click **Open**. (It's
signed and checked by Apple, so that's the only question.) To update it, do the same again and choose **Replace**
when asked. To remove it, drag it from Applications to the Bin.

## What it does

A Mac app for a barrister's skeleton arguments and bundles. One window, with a switch in its title bar between its
two jobs; drop files on it.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/report-dark.png">
  <img src="docs/report.png" alt="A skeleton's citations listed with their marks, and one shown in full: its checks, and a quotation beside the judgment's own words" width="800">
</picture>

(The pictures are of a made-up skeleton citing real judgments, with mistakes planted in it.)

- **Check Authorities.** Drop a skeleton or submissions (Word or PDF) on the window: it shows the file, and nothing
  happens until you click **Check Authorities**.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/ready-dark.png">
  <img src="docs/ready.png" alt="A skeleton dropped on the window, ready to check" width="800">
</picture>

  Then every citation is read, and each is checked against The National Archives' [Find Case Law](https://caselaw.nationalarchives.gov.uk):
  1. the case exists;
  2. the name given is that case's name (a wrong number usually shows here, naming the case it really is);
  3. each pinpoint ("at [45]", "paras 31–33", "[61(v)]") is a paragraph of the judgment;
  4. each quotation tied to the citation is at the paragraph cited, or else where it is, or which words differ.

  The citations are listed on the left with their worst mark (✓, ! or ✗); the one chosen shows on the right with
  each check, and the judgment's paragraph beside each quotation (Problems First puts the worst at the top). Short
  mentions ("*Smith* (above) at [12]", "ibid, [14]", "In *Equitix* …") join the full citation before them. A law
  report cited alone ("[2024] BLR 50") is traced to its judgment by the parties' names, marked ! to confirm. A case
  not found is "not on Find Case Law", never "invented": it doesn't hold every judgment. **Download Authority…** saves
  a judgment as a PDF; **Download All…** saves every one found into a folder you choose. **Copy Report** and **Save
  as Word…** for the report.

- **Make Bundle.** Drop PDFs, or folders of them, on the window. Each folder is a section; titles and dates come
  from the file names ("2024-03-14 Letter to Oakridge.pdf") and can be edited; drag to reorder, sort by date, add a
  cover sheet. The bundle has an index linked to each document, page numbers ("Page 1", "A1"…), bookmarks, and
  optionally double-sided blanks. More PDFs can be dropped on it at any time.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bundle-dark.png">
  <img src="docs/bundle.png" alt="A bundle being made: two sections of PDFs, titles and dates from their names" width="800">
</picture>

A Word file dropped anywhere goes to Check Authorities, a folder or several PDFs to Make Bundle, and a single PDF to
whichever is showing. Files can also be dropped on the Dock icon, or chosen with File › Open Skeleton… (⌘O) and
File › Add PDFs to Bundle… (⇧⌘B); File › New Window (⌘N) for another.

Only the citations go to Find Case Law, never the document. Judgments fetched are kept for 30 days in
`~/Library/Application Support/CiteChecker/Authorities` (CiteChecker › Forget Kept Judgments… empties it). Requests go
one a second. No model reads the judgments, so the check stays within the Open Justice Licence: "Contains information
licensed under the Open Justice Licence v2.0."

## Building

Swift 6.1 or later, macOS 14 or later. The only package is our own [DocxKit](https://github.com/mtbalen/DocxKit).

```sh
scripts/build.sh                 # build/CiteChecker.app
scripts/build.sh --test --install --open
swift test                       # the tests (no network)
CITECHECKER_LIVE=1 swift test --filter LiveCaseLaw   # three against the real site
```
