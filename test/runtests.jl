using Test, HomericMeter, Unicode
using CitableBase, CitableText, CitableCorpus, CiteEXchange

const HM = HomericMeter
const ROOT = dirname(@__DIR__)
const ILIAD = "urn:cts:greekLit:tlg0012.tlg001.allen"

corpus = read_corpus(ROOT)
iliad = HM.find_text(corpus, "tlg0012.tlg001.allen")
analyze(ref) = analyze_line(iliad, get_line(iliad, ref))

function synthetic(text::AbstractString; ref="1.1")
    words = String.(split(text))
    tokens = [HM.Token("$ILIAD.tok:$ref.token$i", i, w, HM.classify_token(w)) for (i, w) in enumerate(words)]
    HM.Line("$ILIAD:$ref", ref, String(text), tokens)
end

hasphen(c, kind, status=nothing) = any(p -> p.kind == kind && (isnothing(status) || p.status == status), c.phenomena)

function modified_pair(f; source_change=identity, token_change=identity)
    mktempdir() do dir
        s = joinpath(dir, "source.cex")
        t = joinpath(dir, "tokens.cex")
        write(s, source_change(read(iliad.source_path, String)))
        write(t, token_change(read(iliad.token_path, String)))
        f(s, t)
    end
end

@testset "Corpus reader" begin
    @test length(corpus) == 5
    @test sum(length(t.lines) for t in corpus) == 29166
    @test sum(length(l.tokens) for t in corpus for l in t.lines) == 240681
    expected = Dict(
        "tlg0012.tlg001.allen" => (15682, "Plaintext"),
        "tlg0012.tlg002.murray" => (12107, "Plaintext"),
        "tlg0013.tlg002.fucex" => (498, "line"),
        "tlg0013.tlg004.fucex" => (586, "line"),
        "tlg0013.tlg005.fucex" => (293, "line"),
    )
    for (id, (count, scheme)) in expected
        t = HM.find_text(corpus, id)
        @test length(t.lines) == count
        @test t.catalog.citation == scheme
        @test length(t.source_sha256) == 64
        @test t.source_sha256 == HM.sha256_file(t.source_path)
    end

    hermes = HM.find_text(corpus, "tlg0013.tlg004.fucex")
    demeter = HM.find_text(corpus, "tlg0013.tlg002.fucex")
    odyssey = HM.find_text(corpus, "tlg0012.tlg002.murray")
    aphrodite = HM.find_text(corpus, "tlg0013.tlg005.fucex")
    @test iliad.licenses == ["Public Domain."]
    @test startswith(only(hermes.licenses), "CC Share Alike")
    @test get_line(demeter, "137a").ref == "137a"
    @test first(get_line(hermes, "1").tokens).kind == :editorial
    @test any(t -> t.kind == :editorial, get_line(hermes, "110").tokens)
    @test any(t -> t.kind == :punctuation, get_line(iliad, "1.2").tokens)
    @test [t.number for t in get_line(iliad, "1.2").tokens] == collect(1:length(get_line(iliad, "1.2").tokens))
    @test endswith(get_line(demeter, "1").text, " ")
    @test odyssey.index["14.64"] < odyssey.index["14.63"]
    @test any(d -> d.code == :out_of_order && endswith(d.urn, ":14.63"), odyssey.diagnostics)
    @test !any(d -> d.code == :gap && (endswith(d.urn, ":14.64") || endswith(d.urn, ":14.65")), odyssey.diagnostics)
    @test any(d -> d.code == :out_of_order && endswith(d.urn, ":87"), aphrodite.diagnostics)
    @test any(d -> d.code == :gap && endswith(d.urn, ":8.549"), iliad.diagnostics)
end

@testset "Corpus validation errors" begin
    firstline = "$ILIAD:1.1#μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"
    modified_pair(; source_change=s -> s * "\n" * firstline * "\n") do s, t
        @test_throws ArgumentError pair_text(s, t)
    end
    modified_pair(; source_change=s -> replace(s, firstline => "$ILIAD:1.1#μῆνιν ἄειδε θεά")) do s, t
        @test_throws ArgumentError pair_text(s, t)
    end
    modified_pair(; token_change=s -> replace(s, "$ILIAD.tok:1.1.token2#" => "$ILIAD.tok:1.1.token9#")) do s, t
        @test_throws ArgumentError pair_text(s, t)
    end
    modified_pair(; source_change=s -> replace(s, "$ILIAD:#Plaintext" => "$ILIAD.other:#Plaintext")) do s, t
        @test_throws ArgumentError pair_text(s, t)
    end
    modified_pair(; token_change=s -> replace(s, "$ILIAD.tok:1.1.token1#μῆνιν" => "$ILIAD.tok:1.1.token1#μῆνινX")) do s, t
        @test_throws ArgumentError pair_text(s, t)
    end
    @test_throws ArgumentError HM.parse_cex("unexpected content")
