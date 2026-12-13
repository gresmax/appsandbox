# App Sandbox

## Changes in this fork

These are the additions and fixes on `gresmax/appsandbox` compared with the [upstream App Sandbox revision merged into this branch](https://github.com/jamesstringer90/appsandbox/tree/e4622a95b277f9910040b6f9108d2f9b05c9b51c).

- **Automatic Custom SMBIOS for new Windows x64 VMs.** Select **Custom SMBIOS** and keep **Secure Boot** checked when creating a VM from an ISO or a Windows template, or pass `customSmbios: true` to `vm_create` with Test Mode off. The new VM trusts the [bundled EFI image](tools/smbios/#what-the-vm-trusts) by its exact digest. Windows Setup restarts automatically and replaces five descriptions with `App Sandbox x64` before first sign-in. No firmware confirmation is needed. Existing VMs retain their boot settings. **Build Template** saves Custom SMBIOS, Secure Boot and Test Mode defaults alongside the generalized Windows disk. Selecting the template restores them for each new VM. You can override them before creation. Older templates have no saved defaults, so select the firmware options explicitly. Each VM gets its own firmware state. CPU, RAM, GPU, network adapters, account and SSH settings are chosen per VM.
- **Windows firmware console.** With `FirmwareConsole=1` in a Windows VM's configuration, opening its display before the guest agent connects uses Hyper-V Basic Session. The normal viewer takes over when the agent connects. [Console setup](tools/smbios/#firmware-console)
- **Windows networking.** **Default NAT** shares the host connection. Create and delete internal switches from **Networks**. Both VM dialogs use one adapter list for App Sandbox networks, existing Hyper-V switches and compatible host adapters. Existing VM connections keep their saved switch IDs and MAC addresses. [Network setup](#multiple-network-adapters-on-windows)
- **Windows edition selection.** Choose an edition from the installation ISO when creating a Windows VM or template. Clones inherit the template's edition. [Edition selection](#choose-a-windows-edition)
- **VM settings and storage.** Inspect settings while a VM is running, see the active VHDX path, and expand an installed VM's disk while it is stopped and has no snapshots or branches. The manager saves the disk capacity and displays **Unknown** if the size is unavailable. [Disk settings](#expand-an-existing-vm-disk-on-windows)
- **Virtual display refresh rates.** The custom Windows guest display driver offers fixed rates of 60, 120 and 144 Hz. In fixed-resolution mode, the updated guest display helper restores the selected rate after a restart. [Display setup](#virtual-display-refresh-rate-on-windows)
- **Viewer startup.** Choose whether each VM opens its display window at startup, including at creation through the Windows API or MCP. New Windows Test Mode VMs start with the viewer closed, including during installation. The monitor button opens it on demand. [Viewer settings](#start-a-vm-with-the-viewer-closed-on-windows)
- **System tray.** Restoring the Windows manager from the tray also restores the WebView's visibility, size and input focus, fixing the blank, unresponsive window.
- **Guest agent compatibility.** The Windows manager accepts older agents that include their version in the initial greeting, including v0.1.14. Their connection and SSH proxy work after a manager upgrade.
- **API and MCP.** On Windows hosts, use `extraSwitches` for additional adapters, `windowsImageIndex` for the ISO edition, and `openDisplayOnStart` for the saved viewer preference. Pass `openDisplay` to override that preference for one boot. [API reference](tools/headless-api/README.md)

![Windows manager showing example VMs, Default NAT, an internal switch, and external adapters](docs/images/windows-manager.png)

App Sandbox is a virtual machine app for Windows and macOS that's focused on performance and ease of use.

[![All-time downloads](https://img.shields.io/github/downloads/jamesstringer90/appsandbox/total?style=for-the-badge&label=All-time%20downloads)](https://github.com/jamesstringer90/appsandbox/releases) [![Discord](https://img.shields.io/badge/Discord-Join%20the%20community-5865F2?style=for-the-badge&logo=discord&logoColor=white)](https://discord.gg/gzKH2C3yzD)

Windows features:
- Works on Windows 11 Home or Pro, without Hyper-V
- Windows 11 or Ubuntu 26.04 LTS VM Support
- Zero touch install
- Copy and Paste
- 2 Channel Audio
- GPU Acceleration via Paravirtualization (GPU-PV) with support for DirectX 12, 11, 10, 9 (Windows only), OpenGL, Vulkan, CUDA, OpenCL
- When an NVIDIA GPU is shared, DLSS and CUDA is supported
- GPU Hardware Video Decoder/Encoder support
- HDR (Windows and Ubuntu 26.04 Guests)
- SSH via Hyper-V socket proxy (no network required)
- File Transfer
- Snapshots
- Multiple resolution options as well as optional dynamic resolution, and fullscreen mode
- Host to client hot-key support
- Provision and boot with / without internet
- Supports running Claude Cowork and Docker inside the VM thanks to Nested Virtualization Support
- Local API, MCP server, and Python SDK

Mac features:
- macOS or Windows 11 ARM VM support
- Zero touch install
- Copy and Paste
- 2 Channel Audio
- macOS: GPU Acceleration via Paravirtualization with support for Metal, Windows: No GPU Acceleration
- SSH via virtio-vsock (no network required)
- File Transfer
- Host to client hot-key support
- Multiple resolution options as well as optional dynamic resolution, and fullscreen mode
- Dynamic display sizing (optional on Windows) and fullscreen mode
- Provision and boot with / without internet
- Local API, MCP server, and Python SDK

Requirements:
Windows 11 with an x64 Processor or macOS 27 or newer (M Series)

## About App Sandbox

App Sandbox creates and runs full desktop virtual machines — Windows 11, Ubuntu, and
macOS. It is free and open-source (MIT), distributed as prebuilt binaries (EV-signed on
Windows, Apple-Developer-signed on macOS) on its
[Releases](https://github.com/jamesstringer90/appsandbox/releases) page. Use the graphical
UI or automate it through the API, MCP server, or Python SDK. Pick an OS and an installer
image, and App Sandbox provisions the disk, runs an unattended install, and boots the
guest. You supply a Windows or Ubuntu ISO; macOS guests download their restore image
automatically. It runs on a Windows 11 (x64) PC or an Apple Silicon Mac, including laptops.

**Runs on Windows 11 Home, without Hyper-V.** On Windows, App Sandbox does not use Hyper-V
or Hyper-V Manager; it creates and runs VMs through the Windows Host Compute System (HCS)
and Host Compute Network (HCN) APIs, which require only the *Virtual Machine Platform*
feature. Hyper-V is limited to Windows 11 Pro and Enterprise, while Virtual Machine
Platform is available on Windows 11 Home, so a Windows 11 Pro license is not required.
Virtual Machine Platform is the same Windows feature WSL2 uses.

**What you can use it for:**
- A full Windows or Ubuntu **desktop** VM — a complete graphical OS with GPU acceleration
  (OpenGL, Vulkan, CUDA, DLSS, D3D) — for building and testing your own software on a clean install.
- Running a program in a VM, kept separate from your main OS and files.
- Developing and testing Windows drivers: a built-in **Test Mode** enables test-signing
  inside the guest, so the host's Secure Boot and boot configuration are left unchanged.
- Running a computer-use AI agent (such as Claude's computer use model) in its own VM. App
  Sandbox provides the desktop and the VM; the agent's own model loop runs inside the guest.
  Several agents can run at once, each in its own VM, on a single laptop or desktop.
- Creating GPU-accelerated (**GPU-PV**) VMs, from the GUI or the headless API.
- Scripting the VM lifecycle from code — create, snapshot, branch, SSH into, and delete
  GPU-accelerated VMs — with the Python SDK.

**API and MCP.** App Sandbox supports automation through a local HTTP API, MCP
server, and Python SDK on Windows and macOS, with the GUI or in headless mode.
See the [API, MCP, and Python SDK documentation](tools/headless-api/README.md)
for setup and usage.

**How it works:** this repo also aims to be a working example of creating full desktop VMs
programmatically with the Windows HCS/HCN APIs and Apple's Virtualization.framework. On
Windows, App Sandbox submits a hand-built HCS machine document to `computecore.dll` /
`computenetwork.dll` — the HCS/HCN layer that also underlies WSL2 and Windows Sandbox —
rather than going through Hyper-V Manager. GPU acceleration uses GPU paravirtualization
(GPU-PV) to share the host's installed GPU with the guest — the same WSL2 path, not a
dedicated passthrough (no VFIO/IOMMU, no second GPU). Windows guests get DirectX 12, 11, 10, 9, OpenGL,
Vulkan, CUDA, and OpenCL; Ubuntu guests the same minus DirectX; macOS guests Metal. A custom
**IddCx** indirect display driver and a virtual audio device carry the screen and sound, and
guest↔host clipboard, audio, input, and SSH run over **Hyper-V sockets**. Guest disks are
built by an in-repo tool with support for ext4, squashfs, qcow2, and VHDX. On macOS, App
Sandbox uses Apple's **Virtualization.framework** (`VZVirtualMachine`, `VZMacOSInstaller`)
over **virtio-vsock**. On Windows, Linux (Ubuntu) guests reach the GPU through a custom
DRM/KMS kernel module (`asb_drm`), Microsoft's WSL2 `dxgkrnl`, and a custom Mesa build. The
apps are native C / Objective-C with an HTML/JS UI (WebView2 on Windows, WKWebView on macOS).

Windows guests on macOS use **QEMU 11.1.3** with HVF acceleration, built from our
public [asb-qemu fork](https://github.com/jamesstringer90/asb-qemu/tree/asb-ivshmem-11.1.3).
It preserves our four ivshmem changes, including support on macOS and the optional
`x-device-id` override. QEMU, its libraries, and firmware ship inside the macOS app.
See the [QEMU build notes](vendor/qemu-ivshmem/README.md) for the pinned source and
rebuild instructions.

## Choose a Windows edition

On a Windows host, choose a Windows installation ISO in **New Sandbox**, then select a **Windows edition** before creating the VM or template. The list comes from the ISO. VMs created from a template inherit its installed edition.

## Multiple network adapters on Windows

Choose **Default NAT** for shared networking. To create a host-only network, choose **Networks → + New network** and enter a name. This creates a Hyper-V internal switch for the host and attached guests. It requires the Hyper-V PowerShell module. Use link-local addresses or configure addresses on the same subnet for an internal switch.

To remove a named switch, disconnect it from each VM, then choose **Delete** beside the switch and confirm. Named NAT switches from older versions remain visible for cleanup. New adapter selections use **Default NAT** for App Sandbox NAT.

Expand **Other switches and host adapters** to see external connections. A host adapter must support the Hyper-V switch binding for direct attachment. This also applies to adapters provided by other virtualization software. In **New Sandbox** or a stopped VM’s settings, use **+ Add adapter** and select a network for each NIC. Remove all adapters for a disconnected VM. New VMs start with **Default NAT** in the first slot. A running VM’s settings show its current connections.

## Start a VM with the viewer closed on Windows

New Windows VMs created with **Test Mode** selected start with the viewer closed, including during installation. For unattended creation on Windows hosts, pass `openDisplayOnStart: false` to `vm_create` to keep the viewer closed from the first boot. To change the startup behavior, stop the VM, open its settings (pencil), set **Open display window on startup** to your preference, and save. Use the monitor icon in the VM row to open the viewer at any time while the VM is running.

## Expand an existing VM disk on Windows

You can open the settings button (pencil icon) while a VM is running to inspect its configuration, including its disk file. Shut down the VM to edit those settings.

Shut down the VM, open **Edit VM**, and check **Disk file** for the active VHDX path on the host. Enter the new total capacity in **Disk Size**, select **Save**, and confirm the increase. For example, enter 80 to grow a 64 GB disk by 16 GB. Disk growth requires a fully installed VM without snapshots or branches.

Start the VM to let a compatible guest agent extend the system partition. If the editor warns that automatic growth is unavailable, the extra capacity may appear as unallocated space inside the guest.

## Virtual display refresh rate on Windows

For a locally test-signed build, select **Test Mode** when creating the Windows VM so it can load the bundled virtual display driver.

With the custom display driver installed in a Windows guest, open **Settings → System → Display → Advanced display**. Select the App Sandbox virtual display and choose **60 Hz**, **120 Hz**, or **144 Hz**. Turn off **Match window size** in the viewer's title-bar menu to use these fixed modes. New guests start at 60 Hz. In Match window size mode, a 50 Hz host monitor uses 60 Hz in the guest. The guest display helper remembers the fixed refresh rate and reapplies it after startup when the driver offers it at the active resolution. Existing VMs need the updated display driver to remove the 50 Hz option. The frame rate visible on the host also depends on the physical monitor and rendering performance.

# Tips:
The default username is `user` and the default password is `test123`

Want to give your old VM the new App Sandbox features? Download and run the new App Sandbox version and give your AI agent this [prompt](https://github.com/jamesstringer90/appsandbox/blob/main/VM-UPGRADE.md) to help with the upgrade

[Windows] Enter fullscreen mode my right clicking the title bar and selecting borderless fullscreen mode.  To exit this mode hold your mouse up on the top of the screen for about 1 second, then you'll see an option to exit.

When your VM is running and open, right clicking its title bar will show several options like transmit hotkeys, mute audio and match window size where your VM display dynamically resizes to your viewers size.

[Windows] Need a high performance remote desktop to remotely access your VM? [Phaze](https://phaze.app) works well  

[Windows] You can check if the GPU-PV driver setup is working by running gpu-test.exe inside your App Sandbox Windows VM, gpu-test.exe will show a box with 6 rotating cubes, each using a different rendering engine (D3D9, D3D10, D3D11, D3D12, OpenGL and Vulkan).  If one or more fail, they will not correctly show a rotating cube for that rendering API.  [gpu-test.zip](https://github.com/jamesstringer90/appsandbox/releases/download/v0.1.2/gpu-test.zip). Note: The rendering API succeeding means that the GPU-PV worked, but sometimes games or apps are coded in such a way that they will not detect the GPU-PV system correctly and still show an error.

## How to support the project

Show people on Reddit, Twitter, Youtube, Tiktok or your favorite forum how you use App Sandbox to do something cool.  Even if you just mention it's one of the tools in your workflow that would be super helpful, and will bring a lot of awareness to the project!  

## Sharing fixes and features

Thank you for sharing fixes and ideas! Pull requests, including AI-assisted changes
from your own fork, are welcome as suggestions. They are unlikely to be formally
reviewed or merged, but contributions that help shape a change will be credited.
See the [contribution guidelines](CONTRIBUTING.md) for details.

## License

AppSandbox is licensed under the [MIT License](LICENSE) — Copyright (c) 2026 James Stringer.

Guest drivers and bundled third-party components retain their own licenses,
including [asb-dxgkrnl](https://github.com/jamesstringer90/asb-dxgkrnl),
[asb-mesa](https://github.com/jamesstringer90/asb-mesa), and QEMU.
AppSandbox's Linux DRM module (`tools/linux/asb_drm/`) is dual-licensed MIT OR
GPL-2.0. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for component
licenses and source links.

## Acknowledgements

Beyond my own experience building [Easy-GPU-PV](https://github.com/jamesstringerparsec/Easy-GPU-PV), I found [NanaBox](https://github.com/M2Team/NanaBox) to be a really helpful resource for understanding HCS.

## Author

[James Stringer](https://www.linkedin.com/in/jamesstringerphotography/) — author of [Easy-GPU-PV](https://github.com/jamesstringerparsec/Easy-GPU-PV).
