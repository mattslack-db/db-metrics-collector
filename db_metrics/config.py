from __future__ import annotations

import json

from db_metrics.models import Target
from db_metrics.platforms import DB_TYPES
from db_metrics.providers.registry import IMPLEMENTATIONS

# Fields that belong directly on Target (not in params)
_KNOWN_FIELDS = {"name", "cloud", "db_type", "hours", "interval"}


def load_targets(path: str) -> list[Target]:
    """Parse a JSON config file and return a validated list of Targets.

    Top-level structure::

        {
            "defaults": {...},   # optional; merged into every target (target keys win)
            "targets": [...]     # required; non-empty list of target dicts
        }

    Raises ValueError for structural problems or invalid target definitions.
    """
    with open(path) as fh:
        raw = json.load(fh)

    defaults: dict = raw.get("defaults", {})
    targets_raw = raw.get("targets")

    if not targets_raw or not isinstance(targets_raw, list):
        raise ValueError(
            "'targets' must be a non-empty list in the config file"
        )

    results: list[Target] = []
    for idx, target_dict in enumerate(targets_raw):
        _validate_and_build(idx, target_dict, defaults, results)

    return results


def _validate_and_build(
    idx: int,
    target_dict: dict,
    defaults: dict,
    results: list[Target],
) -> None:
    # Merge: target keys win over defaults
    merged: dict = {**defaults, **target_dict}

    # Determine a human-readable identifier for error messages
    target_id = merged.get("name", str(idx))

    if "service" in merged:
        raise ValueError(
            f"Target {target_id!r}: 'service' was replaced by 'db_type' in collector 2.0"
        )

    # Validate presence of required identity fields
    for field in ("name", "db_type"):
        if field not in merged:
            raise ValueError(
                f"Target {target_id!r}: missing required field '{field}'"
            )

    name: str = merged["name"]
    db_type: str = merged["db_type"]

    # Validate db_type is known
    if db_type not in DB_TYPES:
        known = ", ".join(sorted(DB_TYPES))
        raise ValueError(
            f"Target {name!r}: unknown db_type '{db_type}'; known: {known}"
        )

    platform = DB_TYPES[db_type]

    # cloud is optional; when given it must match the db_type's cloud
    cloud = merged.get("cloud", platform["cloud"])
    if cloud != platform["cloud"]:
        raise ValueError(
            f"Target {name!r}: cloud mismatch — db_type '{db_type}' requires "
            f"cloud '{platform['cloud']}', got '{cloud}'"
        )

    # Split known fields from params; the platform's fixed params come first
    params: dict = {
        **platform["fixed_params"],
        **{k: v for k, v in merged.items() if k not in _KNOWN_FIELDS},
    }

    # Validate required params are present
    required = IMPLEMENTATIONS[platform["implementation"]]["required_params"]
    missing = [p for p in required if p not in params]
    if missing:
        raise ValueError(
            f"Target {name!r} (db_type '{db_type}') missing required param(s): "
            + ", ".join(missing)
        )

    # Build Target — only pass hours/interval when explicitly provided
    kwargs: dict = {"name": name, "cloud": cloud, "db_type": db_type, "params": params}
    if "hours" in merged:
        kwargs["hours"] = merged["hours"]
    if "interval" in merged:
        kwargs["interval"] = merged["interval"]

    results.append(Target(**kwargs))
