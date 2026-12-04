# Azure platform registry keyed by the Lakebase Toolkit db_type vocabulary (collector 2.0).
# Implementation is the provider code path (the 1.x service id), internal only.
$script:DbTypes = @{
    'azure-flexible'        = @{ SourceEngine = 'postgres';  Implementation = 'postgres-flexible';    RequiredParams = @('subscription', 'resource_group', 'server_name');            FixedParams = @{} }
    'azure-single'          = @{ SourceEngine = 'postgres';  Implementation = 'single-server';        RequiredParams = @('subscription', 'resource_group', 'server_name');            FixedParams = @{ sub_engine = 'postgresql' } }
    'azure-cosmos-postgres' = @{ SourceEngine = 'postgres';  Implementation = 'cosmos-postgres';      RequiredParams = @('subscription', 'resource_group', 'cluster_name');           FixedParams = @{} }
    'azure-mysql-flexible'  = @{ SourceEngine = 'mysql';     Implementation = 'mysql-flexible';       RequiredParams = @('subscription', 'resource_group', 'server_name');            FixedParams = @{} }
    'azure-sql-database'    = @{ SourceEngine = 'sqlserver'; Implementation = 'sql-database';         RequiredParams = @('subscription', 'resource_group', 'server_name', 'database'); FixedParams = @{} }
    'azure-sql-mi'          = @{ SourceEngine = 'sqlserver'; Implementation = 'sql-managed-instance'; RequiredParams = @('subscription', 'resource_group', 'instance_name');          FixedParams = @{} }
}

function Get-DbTypeNames {
    <#
    .SYNOPSIS
    Returns the sorted list of supported db_type values.
    #>
    [OutputType([string[]])] param()
    $script:DbTypes.Keys | Sort-Object
}

function Get-DbTypeMetadata {
    <#
    .SYNOPSIS
    Returns the registry entry (SourceEngine, Implementation, RequiredParams, FixedParams)
    for a db_type; throws for an unknown one.
    #>
    param([Parameter(Mandatory)][string]$DbType)
    if ($DbType -notin $script:DbTypes.Keys) {
        $known = (Get-DbTypeNames) -join ', '
        throw "unknown db_type '$DbType'. Known: $known"
    }
    $script:DbTypes[$DbType]
}

function Resolve-Provider {
    <#
    .SYNOPSIS
    Validates that a target has a known db_type and all required parameters.

    .PARAMETER Target
    A hashtable with keys: name, db_type, params (which is itself a hashtable).
    #>
    [OutputType([void])] param([Parameter(Mandatory)][hashtable]$Target)

    $dbType = $Target['db_type']
    $targetName = $Target['name']
    $params = $Target['params']

    if ($dbType -notin $script:DbTypes.Keys) {
        $known = (Get-DbTypeNames) -join ', '
        throw "Target '$targetName': unknown db_type '$dbType'. Known: $known"
    }

    $required = $script:DbTypes[$dbType]['RequiredParams']
    $missing = @($required | Where-Object { -not $params.ContainsKey($_) })

    if ($missing.Count -gt 0) {
        $missingStr = $missing -join ', '
        throw "Target '$targetName' (db_type '$dbType') missing required param(s): $missingStr"
    }
}
