const RULES_VERSION = "baseline-1"
const DEFAULT_WEIGHTS = joinpath(dirname(@__DIR__), "config", "weights.toml")

struct Weights
    version::String
    correption::Int
    synizesis::Int
    fifth_foot_spondee::Int
    forced_lengthening::Int
end

function Weights(; version="baseline-weights-1", correption=1, synizesis=1, fifth_foot_spondee=1, forced_lengthening=15)
    w = Weights(String(version), correption, synizesis, fifth_foot_spondee, forced_lengthening)
    all(x -> x >= 0, (w.correption, w.synizesis, w.fifth_foot_spondee, w.forced_lengthening)) ||
        throw(ArgumentError("Scansion costs must be nonnegative"))
    w
end

function read_weights(path::AbstractString=DEFAULT_WEIGHTS)
    d = TOML.parsefile(path)
    c = d["costs"]
    expected = Set(["correption", "synizesis", "fifth_foot_spondee", "forced_lengthening"])
    Set(keys(c)) == expected || throw(ArgumentError("$path: expected cost entries $(join(sort(collect(expected)), ", "))"))
    all(v -> v isa Integer, values(c)) || throw(ArgumentError("$path: costs must be integers"))
    Weights(; version=d["version"], (Symbol(k) => v for (k, v) in c)...)
end

const DIPHTHONGS = Set(["αι", "αυ", "ει", "ευ", "ηυ", "οι", "ου", "υι"])

struct Nucleus
    letters::Vector{Letter}
    natural::Symbol
    positional::Bool
    kind::Symbol
end

struct PreparedLine
    letters::Vector{Letter}
    nuclei::Vector{Nucleus}
    nucleus_of::Vector{Int}  # for each letter, nucleus index or 0 for a consonant
end

function line_letters(line::Line)
    out = Letter[]
    for (i, tok) in enumerate(line.tokens)
        tok.kind == :word && append!(out, token_letters(tok.text, i))
    end
    out
end

function positional_length(letters::Vector{Letter}, after::Int)
    count = 0
    for j in after:length(letters)
        c = letters[j].base
        c in VOWELS && return false
        if c in ('ζ', 'ξ', 'ψ')
            count += 2
        elseif count > 0 && c == 'ρ'
            # A following rho does not necessarily make the preceding syllable long.
            continue
        else
            count += 1
        end
        count >= 2 && return true
    end
    false
end

function prepare_line(line::Line)
    letters = line_letters(line)
    groups = Vector{Vector{Int}}()
    i = 1
    while i <= length(letters)
        l = letters[i]
        if is_vowel(l)
            g = [i]
            if i < length(letters)
                n = letters[i+1]
                if is_vowel(n) && n.token == l.token && length(l.text) == 1 &&
                   !occursin('\u0308', n.text) && String([l.base, n.base]) in DIPHTHONGS
                    push!(g, i + 1)
                    i += 1
                end
            end
            push!(groups, g)
        end
        i += 1
    end

    mapping = zeros(Int, length(letters))
    nuclei = Nucleus[]
    for (k, g) in enumerate(groups)
        for j in g
            mapping[j] = k
        end
        ls = letters[g]
        spelling = join(string(l.base) for l in ls)
        natural = if length(ls) > 1 || any(l -> occursin('\u0342', l.text), ls)
            :long
        elseif spelling in ("ε", "ο")
            :short
        elseif spelling in ("η", "ω")
            :long
        else
            :indeterminate
        end
        lastpos = g[end]
        positional = positional_length(letters, lastpos + 1)
        kind = positional ? :long : natural
        if lastpos < length(letters) && is_vowel(letters[lastpos+1])
            next = letters[lastpos+1]
            if next.token != letters[lastpos].token
                kind == :long && (kind = :long_correption)
                kind == :indeterminate && (kind = :indeterminate_correption)
            elseif length(ls) == 1 && ls[1].text in ("ε", "ε\u0301")
                kind = :synizesis
            end
        end
        push!(nuclei, Nucleus(ls, natural, positional, kind))
    end
    PreparedLine(letters, nuclei, mapping)
end

struct Step
    first::Int
    last::Int
    quantity::Symbol
    foot::Int
    position::Int
    synizesis::Bool
    correption::Bool
    forced::Bool
    costs::Vector{Pair{Symbol,Int}}
