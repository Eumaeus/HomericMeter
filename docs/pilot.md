# Homeric Meter pilot

This pilot implements steps 1–5 of the Homeric metrical dataset plan: citation conventions, corpus reading, weighted scansion, derived metrical layers, and a catalog of metrical phenomena. It does not yet import morphology or syntax, or connect to a local language model.

## Running the pilot

The package was tested with Julia 1.12.6. Run these commands from the repository root:

```sh
julia --project=. -e 'using Pkg; Pkg.instantiate()'
julia --project=. bin/homeric_meter.jl validate-corpus
julia --project=. bin/homeric_meter.jl scan --selection config/pilot.toml --output data/pilot
julia --project=. bin/homeric_meter.jl validate-output data/pilot
julia --project=. bin/homeric_meter.jl show tlg0012.tlg001.allen 1.1 --all
julia --project=. -e 'using Pkg; Pkg.test()'
```

`config/pilot.toml` selects lines by the identifiers in the input catalogs. `config/weights.toml` contains the scanning costs. Pass `--weights FILE` to use another cost file and `--timestamp ISO8601` to record a time. By default, timestamps are empty so that repeated runs produce identical files.

The reader loads all five texts and validates every line and token. The pilot writes one directory per text, preserving each text's license. The original files in `Texts/` are unchanged.

## Citation and data conventions

Identifiers come from each input catalog. Derived exemplars append a layer name to the version: `allen.syll`, `murray.quant`, `fucex.half`, and so on. Every derived passage appends an analysis identifier to the complete source line reference.

| Exemplar | Example | Content |
| --- | --- | --- |
| `.syll` | `1.1.a1.foot1.syl3` | Metrical syllable |
| `.quant` | `1.1.a1.foot1.syl3` | Quantity: `—` or `˘` |
| `.feet` | `1.1.a1.foot1` | Complete foot |
| `.half` | `1.1.a1.half1` | Half-line |
| `.meter` | `1.1.a1` | Complete metrical scheme |

A hymn uses its own line reference, such as `137a.a1.foot1.syl1`. Derived catalogs preserve the source catalog's citation-scheme label and append the new levels. Thus the epics retain `Plaintext`, as in `Plaintext/analysis/foot/syllable`.

Each output directory contains:

- `analysis.cex`: copies of the selected source lines and tokens, all derived texts, CITE2 annotation collections, and canonical typed relations in `#!citerelations`.
- `token_syllable.cex`: every word token linked to every syllable containing any of its letters.
- `syllable_foot.cex`: every syllable linked to its foot, cited as a parent passage in `.syll`.
- `token_nucleus.cex`: words linked only to syllables containing their vowel nuclei, for queries about a word's metrical pattern.
- `syllable_quantity.cex`: syllables linked to quantities.

For example, `να` in *Iliad* 1.1 is linked in `token_syllable.cex` to both `μῆνιν` and `ἄειδε`. Punctuation and editorial marks remain in the token data and have no metrical links. Relationship types are defined in the single **Metrical Relations** CITE2 collection. Lists of URNs within annotation fields are separated by `|`. Ranges write both endpoints in full.

The CTS catalog and separate `#!ctsdata` blocks are written last. Each version or exemplar that contains passages has its own block, preserving the order of its passages. The current cite-architecture.js reader fails when another block type follows a catalog or CTS data block, so this order allows that library to load the file.

Every `#!…` header after the beginning of a generated file is preceded by one blank line. All generated CEX blocks use `#` as the field delimiter, as do the source texts and Dramaturg.jl. CITE collections use the standard `#!citecollections`, `#!citeproperties`, and `#!citedata` blocks.

### CITE Relations

A `#!citerelations` block contains any number of triples, one per line, with no column-header row:

