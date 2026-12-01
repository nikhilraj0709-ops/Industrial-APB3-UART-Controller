param(
    [string]$VivadoRoot = $env:XILINX_VIVADO,

    [ValidateSet(
        "all",
        "baseline_gap",
        "corrected_gap",
        "baseline_ab",
        "corrected_ab",
        "gapless_functional",
        "reset_idle",
        "apb_sva",
        "uvm_reset",
        "uvm_stress"
    )]
    [string]$Only = "all"
)

. "$PSScriptRoot\Common.ps1" -VivadoRoot $VivadoRoot

$Engineering = "$RepoRoot\results\engineering"

$Gap = "$Engineering\tx_gap_confirmation_20261130_182541"

$AB = "$Engineering\gapless_tx_candidate_20261130_182926"

$Functional = "$Engineering\gapless_functional_regression_20261130_183308"

$Reset = "$Engineering\gapless_production_integration_20261130_184323"

$Closure = "$Engineering\final_assertion_closure_fixed_20261130_194908\tb"

$CurrentTX = "$RepoRoot\rtl\uart_tx_configurable.sv"

$OriginalTX = "$RepoRoot\revisions\original\uart_tx_configurable.sv"

$ExpectedOriginal = "D50E5CDDB541D136ADE6F7C7C3857FF83DFA137F0F0030E8F14DECF2EF0FA06E"

if ((Get-FileHash $OriginalTX -Algorithm SHA256).Hash -ne $ExpectedOriginal) {
    throw "Original TX integrity failed"
}

$Board = "$RepoRoot\hardware\final_board\uart_boolean_demo.sv"

$OriginalRTL = @(
    foreach ($Path in $RTL) {
        if ((Split-Path $Path -Leaf) -eq "uart_tx_configurable.sv") {
            $OriginalTX
        } else {
            $Path
        }
    }
)

