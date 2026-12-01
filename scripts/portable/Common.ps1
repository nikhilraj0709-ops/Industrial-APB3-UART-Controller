param(
    [string]$VivadoRoot = $env:XILINX_VIVADO
)

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path (
    Split-Path $PSScriptRoot -Parent
) -Parent

if ([string]::IsNullOrWhiteSpace($VivadoRoot)) {
    $VivadoRoot = "C:\2025.1\Vivado"
}

$VivadoRoot = (Resolve-Path -LiteralPath $VivadoRoot).Path

$env:XILINX_VIVADO = $VivadoRoot

$Bin = Join-Path $VivadoRoot "bin"

$UVMInclude = Join-Path $VivadoRoot `
    "data\system_verilog\uvm_1.2"

foreach ($Tool in @(
    "vivado.bat",
    "xvlog.bat",
    "xelab.bat",
    "xsim.bat",
    "xcrg.bat"
)) {
    if (!(Test-Path (Join-Path $Bin $Tool))) {
        throw "Required tool missing: $Tool"
    }
}

if (!(Test-Path $UVMInclude)) {
    throw "UVM 1.2 installation not found"
}

$RTLNames = @(
    "uart_baud_programmable",
    "uart_tx_configurable",
    "uart_rx_configurable",
    "uart_sync_fifo",
    "uart_irq_controller",
    "uart_full_duplex_prog",
    "uart_buffered_prog",
    "uart_apb_irq_prog"
)

$RTL = @(
    foreach ($Name in $RTLNames) {
        $Path = Join-Path $RepoRoot "rtl\$Name.sv"

        if (!(Test-Path -LiteralPath $Path)) {
            throw "Missing RTL: $Path"
        }

        $Path
    }
)

function Test-RTLIntegrity {

    $Manifest = Join-Path $RepoRoot `
        "results\RTL_Integrity.csv"

    $Rows = @(Import-Csv $Manifest)

    if ($Rows.Count -ne 15) {
        throw "Invalid RTL integrity manifest"
    }

    foreach ($Row in $Rows) {

        $Path = Join-Path $RepoRoot `
            ("rtl\" + $Row.File)

        $Hash = (
            Get-FileHash -LiteralPath $Path `
                -Algorithm SHA256
        ).Hash

        if ($Hash -ne $Row.Release_SHA256) {
            throw "RTL integrity mismatch: $($Row.File)"
        }
    }
}

Test-RTLIntegrity
