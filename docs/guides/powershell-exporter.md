# PowerShell Azure Exporter — User Guide

> **Collector 2.0:** the source is selected with `-DbType`, in the Lakebase Toolkit's
> vocabulary; `-Service`, `-SubEngine` and the config key `service` are gone, and reports
> carry `schema_version: 2`, `source_engine` and `db_type`. Feed them to
> `db-metrics-recommend` 2.0, or upload them on a Lakebase Toolkit assessment's Sizing tab.


`Export-DbMetricsAzure.ps1` is a **PowerShell 7+** twin of
[`db-metrics-azure`](./db-metrics-azure.md). It collects the same Azure
control-plane metrics and configuration and emits the **identical JSON schema**,
so its output feeds [`db-metrics-recommend`](./db-metrics-recommend.md) exactly
like the Python collectors.

Use it when you'd rather not install the Python Azure SDK stack, or when
PowerShell is the available runtime. It **never connects to the database**.

---

## How it works (vs the Python tool)

- **Auth:** shells out to the **`az` CLI** for a token
  (`az account get-access-token --resource https://management.azure.com`) — it
  does **not** use the Az PowerShell modules.
- **Collection:** calls the **Azure REST API directly** via `Invoke-RestMethod`
  (Azure Monitor for metrics, Azure Resource Manager for inventory).
- **Dependency-light:** PowerShell 7+ and a logged-in `az` CLI are all you need —
  no `Az.*` modules, no Python.

## Prerequisites

- **PowerShell 7+** (`pwsh`):
  ```bash
  brew install powershell            # macOS
  sudo apt-get install -y powershell # Debian/Ubuntu
  pwsh --version
  ```
- **Azure CLI** logged in:
  ```bash
  az login
  # cross-tenant sandbox? note the tenant and pass -Tenant
  az account show --query tenantId -o tsv
  ```
- Pester 5.4+ (bundled with PowerShell 7) only if you want to run the tests.

## Supported platforms (`-DbType`)

All six Azure platforms, each with a dedicated flag (no config-only gaps):

| `-DbType` | Identifier flag(s) |
|------------|--------------------|
| `azure-flexible` | `-ServerName` |
| `azure-mysql-flexible` | `-ServerName` |
| `azure-sql-database` | `-ServerName -Database` |
| `azure-sql-mi` | `-InstanceName` |
| `azure-cosmos-postgres` | `-ClusterName` |

## Quick start (single target)

```powershell
./Export-DbMetricsAzure.ps1 `
  -DbType azure-flexible `
  -Subscription my-subscription `
  -ResourceGroup my-resource-group `
  -ServerName my-postgres-server `
  -Hours 168 -Interval PT1H
```

Run it from anywhere with an explicit path:

```bash
pwsh /path/to/powershell/Export-DbMetricsAzure.ps1 -DbType azure-flexible ...
```

For a cross-tenant subscription, add `-Tenant <TENANT_ID>`.

## Multi-target via `-Config`

Same config schema as the Python tools — you can reuse the exact same file:

```powershell
./Export-DbMetricsAzure.ps1 -Config targets.json -NoConsole
```

```json
{
  "defaults": { "cloud": "azure", "subscription": "<sub-id>", "hours": 168, "interval": "PT1H" },
  "targets": [
    { "name": "prod-pg", "db_type": "azure-flexible",   "resource_group": "prod", "server_name": "prod-pg-01" },
    { "name": "prod-mi", "db_type": "azure-sql-mi", "resource_group": "prod", "instance_name": "prod-mi-01" }
  ]
}
```

`-Config` is mutually exclusive with the single-target flags.

## Options

| Flag | Default | Description |
|------|---------|-------------|
| `-DbType` | — | One of the six Azure `db_type` values (required unless `-Config`) |
| `-Subscription` | — | Subscription GUID or display name |
| `-ResourceGroup` | — | Resource group name |
| `-ServerName` | — | Server name (`azure-flexible`, `azure-mysql-flexible`, `azure-sql-database`, `azure-single`) |
| `-Database` | — | Database name (`azure-sql-database`) |
| `-InstanceName` | — | Managed-instance name (`azure-sql-mi`) |
| `-ClusterName` | — | Cluster name (`azure-cosmos-postgres`) |
| `-Tenant` | auto | Entra tenant ID override |
| `-Hours` | `1` | Look-back window in hours |
| `-Interval` | `PT1M` | Granularity (ISO-8601 duration) |
| `-Out` | auto | Output JSON path (single target only) |
| `-NoConsole` | off | Suppress console summaries (JSON only) |
| `-Config` | — | Multi-target JSON config file |

## Output & exit codes

- **Per target:** `metrics_<name>_<yyyyMMdd_HHmmss>.json` (UTC).
- **Multi-target runs also write:** `summary_<yyyyMMdd_HHmmss>.json`.
- Files land in the current working directory; a console summary prints unless
  `-NoConsole`.
- Schema is byte-for-byte compatible with the Python collectors — verified
  end-to-end (identical sizing on the same servers).

| Code | Meaning |
|------|---------|
| `0` | All targets collected successfully |
| `1` | At least one target failed (others still written) |
| `2` | Usage/validation error |

## Troubleshooting

| Symptom | Fix |
|---------|-----|
| `az token failed` | `az login`; for a cross-tenant sub add `-Tenant <id>` |
| Metrics come back with an HTTP 4xx error field | Confirm the resource identifier flags match the `-DbType`, and you have Reader/Monitoring Reader |
| `pwsh: command not found` | Install PowerShell 7+ (see Prerequisites) |

## Next step

Feed the JSON into the recommender (Python):

```bash
db-metrics-recommend . --report report.html
```

See the [`db-metrics-recommend` guide](./db-metrics-recommend.md) and the
[end-to-end workflow](../../README.md#workflow). The same `metrics_*.json` files can also be
uploaded on an assessment's **Sizing** tab in the Lakebase Toolkit.
