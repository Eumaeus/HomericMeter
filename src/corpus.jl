struct CexBlock
    name::String
    lines::Vector{String}
end

"""Read CEX blocks while preserving the original text, including trailing whitespace."""
function read_cex(path::AbstractString)
    parse_cex(read(path, String); source=path)
end

function parse_cex(content::AbstractString; source::AbstractString="CEX")
    result = CexBlock[]
    startswith(content, "\ufeff") && (content = chop(content; head=3, tail=0))
    for (n, raw) in enumerate(split(content, '\n'; keepempty=true))
        line = String(endswith(raw, '\r') ? chop(raw) : raw)
        header = strip(line)
        if startswith(header, "#!")
            push!(result, CexBlock(String(header[3:end]), String[]))
        elseif isempty(header) || startswith(header, "//")
            continue
        elseif isempty(result)
            throw(ArgumentError("$source:$n: content before the first CEX block"))
        else
            push!(result[end].lines, line)
        end
    end
    result
end

cex_blocks(bs::Vector{CexBlock}, name::AbstractString) = filter(b -> b.name == name, bs)

"""Whether a URN identifies an object in a CITE2 collection."""
function is_cite_object(u::AbstractString)
    m = match(r"^urn:cite2:[^:\s]+:[^:.\s@,\-]+(?:\.[^:.\s@,\-]+)?\:([^:\s@.,\-]+(?:-[^:\s@.,\-]+)?)(?:@([^@\s]+))?$", u)
    isnothing(m) && return false
    selector = String(m.captures[1])
    isnothing(m.captures[2]) || (!occursin('-', selector) && selector != "null")
end

function is_relation_endpoint(u::AbstractString)
    startswith(u, "urn:cite2:") && return is_cite_object(u)
    occursin(r"^urn:cts:[^:\s]+:[^:\s]+:\S*$", u)
end

"""Read subject, relationship type, and object triples from all CITE Relations blocks."""
function cite_relations(bs::Vector{CexBlock})
    result = Tuple{String,String,String}[]
    for b in cex_blocks(bs, "citerelations")
        for row in b.lines
            f = String.(split(row, '#'; keepempty=true))
            length(f) == 3 || throw(ArgumentError("Malformed CITE relation: $row"))
            for u in (f[1], f[3])
                is_relation_endpoint(u) || throw(ArgumentError("Invalid CITE relation endpoint: $u"))
            end
            is_cite_object(f[2]) || throw(ArgumentError("Invalid CITE relationship type: $(f[2])"))
            push!(result, (f[1], f[2], f[3]))
        end
    end
    result
end

function split_cts(u::AbstractString)
    p = split(u, ':'; limit=5)
    length(p) == 5 && p[1] == "urn" && p[2] == "cts" || throw(ArgumentError("Invalid CTS URN: $u"))
    (String(join(p[1:4], ':')), String(p[5]))
end

struct Catalog
    urn::String          # bibliographic prefix without trailing colon
    citation::String
    group::String
    work::String
    version::String
    exemplar::String
    lang::String
end

struct Token
    urn::String
    number::Int
    text::String
    kind::Symbol
end

struct Line
    urn::String
    ref::String
    text::String
    tokens::Vector{Token}
end

struct Diagnostic
    severity::Symbol
    code::Symbol
    urn::String
    message::String
end

struct HomericText
    catalog::Catalog
    token_catalog::Catalog
    lines::Vector{Line}
    index::Dict{String,Int}
    licenses::Vector{String}
    source_path::String
    token_path::String
    source_sha256::String
    token_sha256::String
    diagnostics::Vector{Diagnostic}
end

function get_line(t::HomericText, ref::AbstractString)
    haskey(t.index, ref) || throw(KeyError(ref))
    t.lines[t.index[ref]]
end

