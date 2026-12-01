param(
    [Parameter(Mandatory=$true)]
    [string]$Bitstream,

    [string]$VivadoRoot = $env:XILINX_VIVADO
)

$Bitstream = (Resolve-Path -LiteralPath $Bitstream).Path

. "$PSScriptRoot\Common.ps1" -VivadoRoot $VivadoRoot

$RunID = [guid]::NewGuid().ToString("N")

$Out = Join-Path $RepoRoot "build\programming\$RunID"

New-Item -ItemType Directory `
    -Path $Out -Force | Out-Null

Write-Host "BITSTREAM=$Bitstream"

Get-FileHash -LiteralPath $Bitstream -Algorithm SHA256 |
    Format-List

Push-Location $Out

try {

    & "$Bin\vivado.bat" `
        -mode batch `
        -source "$PSScriptRoot\Program_FPGA.tcl" `
        -log program.log `
        -journal program.jou `
        -tclargs $Bitstream

    if ($LASTEXITCODE -ne 0) {
        throw "FPGA programming failed"
    }

    $Log = Get-Content program.log -Raw

    if ($Log -notmatch '(?m)^FINAL_FPGA_PROGRAMMING=PASS\s*$') {
        throw "Programming success marker missing"
    }

    Write-Host "FPGA_PROGRAMMING=PASS"

} finally {
    Pop-Location
}
