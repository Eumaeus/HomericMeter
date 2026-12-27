#!/usr/bin/env python3
"""Compare exported Julia scans with an external checkout of epilanthanomai/hexameter.

The reference repository has no license file. It is neither included in this
repository nor required to run HomericMeter.
"""
import argparse
import collections
import csv
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def source_lines():
    result = {}
    for path in sorted((ROOT / "Texts" / "Homer").glob("*.cex")):
        block = None
        for raw in path.read_text(encoding="utf-8").splitlines():
            if raw.startswith("#!"):
                block = raw
            elif block == "#!ctsdata" and raw.strip():
                urn, text = raw.split("#", 1)
                result[urn] = text
    return result


def word_count(text):
    return sum(1 for word in text.replace("—", " ").split() if any(c.isalpha() for c in word))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("reference", type=Path, help="external hexameter checkout")
    parser.add_argument("julia", type=Path, help="TSV written by scripts/export_scans.jl")
    parser.add_argument("--output", type=Path, help="write a JSON comparison report")
    args = parser.parse_args()

    sys.dont_write_bytecode = True
    sys.path.insert(0, str(args.reference.resolve()))
    import scan
    import hexameter

    sources = source_lines()
    with args.julia.open(encoding="utf-8") as f:
        rows = list(csv.DictReader(f, delimiter="\t"))

    counts = collections.Counter()
    differences = []
    unexpected = []
    for row in rows:
        urn = row["urn"]
        text = sources[urn]
        preliminary = scan._local_metrical_analysis(text)
        ref_preliminary = "".join(item[1] for item in preliminary)
        ref_paths = hexameter.normalize(ref_preliminary)
        julia_paths = []
        if row["paths"]:
            for item in row["paths"].split(";"):
                cost, scansion = item.split("=", 1)
                julia_paths.append((int(cost), scansion))

        ref_set = set(ref_paths)
        julia_set = set(julia_paths)
        ref_best_cost = min((c for c, _ in ref_paths), default=None)
        julia_best_cost = min((c for c, _ in julia_paths), default=None)
        ref_best = {s for c, s in ref_paths if c == ref_best_cost}
        julia_best = {s for c, s in julia_paths if c == julia_best_cost}

        counts["lines"] += 1
        counts["reference_paths"] += len(ref_paths)
        counts["julia_candidates"] += len(julia_paths)
        counts["scanned"] += bool(julia_paths)
        counts["preliminary_equal"] += ref_preliminary == row["preliminary"]
        best_equal = ref_best_cost == julia_best_cost and ref_best == julia_best
        counts["best_equal"] += best_equal

        # Every Julia candidate should correspond to a reference path. Reference
        # paths absent from Julia should repeat a retained scansion at higher cost.
        extra = julia_set - ref_set
        missing = ref_set - julia_set
        julia_minimum = {}
        for cost, scansion in julia_paths:
            julia_minimum[scansion] = min(cost, julia_minimum.get(scansion, cost))
        explained_missing = all(
            s in julia_minimum and c > julia_minimum[s] for c, s in missing
        )
        counts["identical_path_sets"] += ref_set == julia_set
        counts["omitted_redundant_reference_paths"] += len(missing)

        ref_caesurae = set()
        normalized_caesurae = set()
        punctuation_at_second_half = False
        total_words = word_count(text)
        for scansion, parts in scan.analyze_line(text):
            if len(parts) == 1:
                ref_caesurae.add(scansion + "@none")
                normalized_caesurae.add(scansion + "@none")
            else:
                index = word_count(parts[0])
                ref_caesurae.add(scansion + "@" + str(index))
                # The reference can treat trailing punctuation as a caesura.
                normalized_caesurae.add(scansion + ("@none" if index == total_words else "@" + str(index)))
                second = parts[1].lstrip()
                if second and not second[0].isalpha():
                    punctuation_at_second_half = True
        julia_caesurae = set(filter(None, row["caesurae"].split(";")))
        caesura_equal = normalized_caesurae == julia_caesurae
        counts["caesura_equal"] += caesura_equal
        counts["caesura_equal_before_ignoring_trailing_punctuation"] += ref_caesurae == julia_caesurae
        trailing_caesura = ref_caesurae != normalized_caesurae
        counts["reference_caesura_at_trailing_punctuation"] += trailing_caesura
        counts["reference_second_half_starts_with_punctuation"] += punctuation_at_second_half

        problems = []
        if ref_preliminary != row["preliminary"]:
            problems.append("preliminary quantities differ")
        if not best_equal:
            problems.append("lowest-cost scans differ")
        if extra:
            problems.append("Julia produced paths absent from the reference")
        if not explained_missing:
            problems.append("reference scansion missing from Julia")
        dash_difference = False
        if not caesura_equal:
            # A dash without surrounding spaces separates word tokens, but the
            # reference recognizes only spaces as word boundaries.
            if "—" in text:
                dash_difference = True
                counts["caesura_differs_at_em_dash"] += 1
            else:
                problems.append("primary caesura differs")

        if problems or missing or punctuation_at_second_half or dash_difference or trailing_caesura:
            entry = {
                "urn": urn,
                "text": text.strip(),
                "omitted_redundant_reference_paths": [
                    {"cost": c, "scansion": s} for c, s in sorted(missing)
                ],
                "reference_second_half_starts_with_punctuation": punctuation_at_second_half,
                "reference_caesura_at_trailing_punctuation": trailing_caesura,
                "unexpected": problems,
            }
            if dash_difference:
                entry["caesura_differs_at_em_dash"] = True
            if not caesura_equal:
                entry["reference_caesurae"] = sorted(ref_caesurae)
                entry["julia_caesurae"] = sorted(julia_caesurae)
            differences.append(entry)
        if problems:
            unexpected.append(urn)

    revision = None
    try:
        revision = subprocess.check_output(
            ["git", "-C", str(args.reference), "rev-parse", "HEAD"],
            text=True, stderr=subprocess.DEVNULL,
        ).strip()
    except (OSError, subprocess.CalledProcessError):
        pass

    report = {
        "reference_repository": "https://github.com/epilanthanomai/hexameter",
        "reference_revision": revision,
        "counts": dict(counts),
        "unexpected_lines": len(unexpected),
        "differences": differences,
    }
    if args.output:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps({k: v for k, v in report.items() if k != "differences"}, ensure_ascii=False, indent=2))
    for entry in differences:
        if entry["unexpected"]:
            print(json.dumps(entry, ensure_ascii=False))
    return 1 if unexpected else 0


if __name__ == "__main__":
    sys.exit(main())
