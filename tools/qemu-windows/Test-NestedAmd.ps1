# Requires QEMU with WHPX and the LLVM Windows tools on PATH.
[CmdletBinding()]
param(
    [string]$Qemu = 'qemu-system-x86_64.exe',
    [switch]$VirGL
)

$ErrorActionPreference = 'Stop'
$exe = (Get-Command $Qemu -CommandType Application).Source
$work = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $work | Out-Null
try {
    & clang.exe -target i386-none-elf -c "$PSScriptRoot/svm.S" -o "$work/svm.o"
    if ($LASTEXITCODE) { throw 'Could not assemble the AMD test sector.' }
    & llvm-objcopy.exe -O binary "$work/svm.o" "$work/svm.img"
    if ($LASTEXITCODE -or (Get-Item "$work/svm.img").Length -ne 512) {
        throw 'Invalid boot sector.'
    }

    # Use relative names so commas or spaces in TEMP never enter QEMU options.
    $options = @(
        '-accel', 'whpx,kernel-irqchip=on', '-cpu', 'host',
        '-machine', 'pc', '-m', '128M', '-smp', '2',
        '-serial', 'none', '-monitor', 'none',
        '-no-reboot', '-nic', 'none',
        '-device', 'isa-debug-exit,iobase=0xf4,iosize=0x04',
        '-debugcon', 'file:trace.txt',
        '-drive', 'file=svm.img,if=ide,format=raw,snapshot=on'
    )
    if ($VirGL) {
        $options += @('-vga', 'none', '-device', 'virtio-gpu-gl-pci,addr=04.0', '-display', 'sdl,gl=on')
        $expected = 'BSNGVxY'
    } else {
        $options += @('-display', 'none')
        $expected = 'BSNVxY'
    }
    $proc = Start-Process -FilePath $exe -ArgumentList $options -WorkingDirectory $work `
        -WindowStyle Hidden -PassThru -RedirectStandardError "$work/qemu.log"
    if (!$proc.WaitForExit(15000)) {
        $proc.Kill()
        $proc.WaitForExit()
        Write-Warning 'QEMU timed out.'
    }
    Get-Content "$work/qemu.log" | Write-Warning
    $trace = if (Test-Path "$work/trace.txt") { [IO.File]::ReadAllText("$work/trace.txt") }
    # isa-debug-exit returns (value << 1) | 1, hence 1 for value zero.
    if ($proc.ExitCode -ne 1 -or $trace -cne $expected) {
        throw "AMD nested guest failed. Trace '$trace', exit $($proc.ExitCode). $(Get-Content "$work/qemu.log" -Raw)"
    }
    Write-Output 'QEMU/WHPX executed the AMD nested guest and intercepted its HLT.'
    if ($VirGL) { Write-Output 'The guest read VIRTIO_GPU_F_VIRGL. Rendering was not tested.' }
} finally {
    foreach ($file in 'svm.o', 'svm.img', 'trace.txt', 'qemu.log') {
        $path = Join-Path $work $file
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    Remove-Item -LiteralPath $work
}
