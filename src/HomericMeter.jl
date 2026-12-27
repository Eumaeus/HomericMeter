module HomericMeter

using Unicode, SHA, TOML
using CitableBase, CitableText, CitableCorpus, CiteEXchange

include("normalization.jl")
include("corpus.jl")
include("scanner.jl")
include("analysis.jl")
include("output.jl")
include("validation.jl")
include("cli.jl")

export read_corpus, pair_text, get_line, read_weights, Weights
export scan_line, analyze_line, best_candidates, write_analysis, validate_output
export metrical_spelling, exact_key, normalized_key, display_line

end
