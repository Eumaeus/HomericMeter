

# Homeric Metrical Analysis

A thorough, documented and falsifiable understanding of Homeric language depends on vocabulary, morphology, syntax, and poetic meter.

Many, many, projects over centuries have analyzed Homeric poetry in these terms. But I would like a single dataset that integrates and aligns poetic, lexical, morphological, syntactic, and metrical analyses.

## Goals

- All data will be in the form of citable texts, cited by CTS-URNs, in CEX format. For the *Iliad*, for example, we will end up with a lot of URNs that start with `urn:cts:greekLit:tlg0012.tlg001:`, but all will have additional *version* and *exemplar* identifiers, *e.g.* `urn:cts:greekLit:tlg0012.tlg00s.allen.tok` (for the word-and-punctuation tokenized exemplar) or `urn:cts:greekLit:tlg0012.tlg00s.allen.syll`  (for a syllabification) or `urn:cts:greekLit:tlg0012.tlg00s.allen.meter` for a metrical analysis.
- A dataset of *citable exemplars* of Homeric poems:
	- Texts citable traditionally by poetic line. This is in place at `Texts/Homer/`.
	- Texts citable by word- and punctuation-token. This is in place at `Texts/Homer_tokenized`.
	- Citable metrical tokenization:
		- Texts citable by: poetic line / foot / metrical syllable. This has yet to be done.
		- A derivative representation of the above, showing the quantity of each syllable. This has yet to be done.
		- Derived from the above, texts citable by: poetic line / poetic half-line (divided by caesura). This has yet to be done. 
- Combined with a morphological and syntactic analysis of each word of the poems (separate projects), The point would be:
	- I have the beginning of this in the [Dramturg](https://github.com/Eumaeus/Dramaturg.jl) project, which includes ambiguous computational parsing of word-tokens. 
		- What remains to be done is human- or AI-disambiguation of morphological parsing.
	- To be able to display poetic lines and their metrical schemes.
	- To be able to query the texts metrically:
		- Given a word-form, find every metrical pattern in which it appears.
		- Given a metrical pattern, find all passages that follow that pattern.
		- Given a word's *lemma*, find all metrical patterns in which it appears, sorted according to its morphological form:
			- What metrical patterns does "Ἀχιλλεύς" appear in when the name is in the nominative? genitive? accusative?
- To catalog instances of correption, synezesis, hiatus, etc., in order to answer questions like: "For what words did the poet have to play fast-and-loose with the meter?"
- We will use CTS URNs as the linking mechanism.
- I prefer to work in Julia for something like this.

## Steps

- Start with a tokenized edition, *e.g.* `Texts/Homer_tokenized/Iliad_tokenized.cex`.
	- This will allow us to generate an index between any analysis and a word cited by line/token, as we go.
	- (Morphological / lexical analysis will likewise be indexed to the same line/token URNs.)
- Analyze each line metrically, generating *weighted candidate* analyses:
	- I like the method used by this project: <https://github.com/epilanthanomai/hexameter/blob/master/hexameter.py>.
	- Syllabification and metrical analysis are inseparable. So each candidate-analysis will be indexed, syllable-by-syllable, to the word-tokens.
	- So I would like an two-column index of word-token URN to syllable-URN.
	- I would like a two-coumn index of syllable-URN to metrical-foot URN.

## Some Sample Data

Original text:

	urn:cts:greekLit:tlg0012.tlg001.allen:1.1#μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος

Tokenized text:

	#!ctsdata
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1#μῆνιν
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token2#ἄειδε
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token3#θεὰ
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token4#Πηληϊάδεω
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token5#Ἀχιλῆος

Metrical Syllables

	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl1#μη
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl2#νι 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl3#να 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl4#ει 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl5#δε 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl6#θε 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl7#α 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl8#πη 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl9#λη 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl10#ι 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl11#α 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl12#δεω 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl13#α 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl14#χι 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl15#λη 
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl16#ος 

Metrical Quantities

	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant1#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant2#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant3#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant4#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant5#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant6#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant7#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant8#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant9#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant10#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant11#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant12#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant13#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant14#˘
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant15#—
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant16#—


Example of indexing

	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl1
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl2
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl3

	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl1 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant1
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl2 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant2
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl3 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metquant3

How to capture metrical half-lines (divided at the caesura). This takes advantage of CTS-URN range-citations. See <https://raw.githubusercontent.com/Eumaeus/cite-architecture.js/refs/heads/main/apis.md>.

	#!ctsdata
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.halfline1#μηνιναειδεθα
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.halfline2#πηληιαδεωαχιληος

	#!ctsdata
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.meter#— ˘ ˘ | — ˘ ˘ | — : — | — ˘ ˘ | — ˘ ˘ | — — 

	#!citerelation
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.halfline1 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl1-metsyl7
	urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.halfline2 \t urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl8-metsyl16

(Note: Even though `urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.metsyl3` includes part of the next word, after `urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1` it gets indexed to `urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.token1`). 

(Note: In the  metrical exemplar, the diaeresis will be inferred and inserted from the analysis by half-line: `urn:cts:greekLit:tlg0012.tlg001.allen.tok:1.1.meter`)



### Final Notes

For metrical disaggregation, I think we should strip accentuation, and use lunate sigmas.

This is a huge overview of a complex project, perhaps imperfectly described. I would like your advice, step-by-step, on how to proceed. I can answer any questions you might have.

Since the *Iliad* is about 16,600 lines, we may not be able to process it all at once, with context-windows and token limits. 

I have LM Studio and am running qwen/qwen4-35b-a3b locally on my 48gb Macbook Pro. I am unfamiliar with using the API for a local LLM, but if you could guide me, I could process the *Iliad* and *Odyssey* (and ideally, ultimately, the Homeric hymns) locally. Perhaps some scrips that would feed poetry to the model piece-by-piece, collect and assemble the resulting content? 

---

Yes `allen.syll:1.1.a1.foot1.syl3` is ideal. You and I clearly think alike about URNs. And also yes. The metrical syllable `να` combining the junction of `μῆνιν ἄειδε` should be indexed to both `μῆνιν` and `ἄειδε`. The principle of CTS is that "you always get what you ask for". So if I ask "what metrical syllables include `μῆνιν`" I should get a correct answer, and if I ask "what syllables include `ἄειδε`" I should also get a correct answer.




