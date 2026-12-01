param(
    [switch]$Coverage,
    [switch]$MultiSeed, [string]$Only = ""
)

$ErrorActionPreference = "Stop"

$p = Split-Path $PSScriptRoot -Parent
$bin = "C:\2025.1\Vivado\bin"

$env:XILINX_VIVADO = "C:\2025.1\Vivado"

$inc = "$env:XILINX_VIVADO\data\system_verilog\uvm_1.2"

$rtl = @(
    "$p\rtl\uart_baud_programmable.sv",
    "$p\rtl\uart_tx_configurable.sv",
    "$p\rtl\uart_rx_configurable.sv",
    "$p\rtl\uart_sync_fifo.sv",
    "$p\rtl\uart_irq_controller.sv",
    "$p\rtl\uart_full_duplex_prog.sv",
    "$p\rtl\uart_buffered_prog.sv",
    "$p\rtl\uart_apb_irq_prog.sv"
)

$tests = @(
    @{Name="smoke"; Marker="UART UVM SMOKE: PASS"},
    @{Name="random"; Marker="UART UVM RANDOM: PASS"},
    @{Name="serial"; Marker="UART UVM SERIAL: PASS"},
    @{Name="stress"; Marker="UART UVM STRESS SCOREBOARD: PASS"},
    @{Name="tx_stress"; Marker="APB BACKPRESSURE AUDIT: PASS"},
    @{Name="reset"; Marker="UART UVM RESET SCOREBOARD: PASS"},
    @{Name="ral"; Marker="UART UVM RAL: PASS"}
)


$tests += @{
    Name="integrated"
    Marker="UART INTEGRATED UVM: PASS"
}

if ($Only) {
    $tests = @($tests | Where-Object {
        $_.Name -eq $Only
    })
    if ($tests.Count -ne 1) {
        throw "Unknown test: $Only"
    }
}

$before = @(foreach ($f in $rtl) {
    Get-FileHash -LiteralPath $f -Algorithm SHA256
})

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$out = "$p\results\uvm\automated_$stamp"

New-Item -ItemType Directory -Path $out -Force |
    Out-Null

$report = @()