end

@testset "Normalization" begin
    @test metrical_spelling("Σίσυφος, Ἄϊδι ᾠδῇ’") == "ϲιϲυφοϲαιδιωδη"
    @test exact_key("Πηληϊάδεω") == Unicode.normalize("Πηληϊάδεω", :NFC)
    @test normalized_key("Πηληϊάδεω") == "πηληιαδεω"
    @test HM.classify_token("†") == :editorial
    @test HM.classify_token(",") == :punctuation
    @test HM.classify_token("δ’") == :word
    p = HM.prepare_line(get_line(iliad, "1.1"))
    nuclei = [metrical_spelling(join(l.text for l in n.letters)) for n in p.nuclei]
    @test nuclei[9:11] == ["η", "ι", "α"]
    p7 = HM.prepare_line(get_line(iliad, "1.7"))
    @test any(n -> n.letters[1].base == 'ι' && length(n.letters) == 1, p7.nuclei)
end

@testset "Iliad 1.1" begin
    a = analyze("1.1")
    @test length(best_candidates(a)) == 1
    c = first(a.candidates)
    @test c.path.cost == 1
    @test [s.text for s in c.syllables] == ["μη", "νι", "να", "ει", "δε", "θε", "α", "πη", "λη", "ι", "α", "δεω", "α", "χι", "λη", "οϲ"]
    @test c.syllables[3].urn == "$ILIAD.syll:1.1.a1.foot1.syl3"
    @test unique(al.token for al in c.syllables[3].alignments) == ["$ILIAD.tok:1.1.token1", "$ILIAD.tok:1.1.token2"]
    @test [al.role for al in c.syllables[3].alignments] == [:consonant, :nucleus]
    @test [h.text for h in c.halves] == ["μηνιναειδεθεα", "πηληιαδεωαχιληοϲ"]
    @test c.meter == "— ˘ ˘ | — ˘ ˘ | — : — | — ˘ ˘ | — ˘ ˘ | — —"
    @test length(c.feet) == 6
    @test c.syllables[end].underlying == :short
    @test c.syllables[end].realized == :long
    @test c.syllables[end].final
    @test c.syllables[end].cause == :final_position
    primary = only(filter(b -> b.primary, c.boundaries))
    @test primary.after == 7
    @test primary.kind == :caesura
    @test all(b -> b.kind == :caesura, c.boundaries)
    # Iliad 1.2: ἣ ends at the end of the second foot.
    c2 = first(analyze("1.2").candidates)
    @test any(b -> b.kind == :metrical_diaeresis && b.left == "$ILIAD.tok:1.2.token3", c2.boundaries)
    @test hasphen(c, :synizesis, :used)
    @test hasphen(c, :hiatus, :observed)

    # The reference also emits a cost-16 path that unnecessarily forces an
    # indeterminate vowel to be long. Julia retains the zero-cost explanation.
    @test [x.path.cost for x in a.candidates] == [1, 17]
end

@testset "Difficult lines and phenomena" begin
    tied = analyze("1.3")
    @test length(best_candidates(tied)) == 2

    c15 = first(analyze("1.15").candidates)
    @test c15.path.components[:synizesis] >= 1
    @test c15.path.components[:correption] >= 1
    @test any(p -> p.kind == :correption && p.status == :used && p.subtype == :with_synizesis, c15.phenomena)

    c33 = first(analyze("1.33").candidates)
    @test c33.path.components[:forced_lengthening] == 15
    @test hasphen(c33, :exceptional_lengthening, :used)

    failed = analyze("1.113")
    @test isempty(failed.candidates)
    @test failed.reason == "no_valid_hexameter"

    c2 = first(analyze("1.2").candidates)
    @test hasphen(c2, :elision, :observed)
    @test all(h -> !occursin(r"[,;·'’ ]", h.text), c2.halves)
    @test hasphen(first(analyze("1.96").candidates), :crasis, :observed)

    c7 = first(analyze("1.7").candidates)
    @test hasphen(c7, :possible_digamma, :proposed)
    @test all(p -> p.status == :proposed, filter(p -> p.kind == :possible_digamma, c7.phenomena))
    @test any(b -> b.primary && b.within_syllable, c7.boundaries)
    @test hasphen(first(analyze("1.3").candidates), :positional_lengthening, :used)

    no_break = analyze("2.772")
    whole = filter(c -> !any(b -> b.primary, c.boundaries), no_break.candidates)
    @test !isempty(whole)
    @test all(c -> length(c.halves) == 1 && c.halves[1].text == join(s.text for s in c.syllables), whole)

    @test scan_line(synthetic("...")).reason == "no_vowels"
    @test isempty(scan_line(synthetic("λόγος")).paths)
