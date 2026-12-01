param(
    [string]$VivadoRoot = $env:XILINX_VIVADO
)

. "$PSScriptRoot\Common.ps1" -VivadoRoot $VivadoRoot

$RunID = (Get-Date -Format "yyyyMMdd_HHmmss") +
    "_" + [guid]::NewGuid().ToString("N").Substring(0,8)

$Out = Join-Path $RepoRoot "build\fpga\$RunID"

New-Item -ItemType Directory `
    -Path $Out -Force | Out-Null

Push-Location $Out

try {

    & "$Bin\vivado.bat" `
        -mode batch `
        -source "$PSScriptRoot\Build_FPGA.tcl" `
        -log build.log `
        -journal build.jou

    if ($LASTEXITCODE -ne 0) {
        throw "FPGA implementation failed"
    }

    $Bit = Join-Path $Out "uart_boolean_gapless_final.bit"

    if (!(Test-Path -LiteralPath $Bit)) {
        throw "Bitstream missing"
    }

    $Log = Get-Content build.log -Raw

    if ($Log -notmatch '(?m)^FINAL_BITSTREAM_GENERATION=PASS\s*$') {
        throw "Bitstream generation gate missing"
    }

    Get-FileHash -LiteralPath $Bit -Algorithm SHA256 |
        Export-Csv "$Out\Bitstream_SHA256.csv" `
            -NoTypeInformation

    Test-RTLIntegrity

    Write-Host "FPGA_IMPLEMENTATION=PASS"
    Write-Host "BITSTREAM=$Bit"
    Write-Host "RESULT_DIRECTORY=$Out"

} finally {
    Pop-Location
}
