const NORMALIZATION_VERSION = "greek-nfd-lunate-1"
const VOWELS = Set("αεηιουω")
const CONSONANTS = Set("βγδζθκλμνξπρσςτφχψϝϲ")
const APOSTROPHES = Set(['\'', '’', 'ʼ', '᾽'])
const EDITORIAL_MARKS = Set(['"', '“', '”', '[', ']', '…', '†', '‡'])

sha256_file(path) = open(path, "r") do io
    bytes2hex(sha256(io))
end
sha256_string(s::AbstractString) = bytes2hex(sha256(codeunits(String(s))))

is_mark(c::Char) = Base.Unicode.category_code(c) in (Base.Unicode.UTF8PROC_CATEGORY_MN, Base.Unicode.UTF8PROC_CATEGORY_MC, Base.Unicode.UTF8PROC_CATEGORY_ME)

"""A Greek letter with its combining marks. Offsets are 1-based, inclusive code points in the NFD token."""
struct Letter
    base::Char
    text::String
    token::Int
    start::Int
    stop::Int
end

is_vowel(l::Letter) = l.base in VOWELS

function token_letters(text::AbstractString, token::Int=1)
    chars = collect(Unicode.normalize(text, :NFD))
    out = Letter[]
    i = 1
    while i <= length(chars)
        j = i
        while j < length(chars) && is_mark(chars[j+1])
            j += 1
        end
        raw = String(chars[i:j])
        lowered = lowercase(string(chars[i]))
        base = first(lowered)
        if base in VOWELS || base in CONSONANTS
            marks = String(chars[i+1:j])
            push!(out, Letter(base, string(base) * marks, token, i, j))
        end
        i = j + 1
    end
    out
end

"""Lowercase metrical spelling without diacritics or punctuation, using lunate sigma."""
function metrical_spelling(text::AbstractString)
    io = IOBuffer()
    for c in Unicode.normalize(text, :NFD)
        is_mark(c) && continue
        l = lowercase(c)
        if l == 'σ' || l == 'ς' || l == 'ϲ'
            print(io, 'ϲ')
        elseif l in VOWELS || l in CONSONANTS
            print(io, l)
        end
    end
    String(take!(io))
end

exact_key(text::AbstractString) = Unicode.normalize(text, :NFC)
normalized_key(text::AbstractString) = metrical_spelling(text)

function comparison_text(text::AbstractString)
    s = Unicode.normalize(text, :NFC)
    s = replace(s, "’" => "'", "…" => "...")
    String([c for c in s if !isspace(c)])
end

function classify_token(text::AbstractString)
    nfd = Unicode.normalize(text, :NFD)
    has_greek = false
    editorial = false
    for c in nfd
        is_mark(c) && continue
        l = lowercase(c)
        if l in VOWELS || l in CONSONANTS
            has_greek = true
        elseif isletter(c) || isnumeric(c)
            return :unsupported
        elseif c in EDITORIAL_MARKS
            editorial = true
        end
    end
    has_greek && return :word
    editorial && return :editorial
    :punctuation
end