end

struct ScanPath
    steps::Vector{Step}
    cost::Int
    components::Dict{Symbol,Int}
end

struct ScanResult
    prepared::PreparedLine
    paths::Vector{ScanPath}
    reason::String
end

function step_options(p::PreparedLine, i::Int, foot::Int, position::Int, w::Weights)
    ns = p.nuclei
    n = ns[i]
    k = n.kind
    options = Step[]
    final = foot == 6 && position == 2
    fifth_second = foot == 5 && position == 2

    function add(quantity, count, costs; syn=false, corr=false, forced=false)
        cs = Vector{Pair{Symbol,Int}}(costs)
        fifth_second && quantity == :long && push!(cs, :fifth_foot_spondee => w.fifth_foot_spondee)
        push!(options, Step(i, i + count - 1, quantity, foot, position, syn, corr, forced, cs))
    end

    can_fuse = k == :synizesis && i < length(ns)
    if final
        add(:long, 1, Pair{Symbol,Int}[])
        can_fuse && add(:long, 2, [:synizesis => w.synizesis]; syn=true)
    elseif position in (1, 2)
        # The first syllable of every foot and the second syllable of a spondee are long.
        if k in (:long, :indeterminate, :long_correption, :indeterminate_correption)
            add(:long, 1, Pair{Symbol,Int}[])
        elseif k in (:short, :synizesis)
            add(:long, 1, [:forced_lengthening => w.forced_lengthening]; forced=true)
        end
        can_fuse && add(:long, 2, [:synizesis => w.synizesis]; syn=true)
    end
    if position in (2, 3) && foot < 6
        if k in (:short, :indeterminate, :indeterminate_correption, :synizesis)
            add(:short, 1, Pair{Symbol,Int}[])
        elseif k == :long_correption
            add(:short, 1, [:correption => w.correption]; corr=true)
        end
        if can_fuse && ns[i+1].kind in (:long_correption, :indeterminate_correption)
            add(:short, 2, [:synizesis => w.synizesis, :correption => w.correption]; syn=true, corr=true)
        end
    end
    options
end

"""Enumerate weighted scansions. Position 1 begins a foot, position 2 follows its first long,
and position 3 is the final short of a dactyl."""
function scan_prepared(p::PreparedLine, w::Weights=Weights())
    ns = p.nuclei
    isempty(ns) && return ScanResult(p, ScanPath[], "no_vowels")
    paths = ScanPath[]
    seen = Set{Vector{Tuple}}()
    current = Step[]

    function visit(i::Int, foot::Int, position::Int)
        if i > length(ns)
            if foot == 7
                steps = copy(current)
                key = [(s.first, s.last, s.quantity, s.foot, s.position, s.synizesis, s.correption, s.forced) for s in steps]
                if !(key in seen)
                    push!(seen, key)
                    components = Dict{Symbol,Int}(k => 0 for k in (:correption, :synizesis, :fifth_foot_spondee, :forced_lengthening))
                    for s in steps, (name, cost) in s.costs
                        components[name] += cost
                    end
                    push!(paths, ScanPath(steps, sum(values(components)), components))
                end
            end
            return
        end
        foot > 6 && return
        for s in step_options(p, i, foot, position, w)
            nextfoot, nextpos = foot, position
            if position == 1
                nextpos = 2
            elseif position == 2 && s.quantity == :short
                nextpos = 3
            else
                nextfoot, nextpos = foot + 1, 1
            end
            remaining = length(ns) - s.last
            # Each remaining syllable consumes one or two nuclei; a hexameter has 12–17 syllables.
            used = length(current) + 1
            slots_left_max = 17 - used
            remaining <= 2 * slots_left_max || continue
            push!(current, s)
            visit(s.last + 1, nextfoot, nextpos)
            pop!(current)
        end
    end

    length(ns) <= 34 && visit(1, 1, 1)
    sort!(paths; by=p -> p.cost, alg=MergeSort)
    ScanResult(p, paths, isempty(paths) ? "no_valid_hexameter" : "")
end

scan_line(line::Line, w::Weights=Weights()) = scan_prepared(prepare_line(line), w)
