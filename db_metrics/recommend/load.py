# db_metrics/recommend/load.py
"""Discover, parse, and validate collector report JSON. Input boundary."""

from __future__ import annotations

import glob
import json
import os
from dataclasses import dataclass

from db_metrics.platforms import DB_TYPES

SCHEMA_VERSION = 2
_REQUIRED_KEYS = ("schema_version", "db_type", "cloud", "inventory", "metrics", "window")


class ReportError(Exception):
    """A report file could not be read or is not a valid collector report."""

    def __init__(self, path: str, reason: str) -> None:
        self.path = path
        self.reason = reason
        super().__init__(f"{path}: {reason}")


@dataclass(frozen=True)
class Report:
    path: str
    data: dict
    display_name: str
    cloud: str
    db_type: str
    source_engine: str
    implementation: str  # the provider code path (the 1.x service id), from platforms.DB_TYPES


def discover_reports(paths: list[str]) -> list[str]:
    """Expand paths: files kept as-is; dirs globbed for metrics_*.json."""
    found: list[str] = []
    for p in paths:
        if os.path.isdir(p):
            found.extend(glob.glob(os.path.join(p, "metrics_*.json")))
        else:
            found.append(p)
    return sorted(set(found))


def load_report(path: str) -> Report:
    """Parse and validate a single report file, or raise ReportError."""
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, json.JSONDecodeError) as exc:
        raise ReportError(path, f"could not read JSON: {exc}") from exc
    if not isinstance(data, dict):
        raise ReportError(path, "top-level JSON is not an object")
    if "service" in data and "db_type" not in data:
        raise ReportError(path, "collector 1.x report; re-run it with collector 2.0 (--db-type)")
    missing = [k for k in _REQUIRED_KEYS if k not in data]
    if missing:
        raise ReportError(path, f"missing keys: {', '.join(missing)}")
    if not isinstance(data["inventory"], dict):
        raise ReportError(path, "inventory must be a JSON object (dict)")
    if not isinstance(data["metrics"], list):
        raise ReportError(path, "metrics must be a JSON array (list)")
    if data["schema_version"] != SCHEMA_VERSION:
        raise ReportError(path, f"schema_version must be {SCHEMA_VERSION}")
    platform = DB_TYPES.get(str(data["db_type"]))
    if platform is None:
        raise ReportError(path, f"unknown db_type '{data['db_type']}'")
    server = (data.get("inventory") or {}).get("server") or {}
    name = data.get("name") or server.get("name") or data.get("resource_scope") or os.path.basename(path)
    return Report(
        path=path,
        data=data,
        display_name=str(name),
        cloud=str(data["cloud"]),
        db_type=str(data["db_type"]),
        source_engine=str(data.get("source_engine") or platform["source_engine"]),
        implementation=platform["implementation"],
    )