```text
#!citerelations
urn:cts:greekLit:tlg0012.tlg001.allen.meter:1.1.a1#urn:cite2:homericmeter:metricalRelations.v1:analysisOf#urn:cts:greekLit:tlg0012.tlg001.allen:1.1
urn:cite2:homericmeter:boundaries.v1:tlg0012_tlg001_allen_1#urn:cite2:homericmeter:metricalRelations.v1:annotates#urn:cts:greekLit:tlg0012.tlg001.allen.syll:1.1.a1.foot1.syl2
```

The first and third fields identify the subject and object. Each can be a CTS URN or a CITE2 URN identifying an object in a collection. The middle field is a CITE2 URN identifying a relationship type. All relationship types in this project belong to `urn:cite2:homericmeter:metricalRelations.v1:`, the **Metrical Relations** collection, whose objects have `urn`, `label`, and `description` fields. Every poem's output includes the same collection so that each file is self-contained. Readers combine all `#!citerelations` blocks in a file.

The CITE Relations section of the cite-architecture.js API documentation is unfinished; this format follows the project's specification and the delimiter and triple order used by the [CITE Relations library](https://github.com/cite-architecture/citerelations). CiteEXchange.jl 0.10 recognizes `#!relations` and `#!citerelationset`, but rejects `#!citerelations`. CitableCorpus.jl uses CiteEXchange.jl and therefore also rejects the complete file; it can load the CTS passages after the `#!citerelations` block is removed. HomericMeter's own readers, Dramaturg.jl's CTS loader, and cite-architecture.js can read the new files.

### Defaults used for undecided conventions

- **Normalization.** The scanner reads accented text. Derived metrical spelling is lowercase, removes all diacritics including breathings, diaeresis marks, and iota subscripts, and writes every sigma as lunate `ϲ` (U+03F2). Punctuation and apostrophes are omitted. The `tokens` collection stores separate NFC exact lookup keys and normalized lookup keys.
- **Offsets.** Character alignments use 1-based, inclusive Unicode code-point offsets into the NFD form of the original token. Each letter's range includes its combining marks.
- **Candidates.** All distinct candidates are retained, including high-cost ones, and ordered by increasing cost. Identical paths are deduplicated. Candidates are labeled `a1`, `a2`, and so on within a run. A separate decision record selects a unique lowest-cost candidate, retains all tied lowest-cost candidates, or marks an unscanned line unresolved. Candidates requiring forced lengthening are flagged for review.
- **Final syllable.** The final syllable is displayed as long. Its underlying quantity and final-position flag are stored separately.
- **Feet.** Feet are retrievable as parent passages of `.syll` and are also stored in a separate `.feet` exemplar.
- **Syllabification.** Consonants before the first vowel join the first syllable. Consonants after the last vowel join the last syllable. A single consonant between vowels joins the following syllable, including across word boundaries. For a cluster between vowels, the following syllable takes the longest ending portion that is a recognized Greek onset, up to three consonants; the rest joins the preceding syllable. The recognized onsets are listed in `permissible_onset` in `src/analysis.jl`.
- **Caesurae.** Every internal boundary between word tokens is recorded as a caesura within a foot or a metrical diaeresis between feet. The primary break is the first caesura starting from the third foot. The meter display marks only this primary break with `:`.
- **Half-lines.** Half-lines concatenate the syllables on either side of the primary break. If no primary break exists, `half1` contains the whole line and the candidate records `primaryBreak` as `none`.
- **Relations.** `#!citerelations` is the canonical link format; two-column indexes are exported as separate files.

## Scanning and phenomena

The scanner builds vowel nuclei from word tokens, preserving accents and diaeresis marks while determining diphthongs. It then enumerates paths through six feet. Costs are 1 for correption, 1 for synizesis, 1 for a fifth-foot spondee, and 15 for forcing a short syllable into a long position.

The underlying quantity is the natural quantity of a vowel or diphthong. Alpha, iota, and upsilon are indeterminate unless a circumflex marks them long. A fused synizesis is recorded as underlying long before any correption. Positional length is recorded separately through the syllable's cause and phenomenon records.

Phenomena have one of four statuses:

