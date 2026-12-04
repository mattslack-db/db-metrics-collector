"""Cloud-agnostic core: targets_from_args (with an injected cloud),
foreign-cloud rejection, and a fully offline run() driven by an injected
resolve_credentials callback + a monkeypatched build_providers."""

from __future__ import annotations

import argparse
import json

import pytest

from db_metrics import cli_core
from db_metrics.models import Target
from db_metrics.providers.base import MetricDef, MetricSeries


class _FakeSource:
    def discover(self, target):
        return [MetricDef(name="cpu", unit="Percent", aggregations=["Average"],
                          dimensions=[], granularities=["PT1M"])]

    def query(self, target, defs, start, end, granularity):
        assert all(isinstance(d, MetricDef) for d in defs)
        return [MetricSeries(name="cpu", unit="Percent", granularity="PT1M",
                             timeseries=[{"dimensions": {}, "points": [],
                                          "summary": {"average": {"latest": 1.0}}}])]


class _FakeAdapter:
    def __init__(self, raises=False, engine="postgres"):
        self._raises = raises
        self._engine = engine

    def collect(self, target):
        if self._raises:
            raise RuntimeError("403 Forbidden")
        return {"server": {"name": "srv", "engine": self._engine}, "parameters": [],
                "resource_id": "/rid"}


def _azure_parser():
    p = argparse.ArgumentParser()
    cli_core.add_common_arguments(p)
    p.add_argument("--db-type", default=None)
    for f in ("--subscription", "--resource-group", "--server-name", "--database"):
        p.add_argument(f, default=None)
    return p


def _aws_parser():
    p = argparse.ArgumentParser()
    cli_core.add_common_arguments(p)
    p.add_argument("--db-type", default=None)
    for f in ("--profile", "--region", "--identifier", "--cluster-identifier"):
        p.add_argument(f, default=None)
    return p


def _install(monkeypatch, adapter=None):
    monkeypatch.setattr(cli_core, "build_providers",
                        lambda target, creds: (_FakeSource(), adapter or _FakeAdapter()))


# targets_from_args -------------------------------------------------------- #

def test_azure_db_type_builds_the_target():
    args = _azure_parser().parse_args(
        ["--db-type", "azure-mysql-flexible", "--subscription", "s", "--resource-group", "rg",
         "--server-name", "srv"])
    t = cli_core.targets_from_args(args, cloud="azure")[0]
    assert t.cloud == "azure" and t.db_type == "azure-mysql-flexible"
    assert t.implementation == "mysql-flexible"
    assert t.params == {"subscription": "s", "resource_group": "rg", "server_name": "srv"}


def test_azure_single_gets_its_fixed_sub_engine():
    args = _azure_parser().parse_args(
        ["--db-type", "azure-single", "--subscription", "s", "--resource-group", "rg",
         "--server-name", "srv"])
    assert cli_core.targets_from_args(args, cloud="azure")[0].params["sub_engine"] == "postgresql"


def test_db_type_is_required():
    args = _azure_parser().parse_args(
        ["--subscription", "s", "--resource-group", "rg", "--server-name", "srv"])
    with pytest.raises(ValueError, match="--db-type is required"):
        cli_core.targets_from_args(args, cloud="azure")


def test_aws_single_target_rds():
    args = _aws_parser().parse_args(
        ["--db-type", "aws-rds", "--profile", "p", "--region", "r", "--identifier", "db1"])
    t = cli_core.targets_from_args(args, cloud="aws")[0]
    assert t.cloud == "aws" and t.db_type == "aws-rds" and t.implementation == "rds"
    assert t.params == {"profile": "p", "region": "r", "identifier": "db1"}


def test_aws_without_db_type_is_usage_error():
    args = _aws_parser().parse_args(["--profile", "p", "--region", "r"])
    with pytest.raises(ValueError):
        cli_core.targets_from_args(args, cloud="aws")


def test_config_plus_single_flag_rejected(tmp_path):
    cfg = tmp_path / "c.json"; cfg.write_text("{}")
    args = _azure_parser().parse_args(["--config", str(cfg), "--subscription", "s"])
    with pytest.raises(ValueError):
        cli_core.targets_from_args(args, cloud="azure")


# reject_foreign_targets --------------------------------------------------- #

