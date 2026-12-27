function cited_records(bs::Vector{CexBlock})
    result = Dict{String,Vector{Dict{String,String}}}()
    ids = Dict{String,Dict{String,String}}()
    for b in cex_blocks(bs, "citedata")
        isempty(b.lines) && throw(ArgumentError("Empty citedata block"))
        header = String.(split(b.lines[1], '#'; keepempty=true))
        for row in b.lines[2:end]
            fields = String.(split(row, '#'; keepempty=true))
            length(fields) == length(header) || throw(ArgumentError("Malformed CITE record: $row"))
            d = Dict(zip(header, fields))
            u = d["urn"]
            haskey(ids, u) && throw(ArgumentError("Duplicate CITE record: $u"))
            ids[u] = d
            m = match(r"^urn:cite2:homericmeter:([^.]+)\.v1:", u)
            isnothing(m) && throw(ArgumentError("Unexpected CITE URN: $u"))
            push!(get!(() -> Dict{String,String}[], result, String(m.captures[1])), d)
        end
    end
    result, ids
end

function cts_records(bs::Vector{CexBlock})
    result = Dict{String,String}()
    order = String[]
    closed = Set{String}()
    previous = ""
    for b in cex_blocks(bs, "ctsdata")
        for row in b.lines
            p = split(row, '#'; limit=2)
            length(p) == 2 || throw(ArgumentError("Malformed CTS record: $row"))
            u, text = String(p[1]), String(p[2])
            CitableText.CtsUrn(u)
            haskey(result, u) && throw(ArgumentError("Duplicate CTS record: $u"))
            base, _ = split_cts(u)
            if base != previous
                base in closed && throw(ArgumentError("Interleaved CTS exemplar: $base"))
                !isempty(previous) && push!(closed, previous)
                previous = base
            end
            result[u] = text
            push!(order, u)
        end
    end
    result, order
end

"""Retrieve an exact passage or all descendants of a hierarchical CTS passage."""
function retrieve(passages::Dict{String,String}, order::Vector{String}, u::AbstractString)
    base, ref = split_cts(u)
    if occursin('-', ref)
        a, b = split(ref, '-'; limit=2)
        firsturn, lasturn = base * ":" * a, base * ":" * b
        i = findfirst(==(firsturn), order)
        j = findfirst(==(lasturn), order)
        (isnothing(i) || isnothing(j) || i > j) && throw(ArgumentError("Invalid range: $u"))
        return [x => passages[x] for x in order[i:j]]
    end
    [x => passages[x] for x in order if x == u || (startswith(x, u * ".") && first(split_cts(x)) == base)]
end

function candidate_of(u::AbstractString, depth::Int)
    base, ref = split_cts(u)
    parts = split(ref, '.')
    length(parts) >= depth + 1 || throw(ArgumentError("Not a metrical citation: $u"))
    version = replace(base, r"\.(syll|quant|feet|half|meter)$" => "")
    version * ".meter:" * join(parts[1:depth+1], '.')
end