- `used`: the candidate applies the phenomenon.
- `possible`: the conditions exist, but the candidate does not apply it.
- `observed`: the written text shows hiatus, elision, or crasis.
- `proposed`: a possible explanation, currently only a possible lost digamma.

Elision is detected from apostrophes. Crasis is detected from an internal coronis. Possible digamma is proposed only when hiatus or forced lengthening precedes a word in a small list of words historically beginning with digamma.

## Reference comparison and licensing

The weighted method follows [epilanthanomai/hexameter](https://github.com/epilanthanomai/hexameter), revision `be6aaaaaf0988d872d101e209579236409d102db`. **That repository has no license file.** This project does not include its code or data. The Julia package is a separate implementation of the scanning rules, and the comparison script loads a reference checkout supplied by the user. Obtain permission or clarify reuse terms before distributing any material from that repository.

To repeat the comparison:

```sh
git clone https://github.com/epilanthanomai/hexameter /tmp/hexameter
julia --project=. scripts/export_scans.jl /tmp/pilot.tsv
python3 scripts/compare_reference.py /tmp/hexameter /tmp/pilot.tsv --output /tmp/pilot-comparison.json

# Optional comparison across the whole corpus; this does not write a full CEX dataset.
julia --project=. scripts/export_scans.jl /tmp/full.tsv --all
python3 scripts/compare_reference.py /tmp/hexameter /tmp/full.tsv --output /tmp/full-comparison.json
```

| Comparison | Pilot | Whole corpus |
| --- | ---: | ---: |
| Lines | 127 | 29,166 |
| Lines with a scansion | 125 | 28,959 |
| Same preliminary quantities | 127 | 29,166 |
| Same lowest-cost scansions and costs | 127 | 29,166 |
| Reference paths | 386 | 75,009 |
| Julia candidates | 171 | 40,140 |

Details are in `data/comparison/`.

### Differences from the reference

1. **Redundant forced lengthening.** The reference can scan an indeterminate vowel as long both at zero cost and as a forced lengthening costing 15. Julia keeps only the ordinary reading. In *Iliad* 1.1, the reference returns the best scansion at costs 1 and 16; Julia stores that scansion once, at cost 1. The reference also returns some exactly duplicated paths.
2. **Written syllables.** Julia adds consonant-inclusive syllables and character alignments. The reference works with vowel clusters.
3. **Punctuation and half-lines.** Julia determines word boundaries from tokens and builds half-lines from normalized syllables. In 18 pilot lines, the reference places punctuation at the beginning of its second half, as in *Iliad* 1.2 and 1.5.
4. **Trailing punctuation.** In four lines of the whole corpus, the reference treats the space before final punctuation as a caesura. Julia records no internal break there.
5. **Dashes between words.** The reference recognizes only spaces as word boundaries, whereas Julia uses word tokens. In *Odyssey* 14.282, 18.358, and 20.85, Julia places the primary caesura at a word boundary marked by a dash without surrounding spaces.

## Limitations

- The baseline rules inherit limitations of the reference: most consonant pairs make a preceding syllable long, treatment of rho and sigma clusters is incomplete, and synizesis is recognized only for certain epsilons within a word.
- Half-lines follow written syllable boundaries. When a word ends in a consonant and the next word begins with a vowel, that consonant belongs to the next syllable. Consequently, a half-line can begin with the final consonant of the preceding word. The boundary record marks this with `crossesSyllable`.
- Elision detection uses apostrophes only; Dramaturg's elision indexes have not been imported.
- Crasis and possible-digamma detection are heuristic and have not been reviewed by a scholar.
- The pilot output is about 7 MB for 127 lines because it retains every candidate and exports several indexes. A full CEX release will need a storage and pruning decision.
- The current cite-architecture.js reader compares every pair of passages when loading a corpus. It loads the *Iliad* 1.1 fixture and the Demeter sample quickly, but loading the larger *Iliad* pilot file did not finish within one minute in testing.
- Candidate identifiers are local to a release. A later run that changes the analyses must be published as a new release.
