param(
    [string]$OutputDir,
    [string]$BitHash
)

$ErrorActionPreference = "Stop"

$Bauds = @(9600,115200,230400,1000000)

$Formats = @(
    @{Name="8N2"; Parity="None"; Stops=2; SW2=0; SW3=0}
    @{Name="8E1"; Parity="Even"; Stops=1; SW2=1; SW3=0}
    @{Name="8E2"; Parity="Even"; Stops=2; SW2=1; SW3=0}
    @{Name="8O1"; Parity="Odd";  Stops=1; SW2=0; SW3=1}
    @{Name="8O2"; Parity="Odd";  Stops=2; SW2=0; SW3=1}
)

$Results = New-Object 'System.Collections.Generic.List[object]'

$Summaries = New-Object 'System.Collections.Generic.List[object]'

$ConfigID = 0

foreach ($Baud in $Bauds) {

    foreach ($Format in $Formats) {

        $ConfigID++

        $SW0 = [int]($Baud -in @(9600,1000000))
        $SW1 = [int]($Baud -in @(230400,1000000))
        $SW2 = $Format.SW2
        $SW3 = $Format.SW3
        $SW4 = [int]($Format.Stops -eq 2)

        $Display = "{0:D8}" -f $Baud

        $Name = $Format.Name

        Write-Host "`n==================================" -ForegroundColor Cyan
        Write-Host "CONFIGURATION $ConfigID / 20"
        Write-Host "BAUD: $Baud"
        Write-Host "FORMAT: $Name"
        Write-Host "=================================="

        Write-Host "SW4 = $SW4"
        Write-Host "SW3 = $SW3"
        Write-Host "SW2 = $SW2"
        Write-Host "SW1 = $SW1"
        Write-Host "SW0 = $SW0"

        Write-Host "`n1 = ON, 0 = OFF"
        Write-Host "Press and release BTN0"
        Write-Host "Expected display: $Display"
        Write-Host "LD0 must be ON"
        Write-Host "LD2 must be OFF"

        $Confirm = Read-Host "Type YES to begin, SKIP to skip"

        if ($Confirm -ne "YES") {

            $Summaries.Add([PSCustomObject]@{
                Config_ID = $ConfigID
                Baud = $Baud
                Format = $Name
                Planned = 256
                Attempted = 0
                Passed = 0
                Failed = 0
                Untested = 256
                Status = "SKIPPED"
                Reason = "CONFIG_NOT_CONFIRMED"
            })

            $Summaries | Export-Csv `
                (Join-Path $OutputDir "matrix_summary.csv") `
                -NoTypeInformation

            continue
        }

        $Port = New-Object System.IO.Ports.SerialPort

        $Port.PortName = "COM6"
        $Port.BaudRate = $Baud
        $Port.DataBits = 8

        $Port.Parity = [System.Enum]::Parse(
            [System.IO.Ports.Parity],
            $Format.Parity
        )

        $Port.StopBits = [System.IO.Ports.StopBits]::One

        if ($Format.Stops -eq 2) {
            $Port.StopBits = [System.IO.Ports.StopBits]::Two
        }

        $Port.Handshake = [System.IO.Ports.Handshake]::None
        $Port.ReadTimeout = 3000
        $Port.WriteTimeout = 3000

        $Port.DtrEnable = $false
        $Port.RtsEnable = $false

        $Port.DiscardNull = $false
        $Port.ParityReplace = 0

        $Passed = 0
        $Failed = 0
        $Attempted = 0

        $FatalReason = ""

        $ConfigResults = New-Object `
            'System.Collections.Generic.List[object]'

        $Timer = [System.Diagnostics.Stopwatch]::StartNew()

        try {

            $Port.Open()

            Start-Sleep -Milliseconds 500

            $Port.DiscardInBuffer()
            $Port.DiscardOutBuffer()

            $Directed = @(0x55,0xAA,0x00,0xFF,0x01,0xFE)

            $Values = $Directed + @(
                0..255 | Where-Object {
                    $_ -notin $Directed
                }
            )

            foreach ($Value in $Values) {

                $Attempted++

                $Rx = -1
                $Status = "FAIL"
                $Reason = ""

                [byte[]]$Tx = @([byte]$Value)

                $RTT = [System.Diagnostics.Stopwatch]::StartNew()

                try {

                    $Port.Write($Tx,0,1)

                    $Rx = $Port.ReadByte()

                    if ($Rx -eq $Value) {

                        $Passed++
                        $Status = "PASS"

                    } else {

                        $Failed++
                        $Reason = "DATA_MISMATCH"
                    }

                } catch {

                    $Failed++

                    $Reason = $_.Exception.Message
                    $Status = "ERROR"

                    if (
                        $_.Exception -is [System.TimeoutException] -or
                        $_.Exception.InnerException -is [System.TimeoutException]
                    ) {
                        $Status = "TIMEOUT"
                    }
                }

                $RTT.Stop()

                $RxHex = "N/A"

                if ($Rx -ge 0) {
                    $RxHex = "0x{0:X2}" -f $Rx
                }

                $Row = [PSCustomObject]@{
                    Config_ID = $ConfigID
                    Baud = $Baud
                    Format = $Name
                    Test_ID = $Attempted
                    TX_Hex = ("0x{0:X2}" -f $Value)
                    RX_Hex = $RxHex
                    Status = $Status
                    Host_RTT_ms = [Math]::Round(
                        $RTT.Elapsed.TotalMilliseconds,3
                    )
                    Reason = $Reason
                }

                $Results.Add($Row)
                $ConfigResults.Add($Row)

                $Color = "Red"

                if ($Status -eq "PASS") {
                    $Color = "Green"
                }

                Write-Host (
                    "[{0:D3}/256] {1} {2} TX=0x{3:X2} RX={4} {5}" -f `
                    $Attempted,$Baud,$Name,$Value,$RxHex,$Status
                ) -ForegroundColor $Color

                if ($Status -ne "PASS") {
                    $FatalReason = $Reason
                    break
                }

                Start-Sleep -Milliseconds 10
            }

            Start-Sleep -Milliseconds 100

            if ($Port.BytesToRead -gt 0) {
                $FatalReason = "UNEXPECTED_EXTRA_RX_DATA"
            }

        } catch {

            $FatalReason = $_.Exception.Message

            Write-Host $FatalReason -ForegroundColor Red

        } finally {

            $Timer.Stop()

            if ($Port.IsOpen) {
                $Port.Close()
            }

            $Port.Dispose()
        }

        $VisualFault = Read-Host "Is LD2 OFF and display free of Err? Type YES"

        if ($VisualFault -ne "YES") {

            $FatalReason = (
                $FatalReason + " VISUAL_FAULT_OR_UNCONFIRMED"
            ).Trim()
        }

        $Unique = @(
            $ConfigResults |
            Where-Object {
                $_.Status -eq "PASS" -and
                $_.TX_Hex -eq $_.RX_Hex
            } |
            Select-Object -ExpandProperty TX_Hex |
            Sort-Object -Unique
        )

        $Final = "FAIL"

        if (
            $Passed -eq 256 -and
            $Failed -eq 0 -and
            $Attempted -eq 256 -and
            $Unique.Count -eq 256 -and
            $FatalReason -eq ""
        ) {
            $Final = "PASS"
        }

        $Summaries.Add([PSCustomObject]@{
            Config_ID = $ConfigID
            Baud = $Baud
            Format = $Name
            Planned = 256
            Attempted = $Attempted
            Passed = $Passed
            Failed = $Failed
            Untested = (256-$Attempted)
            Status = $Final
            Reason = $FatalReason
        })

        $FileName = "baud_${Baud}_${Name}.csv"

        $ConfigResults | Export-Csv `
            (Join-Path $OutputDir $FileName) `
            -NoTypeInformation

        $Results | Export-Csv `
            (Join-Path $OutputDir "matrix_results.csv") `
            -NoTypeInformation

        $Summaries | Export-Csv `
            (Join-Path $OutputDir "matrix_summary.csv") `
            -NoTypeInformation

        Write-Host "`n=================================="
        Write-Host "CONFIGURATION=$ConfigID/20"
        Write-Host "BAUD=$Baud"
        Write-Host "FORMAT=$Name"
        Write-Host "PASSED=$Passed/256"
        Write-Host "FAILED=$Failed"
        Write-Host "UNIQUE_BYTES=$($Unique.Count)"
        Write-Host "ELAPSED_SECONDS=$($Timer.Elapsed.TotalSeconds)"
        Write-Host "STATUS=$Final"
        Write-Host "=================================="
    }
}