end

@testset "Configurable weights and syllabification" begin
    w = read_weights()
    @test (w.correption, w.synizesis, w.fifth_foot_spondee, w.forced_lengthening) == (1, 1, 1, 15)
    changed = Weights(; synizesis=3)
    a = analyze_line(iliad, get_line(iliad, "1.1"), changed)
    @test first(a.candidates).path.cost == 3
    @test_throws ArgumentError Weights(; correption=-1)

    c = first(analyze("1.3").candidates)
    texts = [s.text for s in c.syllables]
    # Cluster division: πολ-λὰς; a permissible stop-liquid onset stays together.
    @test any(==("πολ"), texts)
    @test any(startswith("προ"), texts)
    line = synthetic("μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος")
    decomposed = synthetic(Unicode.normalize(line.text, :NFD))
    @test [s.text for s in first(analyze_line(iliad, decomposed).candidates).syllables] ==
          [s.text for s in first(analyze("1.1").candidates).syllables]
end

@testset "Serialized output" begin
    mktempdir() do dir
        analyses = [analyze(ref) for ref in ("1.1", "1.2", "1.3", "1.113")]
        path = write_analysis(dir, iliad, analyses)
        counts = validate_output(dir)
        @test counts.lines == 4
        content = read(path, String)

        # CiteEXchange.jl 0.10 does not recognize the #!citerelation header.
        # Load the remaining blocks with the Julia CITE libraries.
        bs = HM.read_cex(path)
        @test_throws DomainError CiteEXchange.blocks(content)
        @test_throws DomainError CitableBase.fromcex(content, CitableTextCorpus; delimiter="#")
        without_relations = join([join(["#!" * b.name, b.lines...], "\n") for b in bs if b.name != "citerelation"], "\n\n")
        @test length(CiteEXchange.blocks(without_relations)) == length(bs) - 1
        lib = CitableBase.fromcex(without_relations, CitableTextCorpus; delimiter="#")
        @test length(lib) == sum(length(b.lines) for b in HM.cex_blocks(bs, "ctsdata"))
        foot = CitableBase.urncontains(CtsUrn("$ILIAD.syll:1.1.a1.foot1"), lib)
        @test [CitableCorpus.text(p) for p in foot] == ["μη", "νι", "να"]
        for row in only(HM.cex_blocks(bs, "ctscatalog")).lines[2:end]
            @test CitableBase.fromcex(row, CatalogedText; delimiter="#") isa CatalogedText
        end

        for file in readdir(dir; join=true)
            lines = split(read(file, String), '\n')
            for n in 2:length(lines)
                if startswith(lines[n], "#!")
                    @test isempty(lines[n-1])
                    n > 2 && @test !isempty(lines[n-2])
                end
            end
        end
        cts = HM.cex_blocks(bs, "ctsdata")
        expected_texts = ["", ".tok", ".syll", ".quant", ".feet", ".half", ".meter"]
        @test length(cts) == length(expected_texts)
        for (b, suffix) in zip(cts, expected_texts)
            @test !isempty(b.lines)
            @test all(row -> first(HM.split_cts(first(split(row, '#'; limit=2)))) == ILIAD * suffix, b.lines)
        end

        @test occursin("\n\n#!citerelation\n", content)
        @test isempty(HM.cex_blocks(bs, "relations"))
        relations = HM.cite_relations(bs)
        @test !isempty(relations)
        @test all(r -> startswith(r[2], HM.RELATION_COLLECTION_URN) &&
                       any(d -> d["urn"] == r[2], HM.cited_records(bs)[1]["metricalRelations"]), relations)
        @test count(row -> startswith(row, HM.RELATION_COLLECTION_URN * "#Metrical Relations#"),
                    only(HM.cex_blocks(bs, "citecollections")).lines) == 1
        for (file, _, left, right) in HM.INDEXES
            index = only(HM.cex_blocks(HM.read_cex(joinpath(dir, file * ".cex")), file)).lines
            @test first(index) == "$left#$right"
            @test all(row -> length(split(row, '#'; keepempty=true)) == 2, index)
        end

        index = only(HM.cex_blocks(HM.read_cex(joinpath(dir, "token_syllable.cex")), "token_syllable")).lines
        third = "$ILIAD.syll:1.1.a1.foot1.syl3"
        @test "$ILIAD.tok:1.1.token1#$third" in index
        @test "$ILIAD.tok:1.1.token2#$third" in index
        @test occursin("$ILIAD.half:1.1.a1.half1#$(HM.relation_urn("consistsOf"))#$ILIAD.syll:1.1.a1.foot1.syl1-1.1.a1.foot3.syl1", content)

        records, _ = HM.cited_records(bs)
        decisions = Dict(d["label"] => d for d in records["decisions"])
        @test decisions["1.1"]["status"] == "selected"
        @test decisions["1.3"]["status"] == "tied"
        @test decisions["1.113"]["status"] == "unresolved"

        # Output is deterministic.
        write_analysis(dir, iliad, analyses)
        @test read(path, String) == content

        # A selection containing only unscanned lines is still valid.
        mktempdir() do empty
            empty_path = write_analysis(empty, iliad, [analyze("1.113")])
            @test validate_output(empty).candidates == 0
            @test length(HM.cex_blocks(HM.read_cex(empty_path), "ctsdata")) == 2
        end

        # Detect corrupted serialized data.
        write(path, replace(content, "$ILIAD.half:1.1.a1.half1#μηνιναειδεθεα" => "$ILIAD.half:1.1.a1.half1#μηνιναειδεθα"))
        @test_throws ArgumentError validate_output(dir)
        write(path, content)

        indexpath = joinpath(dir, "token_syllable.cex")
        original_index = read(indexpath, String)
        write(indexpath, replace(original_index, "$ILIAD.tok:1.1.token2#$third\n" => ""))
        @test_throws ArgumentError validate_output(dir)
        write(indexpath, original_index)
        @test validate_output(dir) == counts

        # Validate relationship definitions and the grouping of CTS passages.
        write(path, replace(content, "#$(HM.relation_urn("analysisOf"))#" => "#$(HM.relation_urn("undefined"))#"))
        @test_throws ArgumentError validate_output(dir)
        write(path, replace(content, "\n#!ctsdata\n$ILIAD.tok:" => "\n$ILIAD.tok:"; count=1))
        @test_throws ArgumentError validate_output(dir)
        write(path, content)
        @test validate_output(dir) == counts
    end
