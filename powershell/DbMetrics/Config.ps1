# Known target fields that belong directly on the target object
$script:KnownFields = @('name', 'cloud', 'db_type', 'hours', 'interval')

function Import-TargetConfig {
    <#
    .SYNOPSIS
    Parses a JSON config file and returns a validated array of target hashtables.

    .PARAMETER Path
    Path to a JSON file with structure: { defaults: {...}, targets: [...] }

    .OUTPUTS
    [array] Array of target hashtables, each with keys: name, cloud, db_type, hours, interval, params.

    .THROWS
    ValueError-like exceptions for structural or validation problems.
    #>
    [OutputType([array])] param([Parameter(Mandatory)][string]$Path)

    # Parse JSON
    $raw = Get-Content -Path $Path -Raw | ConvertFrom-Json -AsHashtable

    $defaults = $raw['defaults'] -as [hashtable]
    if ($null -eq $defaults) { $defaults = @{} }

    $targetsRaw = $raw['targets']
    if ($null -eq $targetsRaw -or $targetsRaw.Count -eq 0) {
        throw "'targets' must be a non-empty list in the config file"
    }

    $results = @()
    for ($idx = 0; $idx -lt $targetsRaw.Count; $idx++) {
        $target = Build-DbTarget -Index $idx -TargetDict $targetsRaw[$idx] -Defaults $defaults
        $results += $target
    }

    # Return array-safe: always return an array
    , $results
}

function Build-DbTarget {
    <#
    .SYNOPSIS
    Internal helper: validates and builds a single target from a config dict and defaults.
    #>
    param(
        [int]$Index,
        [hashtable]$TargetDict,
        [hashtable]$Defaults
    )

    # Merge: target keys win over defaults
    $merged = @{}
    $Defaults.Keys | ForEach-Object { $merged[$_] = $Defaults[$_] }
    $TargetDict.Keys | ForEach-Object { $merged[$_] = $TargetDict[$_] }

    # Determine target identifier for error messages
    $targetId = if ('name' -in $merged.Keys) { $merged['name'] } else { $Index }

    if ('service' -in $merged.Keys) {
        throw "Target '$targetId': 'service' was replaced by 'db_type' in collector 2.0"
    }

    # Validate required identity fields
    foreach ($field in @('name', 'db_type')) {
        if ($field -notin $merged.Keys) {
            throw "Target '$targetId': missing required field '$field'"
        }
    }

    $name = $merged['name']
    $dbType = $merged['db_type']

    # Validate db_type is known
    $knownTypes = Get-DbTypeNames
    if ($dbType -notin $knownTypes) {
        $known = $knownTypes -join ', '
        throw "Target '$name': unknown db_type '$dbType'; known: $known"
    }

    # cloud is optional; this exporter is Azure only
    $cloud = if ('cloud' -in $merged.Keys) { $merged['cloud'] } else { 'azure' }
    if ($cloud -ne 'azure') {
        throw "Target '$name': cloud mismatch — db_type '$dbType' requires cloud 'azure', got '$cloud'"
    }

    # Split known fields from params; the platform's fixed params come first
    $metadata = Get-DbTypeMetadata -DbType $dbType
    $params = @{}
    $metadata['FixedParams'].Keys | ForEach-Object { $params[$_] = $metadata['FixedParams'][$_] }
    $merged.Keys | Where-Object { $_ -notin $script:KnownFields } | ForEach-Object {
        $params[$_] = $merged[$_]
    }

    # Validate required params are present
    $required = $metadata['RequiredParams']
    $missing = @($required | Where-Object { -not $params.ContainsKey($_) })

    if ($missing.Count -gt 0) {
        $missingStr = $missing -join ', '
        throw "Target '$name' (db_type '$dbType') missing required param(s): $missingStr"
    }

    # Build target object with known fields
    $target = [ordered]@{
        name = $name
        cloud = $cloud
        db_type = $dbType
        params = $params
    }

    # Only include hours/interval if explicitly provided
    # Use -in operator to handle both hashtable and OrderedDictionary
    if ('hours' -in $merged.Keys) {
        $target['hours'] = $merged['hours']
    }
    if ('interval' -in $merged.Keys) {
        $target['interval'] = $merged['interval']
    }

    $target
}