$Summaries | Format-Table -AutoSize

$PassConfigs = @(
    $Summaries | Where-Object {
        $_.Status -eq "PASS"
    }
)

$TotalPassed = ($Summaries |
    Measure-Object -Property Passed -Sum).Sum

$FinalStatus = "FAIL_OR_INCOMPLETE"

if (
    $PassConfigs.Count -eq 20 -and
    $TotalPassed -eq 5120
) {
    $FinalStatus = "PASS"
}

$Report = @(
    "=================================="
    "EXTENDED PHYSICAL UART MATRIX"
    "=================================="
    "FPGA=xc7s50csga324-1"
    "CLOCK=100MHz"
    "PORT=COM6"
    "BITSTREAM_SHA256=$BitHash"
    "NEW_CONFIGURATIONS=20"
    "PASSED_CONFIGURATIONS=$($PassConfigs.Count)"
    "NEW_EXPECTED_TESTS=5120"
    "NEW_PASSED_TESTS=$TotalPassed"
    "PREVIOUS_8N1_PASS=1024"
    "COMBINED_PASSED=$($TotalPassed+1024)/6144"
    "COMBINED_PASS_CONFIGS=$($PassConfigs.Count+4)/24"
    "FRAME_MATRIX_FINAL=$FinalStatus"
    "EVIDENCE=$OutputDir"
    "=================================="
)

$Report | Set-Content `
    (Join-Path $OutputDir "final_summary.txt")

$Report | ForEach-Object {
    Write-Host $_
}
