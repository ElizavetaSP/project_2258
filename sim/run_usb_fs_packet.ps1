$ErrorActionPreference = 'Stop'
$out = Join-Path ([System.IO.Path]::GetTempPath()) ("scr1_usb_fs_packet_{0}.vvp" -f [guid]::NewGuid())
Push-Location $PSScriptRoot
try {
    & iverilog -g2012 -Wall -s usb_fs_packet_tb -o $out -f usb_fs_packet.f
    if ($LASTEXITCODE -ne 0) { throw "Icarus Verilog compilation failed" }
    & vvp $out
    if ($LASTEXITCODE -ne 0) { throw "USB packet simulation failed" }
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $out) {
        Remove-Item -LiteralPath $out -Force
    }
}
