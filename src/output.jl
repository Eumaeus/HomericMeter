const PACKAGE_ROOT = dirname(@__DIR__)
const PACKAGE_VERSION = "0.1.0"
const LAYERS = [
    ("syll", "analysis/foot/syllable", "metrical syllables"),
    ("quant", "analysis/foot/syllable", "metrical quantities"),
    ("feet", "analysis/foot", "metrical feet"),
    ("half", "analysis/half", "metrical half-lines"),
    ("meter", "analysis", "metrical schemes"),
]

const RELATION_TYPES = [
    "analysisOf" => "Metrical candidate is an analysis of a source line",
    "contributesTo" => "Word token contributes one or more letters to a syllable",
    "hasNucleusIn" => "Word token contributes a vowel nucleus to a syllable",
    "inFoot" => "Syllable belongs to a foot cited as a parent of the syllable exemplar",
    "hasQuantity" => "Syllable corresponds to a quantity record",
    "consistsOf" => "Foot or half-line consists of a range of syllables",
    "annotates" => "Annotation record describes a text passage",
]

const RELATION_COLLECTION = "metricalRelations"
const RELATION_COLLECTION_URN = "urn:cite2:homericmeter:metricalRelations.v1:"
relation_urn(name) = RELATION_COLLECTION_URN * name

const COLLECTIONS = [
    "runs" => ["label", "sourceFile", "sourceSha256", "tokenFile", "tokenSha256", "codeVersion", "codeSha256", "rulesVersion", "weightsVersion", "weights", "normalizationVersion", "candidateRetention", "timestamp"],
    "lines" => ["label", "line", "status", "reason", "candidateCount", "run"],
    "tokens" => ["label", "token", "kind", "exactKey", "normalizedKey"],
    "candidates" => ["label", "line", "candidate", "cost", "correptionCost", "synizesisCost", "fifthFootSpondeeCost", "forcedLengtheningCost", "status", "review", "primaryBreak", "run"],
    "alignments" => ["label", "candidate", "token", "start", "stop", "syllable", "role"],
    "syllables" => ["label", "syllable", "underlying", "realized", "cause", "final"],
    "boundaries" => ["label", "candidate", "afterSyllable", "leftToken", "rightToken", "kind", "rank", "crossesSyllable"],
    "phenomena" => ["label", "candidate", "kind", "status", "subtype", "tokens", "syllables", "rule", "explanation"],
    "decisions" => ["label", "target", "selected", "status", "source", "reason", "timestamp"],
    "diagnostics" => ["label", "target", "severity", "code", "message"],
    "metricalRelations" => ["label", "description"],
]

function write_row(io::IO, values)
    fields = String[v isa AbstractString ? String(v) : string(v) for v in values]
    for f in fields
        (occursin('#', f) || occursin('\n', f) || occursin('\r', f)) &&
            throw(ArgumentError("CEX field contains a delimiter or newline: $f"))
    end
    println(io, join(fields, '#'))
end

function text_id(t::HomericText)
    join(split(split(t.catalog.urn, ':')[4], '.'), '_')
end

function code_checksum()
    files = sort(filter(f -> endswith(f, ".jl"), readdir(joinpath(PACKAGE_ROOT, "src"))))
    io = IOBuffer()
    for f in files
        print(io, f, "\n")
        write(io, read(joinpath(PACKAGE_ROOT, "src", f)))
    end
    bytes2hex(sha256(take!(io)))
end

weights_string(w::Weights) =
    "correption=$(w.correption);synizesis=$(w.synizesis);fifth_foot_spondee=$(w.fifth_foot_spondee);forced_lengthening=$(w.forced_lengthening)"

mutable struct CollectionWriter
    prefix::String
    rows::Dict{String,Vector{Vector{String}}}
end

function record!(cw::CollectionWriter, collection::AbstractString, values...)
    schema = COLLECTIONS[findfirst(p -> first(p) == collection, COLLECTIONS)][2]
    length(values) == length(schema) || throw(ArgumentError("Wrong number of fields for $collection: expected $(length(schema)), got $(length(values))"))
    rows = get!(() -> Vector{String}[], cw.rows, String(collection))
    id = "urn:cite2:homericmeter:$collection.v1:$(cw.prefix)_$(length(rows)+1)"
    push!(rows, String[id, (string(v) for v in values)...])
    id
end

function license_string(t::HomericText)
    isempty(t.licenses) ? "Unspecified" : join(t.licenses, " ; ")
end

"""Start a CEX block, separating it from preceding content with one blank line."""
function write_block_header(io::IO, name::AbstractString)
    position(io) > 0 && println(io)
    println(io, "#!", name)
