$ErrorActionPreference = 'Stop'
$out = Join-Path ([System.IO.Path]::GetTempPath()) ("scr1_axil_crossbar_{0}.vvp" -f [guid]::NewGuid())
Push-Location $PSScriptRoot
try {
    foreach ($usbIntegration in 0, 1) {
        & iverilog -g2012 -Wall -s scr1_axil_crossbar_tb "-Pscr1_axil_crossbar_tb.USB_INTEGRATION=$usbIntegration" -o $out -f scr1_axil_crossbar.f
        if ($LASTEXITCODE -ne 0) { throw 'Icarus Verilog crossbar compilation failed' }
        & vvp $out
        if ($LASTEXITCODE -ne 0) { throw 'AXI Lite crossbar simulation failed' }
    }

    & iverilog -g2012 -Wall -s scr1_axil_crossbar_tb '-Pscr1_axil_crossbar_tb.OVERLAPPING_MAP=1' -o $out -f scr1_axil_crossbar.f
    if ($LASTEXITCODE -ne 0) { throw 'Overlapping address map test compilation failed' }
    $diagnostic = & vvp $out
    if ($LASTEXITCODE -eq 0 -or -not ($diagnostic -match 'AXI-Lite address regions 0 and 1 overlap')) {
        throw "Expected an overlapping address map failure. Output: $diagnostic"
    }
    Write-Output 'PASS: overlapping address map rejected'

    & iverilog -g2012 -Wall -s usb_fs_packet_tb '-Pusb_fs_packet_tb.VIA_CROSSBAR=1' -o $out -f usb_fs_packet.f ../src/interconnect/scr1_axil_crossbar.sv
    if ($LASTEXITCODE -ne 0) { throw 'USB packet test through AXI Lite failed to compile' }
    & vvp $out
    if ($LASTEXITCODE -ne 0) { throw 'USB packet test through AXI Lite failed' }
}
finally {
    Pop-Location
    if (Test-Path -LiteralPath $out) {
        Remove-Item -LiteralPath $out -Force
    }
}