end

@testset "CITE Relations reader" begin
    r = HM.relation_urn("annotates")
    a = "urn:cite2:homericmeter:phenomena.v1:p1"
    b = "urn:cite2:hmt:vaimg.v1:VA012RN_0013@0.0611,0.2252,0.4675,0.0901"
    c = "$ILIAD:1.1"
    triples = HM.cite_relations(HM.parse_cex("#!citerelation\n$a#$r#$c\n\n#!citerelation\n$c#$r#$b\n"))
    @test triples == [(a, r, c), (c, r, b)]
    for row in ("$a#$r", "$a#$r#$c#extra", "invalid#$r#$c", "$a#$c#$c",
                "$a#urn:cite2:homericmeter:metricalRelations.v1:#$c", "$a#$r#")
        @test_throws ArgumentError HM.cite_relations(HM.parse_cex("#!citerelation\n$row\n"))
    end
end

@testset "Hymns and committed pilot" begin
    demeter = HM.find_text(corpus, "tlg0013.tlg002.fucex")
    a = analyze_line(demeter, get_line(demeter, "137a"))
    @test !isempty(a.candidates)
    @test first(first(a.candidates).syllables).urn == "urn:cts:greekLit:tlg0013.tlg002.fucex.syll:137a.a1.foot1.syl1"

    pilot = joinpath(ROOT, "data", "pilot")
    total = 0
    for (t, lines) in HM.select_lines(corpus, joinpath(ROOT, "config", "pilot.toml"))
        dir = joinpath(pilot, replace(split(t.catalog.urn, ':')[4], "." => "_"))
        counts = validate_output(dir)
        @test counts.lines == length(lines)
        total += counts.lines
        bs = HM.read_cex(joinpath(dir, "analysis.cex"))
        @test "license#" * HM.license_string(t) in only(HM.cex_blocks(bs, "citelibrary")).lines
    end
    @test total == 127
end

@testset "Iliad 1.1 regression fixture" begin
    fixture = joinpath(@__DIR__, "fixtures", "iliad-1.1")
    mktempdir() do dir
        write_analysis(dir, iliad, [analyze("1.1")])
        for file in readdir(fixture)
            @test read(joinpath(dir, file), String) == read(joinpath(fixture, file), String)
        end
        @test Set(readdir(dir)) == Set(readdir(fixture))
    end
end
