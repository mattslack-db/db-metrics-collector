"""Provider registry: maps an implementation (the 1.x service id) to a
(MetricSource, InventoryAdapter) pair. Users select platforms by ``db_type``
(``platforms.DB_TYPES``); each ``db_type`` names its implementation.
"""

from __future__ import annotations

from db_metrics.models import Target
from db_metrics.platforms import DB_TYPES


# --------------------------------------------------------------------------- #
# Azure builder                                                                #
# --------------------------------------------------------------------------- #


def _build_aws(target: Target, credentials) -> tuple:
    """Construct the AWS provider pair for an RDS or Aurora target.

    Branches on ``target.implementation`` to set the appropriate CloudWatch dimension
    and select the matching inventory adapter.  Sets target.params["dimension_name"]
    and ["dimension_value"] so that CloudWatchSource.discover / query can read them.
    """
    from db_metrics.providers.aws.cloudwatch import CloudWatchSource
    from db_metrics.providers.aws.inventory import (
        AuroraInventoryAdapter,
        RdsInventoryAdapter,
    )

    if target.implementation == "aurora":
        dim_name = "DBClusterIdentifier"
        dim_value = target.params["cluster_identifier"]
        adapter = AuroraInventoryAdapter(credentials.rds)
    else:  # rds
        dim_name = "DBInstanceIdentifier"
        dim_value = target.params["identifier"]
        adapter = RdsInventoryAdapter(credentials.rds)

    target.params["dimension_name"] = dim_name
    target.params["dimension_value"] = dim_value
    source = CloudWatchSource(credentials.cloudwatch)
    return source, adapter


def _build_azure(target: Target, credentials) -> tuple:
    """Construct the Azure provider pair for a flexible-server target.

    Sets target.params["resource_id"] so that AzureMonitorSource.discover
    has the ARM id it reads from target.params.
    """
    from azure.monitor.query import MetricsQueryClient

    from db_metrics.providers.azure.inventory import (
        AzureInventoryAdapter,
        azure_resource_id,
    )
    from db_metrics.providers.azure.monitor import AzureMonitorSource

    cred = credentials.credential
    sub = credentials.subscription_id
    target.params["resource_id"] = azure_resource_id(target.implementation, sub, target.params)
    source = AzureMonitorSource(MetricsQueryClient(cred))
    adapter = AzureInventoryAdapter(cred, target.implementation, sub)
    return source, adapter


# --------------------------------------------------------------------------- #
# Implementation registry                                                             #
# --------------------------------------------------------------------------- #

IMPLEMENTATIONS: dict[str, dict] = {
    "postgres-flexible": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "server_name"],
        "build": _build_azure,
    },
    "mysql-flexible": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "server_name"],
        "build": _build_azure,
    },
    "cosmos-postgres": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "cluster_name"],
        "build": _build_azure,
    },
    "sql-database": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "server_name", "database"],
        "build": _build_azure,
    },
    "sql-managed-instance": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "instance_name"],
        "build": _build_azure,
    },
    "single-server": {
        "cloud": "azure",
        "required_params": ["subscription", "resource_group", "server_name"],
        "build": _build_azure,
    },
    # profile/region are optional: make_session(None, None) falls back to the
    # default AWS profile and AWS_REGION/AWS_DEFAULT_REGION ambient config.
    "rds": {
        "cloud": "aws",
        "required_params": ["identifier"],
        "build": _build_aws,
    },
    "aurora": {
        "cloud": "aws",
        "required_params": ["cluster_identifier"],
        "build": _build_aws,
    },
}


# --------------------------------------------------------------------------- #
# Public factory                                                               #
# --------------------------------------------------------------------------- #


def build_providers(
    target: Target,
    credentials,
) -> tuple:
    """Return a (MetricSource, InventoryAdapter) pair for the given target.

    Raises ValueError for an unknown db_type or missing required params.
    """
    if target.db_type not in DB_TYPES:
        known = ", ".join(sorted(DB_TYPES))
        raise ValueError(
            f"Target '{target.name}': unknown db_type '{target.db_type}'. Known: {known}"
        )

    required = IMPLEMENTATIONS[target.implementation]["required_params"]
    missing = [p for p in required if not target.params.get(p)]
    if missing:
        raise ValueError(
            f"Target '{target.name}': missing required param(s) for db_type "
            f"'{target.db_type}': {', '.join(missing)}"
        )

    return IMPLEMENTATIONS[target.implementation]["build"](target, credentials)
