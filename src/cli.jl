function display_line(a::LineAnalysis; io::IO=stdout, all::Bool=false)
    println(io, a.line.urn, "  ", rstrip(a.line.text))
    if isempty(a.candidates)
        println(io, "  unscanned: ", a.reason)
        return nothing
    end
    shown = all ? a.candidates : best_candidates(a)
    for c in shown
        println(io, "  ", c.id, " (cost ", c.path.cost, ")")
        println(io, "  ", join([join((s.text for s in c.syllables if s.foot == f), " ") for f in 1:6], " | "))
        println(io, "  ", c.meter)
    end
    nothing
end

function find_text(corpus::Vector{HomericText}, id::AbstractString)
    matches = filter(t -> t.catalog.urn == id || t.catalog.urn * ":" == id ||
        endswith(t.catalog.urn, ":" * id), corpus)
    length(matches) == 1 || throw(ArgumentError("Unknown or ambiguous text: $id"))
    only(matches)
end

"""Select lines from a TOML selection file, preserving source order within each text."""
function select_lines(corpus::Vector{HomericText}, selection::AbstractString)
    d = TOML.parsefile(selection)
    result = Tuple{HomericText,Vector{Line}}[]
    requested = Dict{String,Set{String}}()
    for entry in d["select"]
        t = find_text(corpus, entry["text"])
        refs = get!(() -> Set{String}(), requested, t.catalog.urn)
        for ref in get(entry, "lines", String[])
            get_line(t, String(ref))
            push!(refs, String(ref))
        end
        for range in get(entry, "ranges", Any[])
            length(range) == 2 || throw(ArgumentError("A range needs two line references"))
            a, b = String(range[1]), String(range[2])
            get_line(t, a); get_line(t, b)
            # Numeric ranges select existing lines in the same book, including suffixed lines.
            ap, bp = split(a, '.'), split(b, '.')
            (length(ap) == length(bp) && ap[1:end-1] == bp[1:end-1]) ||
                throw(ArgumentError("Range must stay within one book: $a to $b"))
            lo, hi = reference_key(ap[end]), reference_key(bp[end])
            lo <= hi || throw(ArgumentError("Reversed range: $a to $b"))
            for line in t.lines
                lp = split(line.ref, '.')
                if lp[1:end-1] == ap[1:end-1]
                    key = reference_key(lp[end])
                    lo <= key <= hi && push!(refs, line.ref)
                end
            end
        end
    end
    for t in corpus
        haskey(requested, t.catalog.urn) || continue
        refs = requested[t.catalog.urn]
        push!(result, (t, filter(l -> l.ref in refs, t.lines)))
    end
    result
end

const CLI_HELP = """
Usage:
  julia --project=. bin/homeric_meter.jl validate-corpus [--root DIR]
  julia --project=. bin/homeric_meter.jl scan --selection FILE --output DIR [--root DIR] [--weights FILE] [--timestamp ISO8601]
  julia --project=. bin/homeric_meter.jl validate-output DIR
  julia --project=. bin/homeric_meter.jl show TEXT LINE [--root DIR] [--weights FILE] [--all]

TEXT is a catalog identifier such as tlg0012.tlg001.allen.
"""

function main(args::Vector{String}=ARGS)
    isempty(args) && (print(CLI_HELP); return 0)
    command = args[1]
    command in ("help", "--help", "-h") && (print(CLI_HELP); return 0)
    options = Dict{String,String}()
    positional = String[]
    i = 2
    while i <= length(args)
        arg = args[i]
        if arg == "--all"
            options["all"] = "true"
        elseif startswith(arg, "--")
            key = arg[3:end]
            key in ("root", "selection", "output", "weights", "timestamp") || throw(ArgumentError("Unknown option $arg"))
            i < length(args) || throw(ArgumentError("Missing value for $arg"))
            options[key] = args[i+1]
            i += 1
        else
            push!(positional, arg)
        end
        i += 1
    end
    root = get(options, "root", PACKAGE_ROOT)
    if command == "validate-output"
        length(positional) == 1 || throw(ArgumentError("validate-output requires a directory"))
        dir = positional[1]
        dirs = isfile(joinpath(dir, "analysis.cex")) ? [dir] :
            sort([joinpath(dir, d) for d in readdir(dir) if isfile(joinpath(dir, d, "analysis.cex"))])
        isempty(dirs) && throw(ArgumentError("No analysis found in $dir"))
        for d in dirs
            counts = validate_output(d)
            println("$d: valid; $(counts.lines) lines, $(counts.candidates) candidates, $(counts.syllables) syllables")
        end
        return 0
    end

    corpus = read_corpus(root)
    weights = read_weights(get(options, "weights", DEFAULT_WEIGHTS))
    if command == "validate-corpus"
        for t in corpus
            println("$(t.catalog.urn): $(length(t.lines)) lines, $(sum(length(l.tokens) for l in t.lines)) tokens; license: $(license_string(t))")
            for d in t.diagnostics
                println("  $(d.severity) $(d.code): $(d.urn) $(d.message)")
            end
        end
        println("Total: $(sum(length(t.lines) for t in corpus)) lines, $(sum(length(l.tokens) for t in corpus for l in t.lines)) tokens")
    elseif command == "scan"
        haskey(options, "selection") && haskey(options, "output") || throw(ArgumentError("scan requires --selection and --output"))
        selected = select_lines(corpus, options["selection"])
        for (t, lines) in selected
            analyses = [analyze_line(t, l, weights) for l in lines]
            out = joinpath(options["output"], replace(split(t.catalog.urn, ':')[4], "." => "_"))
            write_analysis(out, t, analyses; weights=weights, timestamp=get(options, "timestamp", ""))
            counts = validate_output(out)
            scanned = count(a -> !isempty(a.candidates), analyses)
            tied = count(a -> length(best_candidates(a)) > 1, analyses)
            println("$(t.catalog.work): $(length(lines)) lines, $scanned scanned, $(length(lines)-scanned) unscanned, $tied tied, $(counts.candidates) candidates -> $out")
        end
    elseif command == "show"
        length(positional) == 2 || throw(ArgumentError("show requires TEXT and LINE"))
        t = find_text(corpus, positional[1])
        display_line(analyze_line(t, get_line(t, positional[2]), weights); all=haskey(options, "all"))
    else
        throw(ArgumentError("Unknown command $command\n$CLI_HELP"))
    end
    return 0
end
