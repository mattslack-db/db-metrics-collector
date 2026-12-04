"""Collector 2.0 platform registry, keyed by the Lakebase Toolkit's ``db_type`` vocabulary.

``implementation`` is the provider code path (the 1.x ``service`` id), internal only.
"""

from __future__ import annotations

from fnmatch import fnmatch


def _p(engine, cloud, impl, rds_engines=(), **fixed):
    return {"source_engine": engine, "cloud": cloud, "implementation": impl,
            "rds_engines": tuple(rds_engines), "fixed_params": dict(fixed)}


DB_TYPES: dict[str, dict] = {
    "azure-flexible": _p("postgres", "azure", "postgres-flexible"),
    "azure-single": _p("postgres", "azure", "single-server", sub_engine="postgresql"),
    "azure-cosmos-postgres": _p("postgres", "azure", "cosmos-postgres"),
    "azure-mysql-flexible": _p("mysql", "azure", "mysql-flexible"),
    "azure-sql-database": _p("sqlserver", "azure", "sql-database"),
    "azure-sql-mi": _p("sqlserver", "azure", "sql-managed-instance"),
    "aws-rds": _p("postgres", "aws", "rds", ["postgres"]),
    "aws-rds-mysql": _p("mysql", "aws", "rds", ["mysql"]),
    "aws-rds-mariadb": _p("mysql", "aws", "rds", ["mariadb"]),
    "aws-rds-sqlserver": _p("sqlserver", "aws", "rds", ["sqlserver-*"]),
    "aws-rds-oracle": _p("oracle", "aws", "rds", ["oracle-*"]),
    "aws-aurora": _p("postgres", "aws", "aurora", ["aurora-postgresql"]),
    "aws-aurora-mysql": _p("mysql", "aws", "aurora", ["aurora-mysql"]),
}


def db_types_for_cloud(cloud: str) -> list[str]:
    return sorted(k for k, v in DB_TYPES.items() if v["cloud"] == cloud)


def check_rds_engine(db_type: str, engine: str | None) -> None:
    """Raise ValueError when an RDS/Aurora inventory engine does not match ``db_type``."""
    patterns = DB_TYPES[db_type]["rds_engines"]
    if not patterns:
        return
    if engine is None or not any(fnmatch(engine, p) for p in patterns):
        raise ValueError(
            f"--db-type {db_type} expects an engine matching {', '.join(patterns)}, "
            f"but the instance reports engine '{engine}'.")
