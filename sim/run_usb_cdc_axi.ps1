$ErrorActionPreference = 'Stop'
$out = Join-Path ([System.IO.Path]::GetTempPath()) ("scr1_usb_cdc_axi_{0}.vvp" -f [guid]::NewGuid())
Push-Location $PSScriptRoot
try {
    & iverilog -g2012 -Wall -s usb_cdc_axi_tb -o $out -f usb_cdc_axi.f
    if ($LASTEXITCODE -ne 0) { throw "Icarus Verilog compilation failed" }
    & vvp $out
    if ($LASTEXITCODE -ne 0) { throw "USB CDC AXI simulation failed" }
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $out) {
        Remove-Item -LiteralPath $out -Force
    }
}
