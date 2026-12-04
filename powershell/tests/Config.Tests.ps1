BeforeAll { Import-Module (Join-Path $PSScriptRoot '..' 'DbMetrics' 'DbMetrics.psd1') -Force }

Describe 'Import-TargetConfig' {
    BeforeEach {
        $testDir = [System.IO.Path]::GetTempPath()
        $testFile = Join-Path $testDir "config-test-$([guid]::NewGuid()).json"
    }

    AfterEach {
        if (Test-Path $testFile) { Remove-Item $testFile -Force }
    }

    Context 'Valid configurations' {
        It 'loads a single valid target' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result.Count | Should -Be 1
            $result[0].name | Should -Be 'my-pg'
        }

        It 'returns an array for a single-target config (array-safety)' {
            $json = @{
                targets = @(@{
                    name = 'single'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result -is [array] | Should -Be $true
            $result.Count | Should -Be 1
        }

        It 'loads multiple valid targets' {
            $json = @{
                targets = @(
                    @{
                        name = 't1'
                        cloud = 'azure'
                        db_type = 'azure-flexible'
                        subscription = 'sub-1'
                        resource_group = 'rg-1'
                        server_name = 'pg-server'
                    },
                    @{
                        name = 't2'
                        cloud = 'azure'
                        db_type = 'azure-mysql-flexible'
                        subscription = 'sub-1'
                        resource_group = 'rg-1'
                        server_name = 'mysql-server'
                    }
                )
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result.Count | Should -Be 2
            $result[0].name | Should -Be 't1'
            $result[1].name | Should -Be 't2'
        }

        It 'merges defaults into targets' {
            $json = @{
                defaults = @{
                    subscription = 'shared-sub'
                    resource_group = 'shared-rg'
                }
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result[0].params['subscription'] | Should -Be 'shared-sub'
            $result[0].params['resource_group'] | Should -Be 'shared-rg'
        }

        It 'target values override defaults' {
            $json = @{
                defaults = @{
                    subscription = 'default-sub'
                    hours = 6
                }
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'override-sub'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result[0].params['subscription'] | Should -Be 'override-sub'
            $result[0].hours | Should -Be 6
        }

        It 'splits known fields from params' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    hours = 2
                    interval = 'PT5M'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                    custom_field = 'custom-value'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result[0].name | Should -Be 'my-pg'
            $result[0].cloud | Should -Be 'azure'
            $result[0].db_type | Should -Be 'azure-flexible'
            $result[0].hours | Should -Be 2
            $result[0].interval | Should -Be 'PT5M'
            $result[0].params['subscription'] | Should -Be 'sub-1'
            $result[0].params['custom_field'] | Should -Be 'custom-value'
        }

        It 'omits hours when not provided' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            ('hours' -in $result[0].Keys) | Should -Be $false
        }

        It 'omits interval when not provided' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            ('interval' -in $result[0].Keys) | Should -Be $false
        }
    }

    Context 'Validation: Missing required fields' {
        It 'throws when name is missing' {
            $json = @{
                targets = @(@{
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*name*"
        }

        It 'defaults cloud to azure when it is missing' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result[0].cloud | Should -Be 'azure'
        }

        It "rejects the 1.x 'service' key" {
            $json = @{
                targets = @(@{
                    name = 'old'
                    service = 'postgres-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*replaced by 'db_type'*"
        }

        It 'throws when db_type is missing' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*db_type*"
        }

        It 'error names the target when missing required field' {
            $json = @{
                targets = @(@{
                    name = 'my-target'
                    cloud = 'azure'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*my-target*"
        }

        It 'error uses index when target has no name' {
            $json = @{
                targets = @(@{
                    cloud = 'azure'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*0*"
        }
    }

    Context 'Validation: Unknown db_type' {
        It 'throws when db_type is unknown' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'unknown-service'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*unknown-service*"
        }

        It 'unknown db_type error names the target' {
            $json = @{
                targets = @(@{
                    name = 'my-target'
                    cloud = 'azure'
                    db_type = 'unknown-service'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*my-target*"
        }

        It 'unknown db_type error lists known db_types' {
            $json = @{
                targets = @(@{
                    name = 'my-target'
                    cloud = 'azure'
                    db_type = 'nope'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*azure-flexible*"
        }
    }

    Context 'Validation: Cloud mismatch' {
        It 'throws when cloud does not match db_type' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'aws'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*cloud*"
        }

        It 'cloud mismatch error names the target' {
            $json = @{
                targets = @(@{
                    name = 'my-target'
                    cloud = 'aws'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'pg-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*my-target*"
        }
    }

    Context 'Validation: Missing required params' {
        It 'throws when postgres-flexible is missing server_name' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*server_name*"
        }

        It 'throws when cosmos-postgres is missing cluster_name' {
            $json = @{
                targets = @(@{
                    name = 'my-cosmos'
                    cloud = 'azure'
                    db_type = 'azure-cosmos-postgres'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*cluster_name*"
        }

        It 'throws when sql-database is missing database' {
            $json = @{
                targets = @(@{
                    name = 'my-sql'
                    cloud = 'azure'
                    db_type = 'azure-sql-database'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                    server_name = 'sql-server'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*database*"
        }

        It 'missing required param error names the target' {
            $json = @{
                targets = @(@{
                    name = 'my-pg'
                    cloud = 'azure'
                    db_type = 'azure-flexible'
                    subscription = 'sub-1'
                    resource_group = 'rg-1'
                })
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*my-pg*"
        }
    }

    Context 'Structural validation' {
        It 'throws when targets key is missing' {
            $json = @{
                defaults = @{}
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*targets*"
        }

        It 'throws when targets list is empty' {
            $json = @{
                targets = @()
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            { Import-TargetConfig -Path $testFile } | Should -Throw -ExpectedMessage "*targets*"
        }
    }

    Context 'Complex scenarios' {
        It 'handles all 6 Azure db_types' {
            $json = @{
                defaults = @{
                    subscription = 'default-sub'
                    resource_group = 'default-rg'
                }
                targets = @(
                    @{
                        name = 'postgres'
                        cloud = 'azure'
                        db_type = 'azure-flexible'
                        server_name = 'pg'
                    },
                    @{
                        name = 'mysql'
                        cloud = 'azure'
                        db_type = 'azure-mysql-flexible'
                        server_name = 'my'
                    },
                    @{
                        name = 'cosmos'
                        cloud = 'azure'
                        db_type = 'azure-cosmos-postgres'
                        cluster_name = 'cos'
                    },
                    @{
                        name = 'sql-db'
                        cloud = 'azure'
                        db_type = 'azure-sql-database'
                        server_name = 'sql'
                        database = 'db'
                    },
                    @{
                        name = 'sql-mi'
                        cloud = 'azure'
                        db_type = 'azure-sql-mi'
                        instance_name = 'sqlmi'
                    },
                    @{
                        name = 'single'
                        cloud = 'azure'
                        db_type = 'azure-single'
                        server_name = 'single'
                    }
                )
            } | ConvertTo-Json
            Set-Content -Path $testFile -Value $json

            $result = Import-TargetConfig -Path $testFile
            $result.Count | Should -Be 6
            $result[0].db_type | Should -Be 'azure-flexible'
            $result[5].db_type | Should -Be 'azure-single'
        }
    }
}

AfterAll { Remove-Module DbMetrics -ErrorAction SilentlyContinue }