end

function write_header(io::IO, t::HomericText, name::AbstractString)
    write_block_header(io, "cexversion")
    println(io, "3.0")
    write_block_header(io, "citelibrary")
    write_row(io, ["name", name])
    write_row(io, ["urn", "urn:cite2:homericmeter:library.v1:$(text_id(t))"])
    write_row(io, ["license", license_string(t)])
end

const INDEXES = [
    ("token_syllable", "contributesTo", "token", "syllable"),
    ("syllable_foot", "inFoot", "syllable", "foot"),
    ("token_nucleus", "hasNucleusIn", "token", "syllable"),
    ("syllable_quantity", "hasQuantity", "syllable", "quantity"),
]

"""Write one text's analyses as a self-contained CEX file and two-column CEX indexes."""
function write_analysis(outdir::AbstractString, t::HomericText, analyses::Vector{LineAnalysis};
                        weights::Weights=Weights(), timestamp::AbstractString="")
    mkpath(outdir)
    cw = CollectionWriter(text_id(t), Dict{String,Vector{Vector{String}}}())
    layers = Dict(name => Pair{String,String}[] for (name, _, _) in LAYERS)
    relations = Tuple{String,String,String}[]
    relation_seen = Set{Tuple{String,String,String}}()
    function relate(a, r, b)
        triple = (String(a), String(r), String(b))
        if !(triple in relation_seen)
            push!(relation_seen, triple)
            push!(relations, triple)
        end
    end

    code = code_checksum()
    runhash = sha256_string(join([t.source_sha256, t.token_sha256, code, RULES_VERSION,
        weights.version, weights_string(weights), NORMALIZATION_VERSION, timestamp,
        (a.line.urn for a in analyses)...], "\n"))
    runlabel = "run_" * runhash[1:16]
    run = record!(cw, "runs", runlabel, basename(t.source_path), t.source_sha256,
        basename(t.token_path), t.token_sha256, PACKAGE_VERSION, code, RULES_VERSION,
        weights.version, weights_string(weights), NORMALIZATION_VERSION, "all", timestamp)

    source = Pair{String,String}[]
    tokens = Pair{String,String}[]
    for a in analyses
        line = a.line
        push!(source, line.urn => line.text)
        record!(cw, "lines", line.ref, line.urn, isempty(a.candidates) ? "unscanned" : "scanned",
                a.reason, length(a.candidates), run)
        for tok in line.tokens
            push!(tokens, tok.urn => tok.text)
            record!(cw, "tokens", tok.text, tok.urn, tok.kind,
                    tok.kind == :word ? exact_key(tok.text) : "",
                    tok.kind == :word ? normalized_key(tok.text) : "")
        end

        best = best_candidates(a)
        for c in a.candidates
            isbest = c.path.cost == best[1].path.cost
            review = any(s -> s.forced, c.path.steps)
            primary = findfirst(b -> b.primary, c.boundaries)
            comp = c.path.components
            record!(cw, "candidates", c.id, line.urn, c.urn, c.path.cost,
                comp[:correption], comp[:synizesis], comp[:fifth_foot_spondee], comp[:forced_lengthening],
                isbest ? "lowest_cost" : "alternative", review ? "needs_review" : "none",
                isnothing(primary) ? "none" : "found", run)
            relate(c.urn, "analysisOf", line.urn)
            push!(layers["meter"], c.urn => c.meter)

            for s in c.syllables
                push!(layers["syll"], s.urn => s.text)
                push!(layers["quant"], s.quantity_urn => quantity_symbol(s.realized))
                relate(s.urn, "inFoot", s.foot_urn)
                relate(s.urn, "hasQuantity", s.quantity_urn)
                record!(cw, "syllables", s.text, s.urn, s.underlying, s.realized, s.cause, s.final)
                for al in s.alignments
                    record!(cw, "alignments", al.text, c.urn, al.token, al.start, al.stop, s.urn, al.role)
                    relate(al.token, "contributesTo", s.urn)
                    al.role == :nucleus && relate(al.token, "hasNucleusIn", s.urn)
                end
            end
            for (f, foot) in enumerate(c.feet)
                push!(layers["feet"], foot)
                ss = filter(s -> s.foot == f, c.syllables)
                relate(first(foot), "consistsOf", cts_range(first(ss).urn, last(ss).urn))
            end
            for h in c.halves
                push!(layers["half"], h.urn => h.text)
                relate(h.urn, "consistsOf", cts_range(c.syllables[h.first].urn, c.syllables[h.last].urn))
            end
            for b in c.boundaries
                id = record!(cw, "boundaries", string(b.kind), c.urn, c.syllables[b.after].urn,
                    b.left, b.right, b.kind, b.primary ? "primary" : "secondary", b.within_syllable)
                relate(id, "annotates", c.syllables[b.after].urn)
            end
            for ph in c.phenomena
                ss = [c.syllables[i].urn for i in ph.syllables]
                id = record!(cw, "phenomena", string(ph.kind), c.urn, ph.kind, ph.status, ph.subtype,
                    join(ph.tokens, '|'), join(ss, '|'), ph.rule, ph.explanation)
                for s in ss
                    relate(id, "annotates", s)
                end
            end
        end

        status = isempty(best) ? "unresolved" : length(best) == 1 ? "selected" : "tied"
        reason = if isempty(best)
            a.reason
        elseif length(best) == 1
            "Unique lowest-cost candidate"
        else
            "All candidates with the lowest cost are retained"
        end
        record!(cw, "decisions", line.ref, line.urn, join((c.urn for c in best), '|'),
                status, "rule", reason, timestamp)
    end
    for d in t.diagnostics
        record!(cw, "diagnostics", string(d.code), d.urn, d.severity, d.code, d.message)
    end

    license = license_string(t)
    mainpath = joinpath(outdir, "analysis.cex")
    open(mainpath, "w") do io
        write_header(io, t, "Homeric Meter: $(t.catalog.work)")
        write_block_header(io, "citecollections")
        println(io, "URN#Description#Labelling property#Ordering property#License")
        for (name, _) in COLLECTIONS
            base = "urn:cite2:homericmeter:$name.v1"
            description = name == RELATION_COLLECTION ? "Metrical Relations" : "Homeric Meter $name"
            write_row(io, [base * ":", description, base * ".label:", "", license])
        end
        write_block_header(io, "citeproperties")
        println(io, "Property#Label#Type#Authority list")
        for (name, fields) in COLLECTIONS
            base = "urn:cite2:homericmeter:$name.v1"
            write_row(io, [base * ".urn:", "URN", "Cite2Urn", ""])
            for f in fields
                write_row(io, [base * ".$f:", f, property_type(f), ""])
            end
        end
        for (name, fields) in COLLECTIONS
            rows = get(cw.rows, name, Vector{String}[])
            if name == RELATION_COLLECTION
                rows = [[relation_urn(r), r, desc] for (r, desc) in RELATION_TYPES]
            end
            isempty(rows) && continue
            write_block_header(io, "citedata")
            write_row(io, ["urn", fields...])
            for row in rows
                write_row(io, row)
            end
        end
        write_block_header(io, "citerelations")
        for (a, r, b) in relations
            write_row(io, [a, relation_urn(r), b])
        end

        # The current cite-architecture.js reader does not stop at unrelated blocks.
        # Keep the catalog and all CTS passages together at the end of the file.
        write_block_header(io, "ctscatalog")
        println(io, "urn#citationScheme#groupName#workTitle#versionLabel#exemplarLabel#online#lang")
        cat = t.catalog
        catalog_row(base, citation, exemplar, online) =
            write_row(io, [base * ":", citation, cat.group, cat.work, cat.version, exemplar, online, cat.lang])
        catalog_row(cat.urn, cat.citation, cat.exemplar, !isempty(source))
        catalog_row(t.token_catalog.urn, t.token_catalog.citation, t.token_catalog.exemplar, !isempty(tokens))
        for (name, scheme, label) in LAYERS
            catalog_row(cat.urn * "." * name, cat.citation * "/" * scheme, label, !isempty(layers[name]))
        end

        for entries in (source, tokens, (layers[name] for (name, _, _) in LAYERS)...)
            isempty(entries) && continue
            write_block_header(io, "ctsdata")
            for (u, text) in entries
                write_row(io, [u, text])
            end
        end
    end

    for (file, rel, left, right) in INDEXES
        open(joinpath(outdir, file * ".cex"), "w") do io
            write_header(io, t, "Homeric Meter: $(t.catalog.work), $file")
            write_block_header(io, file)
            write_row(io, [left, right])
            for (a, r, b) in relations
                r == rel && write_row(io, [a, b])
            end
        end
    end
    mainpath
end

function property_type(f::AbstractString)
    f in ("line", "token", "candidate", "syllable", "afterSyllable", "leftToken", "rightToken", "target") && return "CtsUrn"
    f == "run" && return "Cite2Urn"
    f in ("start", "stop", "cost", "candidateCount", "correptionCost", "synizesisCost", "fifthFootSpondeeCost", "forcedLengtheningCost") && return "Number"
    "String"
end