def test_reject_foreign_targets_names_offender():
    targets = [Target(name="a", cloud="azure", db_type="azure-flexible"),
               Target(name="b", cloud="aws", db_type="aws-rds")]
    msg = cli_core.reject_foreign_targets(targets, "azure")
    assert msg is not None and "b" in msg


def test_reject_foreign_targets_all_match_returns_none():
    targets = [Target(name="a", cloud="aws", db_type="aws-rds")]
    assert cli_core.reject_foreign_targets(targets, "aws") is None


# run ---------------------------------------------------------------------- #

def test_run_happy_path_writes_json(monkeypatch, tmp_path):
    _install(monkeypatch)
    out = tmp_path / "r.json"
    args = _aws_parser().parse_args(
        ["--db-type", "aws-rds", "--profile", "p", "--region", "r",
         "--identifier", "db1", "--out", str(out), "--no-console"])
    rc = cli_core.run(args, cloud="aws",
                      resolve_credentials=lambda t, c: object())
    assert rc == cli_core.EXIT_OK
    assert json.loads(out.read_text())["db_type"] == "aws-rds"


def test_run_bad_interval_is_usage(monkeypatch):
    _install(monkeypatch)
    args = _aws_parser().parse_args(
        ["--db-type", "aws-rds", "--profile", "p", "--region", "r",
         "--identifier", "db1", "--interval", "banana"])
    assert cli_core.run(args, cloud="aws",
                        resolve_credentials=lambda t, c: object()) == cli_core.EXIT_USAGE


def test_run_foreign_config_target_is_usage(monkeypatch, tmp_path):
    _install(monkeypatch)
    cfg = tmp_path / "c.json"
    cfg.write_text(json.dumps({"targets": [
        {"name": "x", "cloud": "aws", "db_type": "aws-rds",
         "profile": "p", "region": "r", "identifier": "db1"}]}))
    args = _azure_parser().parse_args(["--config", str(cfg)])
    rc = cli_core.run(args, cloud="azure",
                      resolve_credentials=lambda t, c: object())
    assert rc == cli_core.EXIT_USAGE


def test_run_inventory_failure_is_error(monkeypatch):
    _install(monkeypatch, adapter=_FakeAdapter(raises=True))
    args = _aws_parser().parse_args(
        ["--db-type", "aws-rds", "--profile", "p", "--region", "r",
         "--identifier", "db1", "--no-console"])
    assert cli_core.run(args, cloud="aws",
                        resolve_credentials=lambda t, c: object()) == cli_core.EXIT_ERROR


# default_out_path ------------------------------------------------------------ #

def test_default_out_path_format():
    """default_out_path returns a timestamped JSON filename for the given name."""
    path = cli_core.default_out_path("my-server")
    assert path.startswith("metrics_my-server_")
    assert path.endswith(".json")
    # Timestamp segment should be present (16-char YYYYMMDD_HHMMSS)
    stem = path[len("metrics_my-server_"):-len(".json")]
    assert len(stem) == 15  # YYYYmmdd_HHMMSS


# _explicit_single_flags — db_type branch -------------------------- #

def test_config_plus_db_type_flag_rejected(tmp_path):
    """--config combined with --db-type must raise ValueError."""
    cfg = tmp_path / "c.json"
    cfg.write_text('{"targets": []}')
    args = _azure_parser().parse_args(
        ["--config", str(cfg), "--db-type", "azure-flexible"])
    with pytest.raises(ValueError, match="mutually exclusive"):
        cli_core.targets_from_args(args, cloud="azure")


# _validate_windows — negative hours (line 119) ------------------------------ #

def test_run_negative_hours_is_usage(monkeypatch, tmp_path):
    """hours <= 0 in a config target must produce EXIT_USAGE."""
    _install(monkeypatch)
    cfg = tmp_path / "c.json"
    cfg.write_text(json.dumps({"targets": [{
        "name": "db1", "cloud": "aws", "db_type": "aws-rds",
        "profile": "p", "region": "us-east-1", "identifier": "db1",
        "hours": -1,
    }]}))
    args = _aws_parser().parse_args(["--config", str(cfg)])
    rc = cli_core.run(args, cloud="aws",
                      resolve_credentials=lambda t, c: object())
    assert rc == cli_core.EXIT_USAGE


