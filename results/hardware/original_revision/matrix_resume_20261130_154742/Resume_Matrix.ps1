param([string]$OutputDir,[string]$BitHash)

$ErrorActionPreference = "Stop"

$Formats = @(
    @{Name="8N2"; Parity="None"; Stops="Two"; SW2=0; SW3=0; SW4=1}
    @{Name="8E1"; Parity="Even"; Stops="One"; SW2=1; SW3=0; SW4=0}
    @{Name="8E2"; Parity="Even"; Stops="Two"; SW2=1; SW3=0; SW4=1}
    @{Name="8O1"; Parity="Odd"; Stops="One"; SW2=0; SW3=1; SW4=0}
    @{Name="8O2"; Parity="Odd"; Stops="Two"; SW2=0; SW3=1; SW4=1}
)

$Results = @()
$Summary = @()
$Index = 0

foreach ($Baud in @(9600,115200,230400,1000000)) {

    foreach ($F in $Formats) {

        if ($Baud -eq 9600 -and $F.Name -in @("8N2","8E1")) {
            continue
        }

        $Index++

        $Name = $F.Name
        $SW0 = [int]($Baud -in @(9600,1000000))
        $SW1 = [int]($Baud -in @(230400,1000000))

        Write-Host "`n==================================" -ForegroundColor Cyan
        Write-Host "REMAINING CONFIGURATION $Index/18"
        Write-Host "BAUD=$Baud FORMAT=$Name"
        Write-Host "=================================="

        Write-Host "SW4 = $($F.SW4)"
        Write-Host "SW3 = $($F.SW3)"
        Write-Host "SW2 = $($F.SW2)"
        Write-Host "SW1 = $SW1"
        Write-Host "SW0 = $SW0"

        Write-Host "1=ON, 0=OFF"
        Write-Host "Set switches. DO NOT RESET YET."

        $Port = New-Object System.IO.Ports.SerialPort

        $Port.PortName = "COM6"
        $Port.BaudRate = $Baud
        $Port.DataBits = 8
        $Port.Parity = [System.Enum]::Parse(
            [System.IO.Ports.Parity],$F.Parity
        )
        $Port.StopBits = [System.Enum]::Parse(
            [System.IO.Ports.StopBits],$F.Stops
        )

        $Port.Handshake = [System.IO.Ports.Handshake]::None
        $Port.ReadTimeout = 3000
        $Port.WriteTimeout = 3000
        $Port.DtrEnable = $false
        $Port.RtsEnable = $false
        $Port.DiscardNull = $false
        $Port.ParityReplace = 0

        $Passed = 0
        $Attempted = 0
        $Reason = ""
        $Rows = @()
        $Confirmed = $false

        try {

            $Port.Open()

            Start-Sleep -Milliseconds 1000

            Write-Host "SERIAL PORT OPEN: PASS" -ForegroundColor Green

            Write-Host "NOW PRESS AND RELEASE BTN0"
            Write-Host ("EXPECTED DISPLAY: {0:D8}" -f $Baud)
            Write-Host "LD0 ON, LD2 OFF"

            $Answer = Read-Host "Confirm switches and initialization. Type YES"

            if ($Answer -ne "YES") {
                throw "CONFIGURATION_NOT_CONFIRMED"
            }

            Start-Sleep -Milliseconds 500

            $Port.DiscardInBuffer()
            $Port.DiscardOutBuffer()

            $Values = @(0x55) + @(0..255 | Where-Object { $_ -ne 0x55 })

            foreach ($Value in $Values) {

                $Attempted++
                $Rx = -1
                $Status = "FAIL"
                $ErrorText = ""

                [byte[]]$Tx = @([byte]$Value)

                try {

                    $Port.Write($Tx,0,1)
                    $Rx = $Port.ReadByte()

                    if ($Rx -eq $Value) {
                        $Status = "PASS"
                        $Passed++
                    }

                    if ($Rx -ne $Value) {
                        $ErrorText = "DATA_MISMATCH"
                    }

                } catch {

                    $Status = "ERROR"
                    $ErrorText = $_.Exception.Message
                }

                $RxHex = "N/A"

                if ($Rx -ge 0) {
                    $RxHex = "0x{0:X2}" -f $Rx
                }

                $Row = [PSCustomObject]@{
                    Baud = $Baud
                    Format = $Name
                    Test_ID = $Attempted
                    TX_Hex = ("0x{0:X2}" -f $Value)
                    RX_Hex = $RxHex
                    Status = $Status
                    Reason = $ErrorText
                }

                $Rows += $Row

                $Color = "Red"

                if ($Status -eq "PASS") {
                    $Color = "Green"
                }

                Write-Host (
                    "[{0}/256] {1} {2} TX=0x{3:X2} RX={4} {5}" -f
                    $Attempted,$Baud,$Name,$Value,$RxHex,$Status
                ) -ForegroundColor $Color

                if ($Status -ne "PASS") {
                    $Reason = $ErrorText
                    break
                }

                Start-Sleep -Milliseconds 10
            }

            Start-Sleep -Milliseconds 100

            if ($Port.BytesToRead -gt 0) {
                $Reason = "UNEXPECTED_EXTRA_RX_DATA"
            }

            Write-Host "`nCHECK FPGA DISPLAY AND LEDS"

            $Visual = Read-Host "Type PASS if LD2 is OFF and no Err is displayed"

            $Confirmed = ($Visual -eq "PASS")

            if (!$Confirmed) {
                $Reason = ($Reason + " VISUAL_CHECK_NOT_PASSED").Trim()
            }

        } catch {

            $Reason = $_.Exception.Message

        } finally {

            if ($Port.IsOpen) {
                $Port.Close()
            }

            $Port.Dispose()
        }

        $Unique = @(
            $Rows |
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
            $Attempted -eq 256 -and
            $Unique.Count -eq 256 -and
            $Confirmed -and
            $Reason -eq ""
        ) {
            $Final = "PASS"
        }

        $Results += $Rows

        $Summary += [PSCustomObject]@{
            Config = $Index
            Baud = $Baud
            Format = $Name
            Attempted = $Attempted
            Passed = $Passed
            Failed = ($Attempted-$Passed)
            Unique_Bytes = $Unique.Count
            Status = $Final
            Reason = $Reason
        }

        $Results | Export-Csv (
            Join-Path $OutputDir "resumed_results.csv"
        ) -NoTypeInformation

        $Summary | Export-Csv (
            Join-Path $OutputDir "resumed_summary.csv"
        ) -NoTypeInformation

        Write-Host "`n=================================="
        Write-Host "CONFIGURATION=$Index/18"
        Write-Host "BAUD=$Baud"
        Write-Host "FORMAT=$Name"
        Write-Host "PASSED=$Passed/256"
        Write-Host "STATUS=$Final"
        Write-Host "=================================="

        if ($Final -ne "PASS") {
            Write-Host "FAILURE EVIDENCE SAVED" -ForegroundColor Red

            $Continue = Read-Host "Type CONTINUE for next configuration or STOP"

            if ($Continue -ne "CONTINUE") {
                break
            }
        }
    }

    if ($Continue -eq "STOP") {
        break
    }
}

$Summary | Format-Table -AutoSize

$PassedConfigs = @(
    $Summary | Where-Object { $_.Status -eq "PASS" }
)

$NewPassed = 0

foreach ($S in $PassedConfigs) {
    $NewPassed += $S.Passed
}

$FinalStatus = "INCOMPLETE_OR_FAIL"

if ($PassedConfigs.Count -eq 18 -and $NewPassed -eq 4608) {
    $FinalStatus = "PASS"
}

$Report = @(
    "=================================="
    "RESUMED UART HARDWARE MATRIX"
    "=================================="
    "BITSTREAM_SHA256=$BitHash"
    "PREVIOUS_VERIFIED_BYTES=1536"
    "NEW_QUALIFIED_BYTES=$NewPassed"
    "COMBINED_VERIFIED=$($NewPassed+1536)/6144"
    "COMBINED_CONFIGS=$($PassedConfigs.Count+6)/24"
    "FRAME_MATRIX_FINAL=$FinalStatus"
    "EVIDENCE=$OutputDir"
    "=================================="
)

$Report | Set-Content (
    Join-Path $OutputDir "final_summary.txt"
)

$Report | ForEach-Object { Write-Host $_ }

