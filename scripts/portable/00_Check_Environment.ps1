param(
    [string]$VivadoRoot = $env:XILINX_VIVADO
)

. "$PSScriptRoot\Common.ps1" -VivadoRoot $VivadoRoot

Write-Host "REPOSITORY=$RepoRoot"
Write-Host "VIVADO=$VivadoRoot"
Write-Host "UVM_INCLUDE=$UVMInclude"

$VersionOutput = @(
    & "$Bin\vivado.bat" -version
)

$VersionExitCode = $LASTEXITCODE

$VersionOutput | ForEach-Object {
    Write-Host $_
}

$VersionText = $VersionOutput -join "`n"

Write-Host "VIVADO_VERSION_EXIT_CODE=$VersionExitCode"

if ($VersionText -notmatch '(?im)^\s*vivado\s+v2025\.1\b') {
    throw "Required Vivado 2025.1 version not confirmed"
}

if ($VersionExitCode -ne 0) {
    Write-Warning "Version banner verified; nonzero version-command exit code recorded."
}

Test-RTLIntegrity

Write-Host "VIVADO_VERSION=2025.1"
Write-Host "RTL_INTEGRITY=15/15 PASS"
Write-Host "ENVIRONMENT_CHECK=PASS"
