const STOPS = Set("πβφτδθκγχ")

function permissible_onset(cs::AbstractVector{Char})
    n = length(cs)
    n == 1 && return true
    n == 0 && return false
    s = String(cs)
    if n == 2
        a, b = cs[1], cs[2]
        a in STOPS && b == 'ρ' && return true
        a in ('π', 'β', 'φ', 'κ', 'γ', 'χ', 'τ', 'θ') && b == 'λ' && return true
        return s in ("κν", "χν", "γν", "πν", "μν", "σπ", "στ", "σκ", "σφ", "σθ", "σχ", "σμ",
                     "πτ", "κτ", "φθ", "χθ", "βδ")
    elseif n == 3
        return s in ("στρ", "σπρ", "σκρ", "σπλ", "σκλ", "σφρ")
    end
    false
end

"""Assign every letter to a metrical syllable. A single intervocalic consonant starts the
following syllable, even across words. Clusters give the following syllable their longest
permissible Greek onset."""
function syllabify(p::PreparedLine, path::ScanPath)
    nucleus_step = zeros(Int, length(p.nuclei))
    for (s, step) in enumerate(path.steps)
        for k in step.first:step.last
            nucleus_step[k] = s
        end
    end
    syllables = [Letter[] for _ in path.steps]
    letters = p.letters
    i = 1
    previous = 0
    while i <= length(letters)
        k = p.nucleus_of[i]
        if k != 0
            previous = nucleus_step[k]
            push!(syllables[previous], letters[i])
            i += 1
        else
            j = i
            while j < length(letters) && p.nucleus_of[j+1] == 0
                j += 1
            end
            cluster = letters[i:j]
            if previous == 0
                append!(syllables[1], cluster)
            elseif j == length(letters)
                append!(syllables[previous], cluster)
            else
                following = nucleus_step[p.nucleus_of[j+1]]
                chars = [l.base for l in cluster]
                onset = 1
                for size in 2:min(3, length(chars))
                    permissible_onset(chars[end-size+1:end]) && (onset = size)
                end
                cut = length(cluster) - onset
                append!(syllables[previous], cluster[1:cut])
                append!(syllables[following], cluster[cut+1:end])
            end
            i = j + 1
        end
    end
    syllables
end

struct Alignment
    token::String
    start::Int
    stop::Int
    role::Symbol
    text::String
end

struct Syllable
    urn::String
    quantity_urn::String
    foot_urn::String
    foot::Int
    position::Int
    text::String
    letters::Vector{Letter}
    underlying::Symbol
    realized::Symbol
    cause::Symbol
    final::Bool
    alignments::Vector{Alignment}
end

struct Boundary
    after::Int
    left::String
    right::String
    kind::Symbol
    primary::Bool
    within_syllable::Bool
end

struct Phenomenon
    kind::Symbol
    status::Symbol       # used, possible, observed, proposed
    subtype::Symbol
    tokens::Vector{String}
    syllables::Vector{Int}
    rule::String
    explanation::String
end

struct HalfLine
    urn::String
    first::Int
    last::Int
    text::String
end

struct Candidate
    id::String
    urn::String
    path::ScanPath
    syllables::Vector{Syllable}
    feet::Vector{Pair{String,String}}
    halves::Vector{HalfLine}
    boundaries::Vector{Boundary}
    phenomena::Vector{Phenomenon}
    meter::String
end

struct LineAnalysis
    line::Line
    candidates::Vector{Candidate}
    reason::String
end

derived_urn(t::HomericText, layer::AbstractString, ref::AbstractString) = "$(t.catalog.urn).$layer:$ref"

quantity_symbol(q::Symbol) = q == :long ? "—" : q == :short ? "˘" : "?"

function cts_range(a::AbstractString, b::AbstractString)
    a == b && return String(a)
    base, _ = split_cts(a)
    other, ending = split_cts(b)
    base == other || throw(ArgumentError("Range endpoints belong to different texts"))
    "$a-$ending"
end