# reject_foreign_targets — error message content (line 105-107) --------------- #

def test_reject_foreign_targets_message_names_correct_tool():
    """Error message must name the right sibling executable for each allowed cloud."""
    targets = [Target(name="srv", cloud="aws", db_type="aws-rds")]
    msg_azure = cli_core.reject_foreign_targets(targets, allowed_cloud="azure")
    assert msg_azure is not None and "db-metrics-aws" in msg_azure

    targets2 = [Target(name="srv", cloud="azure", db_type="azure-flexible")]
    msg_aws = cli_core.reject_foreign_targets(targets2, allowed_cloud="aws")
    assert msg_aws is not None and "db-metrics-azure" in msg_aws


# _validate_params — single-target missing required param → EXIT_USAGE ---------- #

def test_run_single_target_missing_subscription_is_usage(monkeypatch, capsys):
    """Single-target azure run missing --subscription must return EXIT_USAGE (not EXIT_ERROR)."""
    _install(monkeypatch)
    args = _azure_parser().parse_args(
        ["--db-type", "azure-flexible", "--resource-group", "rg", "--server-name", "srv"])
    rc = cli_core.run(args, cloud="azure",
                      resolve_credentials=lambda t, c: object())
    assert rc == cli_core.EXIT_USAGE
    captured = capsys.readouterr()
    assert "subscription" in captured.err


# multi-target run — summary branch + console output (lines 54-55, 168, 177-182) #

def test_run_multi_target_writes_summary(monkeypatch, tmp_path, capsys):
    """Carry-forward from Task 5: two-target run writes per-target + summary files
    and prints both per-target and summary console output."""
    _install(monkeypatch)
    cfg = tmp_path / "c.json"
    cfg.write_text(json.dumps({"targets": [
        {"name": "db1", "cloud": "aws", "db_type": "aws-rds",
         "profile": "p", "region": "us-east-1", "identifier": "db1"},
        {"name": "db2", "cloud": "aws", "db_type": "aws-rds",
         "profile": "p", "region": "us-east-1", "identifier": "db2"},
    ]}))
    monkeypatch.chdir(tmp_path)
    # No --no-console so render_console_summary (line 168) and
    # render_summary_table (line 181) are both exercised.
    args = _aws_parser().parse_args(["--config", str(cfg)])
    rc = cli_core.run(args, cloud="aws",
                      resolve_credentials=lambda t, c: object())

    assert rc == cli_core.EXIT_OK

    metrics_files = sorted(tmp_path.glob("metrics_*.json"))
    summary_files = list(tmp_path.glob("summary_*.json"))
    assert len(metrics_files) == 2, f"expected 2 metrics files, found: {metrics_files}"
    assert len(summary_files) == 1, f"expected 1 summary file, found: {summary_files}"

    # Summary JSON is well-formed with two targets
    summary = json.loads(summary_files[0].read_text())
    assert summary["target_count"] == 2
    assert summary["error_target_count"] == 0

    # Console output was printed (per-target summary + multi-target table)
    captured = capsys.readouterr()
    assert "Targets: 2" in captured.out  # from render_summary_table


# collector 2.0 ------------------------------------------------------------ #

def test_service_flag_is_gone():
    from db_metrics import cli_azure

    with pytest.raises(SystemExit):
        cli_azure.build_parser().parse_args(["--service", "postgres-flexible"])


def test_db_type_builds_the_aws_target():
    from db_metrics import cli_aws

    args = cli_aws.build_parser().parse_args(["--db-type", "aws-rds-mysql", "--identifier", "db1"])
    [t] = cli_core.targets_from_args(args, cloud="aws")
    assert (t.db_type, t.implementation, t.params["identifier"]) == ("aws-rds-mysql", "rds", "db1")


def test_rds_engine_mismatch_fails_the_target(monkeypatch, capsys):
    _install(monkeypatch, adapter=_FakeAdapter(engine="postgres"))
    args = _aws_parser().parse_args(
        ["--db-type", "aws-rds-mysql", "--identifier", "db1", "--no-console"])
    rc = cli_core.run(args, cloud="aws", resolve_credentials=lambda t, c: object())
    assert rc == cli_core.EXIT_ERROR
    err = capsys.readouterr().err
    assert "aws-rds-mysql" in err and "postgres" in err
