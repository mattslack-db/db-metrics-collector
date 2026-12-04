BeforeAll { Import-Module (Join-Path $PSScriptRoot '..' 'DbMetrics' 'DbMetrics.psd1') -Force }

Describe 'Get-DbTypeNames' {
    It 'returns the 6 Azure db_type values of collector 2.0 in sorted order' {
        $names = Get-DbTypeNames
        $names.Count | Should -Be 6
        $expected = @('azure-cosmos-postgres', 'azure-flexible', 'azure-mysql-flexible', 'azure-single', 'azure-sql-database', 'azure-sql-mi')
        $names | Should -Be $expected
    }
}

Describe 'Get-DbTypeMetadata' {
    It 'maps each db_type to its engine and implementation' {
        $m = Get-DbTypeMetadata -DbType 'azure-sql-mi'
        $m.SourceEngine | Should -Be 'sqlserver'
        $m.Implementation | Should -Be 'sql-managed-instance'
        (Get-DbTypeMetadata -DbType 'azure-flexible').Implementation | Should -Be 'postgres-flexible'
    }

    It 'gives azure-single a fixed PostgreSQL sub_engine' {
        (Get-DbTypeMetadata -DbType 'azure-single').FixedParams.sub_engine | Should -Be 'postgresql'
    }

    It 'rejects an unknown db_type' {
        { Get-DbTypeMetadata -DbType 'aws-rds' } | Should -Throw -ExpectedMessage '*unknown db_type*'
    }
}

Describe 'Resolve-Provider' {
    It 'accepts a valid postgres-flexible target' {
        $target = @{
            name = 'test-pg'
            db_type = 'azure-flexible'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                server_name = 'pg-server'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'accepts a valid mysql-flexible target' {
        $target = @{
            name = 'test-mysql'
            db_type = 'azure-mysql-flexible'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                server_name = 'mysql-server'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'accepts a valid cosmos-postgres target' {
        $target = @{
            name = 'test-cosmos'
            db_type = 'azure-cosmos-postgres'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                cluster_name = 'cosmos-cluster'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'accepts a valid sql-database target' {
        $target = @{
            name = 'test-sql'
            db_type = 'azure-sql-database'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                server_name = 'sql-server'
                database = 'mydb'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'accepts a valid sql-managed-instance target' {
        $target = @{
            name = 'test-sqlmi'
            db_type = 'azure-sql-mi'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                instance_name = 'sqlmi-instance'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'accepts a valid single-server target' {
        $target = @{
            name = 'test-single'
            db_type = 'azure-single'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                server_name = 'single-server'
            }
        }
        { Resolve-Provider $target } | Should -Not -Throw
    }

    It 'throws on unknown db_type' {
        $target = @{
            name = 'test'
            db_type = 'unknown-service'
            params = @{}
        }
        { Resolve-Provider $target } | Should -Throw
    }

    It 'throws on unknown db_type and names it' {
        $target = @{
            name = 'my-target'
            db_type = 'unknown-service'
            params = @{}
        }
        { Resolve-Provider $target } | Should -Throw -ExpectedMessage "*unknown-service*"
    }

    It 'throws on unknown db_type and lists known db_types' {
        $target = @{
            name = 'my-target'
            db_type = 'unknown-service'
            params = @{}
        }
        { Resolve-Provider $target } | Should -Throw -ExpectedMessage "*azure-flexible*"
    }

    It 'throws on missing required param and names the param' {
        $target = @{
            name = 'test-pg'
            db_type = 'azure-flexible'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                # server_name is missing
            }
        }
        { Resolve-Provider $target } | Should -Throw -ExpectedMessage "*server_name*"
    }

    It 'throws on missing required param and names the target' {
        $target = @{
            name = 'my-server'
            db_type = 'azure-flexible'
            params = @{
                subscription = 'sub-1'
                # resource_group and server_name are missing
            }
        }
        { Resolve-Provider $target } | Should -Throw -ExpectedMessage "*my-server*"
    }

    It 'throws on missing multiple required params' {
        $target = @{
            name = 'test-sql'
            db_type = 'azure-sql-database'
            params = @{
                subscription = 'sub-1'
                # resource_group, server_name, database are missing
            }
        }
        { Resolve-Provider $target } | Should -Throw
    }

    It 'cosmos-postgres requires cluster_name not server_name' {
        $target = @{
            name = 'test-cosmos'
            db_type = 'azure-cosmos-postgres'
            params = @{
                subscription = 'sub-1'
                resource_group = 'rg-1'
                server_name = 'wrong-param'
                # cluster_name is missing
            }
        }
        { Resolve-Provider $target } | Should -Throw -ExpectedMessage "*cluster_name*"
    }
}

AfterAll { Remove-Module DbMetrics -ErrorAction SilentlyContinue }
