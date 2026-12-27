# Homeric Meter viewer

Open `viewer/index.html` directly in a modern web browser, for example by double-clicking it. The viewer needs no installation, build step, web server, or internet connection. To copy it to another computer, copy the entire `viewer` folder.

The bundled pilot opens automatically and includes 127 lines from the *Iliad*, the *Odyssey*, and the hymns to Demeter, Hermes, and Aphrodite. Each line displays its original text, word and punctuation tokens, syllabification, and metrical scansion. Select a candidate analysis to compare alternatives. Hover over or select a word or syllable to highlight the corresponding words and syllables.

- **‖** marks the primary caesura.
- **C** marks another caesura, a word boundary within a foot.
- **D** marks a metrical diaeresis, a word boundary between feet.
- **\*** marks a word boundary that differs from the written syllable boundary.

Use **Previous** and **Next**, the arrow keys, the line list, or **Go to line** to navigate. The sidebar filters lines by book, text, and analysis status. **Lines shown** displays up to five consecutive lines.

## Loading CEX files

**Open CEX files** replaces the current data. **Add CEX files** combines additional files with the current data. You can also drop files or folders onto the page, or use **Open folder** under **Data & files**. The same panel restores the bundled pilot.

The viewer recognizes files by their CEX contents and joins poems by CTS URN:

- Original line texts, such as `Texts/Homer/homer_iliad.cex`.
- Tokenized texts, such as `Texts/Homer_tokenized/Iliad_tokenized.cex`.
- Combined analyses, such as `data/pilot/tlg0012_tlg001_allen/analysis.cex`. Each of these files is sufficient to display its lines.
- The four separate indexes: `token_syllable.cex`, `syllable_foot.cex`, `token_nucleus.cex`, and `syllable_quantity.cex`. Load these together with their analysis.

The viewer combines multiple `#!ctsdata` blocks and reads `#!citerelations` triples whose relationship types belong to the **Metrical Relations** collection (`urn:cite2:homericmeter:metricalRelations.v1:`). Expand **CITE Relations** below an analysis to see each relation for the selected candidate, with the definitions from the loaded collection. The viewer also reads previously generated pilot files that use `#!relations` and the `relationTypes` collection.

Source texts and tokens can be viewed without a metrical analysis. Such lines are labeled **No analysis loaded**, while lines for which the scanner found no hexameter are labeled **Unscanned**. If two loaded analyses cover the same line, the more recently loaded analysis replaces the earlier one for that line, because candidate identifiers are specific to a release.

Files are read locally and are not uploaded. The reader indexes passages and annotations with maps and renders only a limited number of lines at a time, so it can also open the complete corpus.

## Updating and testing

After regenerating the pilot data, run this command from the repository root to refresh the bundled copy:

```sh
python3 scripts/bundle_viewer.py
```

The bundle is a classic JavaScript file because browsers restrict fetching local files from pages opened with `file://`. It contains the original CEX content in compressed form, including each poem's license.

Run the data-reader tests with Node.js 22 or later:

```sh
node --test viewer/test/cex.test.cjs
```