function read_cex_text(path::AbstractString)
    bs = read_cex(path)
    versions = cex_blocks(bs, "cexversion")
    for v in versions
        length(v.lines) == 1 && strip(v.lines[1]) == "3.0" || throw(ArgumentError("$path: unsupported CEX version"))
    end
    cats = cex_blocks(bs, "ctscatalog")
    length(cats) == 1 || throw(ArgumentError("$path: expected one CTS catalog"))
    rows = cats[1].lines
    length(rows) == 2 || throw(ArgumentError("$path: expected one catalog entry"))
    header = String.(split(rows[1], '#'; keepempty=true))
    values = String.(split(rows[2], '#'; keepempty=true))
    length(header) == length(values) || throw(ArgumentError("$path: malformed catalog"))
    d = Dict(zip(header, values))
    for k in ("urn", "citationScheme", "groupName", "workTitle", "versionLabel", "exemplarLabel", "online", "lang")
        haskey(d, k) || throw(ArgumentError("$path: catalog lacks $k"))
    end
    CitableText.CtsUrn(d["urn"])
    base, passage = split_cts(d["urn"])
    isempty(passage) || throw(ArgumentError("$path: catalog URN has a passage"))
    cat = Catalog(base, d["citationScheme"], d["groupName"], d["workTitle"], d["versionLabel"], d["exemplarLabel"], d["lang"])

    license = ""
    for lib in cex_blocks(bs, "citelibrary")
        for row in lib.lines
            p = split(row, '#'; limit=2)
            length(p) == 2 && p[1] == "license" && (license = String(p[2]))
        end
    end

    data = Pair{String,String}[]
    seen = Set{String}()
    for b in cex_blocks(bs, "ctsdata")
        for row in b.lines
            p = split(row, '#'; limit=2)
            length(p) == 2 || throw(ArgumentError("$path: malformed CTS record: $row"))
            u, text = String(p[1]), String(p[2])
            bbase, ref = split_cts(u)
            bbase == base || throw(ArgumentError("$path: $u does not match catalog $base"))
            isempty(ref) && throw(ArgumentError("$path: missing passage in $u"))
            u in seen && throw(ArgumentError("$path: duplicate URN $u"))
            push!(seen, u)
            push!(data, u => text)
        end
    end
    isempty(data) && throw(ArgumentError("$path: no CTS data"))
    (catalog=cat, data=data, license=license)
end

function reference_key(ref::AbstractString)
    m = match(r"^(\d+)(.*)$", ref)
    isnothing(m) ? (typemax(Int), String(ref)) : (parse(Int, m.captures[1]), String(m.captures[2]))
end