function syllable_alignments(line::Line, p::PreparedLine, letters::Vector{Letter})
    out = Alignment[]
    for l in letters
        role = is_vowel(l) ? :nucleus : :consonant
        tok = line.tokens[l.token].urn
        if !isempty(out) && out[end].token == tok && out[end].role == role && out[end].stop + 1 == l.start
            prev = out[end]
            out[end] = Alignment(tok, prev.start, l.stop, role, prev.text * l.text)
        else
            push!(out, Alignment(tok, l.start, l.stop, role, l.text))
        end
    end
    out
end

function quantity_details(p::PreparedLine, s::Step, final::Bool)
    n = p.nuclei[s.last]
    underlying = n.natural
    if s.synizesis
        # The fused unit is treated as long before any correption.
        underlying = :long
    end
    cause = if final
        :final_position
    elseif s.forced
        :exceptional
    elseif s.correption
        :correption
    elseif s.synizesis
        :synizesis
    elseif s.quantity == :short
        :short
    elseif n.natural == :long
        :natural
    elseif n.positional
        :positional
    else
        :indeterminate
    end
    underlying, cause
end

# Words that commonly preserve evidence of an initial digamma in Homeric verse.
# Matching is only a proposed explanation; the list is intentionally limited.
const DIGAMMA_STEMS = [
    ("ανακ", "ϝάναξ"), ("αναξ", "ϝάναξ"), ("αναϲ", "ϝάναξ"),
    ("αϲτυ", "ϝάστυ"), ("αϲτε", "ϝάστυ"),
    ("εργ", "ϝέργον"), ("εποϲ", "ϝέπος"), ("επε", "ϝέπος"),
    ("οικ", "ϝοῖκος"), ("οινο", "ϝοῖνος"),
    ("ιϲο", "ϝῖσος"), ("εκαϲτ", "ϝέκαστος"),
    ("ιδε", "ϝιδεῖν"), ("οιδα", "ϝοῖδα"),
    ("οι", "ϝοι"), ("εο", "ϝεο"),
]

function digamma_evidence(text::AbstractString)
    key = metrical_spelling(text)
    # Restrict short pronoun forms to exact matches.
    for (stem, evidence) in DIGAMMA_STEMS
        if stem in ("οι", "εο")
            key == stem && return evidence
        elseif startswith(key, stem)
            return evidence
        end
    end
    nothing
end

