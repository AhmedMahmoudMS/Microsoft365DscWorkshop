BeforeAll {
    Import-Module -Name InvokeBuild -ErrorAction Stop

    $script:repositoryRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    $script:taskFile = Join-Path -Path $script:repositoryRoot -ChildPath '.build\Export\DeltaReport.ps1'
    $script:pipelineFile = Join-Path -Path $script:repositoryRoot -ChildPath 'pipelines\deltaReport.yml'
    $script:previousOutputDirectory = Get-Variable -Name OutputDirectory -Scope Global -ErrorAction SilentlyContinue
    $script:previousDeltaReportInputDirectory = $env:DeltaReportInputDirectory
    $script:previousDeltaReportSourceTenant = $env:DeltaReportSourceTenant
    $script:previousFailDeltaReport = Get-Variable -Name FailDeltaReport -Scope Global -ErrorAction SilentlyContinue
    $script:previousDeltaReportStagingPath = Get-Variable -Name DeltaReportStagingPath -Scope Global -ErrorAction SilentlyContinue

    function global:Join-M365DSCConfiguration {
        param($ConfigurationFile, $ConfigurationPath)

        $null = $ConfigurationFile, $ConfigurationPath
        return 'Configuration Merged { }'
    }

    function global:New-M365DSCDeltaReport {
        param($Source, $Destination, $OutputPath, $Type, $DriftOnly)

        if ((Get-Variable -Name FailDeltaReport -Scope Global -ValueOnly -ErrorAction SilentlyContinue))
        {
            Set-Variable -Name DeltaReportStagingPath -Scope Global -Value (Split-Path -Path $Source -Parent)
            throw 'Test report generation failure'
        }

        $null = $Destination, $Type, $DriftOnly
        Set-Content -Path $OutputPath -Value '<html>report</html>'
    }
}

AfterAll {
    Remove-Item -Path Function:\global:Join-M365DSCConfiguration -ErrorAction SilentlyContinue
    Remove-Item -Path Function:\global:New-M365DSCDeltaReport -ErrorAction SilentlyContinue

    if ($script:previousOutputDirectory)
    {
        Set-Variable -Name OutputDirectory -Scope Global -Value $script:previousOutputDirectory.Value
    }
    else
    {
        Remove-Variable -Name OutputDirectory -Scope Global -ErrorAction SilentlyContinue
    }

    if ($script:previousFailDeltaReport)
    {
        Set-Variable -Name FailDeltaReport -Scope Global -Value $script:previousFailDeltaReport.Value
    }
    else
    {
        Remove-Variable -Name FailDeltaReport -Scope Global -ErrorAction SilentlyContinue
    }

    if ($script:previousDeltaReportStagingPath)
    {
        Set-Variable -Name DeltaReportStagingPath -Scope Global -Value $script:previousDeltaReportStagingPath.Value
    }
    else
    {
        Remove-Variable -Name DeltaReportStagingPath -Scope Global -ErrorAction SilentlyContinue
    }

    if ($null -eq $script:previousDeltaReportInputDirectory)
    {
        Remove-Item -Path Env:\DeltaReportInputDirectory -ErrorAction SilentlyContinue
    }
    else
    {
        Set-Item -Path Env:\DeltaReportInputDirectory -Value $script:previousDeltaReportInputDirectory
    }

    if ($null -eq $script:previousDeltaReportSourceTenant)
    {
        Remove-Item -Path Env:\DeltaReportSourceTenant -ErrorAction SilentlyContinue
    }
    else
    {
        Set-Item -Path Env:\DeltaReportSourceTenant -Value $script:previousDeltaReportSourceTenant
    }
}

Describe 'Delta report artifact' {
    It 'does not log the full process environment in the pipeline' {
        Get-Content -Path $script:pipelineFile -Raw | Should -Not -Match 'dir\s+-Path\s+env:'
    }

    It 'publishes report files without merged tenant configurations' {
        $inputDirectory = Join-Path -Path $TestDrive -ChildPath 'input'
        $outputDirectory = Join-Path -Path $TestDrive -ChildPath 'output'

        foreach ($tenant in 'source', 'destination') {
            $resourceDirectory = Join-Path -Path (Join-Path -Path $inputDirectory -ChildPath $tenant) -ChildPath 'AADApplication'
            New-Item -Path $resourceDirectory -ItemType Directory -Force | Out-Null
            Set-Content -Path (Join-Path -Path $resourceDirectory -ChildPath 'M365TenantConfig.ps1') -Value "Configuration $tenant { }"
        }

        Set-Variable -Name OutputDirectory -Scope Global -Value $outputDirectory
        $env:DeltaReportInputDirectory = $inputDirectory
        $env:DeltaReportSourceTenant = 'source'

        Invoke-Build -File $script:taskFile -Task NewM365DscDeltaReport | Out-Null

        $artifactFiles = @(Get-ChildItem -Path (Join-Path -Path $outputDirectory -ChildPath 'DeltaReport') -File)
        $artifactFiles | Should -HaveCount 1
        $artifactFiles.Extension | Should -Be '.html'
    }

    It 'cleans merged configurations when report generation fails' {
        $inputDirectory = Join-Path -Path $TestDrive -ChildPath 'failure-input'
        $outputDirectory = Join-Path -Path $TestDrive -ChildPath 'failure-output'

        foreach ($tenant in 'source', 'destination') {
            $resourceDirectory = Join-Path -Path (Join-Path -Path $inputDirectory -ChildPath $tenant) -ChildPath 'AADApplication'
            New-Item -Path $resourceDirectory -ItemType Directory -Force | Out-Null
            Set-Content -Path (Join-Path -Path $resourceDirectory -ChildPath 'M365TenantConfig.ps1') -Value "Configuration $tenant { }"
        }

        Set-Variable -Name OutputDirectory -Scope Global -Value $outputDirectory
        $env:DeltaReportInputDirectory = $inputDirectory
        $env:DeltaReportSourceTenant = 'source'
        Set-Variable -Name FailDeltaReport -Scope Global -Value $true

        { Invoke-Build -File $script:taskFile -Task NewM365DscDeltaReport } | Should -Throw '*Test report generation failure*'

        Test-Path -Path (Get-Variable -Name DeltaReportStagingPath -Scope Global -ValueOnly) | Should -BeFalse
    }
}