$CornerSources = @(
    Get-ChildItem -LiteralPath $Closure `
        -Filter "uart_cov_*.sv" -File |
        Sort-Object Name |
        Select-Object -ExpandProperty FullName
)

$Cases = @(

    @{
        Name = "baseline_gap"
        Top = "tb_tx_gap"
        Sources = @($OriginalTX, "$Gap\tb_tx_gap.sv")
        UVM = $false
        Markers = @(
            "CONFIGURATIONS=6/6",
            "INTERVALS_CHECKED=48/48",
            "EXTRA_GAP_INTERVALS=48",
            "GAPLESS_INTERVALS=0",
            "UNEXPECTED_INTERVALS=0",
            "TX_EXTRA_GAP_BUG=CONFIRMED"
        )
    },

    @{
        Name = "corrected_gap"
        Top = "tb_tx_gap"
        Sources = @($CurrentTX, "$Gap\tb_tx_gap.sv")
        UVM = $false
        Markers = @(
            "CONFIGURATIONS=6/6",
            "INTERVALS_CHECKED=48/48",
            "EXTRA_GAP_INTERVALS=0",
            "GAPLESS_INTERVALS=48",
            "UNEXPECTED_INTERVALS=0",
            "TX_EXTRA_GAP_BUG=NOT_REPRODUCED"
        )
    },

    @{
        Name = "baseline_ab"
        Top = "tb_continuous_ab"
        Sources = @($OriginalRTL) + @(
            $Board,
            "$AB\tb_continuous_ab.sv"
        )
        UVM = $false
        Markers = @(
            "TX_BYTES=1024",
            "RX_BYTES=965",
            "MISSING_BYTES=59",
            "RX_OVERRUN_EVENTS=59",
            "CONTINUOUS_AB_STATUS=FAIL"
        )
    },

    @{
        Name = "corrected_ab"
        Top = "tb_continuous_ab"
        Sources = @($RTL) + @(
            $Board,
            "$AB\tb_continuous_ab.sv"
        )
        UVM = $false
        Markers = @(
            "TX_BYTES=1024",
            "RX_BYTES=1024",
            "MISSING_BYTES=0",
            "POSITIONAL_MISMATCHES=0",
            "RX_OVERRUN_EVENTS=0",
            "OTHER_ERROR_EVENTS=0",
            "MONITOR_STOP_ERRORS=0",
            "BOARD_FAULT_LED=0",
            "CONTINUOUS_AB_STATUS=PASS"
        )
    },

    @{
        Name = "gapless_functional"
        Top = "tb_gapless_functional"
        Sources = @(
            $CurrentTX,
            "$Functional\tb_gapless_functional.sv"
        )
        UVM = $false
        Markers = @(
            "ACCEPTED_FRAMES=5704/5704",
            "COMPLETED_FRAMES=5704/5704",
            "VERIFIED_FRAMES=5704/5704",
            "EXHAUSTIVE_PAYLOAD_COVERAGE=1536/1536",
            "FORMAT_TRANSITION_COVERAGE=36/36",
            "SERIAL_BIT_CHECKS=63673",
            "GAP_CHECKS=5703/5703",
            "GAP_ERRORS=0",
            "DATA_ERRORS=0",
            "PARITY_ERRORS=0",
            "STOP_ERRORS=0",
            "HANDSHAKE_ERRORS=0",
            "GAPLESS_FUNCTIONAL_STATUS=PASS"
        )
    },

    @{
        Name = "reset_idle"
        Top = "tb_gapless_reset_idle"
        Sources = @(
            $CurrentTX,
            "$Reset\tb_gapless_reset_idle.sv"
        )
        UVM = $false
        Markers = @(
            "RESET_INTERRUPTION_TESTS=67/67",
            "RESET_RECOVERY_FRAMES=67/67",
            "SPARSE_TRAFFIC_FRAMES=128/128",
            "IDLE_CHECK_WINDOWS=196/196",
            "TOTAL_ERRORS=0",
            "RESET_IDLE_GATE=PASS"
        )
    },

    @{
        Name = "apb_sva"
        Top = "uart_release_apb_sva_tb"
        Sources = @($RTL) + @($CornerSources) + @(
            "$Closure\uart_release_apb_sva_tb.sv"
        )
        UVM = $false
        Markers = @(
            "UNIFIED PHASES: 4/4 PASS",
            "UNIFIED NATIVE REGRESSION: PASS",
            "PATCH_APB_SVA: 10/10 ACTIVE"
        )
    },

    @{
        Name = "uvm_reset"
        Top = "uart_uvm_reset_tb"
        Sources = @($RTL) + @(
            "$Closure\uart_uvm_reset_tb.sv"
        )
        UVM = $true
        Markers = @(
            "UART UVM RESET SCOREBOARD: PASS",
            "PATCH_FUNCTIONAL reset BINS=3/3 COVERAGE=100.00",
            "ADVANCED UVM RESET: PASS"
        )
    },

    @{
        Name = "uvm_stress"
        Top = "uart_uvm_stress_tb"
        Sources = @($RTL) + @(
            "$Closure\uart_uvm_stress_tb.sv"
        )
        UVM = $true
        Markers = @(
            "UART UVM STRESS SCOREBOARD: PASS",
            "PATCH_FUNCTIONAL stress BINS=6/6 COVERAGE=100.00",
            "ADVANCED UVM STRESS: PASS"
        )
    }
)

if ($Only -ne "all") {
    $Cases = @(
        $Cases | Where-Object Name -eq $Only
    )
}

if ($Cases.Count -eq 0) {
    throw "No test selected"
}

foreach ($Case in $Cases) {

    foreach ($Source in $Case.Sources) {

        if (!(Test-Path -LiteralPath $Source -PathType Leaf)) {
            throw "Missing source: $Source"
        }
    }
}

$RunID = (Get-Date -Format "yyyyMMdd_HHmmss") +
    "_" + [guid]::NewGuid().ToString("N").Substring(0,8)

$Out = "$RepoRoot\build\functional\$RunID"

New-Item -ItemType Directory `
    -Path $Out -Force | Out-Null

$Results = @()

foreach ($Case in $Cases) {

    $Name = $Case.Name

    $Work = Join-Path $Out $Name

    New-Item -ItemType Directory `
        -Path $Work -Force | Out-Null

    Push-Location $Work

    $Status = "FAIL"
    $Detail = ""

    try {

        Write-Host "`n================================"
        Write-Host "TEST=$Name"
        Write-Host "================================"

        $CompileArgs = @("-sv")

        if ($Case.UVM) {
            $CompileArgs += @(
                "-L","uvm","-i",$UVMInclude
            )
        }

        $Sources = @($Case.Sources)

        Write-Host "STAGE: COMPILATION"

        & "$Bin\xvlog.bat" `
            @CompileArgs @Sources -log compile.log

        if ($LASTEXITCODE -ne 0) {
            throw "Compilation failed"
        }

        $ElabArgs = @(
            "work.$($Case.Top)",
            "-s","release_test",
            "-debug","typical",
            "-mt","off",
            "-timescale","1ns/1ps",
            "-override_timeunit",
            "-override_timeprecision",
            "-log","elaborate.log"
        )

        if ($Case.UVM) {
            $ElabArgs += @("-L","uvm")
        }

        Write-Host "STAGE: ELABORATION"

        & "$Bin\xelab.bat" @ElabArgs

        if ($LASTEXITCODE -ne 0) {
            throw "Elaboration failed"
        }

        Write-Host "STAGE: SIMULATION"

        & "$Bin\xsim.bat" `
            release_test `
            -sv_seed 20261129 `
            -runall `
            -log simulation.log

        if ($LASTEXITCODE -ne 0) {
            throw "Simulation execution failed"
        }

        $Log = Get-Content "simulation.log" -Raw

        if (!$Log.Contains('$finish called')) {
            throw "Incomplete simulation"
        }

        if ($Log -match '(?im)^\s*(Fatal|Error)\s*:') {
            throw "Simulator reported an error"
        }

        foreach ($Marker in $Case.Markers) {

            $Pattern = '(?m)^\s*' +
                [regex]::Escape($Marker) + '\s*$'

            if ($Log -notmatch $Pattern) {
                throw "Reference result not reproduced: $Marker"
            }
        }

        if ($Case.UVM) {

            if (
                $Log -notmatch '(?m)UVM_ERROR\s*:\s*0\s*$' -or
                $Log -notmatch '(?m)UVM_FATAL\s*:\s*0\s*$'
            ) {
                throw "UVM error or fatal detected"
            }

            if ($Log -match 'Functional Coverage Database has not been updated') {
                throw "Functional coverage database not updated"
            }
        }

        $Status = "PASS"

        if ($Name -eq "baseline_ab") {
            $Detail = "Expected historical failure reproduced"
        }
        elseif ($Name -eq "baseline_gap") {
            $Detail = "Expected historical TX gap reproduced"
        }
        else {
            $Detail = "Reference acceptance criteria reproduced"
        }

    }
    catch {
        $Detail = $_.Exception.Message
    }
    finally {
        Pop-Location
    }

    $Results += [PSCustomObject]@{
        Test = $Name
        Reproduction = $Status
        Detail = $Detail
        Log = "$Name/simulation.log"
    }

    $Results | Export-Csv `
        "$Out\Functional_Results.csv" `
        -NoTypeInformation

    Write-Host "REPRODUCTION=$Status"
    Write-Host "DETAIL=$Detail"
}

Test-RTLIntegrity

$Results | Format-Table -AutoSize

$Passed = @(
    $Results | Where-Object Reproduction -eq "PASS"
).Count

Write-Host "REPRODUCED_CASES=$Passed/$($Cases.Count)"
Write-Host "RESULT_DIRECTORY=$Out"
Write-Host "RTL_INTEGRITY=15/15 PASS"

if ($Passed -ne $Cases.Count) {
    throw "One or more reference results were not reproduced"
}

Write-Host "FUNCTIONAL_REPRODUCTION=PASS"
