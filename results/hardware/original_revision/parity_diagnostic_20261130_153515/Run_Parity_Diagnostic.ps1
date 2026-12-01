param([string]$OutputDir)

$ErrorActionPreference = "Stop"

$Configs = @(
    @{Format="8E2"; Parity="Even"; Stop="Two"; Switches="SW4, SW2, SW0 ON"}
    @{Format="8O1"; Parity="Odd"; Stop="One"; Switches="SW3, SW0 ON"}
)

$Results = @()

foreach ($Config in $Configs) {

    Write-Host "`n==================================" -ForegroundColor Cyan
    Write-Host "DIAGNOSTIC: 9600 $($Config.Format)"
    Write-Host "=================================="

    Write-Host $Config.Switches
    Write-Host "All other configuration switches OFF"

    $Confirm = Read-Host "Set switches, but do NOT reset yet. Type YES"

    if ($Confirm -ne "YES") {
        continue
    }

    $Port = New-Object System.IO.Ports.SerialPort

    $Port.PortName = "COM6"
    $Port.BaudRate = 9600
    $Port.DataBits = 8

    $Port.Parity = [System.Enum]::Parse(
        [System.IO.Ports.Parity],
        $Config.Parity
    )

    $Port.StopBits = [System.Enum]::Parse(
        [System.IO.Ports.StopBits],
        $Config.Stop
    )

    $Port.Handshake = [System.IO.Ports.Handshake]::None
    $Port.ReadTimeout = 1500
    $Port.WriteTimeout = 1500
    $Port.DtrEnable = $false
    $Port.RtsEnable = $false
    $Port.DiscardNull = $false
    $Port.ParityReplace = 0

    try {

        $Port.Open()

        Start-Sleep -Milliseconds 1000

        Write-Host "`nSERIAL PORT OPEN: PASS" -ForegroundColor Green

        Write-Host "Baud: $($Port.BaudRate)"
        Write-Host "Parity: $($Port.Parity)"
        Write-Host "StopBits: $($Port.StopBits)"

        Write-Host "`nNOW PRESS AND RELEASE BTN0" -ForegroundColor Yellow

        Write-Host "Expected display: 00009600"
        Write-Host "LD0 ON, LD2 OFF"

        $Ready = Read-Host "Is board initialization correct? Type YES"

        if ($Ready -ne "YES") {
            continue
        }

        Start-Sleep -Milliseconds 500

        $Port.DiscardInBuffer()
        $Port.DiscardOutBuffer()

        foreach ($Value in @(0x55,0x01,0xAA,0x00,0xFF,0xFE)) {

            [byte[]]$Tx = @([byte]$Value)

            $Rx = -1
            $Status = "FAIL"
            $Reason = ""

            try {

                $Port.Write($Tx,0,1)

                $Rx = $Port.ReadByte()

                if ($Rx -eq $Value) {
                    $Status = "PASS"
                }

                if ($Rx -ne $Value) {
                    $Reason = "DATA_MISMATCH"
                }

            } catch {

                $Status = "ERROR"
                $Reason = $_.Exception.Message
            }

            $RxHex = "N/A"

            if ($Rx -ge 0) {
                $RxHex = "0x{0:X2}" -f $Rx
            }

            Write-Host (
                "{0} TX=0x{1:X2} RX={2} STATUS={3}" -f
                $Config.Format,$Value,$RxHex,$Status
            )

            $Display = Read-Host "Enter current FPGA display exactly"

            $LD2 = Read-Host "Is LD2 ON? Type YES or NO"

            $Results += [PSCustomObject]@{
                Baud = 9600
                Format = $Config.Format
                TX_Hex = ("0x{0:X2}" -f $Value)
                RX_Hex = $RxHex
                Status = $Status
                FPGA_Display = $Display
                LD2_ON = $LD2
                Reason = $Reason
            }

            $Results | Export-Csv (
                Join-Path $OutputDir "parity_diagnostic.csv"
            ) -NoTypeInformation

            if ($Status -ne "PASS" -or $LD2 -ne "NO") {

                Write-Host "Reset FPGA before next diagnostic byte." -ForegroundColor Yellow

                $Reset = Read-Host "Press BTN0, confirm 00009600 and LD2 OFF, then type YES"

                if ($Reset -ne "YES") {
                    break
                }

                Start-Sleep -Milliseconds 500

                $Port.DiscardInBuffer()
                $Port.DiscardOutBuffer()
            }

            Start-Sleep -Milliseconds 100
        }

    } catch {

        Write-Host $_.Exception.Message -ForegroundColor Red

    } finally {

        if ($Port.IsOpen) {
            $Port.Close()
        }

        $Port.Dispose()
    }
}

Write-Host "`n=== PARITY DIAGNOSTIC RESULTS ===" -ForegroundColor Cyan

$Results | Format-Table Baud,Format,TX_Hex,RX_Hex,Status,FPGA_Display,LD2_ON -AutoSize

Write-Host "EVIDENCE=$OutputDir"

