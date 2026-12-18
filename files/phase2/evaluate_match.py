"""Compare saved OSRM Match responses against the app's recorded GPS distance."""

import argparse
import json
import math
import statistics
from pathlib import Path


def nonnegative(value):
    if type(value) not in (float, int) or not math.isfinite(value) or value < 0:
        raise ValueError("Expected a finite nonnegative number")
    return value


def candidate(section, minimum_confidence, maximum_ratio):
    gps = nonnegative(section["gpsDistanceMetres"])
    count = section["fixCount"]
    if type(count) is not int or count < 0:
        raise ValueError("Expected a nonnegative integer fix count")
    if count < 2 or gps == 0:
        return None, "no moving section"
    response = section.get("match")
    if not response or response.get("code") != "Ok":
        return None, "no match"
    matchings = response.get("matchings", [])
    if len(matchings) != 1:
        return None, "split match"
    points = response.get("tracepoints", [])
    if len(points) != count or any(not isinstance(point, dict) for point in points):
        return None, "unmatched fixes"
    if any(point.get("alternatives_count") != 0 for point in points):
        return None, "ambiguous road"
    if any(
        point.get("matchings_index") != 0 or point.get("waypoint_index") != index
        for index, point in enumerate(points)
    ):
        return None, "unexpected waypoint order"
    match = matchings[0]
    confidence = nonnegative(match["confidence"])
    if not minimum_confidence <= confidence <= 1:
        return None, "low confidence"
    distance = nonnegative(match["distance"])
    if not gps / maximum_ratio <= distance <= gps * maximum_ratio:
        return None, "implausible distance"
    return distance, "matched"


def score(section, minimum_confidence, maximum_ratio):
    matched, decision = candidate(section, minimum_confidence, maximum_ratio)
    gps = section["gpsDistanceMetres"]
    chosen = gps if matched is None else matched
    reference = section.get("referenceDistanceMetres")
    gps_road = section.get("gpsOnDrivenRoad")
    matched_road = section.get("matchOnDrivenRoad")
    if any(value is not None and type(value) is not bool for value in (gps_road, matched_road)):
        raise ValueError("Expected road verdicts to be boolean or null")

    if reference is not None:
        reference = nonnegative(reference)
    return {
        "id": section["id"],
        "decision": decision,
        "graphVersion": (section.get("match") or {}).get("data_version"),
        "gpsDistanceMetres": gps,
        "candidateDistanceMetres": chosen,
        "gpsAbsoluteErrorMetres": abs(gps - reference) if reference is not None else None,
        "candidateAbsoluteErrorMetres": abs(chosen - reference) if reference is not None else None,
        "gpsOnDrivenRoad": gps_road,
        "candidateOnDrivenRoad": gps_road if matched is None else matched_road,
    }


def evaluate(dataset, minimum_confidence, maximum_ratio):
    records = [score(section, minimum_confidence, maximum_ratio) for section in dataset["sections"]]
    ids = [record["id"] for record in records]
    if not ids or len(ids) != len(set(ids)):
        raise ValueError("Provide at least one section and use unique IDs")
    distance_pairs = [row for row in records if row["gpsAbsoluteErrorMetres"] is not None]
    road_pairs = [
        row for row in records
        if row["gpsOnDrivenRoad"] is not None and row["candidateOnDrivenRoad"] is not None
    ]
    return {
        "dataset": dataset["name"],
        "synthetic": dataset["synthetic"],
        "screening": {"minimumConfidence": minimum_confidence, "maximumDistanceRatio": maximum_ratio},
        "sections": records,
        "summary": {
            "matchedSections": sum(row["decision"] == "matched" for row in records),
            "distancePairs": len(distance_pairs),
            "gpsMeanAbsoluteErrorMetres": statistics.fmean(
                row["gpsAbsoluteErrorMetres"] for row in distance_pairs
            ) if distance_pairs else None,
            "candidateMeanAbsoluteErrorMetres": statistics.fmean(
                row["candidateAbsoluteErrorMetres"] for row in distance_pairs
            ) if distance_pairs else None,
            "roadPairs": len(road_pairs),
            "roadsImproved": sum(row["candidateOnDrivenRoad"] and not row["gpsOnDrivenRoad"] for row in road_pairs),
            "roadsRegressed": sum(row["gpsOnDrivenRoad"] and not row["candidateOnDrivenRoad"] for row in road_pairs),
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("evidence", type=Path)
    parser.add_argument("--minimum-confidence", type=float, required=True)
    parser.add_argument("--maximum-distance-ratio", type=float, required=True)
    args = parser.parse_args()
    if not 0 <= args.minimum_confidence <= 1 or not math.isfinite(args.maximum_distance_ratio) or args.maximum_distance_ratio < 1:
        parser.error("Confidence must be 0–1 and the distance ratio must be finite and at least one.")
    try:
        dataset = json.loads(args.evidence.read_text(encoding="utf-8"))
        print(json.dumps(evaluate(dataset, args.minimum_confidence, args.maximum_distance_ratio), indent=2))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
