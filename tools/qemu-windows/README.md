# Windows QEMU experiments

Run from the repository root on Windows 11 with AMD SVM, Windows Hypervisor
Platform, LLVM (clang and llvm-objcopy) and a recent x86-64 QEMU with SeaBIOS.
Pass -Qemu with a full path if QEMU is outside PATH.

```powershell
.\tools\qemu-windows\Test-NestedAmd.ps1
.\tools\qemu-windows\Test-NestedAmd.ps1 -VirGL
```

The script assembles a disposable boot sector and starts a networkless QEMU
process with two vCPUs and 128 MiB of RAM. The optional second run needs SDL,
OpenGL and virglrenderer and may briefly open a window. No existing VM is used.

The boot sector traces boot (B), AMD SVM (S), nested paging capability (N),
optional VirGL capability (G) and preparation for VMRUN (V). An inner guest
writes Y to AL and executes HLT. The outer guest checks the intercept code
0x78 (x) and sends the saved AL to the debug console. A successful trace ends
in xY. The process exit code alone is insufficient.

## Observations on Ryzen 7 7700X, Windows build 26300, QEMU 11.1.93

| Configuration | Trace |
| --- | --- |
| WHPX with kernel-irqchip=on and host CPU | BSNVxY |
| Same with virtio-gpu-gl-pci at 00:04.0 | BSNGVxY |
| Same with 2D virtio-gpu-pci at 00:04.0 | BSNVxY |
| WHPX with kernel-irqchip=off | BF |

WHPX also reported interrupt vector 0 and failed writes to TscDeadline
(0x2095, HRESULT 0xc0350005) during reset. These runs do not establish timer
correctness or support for running a full nested Windows hypervisor.

The G check reads the device feature bit from the QEMU PCI common configuration.
It does not submit drawing commands or identify the renderer. Windows guest
NVIDIA drivers require a compatible GPU interface. App Sandbox currently uses
[GPU-PV over VMBus](https://learn.microsoft.com/windows-hardware/drivers/display/gpu-paravirtualization)
through HCS. That path is unavailable in this QEMU configuration.
