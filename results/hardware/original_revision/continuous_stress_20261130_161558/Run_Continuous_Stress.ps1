param(
    [string]$OutputDir,
    [string]$BitHash
)

$ErrorActionPreference = "Stop"

# CRC32 and concurrent serial receive engine

Add-Type -TypeDefinition @"
using System;
using System.IO.Ports;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;

public class UARTStressResult
{
    public byte[] Received;
    public int Count;
    public double ElapsedMs;
    public string Error;
}

public static class UARTStressEngine
{
    public static string CRC32(byte[] data, int count)
    {
        uint crc = 0xFFFFFFFF;

        for (int i = 0; i < count; i++)
        {
            crc ^= data[i];

            for (int j = 0; j < 8; j++)
            {
                if ((crc & 1) != 0)
                    crc = (crc >> 1) ^ 0xEDB88320u;
                else
                    crc >>= 1;
            }
        }

        return (crc ^ 0xFFFFFFFFu).ToString("X8");
    }

    public static UARTStressResult Exchange(
        SerialPort port,
        byte[] tx,
        int timeoutMs)
    {
        UARTStressResult result = new UARTStressResult();

        result.Received = new byte[tx.Length];
        result.Count = 0;
        result.Error = "";

        Stopwatch timer = Stopwatch.StartNew();

        Task reader = Task.Factory.StartNew(() =>
        {
            try
            {
                while (result.Count < tx.Length &&
                       timer.ElapsedMilliseconds < timeoutMs)
                {
                    try
                    {
                        int n = port.Read(
                            result.Received,
                            result.Count,
                            tx.Length - result.Count
                        );

                        result.Count += n;
                    }
                    catch (TimeoutException)
                    {
                    }
                }
            }
            catch (Exception ex)
            {
                result.Error = ex.Message;
            }
        });

        string writeError = "";

        try
        {
            port.Write(tx, 0, tx.Length);
        }
        catch (Exception ex)
        {
            writeError = ex.Message;
        }

        reader.Wait();

        timer.Stop();

        result.ElapsedMs = timer.Elapsed.TotalMilliseconds;

        if (writeError.Length > 0)
            result.Error = writeError;

        if (result.Count != tx.Length &&
            result.Error.Length == 0)
            result.Error = "INCOMPLETE_RX";

        return result;
    }
}
"@

$Results = @()
$Summary = @()

$TotalSent = 0
$TotalReceived = 0
$QualifiedBytes = 0
$TestID = 0

$Bauds = @(9600,115200,230400,1000000)

$Random = New-Object System.Random -ArgumentList 20261130

$TestCases = @(
    @{Name="ALL_ZERO";        Size=256;   Pattern="ZERO"}
    @{Name="ALL_FF";          Size=256;   Pattern="FF"}
    @{Name="ALTERNATING";     Size=256;   Pattern="ALT"}
    @{Name="SEQUENTIAL";      Size=256;   Pattern="SEQ"}
    @{Name="RANDOM_16";       Size=16;    Pattern="RAND"}
    @{Name="RANDOM_32";       Size=32;    Pattern="RAND"}
    @{Name="RANDOM_64";       Size=64;    Pattern="RAND"}
    @{Name="RANDOM_128";      Size=128;   Pattern="RAND"}
    @{Name="RANDOM_256";      Size=256;   Pattern="RAND"}
    @{Name="RANDOM_512";      Size=512;   Pattern="RAND"}
    @{Name="RANDOM_1024";     Size=1024;  Pattern="RAND"}
    @{Name="RANDOM_4096";     Size=4096;  Pattern="RAND"}
    @{Name="RANDOM_16384";    Size=16384; Pattern="RAND"}
    @{Name="CONTINUOUS_32K";  Size=32768; Pattern="RAND"}
)

$StopAll = $false