function derive_candidate(t::HomericText, line::Line, p::PreparedLine, path::ScanPath, number::Int)
    id = "a$number"
    prefix = "$(line.ref).$id"
    groups = syllabify(p, path)
    syllables = Syllable[]
    nucleus_syllable = zeros(Int, length(p.nuclei))

    for (i, s) in enumerate(path.steps)
        ref = "$prefix.foot$(s.foot).syl$(s.position)"
        final = i == length(path.steps)
        underlying, cause = quantity_details(p, s, final)
        text = join((metrical_spelling(l.text) for l in groups[i]), "")
        push!(syllables, Syllable(
            derived_urn(t, "syll", ref), derived_urn(t, "quant", ref),
            derived_urn(t, "syll", "$prefix.foot$(s.foot)"),
            s.foot, s.position, text, groups[i], underlying, s.quantity, cause, final,
            syllable_alignments(line, p, groups[i])))
        for k in s.first:s.last
            nucleus_syllable[k] = i
        end
    end

    feet = Pair{String,String}[]
    for f in 1:6
        push!(feet, derived_urn(t, "feet", "$prefix.foot$f") => join(s.text for s in syllables if s.foot == f))
    end

    # Locate each word boundary after the most recent vowel nucleus.
    token_last_nucleus = zeros(Int, length(line.tokens))
    token_first_nucleus = zeros(Int, length(line.tokens))
    for (k, n) in enumerate(p.nuclei)
        ti = n.letters[1].token
        token_first_nucleus[ti] == 0 && (token_first_nucleus[ti] = k)
        token_last_nucleus[ti] = k
    end
    token_syllables = [Int[] for _ in line.tokens]
    for (i, s) in enumerate(syllables), l in s.letters
        i in token_syllables[l.token] || push!(token_syllables[l.token], i)
    end

    words = findall(tok -> tok.kind == :word, line.tokens)
    boundaries = Boundary[]
    primary = 0
    latest = 0
    for w in 1:length(words)-1
        left, right = words[w], words[w+1]
        token_last_nucleus[left] > 0 && (latest = token_last_nucleus[left])
        latest == 0 && continue
        si = nucleus_syllable[latest]
        # Trailing consonant-only words after the final nucleus do not create an internal break.
        si == length(syllables) && continue
        s = syllables[si]
        end_of_foot = syllables[si+1].foot != s.foot
        kind = end_of_foot ? :metrical_diaeresis : :caesura
        is_primary = primary == 0 && kind == :caesura && s.foot >= 3
        is_primary && (primary = length(boundaries) + 1)
        # Determine whether the written syllable boundary differs from the word boundary.
        crosses = any(l -> l.token <= left, syllables[si+1].letters) ||
                  any(l -> l.token >= right, syllables[si].letters)
        push!(boundaries, Boundary(si, line.tokens[left].urn, line.tokens[right].urn, kind, is_primary, crosses))
    end

    halves = HalfLine[]
    if primary == 0
        push!(halves, HalfLine(derived_urn(t, "half", "$prefix.half1"), 1, length(syllables), join(s.text for s in syllables)))
    else
        cut = boundaries[primary].after
        push!(halves, HalfLine(derived_urn(t, "half", "$prefix.half1"), 1, cut, join(s.text for s in syllables[1:cut])))
        push!(halves, HalfLine(derived_urn(t, "half", "$prefix.half2"), cut + 1, length(syllables), join(s.text for s in syllables[cut+1:end])))
    end

    meter_feet = String[]
    for f in 1:6
        io = IOBuffer()
        ids = findall(s -> s.foot == f, syllables)
        for (j, i) in enumerate(ids)
            j > 1 && print(io, " ")
            print(io, quantity_symbol(syllables[i].realized))
            if primary != 0 && boundaries[primary].after == i
                print(io, " :")
            end
        end
        push!(meter_feet, String(take!(io)))
    end

    phenomena = collect_phenomena(line, p, path, syllables, nucleus_syllable, token_syllables, words)
    Candidate(id, derived_urn(t, "meter", prefix), path, syllables, feet, halves, boundaries, phenomena, join(meter_feet, " | "))
end