function pair_text(source_path::AbstractString, token_path::AbstractString)
    s = read_cex_text(source_path)
    t = read_cex_text(token_path)
    sc, tc = s.catalog, t.catalog
    parts = split(split(sc.urn, ':')[4], '.')
    length(parts) == 3 || throw(ArgumentError("$source_path: expected a version-level catalog URN"))
    tc.urn == sc.urn * ".tok" || throw(ArgumentError("Token catalog $(tc.urn) does not match $(sc.urn)"))
    tc.citation == sc.citation * "/token" || throw(ArgumentError("Token citation scheme $(tc.citation) does not match $(sc.citation)"))

    # The epics label their two-level citation scheme "Plaintext".
    depth = sc.citation == "Plaintext" ? 2 : length(split(sc.citation, '/'))
    diags = Diagnostic[]
    grouped = Dict{String,Vector{Token}}()
    source_refs = Set(last(split_cts(u)) for (u, _) in s.data)

    for (u, text) in t.data
        ref = last(split_cts(u))
        k = findlast('.', ref)
        isnothing(k) && throw(ArgumentError("Invalid token reference: $u"))
        parent = String(ref[1:prevind(ref, k)])
        leaf = String(ref[nextind(ref, k):end])
        m = match(r"^token([1-9]\d*)$", leaf)
        isnothing(m) && throw(ArgumentError("Invalid token reference: $u"))
        parent in source_refs || throw(ArgumentError("Token $u has no source line"))
        number = parse(Int, m.captures[1])
        vec = get!(() -> Token[], grouped, parent)
        number == length(vec) + 1 || throw(ArgumentError("Nonconsecutive token sequence at $u"))
        kind = classify_token(text)
        kind == :unsupported && throw(ArgumentError("Unsupported characters in token $u: $text"))
        push!(vec, Token(u, number, text, kind))
    end

    lines = Line[]
    index = Dict{String,Int}()
    previous = Dict{String,String}()
    last_parent = nothing
    for (u, text) in s.data
        ref = last(split_cts(u))
        rp = String.(split(ref, '.'; keepempty=true))
        (length(rp) == depth && all(!isempty, rp) && !occursin('-', ref)) || throw(ArgumentError("Invalid line reference $u for citation scheme $(sc.citation)"))
        tokens = get(grouped, ref, Token[])
        isempty(tokens) && throw(ArgumentError("Source line $u has no tokens"))
        joined = join((tok.text for tok in tokens), "")
        comparison_text(text) == comparison_text(joined) || throw(ArgumentError("Source line and tokens disagree at $u"))
        push!(lines, Line(u, ref, text, tokens))
        index[ref] = length(lines)

        parent = join(rp[1:end-1], '.')
        if haskey(previous, parent)
            prev = previous[parent]
            a, b = reference_key(prev), reference_key(rp[end])
            if b < a
                push!(diags, Diagnostic(:warning, :out_of_order, u, "$ref follows $parent$(isempty(parent) ? "" : ".")$prev in the source file"))
            end
        end
        if !isnothing(last_parent) && last_parent != parent && haskey(previous, parent)
            push!(diags, Diagnostic(:warning, :out_of_order, u, "Citation group $parent reappears after $last_parent"))
        end
        previous[parent] = rp[end]
        last_parent = parent
    end

    # Detect gaps independently of file order, so displaced lines do not create false gaps.
    numbered = Dict{String,Dict{Int,Line}}()
    parents = String[]
    for line in lines
        rp = split(line.ref, '.')
        parent = join(rp[1:end-1], '.')
        if !haskey(numbered, parent)
            numbered[parent] = Dict{Int,Line}()
            push!(parents, parent)
        end
        number = reference_key(rp[end])[1]
        get!(numbered[parent], number, line)
    end
    for parent in parents
        entries = numbered[parent]
        numbers = sort(collect(keys(entries)))
        for (a, b) in zip(numbers, Iterators.drop(numbers, 1))
            if b > a + 1
                line = entries[b]
                push!(diags, Diagnostic(:warning, :gap, line.urn, "Line numbers between $a and $b are absent before $(line.ref)"))
            end
        end
    end

    licenses = unique(filter(!isempty, [s.license, t.license]))
    isempty(licenses) && push!(diags, Diagnostic(:warning, :missing_license, sc.urn * ":", "Input files declare no license"))
    HomericText(sc, tc, lines, index, licenses, String(source_path), String(token_path),
                sha256_file(source_path), sha256_file(token_path), diags)
end

"""Discover and pair all line and token files by their catalogs."""
function read_corpus(root::AbstractString)
    sources = sort(filter(f -> endswith(f, ".cex"), readdir(joinpath(root, "Texts", "Homer"); join=true)))
    tokens = sort(filter(f -> endswith(f, ".cex"), readdir(joinpath(root, "Texts", "Homer_tokenized"); join=true)))
    catalog_id(path) = begin
        for b in cex_blocks(read_cex(path), "ctscatalog")
            length(b.lines) == 2 || throw(ArgumentError("$path: expected one catalog entry"))
            return first(split_cts(first(split(b.lines[2], '#'))))
        end
        throw(ArgumentError("$path: missing catalog"))
    end
    token_map = Dict{String,String}()
    for p in tokens
        id = catalog_id(p)
        haskey(token_map, id) && throw(ArgumentError("Duplicate token catalog $id"))
        token_map[id] = p
    end
    result = HomericText[]
    seen = Set{String}()
    for p in sources
        id = catalog_id(p)
        id in seen && throw(ArgumentError("Duplicate source catalog $id"))
        push!(seen, id)
        tid = id * ".tok"
        haskey(token_map, tid) || throw(ArgumentError("No token file for $id"))
        push!(result, pair_text(p, pop!(token_map, tid)))
    end
    isempty(token_map) || throw(ArgumentError("Unpaired token catalogs: $(join(sort(collect(keys(token_map))), ", "))"))
    result
end
