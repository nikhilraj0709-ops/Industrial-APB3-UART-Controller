param(
    [string]$VivadoRoot = $env:XILINX_VIVADO,
    [switch]$Coverage,
    [ValidateSet(
        "all","smoke","random","serial","stress",
        "tx_stress","reset","ral","integrated"
    )]
    [string]$Only = "all"
)

. "$PSScriptRoot\Common.ps1" -VivadoRoot $VivadoRoot

$Tests = @(
    @{Name="smoke"; Marker="UART UVM SMOKE: PASS"},
    @{Name="random"; Marker="UART UVM RANDOM: PASS"},
    @{Name="serial"; Marker="UART UVM SERIAL: PASS"},
    @{Name="stress"; Marker="UART UVM STRESS SCOREBOARD: PASS"},
    @{Name="tx_stress"; Marker="APB BACKPRESSURE AUDIT: PASS"},
    @{Name="reset"; Marker="UART UVM RESET SCOREBOARD: PASS"},
    @{Name="ral"; Marker="UART UVM RAL: PASS"},
    @{Name="integrated"; Marker="UART INTEGRATED UVM: PASS"}
)

if ($Only -ne "all") {
    $Tests = @(
        $Tests | Where-Object Name -eq $Only
    )
}

$RunID = (Get-Date -Format "yyyyMMdd_HHmmss") +
    "_" + [guid]::NewGuid().ToString("N").Substring(0,8)

$Out = Join-Path $RepoRoot "build\uvm\$RunID"

New-Item -ItemType Directory `
    -Path $Out -Force | Out-Null

$Results = @()

foreach ($Test in $Tests) {

    $Name = $Test.Name

    $Seeds = @(20261129)

    if ($Name -in @("random","serial","tx_stress")) {
        $Seeds = @(20261129,13579,98765)
    }

    foreach ($Seed in $Seeds) {

        $Label = "${Name}_${Seed}"

        $Work = Join-Path $Out $Label

        New-Item -ItemType Directory `
            -Path $Work -Force | Out-Null

        $Top = "uart_uvm_${Name}_tb"
        $Snapshot = "reg_$Name"

        $TB = Join-Path $RepoRoot "tb\uvm\$Top.sv"

        $Sources = @($RTL)

        if ($Name -eq "integrated") {
            $Sources += Join-Path $RepoRoot `
                "tb\uvm\uart_common_pkg.sv"
        }

        $Sources += $TB

        $Status = "FAIL"
        $CoverageStatus = "NOT_REQUESTED"
        $Detail = ""

        Push-Location $Work

        try {

            Write-Host "`nRUNNING: $Label"

            Write-Host "STAGE: COMPILATION"
            & "$Bin\xvlog.bat" `
                -sv -L uvm -i $UVMInclude `
                @Sources -log compile.log

            if ($LASTEXITCODE -ne 0) {
                throw "Compilation failed"
            }

            $ElabArgs = @(
                "work.$Top",
                "-L","uvm",
                "-s",$Snapshot,
                "-debug","typical",
                "-mt","off",
                "-timescale","1ns/1ps",
                "-override_timeunit",
                "-override_timeprecision",
                "-log","elaborate.log"
            )

            if ($Coverage) {
                $ElabArgs += @("-cc_type","sbct")
            }

            Write-Host "STAGE: ELABORATION"
            & "$Bin\xelab.bat" @ElabArgs

            if ($LASTEXITCODE -ne 0) {
                throw "Elaboration failed"
            }

            $SimArgs = @(
                $Snapshot,
                "-sv_seed","$Seed",
                "-runall",
                "-log","simulation.log"
            )

            if ($Coverage) {
                $SimArgs += @(
                    "-cov_db_name",$Snapshot,
                    "-cov_db_dir","."
                )
            }

            Write-Host "STAGE: SIMULATION"
            & "$Bin\xsim.bat" @SimArgs

            $ExitCode = $LASTEXITCODE

            $Log = Get-Content `
                -LiteralPath "simulation.log" -Raw

            $Pass = (
                $ExitCode -eq 0 -and
                $Log.Contains($Test.Marker) -and
                $Log.Contains('$finish called') -and
                $Log -match '(?m)UVM_ERROR\s*:\s*0\s*$' -and
                $Log -match '(?m)UVM_FATAL\s*:\s*0\s*$' -and
                $Log -notmatch '(?im)^[ \t]*(Error|Fatal):'
            )

            if (!$Pass) {
                throw "Simulation acceptance criteria failed"
            }

            $Status = "PASS"

            if ($Coverage) {

                $CoverageStatus = "FAIL"

                $NativeRoot = Join-Path $Work "xsim.codeCov"

                $DBs = @(
                    Get-ChildItem `
                        -LiteralPath $NativeRoot -Directory |
                    Where-Object {
                        Test-Path (
                            Join-Path $_.FullName "xsim.CCInfo"
                        )
                    }
                )

                if ($DBs.Count -ne 1) {
                    throw "Expected one native coverage database"
                }

                $DB = $DBs[0]

                if ((Get-Item (
                    Join-Path $DB.FullName "xsim.CCInfo"
                )).Length -le 0) {
                    throw "Coverage database empty"
                }

                $ReportPath = Join-Path $Work "coverage_html"

                Write-Host "STAGE: NATIVE CODE COVERAGE"
                & "$Bin\xcrg.bat" `
                    -cov_db_dir $Work `
                    -cov_db_name $DB.Name `
                    -cc_report $ReportPath `
                    -log coverage.log

                if ($LASTEXITCODE -ne 0) {
                    throw "Coverage report generation failed"
                }

                $HTML = @(
                    Get-ChildItem -LiteralPath $ReportPath `
                        -Recurse -File -Filter "*.html"
                )

                if ($HTML.Count -eq 0) {
                    throw "Coverage HTML missing"
                }

                $CoverageStatus = "PASS"
            }

            $Detail = "Acceptance criteria satisfied"

        } catch {
            $Detail = $_.Exception.Message
        } finally {
            Pop-Location
        }

        $Results += [PSCustomObject]@{
            Test = $Name
            Seed = $Seed
            Result = $Status
            Coverage = $CoverageStatus
            Detail = $Detail
            Log = "$Label/simulation.log"
        }

        $Results | Export-Csv `
            "$Out\Regression_Summary.csv" `
            -NoTypeInformation

        Write-Host "$Label : SIM=$Status COVERAGE=$CoverageStatus"
    }
}

Test-RTLIntegrity

$Results | Format-Table -AutoSize

$Failures = @(
    $Results | Where-Object {
        $_.Result -ne "PASS" -or
        ($Coverage -and $_.Coverage -ne "PASS")
    }
)

Write-Host "RESULT_DIRECTORY=$Out"

if ($Failures.Count -gt 0) {
    throw "One or more requested regression gates failed"
}

Write-Host "REGRESSION_CASES=$($Results.Count)"
Write-Host "RTL_INTEGRITY=15/15 PASS"
Write-Host "REQUESTED_REGRESSION=PASS"

