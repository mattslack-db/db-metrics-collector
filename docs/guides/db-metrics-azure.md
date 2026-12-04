# `db-metrics-azure` — User Guide

Collect control-plane performance metrics and configuration for **Azure**
databases. Reads only the Azure Monitor and Azure Resource Manager APIs — it
**never connects to the database** and never reads row-level data.

The output is one JSON report per target (plus a summary for multi-target runs),
in a schema shared with `db-metrics-aws` and the PowerShell exporter, ready to
feed into [`db-metrics-recommend`](./db-metrics-recommend.md) (or to upload on the Lakebase
Toolkit's Sizing tab).

---

## Prerequisites

- **Python 3.12+**
- The Azure extra installed:
  ```bash
  pip install -e '.[azure]'
  ```
  (or `.[azure,aws,report]` for everything)
- **Azure CLI** (`az`) installed and logged in — see Authentication below.

## Authentication

The collector authenticates through your `az` CLI session:

```bash
az login
```

- It calls `az account show` to resolve the subscription's **home tenant**, then
  pins `AzureCliCredential` to it — so **cross-tenant sandbox subscriptions work
  without extra flags**. If no tenant is resolved it falls back to
  `DefaultAzureCredential` (env vars / managed identity).
- Override the tenant explicitly with `--tenant <TENANT_ID>` when needed.

You need at least **Reader** on the target resource (Monitoring Reader is enough
for metrics; Reader for the inventory/configuration calls).

## Supported platforms (`--db-type`)

| `--db-type` | Azure resource | Single-target flags | Config-only params |
|-------------|----------------|---------------------|--------------------|
| `azure-flexible` | PostgreSQL Flexible Server | `--server-name` | — |
| `azure-mysql-flexible` | MySQL Flexible Server | `--server-name` | — |
| `azure-sql-database` | Azure SQL Database | `--server-name --database` | — |
| `azure-cosmos-postgres` | Cosmos DB for PostgreSQL | *(none — use `--config`)* | `cluster_name` |
| `azure-sql-mi` | Azure SQL Managed Instance | *(none — use `--config`)* | `instance_name` |
| `azure-single` | PostgreSQL Single Server | *(none — use `--config`)* | `server_name` |

> **Note:** the single-target CLI only exposes `--server-name` and `--database`
> identifiers. `azure-cosmos-postgres`, `azure-sql-mi` and `azure-single` need identifiers
> (`cluster_name`, `instance_name`) or a server name that are only settable through a
> `--config` file (see below). The PowerShell exporter has dedicated flags for all six if you
> prefer flags. Azure Single Server for MySQL (retired) is not supported.

## Quick start (single target)

PostgreSQL Flexible Server, last 6 hours at 5-minute grain:

```bash
db-metrics-azure \
  --db-type azure-flexible \
  --subscription my-subscription \
  --resource-group my-resource-group \
  --server-name my-postgres-server \
  --hours 6 --interval PT5M
```

Azure SQL Database (needs `--database`):

```bash
db-metrics-azure \
  --db-type azure-sql-database \
  --subscription <SUB> --resource-group <RG> \
  --server-name <SQL_SERVER> --database <DB_NAME>
```

## Multi-target via `--config`

Point at one JSON file describing many targets. `defaults` is merged into every
target (per-target keys win). Any key that isn't `name`/`cloud`/`db_type`/
`hours`/`interval` becomes a resource identifier parameter.

```bash
db-metrics-azure --config targets.json
```

```json
{
  "defaults": { "cloud": "azure", "subscription": "<sub-id>", "hours": 168, "interval": "PT1H" },
  "targets": [
    { "name": "prod-pg",  "db_type": "azure-flexible",    "resource_group": "prod", "server_name": "prod-pg-01" },
    { "name": "prod-my",  "db_type": "azure-mysql-flexible",        "resource_group": "prod", "server_name": "prod-my-01", "hours": 24 },
    { "name": "prod-mi",  "db_type": "azure-sql-mi",  "resource_group": "prod", "instance_name": "prod-mi-01" },
    { "name": "citus",    "db_type": "azure-cosmos-postgres",       "resource_group": "prod", "cluster_name": "citus-01" }
  ]
}
```

`--config` is mutually exclusive with the single-target flags.

## Options

| Flag | Default | Description |
|------|---------|-------------|
| `--db-type` | — | One of the six Azure `db_type` values (required unless `--config`) |
| `--subscription` | — | Subscription GUID or display name |
| `--resource-group` | — | Resource group name |
| `--server-name` | — | Server name (`azure-flexible`, `azure-mysql-flexible`, `azure-sql-database`, `azure-single`) |
| `--database` | — | Database name (`azure-sql-database` only) |
| `--instance-name` | — | Managed instance name (`azure-sql-mi`) |
| `--cluster-name` | — | Cluster name (`azure-cosmos-postgres`) |
| `--tenant` | auto | Entra tenant ID override (default: subscription's home tenant) |
| `--hours` | `1` | Look-back window in hours |
| `--interval` | `PT1M` | Granularity (ISO-8601 duration); auto-coarsened per metric when needed |
| `--out` | auto | Output JSON path (single target only) |
| `--no-console` | off | Suppress the console summary (write JSON only) |
| `--config` | — | Multi-target JSON config file |

> **Tip for sizing:** the recommender sizes from observed peaks, so a longer
> window catches more of them. A week at hourly grain (`--hours 168 --interval PT1H`)
> is a good default; a single hour at `PT1M` is fine for a quick spot check.

## Output

- **Per target:** `metrics_<name>_<timestamp>.json` (UTC timestamp) — inventory,
  metric definitions, and per-metric time-series with a latest/min/max/avg summary.
- **Multi-target runs also write:** `summary_<timestamp>.json` — per-target
  status and metric/error counts.
- Files land in the **current working directory** (single target: override with
  `--out`). A console summary prints unless `--no-console`.

### Exit codes

| Code | Meaning |
|------|---------|
| `0` | All targets collected successfully |
| `1` | At least one target failed (others still written; failure recorded in the summary) |
| `2` | Usage/validation error (bad flags, unknown db_type, bad interval, missing required params) |

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `Azure support is not installed` | `pip install -e '.[azure]'` |
| `cannot configure default credentials` / auth errors | `az login`; for a cross-tenant subscription add `--tenant <id>` |
| `missing required param(s)` | Provide the identifier the db_type needs (see the table); use `--config` for `cluster_name`/`instance_name` |
| Empty/partial metrics | Confirm you have Monitoring Reader on the resource and the window overlaps live data |

## Next step

Feed the JSON into the recommender:

```bash
db-metrics-recommend . --report report.html
```

See the [`db-metrics-recommend` guide](./db-metrics-recommend.md) and the
[end-to-end workflow](../../README.md#workflow). The same `metrics_*.json` files can also be
uploaded on an assessment's **Sizing** tab in the Lakebase Toolkit.

## Migrating from 1.x

Collector 2.0 selects the source with `--db-type`, in the Lakebase Toolkit's vocabulary
(the same values as the assessment collectors' `--db-type`); `--service` and the config key
`service` are gone. Reports carry `schema_version: 2`, `source_engine` and `db_type` instead
of `service`. `db-metrics-recommend` 2.0 and the Lakebase Toolkit both reject 1.x reports.