foreach ($test in $tests) {

    $name = $test.Name
    $top = "uart_uvm_${name}_tb"
    $tb = "$p\tb\uvm\$top.sv"

    $work = "$out\$name"
    $snapshot = "reg_$name"

    New-Item -ItemType Directory `
        -Path $work -Force | Out-Null

    Push-Location $work

    try {

        $sources = $rtl + @($tb)
    if ($name -eq "integrated") {
        $sources = $rtl + @("$p\tb\uvm\uart_common_pkg.sv",$tb)
    }

        Write-Host "COMPILING: $name"

        & "$bin\xvlog.bat" `
            -sv -L uvm -i $inc `
            @sources -log compile.log

        if ($LASTEXITCODE -ne 0) {
            throw "COMPILATION FAILED: $name"
        }

        $elab = @(
            "work.$top",
            "-L","uvm",
            "-s",$snapshot,
            "-debug","typical",
            "-mt","off",
            "-timescale","1ns/1ps",
            "-override_timeunit",
            "-override_timeprecision",
            "-log","elaborate.log"
        )

        if ($Coverage) {
            $elab += @("-cc_type","sbct")
        }

        & "$bin\xelab.bat" @elab

        if ($LASTEXITCODE -ne 0) {
            throw "ELABORATION FAILED: $name"
        }

        $seeds = @(20261129)

        if ($MultiSeed -and
            $name -in @("random","serial","tx_stress")) {

            $seeds = @(20261129,13579,98765)
        }

        foreach ($seed in $seeds) {

            $logFile = "simulate_$seed.log"
            $db = "${snapshot}_$seed"

            $simArgs = @(
                $snapshot,
                "-sv_seed","$seed",
                "-runall",
                "-log",$logFile
            )

            if ($Coverage) {

                $simArgs += @(
                    "-cov_db_name",$db,
                    "-cov_db_dir","."
                )
            }

            $timer = [Diagnostics.Stopwatch]::StartNew()

            & "$bin\xsim.bat" @simArgs

            $exitCode = $LASTEXITCODE

            $timer.Stop()

            $log = ""

            if (Test-Path $logFile) {
                $log = Get-Content $logFile -Raw
            }

            $pass = (
                $exitCode -eq 0 -and
                $log.Contains($test.Marker) -and
                $log.Contains('$finish called') -and
                $log -match '(?m)UVM_ERROR\s*:\s*0\s*$' -and
                $log -match '(?m)UVM_FATAL\s*:\s*0\s*$' -and
                $log -notmatch '(?im)^[ \t]*(Error|Fatal):'
            )

            $result = "FAIL"

            if ($pass) {
                $result = "PASS"
            }

            $report += [PSCustomObject]@{
                Test = $name
                Seed = $seed
                Result = $result
                RuntimeSeconds = [math]::Round(
                    $timer.Elapsed.TotalSeconds,2
                )
                Log = "$work\$logFile"
            }

            $report | Export-Csv `
                "$out\Regression_Summary.csv" `
                -NoTypeInformation

            if (!$pass) {
                throw "REGRESSION FAILED: $name seed=$seed"
            }


            if ($Coverage) {

                $nativeRoot = Join-Path $work "xsim.codeCov"

                $candidates = @(
                    Get-ChildItem `
                        -LiteralPath $nativeRoot `
                        -Directory |
                    Where-Object {

                        $validName = (
                            $_.Name -eq "reg_$name" -or
                            $_.Name -eq $db
                        )

                        $validName -and (
                            Test-Path (
                                Join-Path $_.FullName "xsim.CCInfo"
                            )
                        )
                    }
                )

                if ($candidates.Count -ne 1) {
                    throw "EXPECTED ONE NATIVE DB: $name seed=$seed"
                }

                $actual = $candidates[0]

                $actualName = $actual.Name

                $info = Get-Item (
                    Join-Path $actual.FullName "xsim.CCInfo"
                )

                if ($info.Length -le 0) {
                    throw "EMPTY CODE COVERAGE DATABASE"
                }

                # Preserve each seed independently.

                $archiveRoot = Join-Path `
                    $work "native_coverage_$seed"

                $archiveDBRoot = Join-Path `
                    $archiveRoot "xsim.codeCov"

                New-Item -ItemType Directory `
                    -Path $archiveDBRoot -Force |
                    Out-Null

                $destination = Join-Path `
                    $archiveDBRoot $actualName

                if (Test-Path $destination) {
                    throw "COVERAGE ARCHIVE ALREADY EXISTS"
                }

                Move-Item `
                    -LiteralPath $actual.FullName `
                    -Destination $destination

                $savedDB = Join-Path `
                    $destination "xsim.CCInfo"

                if (!(Test-Path $savedDB)) {
                    throw "COVERAGE ARCHIVE FAILED"
                }

                # Generate native code coverage report.

                $reportPath = Join-Path `
                    $archiveRoot "html"

                & "$bin\xcrg.bat" `
                    -cov_db_dir $archiveRoot `
                    -cov_db_name $actualName `
                    -cc_report $reportPath `
                    -log "coverage_$seed.log"

                if ($LASTEXITCODE -ne 0) {
                    throw "NATIVE COVERAGE REPORT FAILED"
                }

                $htmlFiles = @(
                    Get-ChildItem $reportPath `
                        -Recurse -File -Filter "*.html"
                )

                if ($htmlFiles.Count -eq 0) {
                    throw "NATIVE COVERAGE HTML MISSING"
                }

                Write-Host "NATIVE COVERAGE SAVED: $name seed=$seed"

                Write-Host "ACTUAL DATABASE: $actualName"

            }

            Write-Host "$name SEED $seed PASS" `
                -ForegroundColor Green
        }
    }
    finally {
        Pop-Location
    }
}

$after = @(foreach ($f in $rtl) {
    Get-FileHash -LiteralPath $f -Algorithm SHA256
})

if (Compare-Object $before $after -Property Path,Hash) {
    throw "RTL INTEGRITY FAILED"
}

$after | Export-Csv `
    "$out\RTL_SHA256.csv" -NoTypeInformation

$report | Format-Table -AutoSize

Write-Host "================================"
Write-Host "TOTAL REGRESSIONS: $($report.Count)"
Write-Host "RTL SOURCE INTEGRITY: PASS"
Write-Host "AUTOMATED REGRESSION: PASS" `
    -ForegroundColor Green
Write-Host "RESULT DIRECTORY: $out"
Write-Host "================================"


