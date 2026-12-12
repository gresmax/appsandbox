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

## GPU-PV transport on Windows build 26300

The manager configures GPU-PV using an HCS compute system handle in
[`hcs_vm.c`](../../src/backend_win/hcs_vm.c). QEMU/WHPX creates a WHP
partition. The Windows SDK does not expose a conversion from that partition
handle to an HCS compute system handle. Copying NVIDIA user-mode drivers
would still leave Windows without a virtual render device and DXGK channels.

We tested a possible alternative, delivering guest VMBus control messages
to a user-mode device model. The following results come from temporary WHP
partitions outside QEMU on Windows 11 Pro, using SDK 10.0.26100.0. Each had
two configured CPUs, x2APIC and synthetic SynIC, hypercall, VP index and
signal-event features enabled. A 32-bit protected-mode guest called the
Hyper-V hypercall page with connection ID 1. We recorded the first VP exit
or the return status if execution continued to the next I/O instruction.

| Nested | HypercallExit | UnknownSynicConnection | HvPostMessage (0x5C) | HvSignalEvent (0x5D) |
| --- | --- | --- | --- | --- |
| Off | On | On | Hypercall exit | Hypercall exit |
| Off | Off | On | Status 0x02 | Hypercall exit |
| On | Off | On | Status 0x02 | Hypercall exit |
| On | Off | Off | Status 0x02 | Status 0x12 |
| On | On | Either | WHvSetupPartition failed with 0xC0350005 | Same setup failure |

This rules out relying on the unknown-connection exit alone for
[message delivery](https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/tlfs/hypercalls/hvcallpostmessage).
The generic exit needed for this approach conflicts with nesting on this
host, as also documented in [OpenVMM's WHP implementation](https://github.com/microsoft/openvmm/blob/main/vmm_core/virt_whp/src/lib.rs).
This test covers transport only. Even a successful exit would still require
a Windows GPU provider and guest memory integration. The
[Guesthouse QEMU GPU-PV patch](https://github.com/ruxnlabs/guesthouse/blob/main/qemu/qemu-gpupv.patch)
uses [QEMU's KVM-dependent VMBus](https://github.com/qemu/qemu/blob/20c0565dea3cafee2ac9f1e9e28b4ee2b1df7746/hw/hyperv/Kconfig).