function collect_phenomena(line::Line, p::PreparedLine, path::ScanPath, syllables::Vector{Syllable},
                           nucleus_syllable::Vector{Int}, token_syllables::Vector{Vector{Int}}, words::Vector{Int})
    out = Phenomenon[]
    add(kind, status, subtype, tokens, syls, rule, explanation="") =
        push!(out, Phenomenon(kind, status, subtype, String.(tokens), Int.(unique(syls)), rule, explanation))
    tok(n::Nucleus) = line.tokens[n.letters[1].token].urn

    for (i, s) in enumerate(path.steps)
        n = p.nuclei[s.first]
        lastn = p.nuclei[s.last]
        if s.synizesis
            add(:synizesis, :used, :within_word, [tok(n)], [i], "epsilon_synizesis",
                "Two adjacent vowel nuclei within one word form one metrical syllable.")
        elseif n.kind == :synizesis
            next = n === lastn && s.first < length(p.nuclei) ? nucleus_syllable[s.first+1] : i
            add(:synizesis, :possible, :within_word, [tok(n)], [i, next], "epsilon_synizesis",
                "The epsilon could combine with the following vowel; this candidate keeps them separate.")
        end

        if s.correption
            add(:correption, :used, s.synizesis ? :with_synizesis : :final_vowel,
                [tok(lastn)], [i], "final_vowel_before_vowel",
                "The final vowel or diphthong is shortened before the next word's initial vowel.")
        elseif lastn.kind == :long_correption
            add(:correption, :possible, :final_vowel, [tok(lastn)], [i], "final_vowel_before_vowel",
                "Correption was possible; this candidate retains a long syllable.")
        end

        syl = syllables[i]
        if s.forced
            add(:exceptional_lengthening, :used, :short_as_long, [tok(n)], [i], "short_in_long_position",
                "A short syllable occupies a long metrical position.")
        elseif s.quantity == :long && !s.synizesis && n.natural != :long && n.positional
            add(:positional_lengthening, :used, :following_consonants, [tok(n)], [i], "following_consonant_count",
                "Following consonants make the syllable long.")
        end
    end

    for w in 1:length(words)
        ti = words[w]
        word = line.tokens[ti]
        ls = token_letters(word.text, ti)
        if w < length(words)
            tj = words[w+1]
            following = line.tokens[tj]
            rs = token_letters(following.text, tj)
            if is_vowel(ls[end]) && is_vowel(rs[1])
                leftk = findlast(n -> n.letters[end].token == ti, p.nuclei)
                rightk = findfirst(n -> n.letters[1].token == tj, p.nuclei)
                li, ri = nucleus_syllable[leftk], nucleus_syllable[rightk]
                corrected = path.steps[li].correption && path.steps[li].last == leftk
                add(:hiatus, :observed, corrected ? :with_correption : :without_correption,
                    [word.urn, following.urn], [li, ri], "adjacent_word_vowels",
                    "A word ending in a vowel is followed by a word beginning in a vowel.")
                evidence = digamma_evidence(following.text)
                if !isnothing(evidence) && !corrected
                    add(:possible_digamma, :proposed, :hiatus, [word.urn, following.urn], [li, ri],
                        "digamma_word_list", "The following word may originally have begun with digamma ($evidence).")
                end
            end
            # A forced lengthening at the end of a word may be explained by a lost digamma.
            if !isempty(ls)
                endk = findlast(n -> n.letters[end].token == ti, p.nuclei)
                if !isnothing(endk)
                    ei = nucleus_syllable[endk]
                    if path.steps[ei].forced && path.steps[ei].last == endk
                        evidence = digamma_evidence(following.text)
                        if !isnothing(evidence)
                            add(:possible_digamma, :proposed, :exceptional_lengthening,
                                [word.urn, following.urn], [ei], "digamma_word_list",
                                "The following word may originally have begun with digamma ($evidence).")
                        end
                    end
                end
            end
        end

        normalized = Unicode.normalize(word.text, :NFC)
        chars = collect(strip(normalized))
        if !isempty(chars) && chars[end] in APOSTROPHES
            nexttokens = w < length(words) ? [line.tokens[words[w+1]].urn] : String[]
            add(:elision, :observed, :final_apostrophe, [word.urn, nexttokens...], token_syllables[ti],
                "word_final_apostrophe", "An apostrophe marks an omitted final vowel.")
        elseif !isempty(chars) && chars[1] in APOSTROPHES
            add(:elision, :observed, :initial_apostrophe, [word.urn], token_syllables[ti],
                "word_initial_apostrophe", "An apostrophe marks an omitted initial vowel.")
        end

        for (j, l) in enumerate(ls)
            j == 1 && continue
            initial_diphthong = j == 2 && is_vowel(ls[1]) && is_vowel(l) &&
                                String([ls[1].base, l.base]) in DIPHTHONGS
            initial_diphthong && continue
            if is_vowel(l) && (occursin('\u0313', l.text))
                affected = [i for (i, s) in enumerate(syllables) if l in s.letters]
                add(:crasis, :observed, :internal_coronis, [word.urn], affected, "internal_coronis",
                    "An internal smooth breathing marks a contraction across original word or prefix boundaries.")
            end
        end
    end
    out
end

function analyze_line(t::HomericText, line::Line, w::Weights=Weights())
    result = scan_line(line, w)
    candidates = [derive_candidate(t, line, result.prepared, path, i) for (i, path) in enumerate(result.paths)]
    LineAnalysis(line, candidates, result.reason)
end

best_candidates(a::LineAnalysis) = isempty(a.candidates) ? Candidate[] :
    filter(c -> c.path.cost == a.candidates[1].path.cost, a.candidates)