foreach ($Baud in $Bauds) {

    $SW0 = [int]($Baud -in @(9600,1000000))
    $SW1 = [int]($Baud -in @(230400,1000000))

    Write-Host "`n====================================" -ForegroundColor Cyan
    Write-Host "CONTINUOUS STRESS: $Baud BAUD"
    Write-Host "FORMAT: 8N1"
    Write-Host "===================================="

    Write-Host "SW4 = 0"
    Write-Host "SW3 = 0"
    Write-Host "SW2 = 0"
    Write-Host "SW1 = $SW1"
    Write-Host "SW0 = $SW0"
    Write-Host "Set switches. DO NOT RESET YET."

    $Port = New-Object System.IO.Ports.SerialPort

    $Port.PortName = "COM6"
    $Port.BaudRate = $Baud
    $Port.DataBits = 8

    $Port.Parity = [System.IO.Ports.Parity]::None
    $Port.StopBits = [System.IO.Ports.StopBits]::One
    $Port.Handshake = [System.IO.Ports.Handshake]::None

    $Port.ReadTimeout = 200
    $Port.WriteTimeout = 120000

    $Port.ReadBufferSize = 131072
    $Port.WriteBufferSize = 131072

    $Port.DtrEnable = $false
    $Port.RtsEnable = $false
    $Port.DiscardNull = $false
    $Port.ParityReplace = 0

    $PassTests = 0
    $AttemptedTests = 0
    $BaudSent = 0
    $BaudReceived = 0
    $BaudQualified = 0
    $Reason = ""
    $Visual = "NOT_CHECKED"

    try {

        $Port.Open()

        Start-Sleep -Milliseconds 1000

        Write-Host "SERIAL PORT OPEN: PASS" -ForegroundColor Green

        Write-Host "NOW PRESS AND RELEASE BTN0"
        Write-Host ("EXPECTED DISPLAY: {0:D8}" -f $Baud)
        Write-Host "LD0 ON, LD2 OFF"

        $Confirm = Read-Host "Confirm initialization. Type YES"

        if ($Confirm -ne "YES") {
            throw "INITIALIZATION_NOT_CONFIRMED"
        }

        Start-Sleep -Milliseconds 500

        $Port.DiscardInBuffer()
        $Port.DiscardOutBuffer()

        foreach ($T in $TestCases) {

            $TestID++
            $AttemptedTests++

            $Size = [int]$T.Size

            [byte[]]$Tx = New-Object byte[] $Size

            switch ($T.Pattern) {

                "ZERO" {
                    for ($i=0; $i -lt $Size; $i++) {
                        $Tx[$i] = 0
                    }
                }

                "FF" {
                    for ($i=0; $i -lt $Size; $i++) {
                        $Tx[$i] = 255
                    }
                }

                "ALT" {
                    for ($i=0; $i -lt $Size; $i++) {

                        if (($i % 2) -eq 0) {
                            $Tx[$i] = 0x55
                        }
                        else {
                            $Tx[$i] = 0xAA
                        }
                    }
                }

                "SEQ" {
                    for ($i=0; $i -lt $Size; $i++) {
                        $Tx[$i] = [byte]($i % 256)
                    }
                }

                "RAND" {
                    $Random.NextBytes($Tx)
                }
            }

            Write-Host "`nTEST $TestID : $($T.Name)"
            Write-Host "TRANSMIT BLOCK: $Size BYTES"

            if ($Port.BytesToRead -gt 0) {
                throw "STALE_OR_UNEXPECTED_RX_BEFORE_TEST"
            }

            # One start bit + eight data bits + one stop bit

            $IdealMs = ($Size * 10.0 * 1000.0) / $Baud

            $Timeout = [int][Math]::Max(
                5000,
                ($IdealMs * 3.0) + 3000
            )

            $Exchange = [UARTStressEngine]::Exchange(
                $Port,
                $Tx,
                $Timeout
            )

            $RxCount = [int]$Exchange.Count

            $Mismatches = 0
            $FirstMismatch = -1

            $CompareCount = [Math]::Min($Size,$RxCount)

            for ($i=0; $i -lt $CompareCount; $i++) {

                if ($Tx[$i] -ne $Exchange.Received[$i]) {

                    $Mismatches++

                    if ($FirstMismatch -eq -1) {
                        $FirstMismatch = $i
                    }
                }
            }

            Start-Sleep -Milliseconds 100

            $Extra = $Port.BytesToRead

            $TxCRC = [UARTStressEngine]::CRC32(
                $Tx,$Size
            )

            $RxCRC = [UARTStressEngine]::CRC32(
                $Exchange.Received,$RxCount
            )

            $Missing = $Size - $RxCount

            $Status = "FAIL"

            if (
                $RxCount -eq $Size -and
                $Mismatches -eq 0 -and
                $Extra -eq 0 -and
                $TxCRC -eq $RxCRC -and
                $Exchange.Error -eq ""
            ) {
                $Status = "PASS"
                $PassTests++
                $BaudQualified += $Size
            }

            $BaudSent += $Size
            $BaudReceived += $RxCount

            $Elapsed = [Math]::Round(
                $Exchange.ElapsedMs,3
            )

            $Rate = 0

            if ($Exchange.ElapsedMs -gt 0) {

                $Rate = [Math]::Round(
                    ($RxCount * 1000.0) /
                    $Exchange.ElapsedMs,2
                )
            }

            $Prefix = "{0}_{1:D3}_{2}" -f `
                $Baud,$TestID,$T.Name

            $TxFile = Join-Path $OutputDir (
                $Prefix + "_tx.bin"
            )

            $RxFile = Join-Path $OutputDir (
                $Prefix + "_rx.bin"
            )

            [System.IO.File]::WriteAllBytes(
                $TxFile,$Tx
            )

            [byte[]]$RxActual = New-Object byte[] $RxCount

            if ($RxCount -gt 0) {
                [Array]::Copy(
                    $Exchange.Received,
                    $RxActual,
                    $RxCount
                )
            }

            [System.IO.File]::WriteAllBytes(
                $RxFile,$RxActual
            )

            $Row = [PSCustomObject]@{
                Timestamp = (Get-Date -Format "o")
                Test_ID = $TestID
                Baud = $Baud
                Format = "8N1"
                Test_Name = $T.Name
                Requested_Bytes = $Size
                Received_Bytes = $RxCount
                Missing_Bytes = $Missing
                Extra_Bytes_Pending = $Extra
                Positional_Mismatches = $Mismatches
                First_Mismatch_Index = $FirstMismatch
                TX_CRC32 = $TxCRC
                RX_CRC32 = $RxCRC
                Elapsed_ms = $Elapsed
                Ideal_One_Way_ms = [Math]::Round(
                    $IdealMs,3
                )
                Host_Observed_Bytes_Per_Second = $Rate
                Status = $Status
                Error = $Exchange.Error
                TX_File = $TxFile
                RX_File = $RxFile
                Bitstream_SHA256 = $BitHash
                Random_Seed = 20261130
            }

            $Results += $Row

            $Row | Export-Csv (
                Join-Path $OutputDir "stress_results.csv"
            ) -Append -NoTypeInformation

            $Color = "Red"

            if ($Status -eq "PASS") {
                $Color = "Green"
            }

            Write-Host "TX BYTES: $Size"
            Write-Host "RX BYTES: $RxCount"
            Write-Host "MISSING: $Missing"
            Write-Host "MISMATCHES: $Mismatches"
            Write-Host "EXTRA PENDING: $Extra"
            Write-Host "TX CRC32: $TxCRC"
            Write-Host "RX CRC32: $RxCRC"
            Write-Host "ELAPSED: $Elapsed ms"
            Write-Host "HOST RATE: $Rate bytes/sec"
            Write-Host "STATUS: $Status" -ForegroundColor $Color

            if ($Status -ne "PASS") {

                $Reason = "BLOCK_FAILURE: $($T.Name)"

                Write-Host "FAILURE EVIDENCE SAVED" -ForegroundColor Red
                Write-Host "DO NOT RESET BEFORE VISUAL CHECK"

                break
            }
        }

        Write-Host "`nCHECK FPGA DISPLAY AND LD2"

        $Display = Read-Host "Enter actual FPGA display"

        $Visual = Read-Host "Type PASS if LD2 OFF and no Err is displayed"

        if ($Visual -ne "PASS") {

            $Reason = (
                $Reason + " VISUAL_CHECK_NOT_PASSED"
            ).Trim()
        }

    } catch {

        $Reason = $_.Exception.GetBaseException().Message
        $Display = "NOT_CHECKED"

    } finally {

        if ($Port.IsOpen) {
            $Port.Close()
        }

        $Port.Dispose()
    }

    $Final = "FAIL"

    if (
        $PassTests -eq $TestCases.Count -and
        $Visual -eq "PASS" -and
        $Reason -eq ""
    ) {
        $Final = "PASS"
        $QualifiedBytes += $BaudQualified
    }

    $TotalSent += $BaudSent
    $TotalReceived += $BaudReceived

    $Summary += [PSCustomObject]@{
        Baud = $Baud
        Format = "8N1"
        Attempted_Tests = $AttemptedTests
        Passed_Tests = $PassTests
        Requested_Bytes = $BaudSent
        Received_Bytes = $BaudReceived
        Matched_Block_Bytes = $BaudQualified
        Visual_Check = $Visual
        Display = $Display
        Status = $Final
        Reason = $Reason
    }

    $Summary | Export-Csv (
        Join-Path $OutputDir "stress_summary.csv"
    ) -NoTypeInformation

    Write-Host "`n===================================="
    Write-Host "BAUD=$Baud"
    Write-Host "TESTS=$PassTests/$($TestCases.Count)"
    Write-Host "REQUESTED=$BaudSent"
    Write-Host "RECEIVED=$BaudReceived"
    Write-Host "STATUS=$Final"
    Write-Host "===================================="

    if ($Final -ne "PASS") {

        $Answer = Read-Host "Type CONTINUE or STOP"

        if ($Answer -ne "CONTINUE") {
            $StopAll = $true
        }
    }

    if ($StopAll) {
        break
    }
}

$PassedBauds = @(
    $Summary | Where-Object {
        $_.Status -eq "PASS"
    }
).Count

$PassedTests = @(
    $Results | Where-Object {
        $_.Status -eq "PASS"
    }
).Count

$ExpectedPerBaud = (
    $TestCases |
    Measure-Object -Property Size -Sum
).Sum

$ExpectedTotal = $ExpectedPerBaud * 4

$FinalStatus = "FAIL_OR_INCOMPLETE"

if (
    $PassedBauds -eq 4 -and
    $PassedTests -eq 56 -and
    $QualifiedBytes -eq $ExpectedTotal
) {
    $FinalStatus = "PASS"
}

$Report = @(
    "========================================"
    "UART CONTINUOUS HARDWARE STRESS SUMMARY"
    "========================================"
    "BITSTREAM_SHA256=$BitHash"
    "BAUD_CONFIGURATIONS=$PassedBauds/4"
    "BLOCK_TESTS=$PassedTests/56"
    "TOTAL_REQUESTED_BYTES=$TotalSent"
    "TOTAL_RECEIVED_BYTES=$TotalReceived"
    "QUALIFIED_BYTES=$QualifiedBytes/$ExpectedTotal"
    "CONTINUOUS_STRESS_STATUS=$FinalStatus"
    "EVIDENCE=$OutputDir"
    "========================================"
)

$Report | Set-Content (
    Join-Path $OutputDir "final_stress_summary.txt"
)

$Summary | Format-Table -AutoSize

$Report | ForEach-Object {
    Write-Host $_
}

