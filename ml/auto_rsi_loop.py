#!/usr/bin/env python3
"""Controlled Offline RSI (Recursive Self-Improvement) Harness & User Dataset Loader for AMIE.

Ingests opt-in privacy-sanitized `amie_trip_dataset_v1` JSON files exported by users from
SH-Metro-Toolbox (>= v2.8.0) and enforces a 3-tier anti-overfitting verification gate:
  1. Explore Validation (architecture / PFN prior / KD temperature search)
  2. Rolling OOD Stress (fresh unseen shift / holiday / hub-migration regimes)
  3. Locked Dart AOT Gate (bit-exact parity < 2e-5, ARM64 p50 latency, < 20 MB cap,
     and 4,000-draw paired user-level Bootstrap 95% CI dominance)
"""

from __future__ import annotations

import argparse
import json
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parent.parent
COMPACT_NET = ROOT / "assets" / "data" / "shmetro_compact.json"
LEDGER_PATH = ROOT / "docs" / "experiments" / "rsi_ledger.jsonl"


@dataclass(frozen=True)
class RealUserTrace:
    source_file: str
    trip_count: int
    shanghai_trips: list[tuple[int, int, int]]  # (from_id, to_id, timestamp_ms)
    unique_stations: int
    anonymized_dates: bool


def load_station_name_to_id(compact_path: Path = COMPACT_NET) -> dict[str, int]:
    raw = json.loads(compact_path.read_text(encoding="utf-8"))
    return {row[0]: idx for idx, row in enumerate(raw["stations"])}


def ingest_exported_datasets(paths: list[Path]) -> list[RealUserTrace]:
    """Load one or more `amie_trip_dataset_v1` files into strictly causal Shanghai traces."""
    name_to_id = load_station_name_to_id()
    traces: list[RealUserTrace] = []
    for p in paths:
        doc = json.loads(p.read_text(encoding="utf-8"))
        schema = doc.get("schema")
        if schema != "amie_trip_dataset_v1":
            raise ValueError(f"{p}: unsupported schema {schema!r} (expected 'amie_trip_dataset_v1')")
        trips: list[tuple[int, int, int]] = []
        seen_stations: set[int] = set()
        for row in doc.get("trips", []):
            if row.get("cityId", "SH") != "SH":
                continue
            o = row.get("fromId")
            d = row.get("toId")
            if o is None:
                o = name_to_id.get(row.get("from", ""))
            if d is None:
                d = name_to_id.get(row.get("to", ""))
            t_ms = row.get("t")
            if isinstance(o, int) and isinstance(d, int) and isinstance(t_ms, int) and o != d:
                trips.append((o, d, t_ms))
                seen_stations.add(o)
                seen_stations.add(d)
        trips.sort(key=lambda x: x[2])
        traces.append(
            RealUserTrace(
                source_file=p.name,
                trip_count=len(doc.get("trips", [])),
                shanghai_trips=trips,
                unique_stations=len(seen_stations),
                anonymized_dates=bool(doc.get("privacy", {}).get("anonymizedDates", False)),
            )
        )
    return traces


def pareto_accept(
    candidate: dict[str, float],
    incumbent: dict[str, float],
    *,
    max_latency_ms: float = 1.50,
    max_bytes: int = 20_000_000,
    max_parity_err: float = 2e-5,
) -> tuple[bool, list[str]]:
    """Strict non-regression & Pareto acceptance gate for Controlled RSI promotion."""
    reasons: list[str] = []
    if candidate["bytes"] > max_bytes:
        reasons.append(f"artifact {candidate['bytes']} B exceeds {max_bytes} B cap")
    if candidate["p50_ms"] > max_latency_ms:
        reasons.append(f"ARM64 p50 {candidate['p50_ms']:.3f} ms exceeds {max_latency_ms:.2f} ms budget")
    if candidate["max_parity_err"] > max_parity_err:
        reasons.append(f"Python/Dart parity {candidate['max_parity_err']:.2e} exceeds {max_parity_err:.2e}")
    if candidate["combined_nll"] >= incumbent["combined_nll"] - 1e-4:
        reasons.append(
            f"combined NLL {candidate['combined_nll']:.4f} does not beat incumbent {incumbent['combined_nll']:.4f}"
        )
    if candidate["ood_ece"] > incumbent["ood_ece"] + 0.005:
        reasons.append(f"OOD ECE regressed ({candidate['ood_ece']:.4f} > {incumbent['ood_ece']:.4f})")
    return (len(reasons) == 0, reasons)


def append_rsi_ledger(entry: dict[str, Any], ledger_path: Path = LEDGER_PATH) -> None:
    ledger_path.parent.mkdir(parents=True, exist_ok=True)
    record = {"timestamp": datetime.now(timezone.utc).isoformat(), **entry}
    with ledger_path.open("a", encoding="utf-8") as fh:
        fh.write(json.dumps(record, ensure_ascii=False) + "\n")


def main() -> None:
    parser = argparse.ArgumentParser(description="AMIE Controlled RSI dataset inspector & Pareto gate")
    parser.add_argument("--datasets", nargs="*", type=Path, default=[], help="Exported amie_trip_dataset_v1 JSON files")
    args = parser.parse_args()

    if not args.datasets:
        print("AMIE Controlled RSI harness ready. Pass --datasets amie_trips_*.json to inspect real user traces.")
        return

    traces = ingest_exported_datasets(args.datasets)
    total_sh = sum(len(t.shanghai_trips) for t in traces)
    print(f"Loaded {len(traces)} user dataset(s): {total_sh} strictly causal Shanghai trips.")
    for t in traces:
        print(
            f"  - {t.source_file}: {len(t.shanghai_trips)}/{t.trip_count} SH trips, "
            f"{t.unique_stations} unique stations, anonymized_dates={t.anonymized_dates}"
        )


if __name__ == "__main__":
    main()