"""Validate serialized pilot output and return counts. Throws on the first inconsistency."""
function validate_output(outdir::AbstractString)
    bs = read_cex(joinpath(outdir, "analysis.cex"))
    passages, order = cts_records(bs)
    records, ids = cited_records(bs)
    rec(name) = get(records, name, Dict{String,String}[])
    check(condition, message) = condition || throw(ArgumentError("Validation failed in $outdir: $message"))

    catalogs = Dict{String,Vector{String}}()
    for b in cex_blocks(bs, "ctscatalog")
        for row in b.lines[2:end]
            f = String.(split(row, '#'; keepempty=true))
            length(f) == 8 || throw(ArgumentError("Malformed catalog: $row"))
            base = first(split_cts(f[1]))
            haskey(catalogs, base) && throw(ArgumentError("Duplicate catalog: $base"))
            catalogs[base] = f
        end
    end
    present = Set(first(split_cts(u)) for u in order)
    for u in order
        base, ref = split_cts(u)
        haskey(catalogs, base) || throw(ArgumentError("Uncataloged passage: $u"))
        parts = split(ref, '.')
        for k in 1:length(parts)-1
            parent = base * ":" * join(parts[1:k], '.')
            haskey(passages, parent) && throw(ArgumentError("Non-leaf passage stored: $parent"))
        end
    end
    for (base, f) in catalogs
        check((f[7] == "true") == (base in present), "catalog online flag for $base")
    end

    lines = rec("lines")
    candidates = Dict(c["candidate"] => c for c in rec("candidates"))
    runs = Set(r["urn"] for r in rec("runs"))
    check(length(runs) == 1, "expected one run")
    run = only(runs)
    source_bases = Set{String}()
    for l in lines
        check(haskey(passages, l["line"]), "missing source line $(l["line"])")
        push!(source_bases, first(split_cts(l["line"])))
        check(l["run"] == run, "line run")
        cs = filter(c -> c["line"] == l["line"], rec("candidates"))
        check(length(cs) == parse(Int, l["candidateCount"]), "candidate count for $(l["line"])")
        check((l["status"] == "scanned") == !isempty(cs), "line status for $(l["line"])")
        l["status"] == "unscanned" && check(!isempty(l["reason"]), "missing failure reason")
    end
    check(length(source_bases) <= 1, "multiple source texts")
    isempty(source_bases) && return (lines=0, candidates=0, syllables=0)
    sourcebase = only(source_bases)
    firstline = lines[1]["line"]
    depth = length(split(last(split_cts(firstline)), '.'))

    function expand(u)
        haskey(ids, u) && return [String(u)]
        base, ref = split_cts(u)
        if occursin('-', ref)
            a, b = split(ref, '-'; limit=2)
            x, y = base * ":" * a, base * ":" * b
            (haskey(passages, x) && haskey(passages, y)) || return String[]
            i, j = positions[x], positions[y]
            return i <= j ? order[i:j] : String[]
        end
        haskey(passages, u) && return [String(u)]
        haskey(ids, u) && return [String(u)]
        # Feet are parent passages of the syllable exemplar.
        if endswith(base, ".syll") && occursin(r"\.foot[1-6]$", ref)
            return get(children, String(u), String[])
        end
        String[]
    end

    # Build lookup tables for efficient reference resolution.
    positions = Dict(u => i for (i, u) in enumerate(order))
    children = Dict{String,Vector{String}}()
    for u in order
        base, ref = split_cts(u)
        if endswith(base, ".syll")
            k = findlast('.', ref)
            parent = base * ":" * ref[1:prevind(ref, k)]
            push!(get!(() -> String[], children, parent), u)
        end
    end

    seen_texts = Set{String}()
    for b in cex_blocks(bs, "ctsdata")
        isempty(b.lines) && continue
        bases = Set(first(split_cts(first(split(row, '#'; limit=2)))) for row in b.lines)
        check(length(bases) == 1, "CTS data block contains multiple versions or exemplars")
        base = only(bases)
        check(!(base in seen_texts), "multiple CTS data blocks for $base")
        push!(seen_texts, base)
    end

    check(isempty(cex_blocks(bs, "relations")), "expected #!citerelations; regenerate the output")
    check(!isempty(cex_blocks(bs, "citerelations")), "missing #!citerelations block")
    definitions = String[]
    for b in cex_blocks(bs, "citecollections")
        for row in b.lines[2:end]
            f = split(row, '#'; keepempty=true)
            String(f[1]) == RELATION_COLLECTION_URN && push!(definitions, length(f) > 1 ? String(f[2]) : "")
        end
    end
    check(definitions == ["Metrical Relations"], "expected one Metrical Relations collection")
    relations = cite_relations(bs)
    check(length(unique(relations)) == length(relations), "duplicate relations")

    function metrical_candidate(u)
        startswith(u, "urn:cts:") || return nothing
        base, _ = split_cts(u)
        for (layer, _, _) in LAYERS
            base == sourcebase * "." * layer && return candidate_of(u, depth)
        end
        nothing
    end

    byrel = Dict{String,Vector{Pair{String,String}}}()
    for (a, r, b) in relations
        check(haskey(ids, r) && startswith(r, RELATION_COLLECTION_URN), "unknown relation type $r")
        aa, bb = expand(a), expand(b)
        check(!isempty(aa), "missing relation subject $a")
        check(!isempty(bb), "missing relation object $b")
        involved = Set{String}()
        for x in vcat(aa, bb)
            c = metrical_candidate(x)
            isnothing(c) || push!(involved, c)
        end
        if haskey(ids, a) && haskey(ids[a], "candidate")
            push!(involved, ids[a]["candidate"])
        end
        check(length(involved) <= 1, "relation crosses candidates: $a -> $b")
        push!(get!(() -> Pair{String,String}[], byrel, r), a => b)
    end

    # Check annotation references stored in collections.
    for (collection, rows) in records, row in rows
        for (field, value) in row
            field == "urn" && continue
            if field in ("line", "token", "candidate", "syllable", "afterSyllable", "leftToken", "rightToken", "target", "run", "tokens", "syllables", "selected")
                isempty(value) && continue
                for u in split(value, '|')
                    exists = haskey(passages, u) || haskey(ids, u) || endswith(u, ":") && haskey(catalogs, String(u[1:end-1]))
                    # Input diagnostics describe the complete source text, including lines outside this selection.
                    if collection == "diagnostics" && field == "target" && startswith(u, "urn:cts:")
                        exists = first(split_cts(u)) == sourcebase
                    end
                    check(exists, "missing $collection.$field reference $u")
                    if haskey(row, "candidate") && field != "candidate"
                        c = metrical_candidate(u)
                        isnothing(c) || check(c == row["candidate"], "$collection crosses candidates: $u")
                    end
                end
            end
        end
    end

    tokenmap = Dict(tok["token"] => tok for tok in rec("tokens"))
    details = Dict{String,Dict{String,String}}()
    for d in rec("syllables")
        check(!haskey(details, d["syllable"]), "duplicate syllable details")
        details[d["syllable"]] = d
    end

    sylls_by_candidate = Dict{String,Vector{String}}()
    for u in order
        if first(split_cts(u)) == sourcebase * ".syll"
            push!(get!(() -> String[], sylls_by_candidate, candidate_of(u, depth)), u)
        end
    end
    align_by_candidate = Dict{String,Vector{Dict{String,String}}}()
    for al in rec("alignments")
        push!(get!(() -> Dict{String,String}[], align_by_candidate, al["candidate"]), al)
    end

    feet_relation = Dict{String,Vector{String}}()
    quantity_relation = Dict{String,Vector{String}}()
    contributions = Set{Pair{String,String}}()
    nuclei = Set{Pair{String,String}}()
    composition = Dict{String,String}()
    for (a, b) in get(byrel, relation_urn("inFoot"), Pair{String,String}[])
        push!(get!(() -> String[], feet_relation, a), b)
    end
    for (a, b) in get(byrel, relation_urn("hasQuantity"), Pair{String,String}[])
        push!(get!(() -> String[], quantity_relation, a), b)
    end
    union!(contributions, get(byrel, relation_urn("contributesTo"), Pair{String,String}[]))
    union!(nuclei, get(byrel, relation_urn("hasNucleusIn"), Pair{String,String}[]))
    for (a, b) in get(byrel, relation_urn("consistsOf"), Pair{String,String}[])
        check(!haskey(composition, a), "duplicate composition $a")
        composition[a] = b
    end

    expected_contributions = Set{Pair{String,String}}()
    expected_nuclei = Set{Pair{String,String}}()
    line_tokens = Dict{String,Vector{String}}()
    for tok in rec("tokens")
        ref = last(split_cts(tok["token"]))
        parent = ref[1:prevind(ref, findlast('.', ref))]
        push!(get!(() -> String[], line_tokens, sourcebase * ":" * parent), tok["token"])
    end

    for (cu, c) in candidates
        ss = get(sylls_by_candidate, cu, String[])
        check(!isempty(ss), "candidate without syllables $cu")
        _, cref = split_cts(cu)
        foot_patterns = [String[] for _ in 1:6]
        for s in ss
            _, ref = split_cts(s)
            parts = split(ref, '.')
            check(length(parts) == depth + 3, "syllable citation depth $s")
            fm = match(r"^foot([1-6])$", parts[end-1])
            check(!isnothing(fm), "invalid foot $s")
            f = parse(Int, fm.captures[1])
            check(parts[end] == "syl$(length(foot_patterns[f])+1)", "syllable sequence $s")
            check(get(feet_relation, s, String[]) == [sourcebase * ".syll:" * join(parts[1:end-1], '.')], "foot index $s")
            qs = get(quantity_relation, s, String[])
            check(qs == [sourcebase * ".quant:" * ref], "quantity index $s")
            q = passages[only(qs)]
            push!(foot_patterns[f], q)
            check(haskey(details, s), "missing syllable details $s")
            check(quantity_symbol(Symbol(details[s]["realized"])) == q, "quantity details $s")
            check((details[s]["final"] == "true") == (s == ss[end]), "final syllable flag $s")
        end
        for f in 1:6
            pattern = join(foot_patterns[f], " ")
            valid = f == 6 ? pattern == "— —" : pattern in ("— —", "— ˘ ˘")
            check(valid, "invalid foot $f in $cu: $pattern")
            fu = sourcebase * ".feet:$cref.foot$f"
            check(haskey(passages, fu) && haskey(composition, fu), "missing foot $fu")
            fs = expand(composition[fu])
            check(passages[fu] == join(passages[s] for s in fs), "foot text $fu")
            check(fs == filter(s -> occursin(".foot$f.", s), ss), "foot range $fu")
        end

        hs = [sourcebase * ".half:$cref.half$h" for h in 1:2 if haskey(passages, sourcebase * ".half:$cref.half$h")]
        expected_halves = c["primaryBreak"] == "found" ? 2 : 1
        check(length(hs) == expected_halves, "half-line count $cu")
        covered = String[]
        for h in hs
            check(haskey(composition, h), "missing half-line range $h")
            hsyl = expand(composition[h])
            append!(covered, hsyl)
            check(passages[h] == join(passages[s] for s in hsyl), "half-line text $h")
        end
        check(covered == ss, "half-line coverage $cu")

        # Every letter of every word must occur exactly once, in order.
        aligned = Dict{String,Vector{Char}}()
        aligned_offsets = Dict{String,Vector{Int}}()
        syllable_text = Dict(s => IOBuffer() for s in ss)
        for al in get(align_by_candidate, cu, Dict{String,String}[])
            token = al["token"]
            check(haskey(tokenmap, token) && tokenmap[token]["kind"] == "word", "alignment to nonword $token")
            chars = collect(Unicode.normalize(passages[token], :NFD))
            a, b = parse(Int, al["start"]), parse(Int, al["stop"])
            check(1 <= a <= b <= length(chars), "alignment offsets $token")
            segment = String(chars[a:b])
            check(lowercase(segment) == al["label"], "alignment text $token")
            append!(get!(() -> Int[], aligned_offsets, token), a:b)
            print(syllable_text[al["syllable"]], metrical_spelling(segment))
            push!(expected_contributions, token => al["syllable"])
            al["role"] == "nucleus" && push!(expected_nuclei, token => al["syllable"])
        end
        for s in ss
            check(String(take!(syllable_text[s])) == passages[s], "alignment spelling $s")
        end
        for token in get(line_tokens, c["line"], String[])
            tokenmap[token]["kind"] == "word" || continue
            expected = Int[]
            for l in token_letters(passages[token])
                append!(expected, l.start:l.stop)
            end
            check(get(aligned_offsets, token, Int[]) == expected, "letter coverage for $token in $cu")
        end

        cost = sum(parse(Int, c[k]) for k in ("correptionCost", "synizesisCost", "fifthFootSpondeeCost", "forcedLengtheningCost"))
        check(cost == parse(Int, c["cost"]), "cost total $cu")
    end

    check(contributions == expected_contributions, "word-to-syllable index differs from character alignment")
    check(nuclei == expected_nuclei, "nucleus index differs from character alignment")
    check(length(details) == count(u -> first(split_cts(u)) == sourcebase * ".syll", order), "syllable detail count")
    check(count(u -> first(split_cts(u)) == sourcebase * ".quant", order) == length(details), "quantity count")

    decisions = rec("decisions")
    check(length(decisions) == length(lines), "decision count")
    decision_targets = Set(d["target"] for d in decisions)
    for l in lines
        check(l["line"] in decision_targets, "missing decision $(l["line"])")
    end
    for d in decisions
        cs = [c for c in rec("candidates") if c["line"] == d["target"]]
        selected = isempty(d["selected"]) ? String[] : String.(split(d["selected"], '|'))
        if isempty(cs)
            check(d["status"] == "unresolved" && isempty(selected), "unresolved decision")
        else
            minimum_cost = minimum(parse(Int, c["cost"]) for c in cs)
            expected = Set(c["candidate"] for c in cs if parse(Int, c["cost"]) == minimum_cost)
            check(Set(selected) == expected, "selected candidates for $(d["target"])")
            check(d["status"] == (length(expected) == 1 ? "selected" : "tied"), "decision status")
        end
    end

    for (file, rel, left, right) in INDEXES
        ibs = cex_blocks(read_cex(joinpath(outdir, file * ".cex")), file)
        check(length(ibs) == 1, "missing index $file")
        rows = ibs[1].lines
        check(!isempty(rows) && rows[1] == "$left#$right", "index header $file")
        actual = String.(rows[2:end])
        expected = ["$a#$b" for (a, b) in get(byrel, relation_urn(rel), Pair{String,String}[])]
        check(actual == expected, "index $file differs from canonical relations")
    end

    (lines=length(lines), candidates=length(candidates), syllables=length(details))
end
