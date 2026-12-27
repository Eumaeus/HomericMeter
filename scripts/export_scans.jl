# Export scans as tab-separated data for comparison with an external reference scanner.
# Usage: julia --project=. scripts/export_scans.jl OUTPUT.tsv [--all]

using HomericMeter
const HM = HomericMeter

length(ARGS) >= 1 || error("Usage: export_scans.jl OUTPUT.tsv [--all]")
root = HM.PACKAGE_ROOT
corpus = read_corpus(root)
selected = length(ARGS) >= 2 && ARGS[2] == "--all" ?
    [(t, t.lines) for t in corpus] : HM.select_lines(corpus, joinpath(root, "config", "pilot.toml"))

function encoded_scan(c)
    out = IOBuffer()
    for (i, s) in enumerate(c.path.steps)
        s.synizesis && print(out, '.')
        print(out, s.quantity == :long ? '+' : '-')
        if i < length(c.path.steps) && c.path.steps[i+1].foot != s.foot
            print(out, '|')
        end
    end
    String(take!(out))
end

const CODES = Dict(:long => "+", :short => "-", :indeterminate => "?",
    :long_correption => "C", :indeterminate_correption => "c", :synizesis => ",")

open(ARGS[1], "w") do io
    println(io, "urn\tpreliminary\tpaths\tbest\tcaesurae")
    for (t, lines) in selected, line in lines
        a = analyze_line(t, line)
        p = HM.prepare_line(line)
        preliminary = join((CODES[n.kind] for n in p.nuclei), "")
        paths = join(("$(c.path.cost)=$(encoded_scan(c))" for c in a.candidates), ';')
        best = best_candidates(a)
        besttext = join(unique(encoded_scan(c) for c in best), ';')
        caesurae = String[]
        for c in best
            b = findfirst(x -> x.primary, c.boundaries)
            if isnothing(b)
                push!(caesurae, encoded_scan(c) * "@none")
            else
                boundary = c.boundaries[b]
                words = filter(tok -> tok.kind == :word, line.tokens)
                index = findfirst(tok -> tok.urn == boundary.left, words)
                push!(caesurae, encoded_scan(c) * "@" * string(index))
            end
        end
        println(io, join([line.urn, preliminary, paths, besttext, join(unique(caesurae), ';')], '\t'))
    end
end
