# QCA6174A Wireless

Experimental native Wi-Fi, Bluetooth and a menu bar companion for Intel Macs running macOS Tahoe with OpenCore. Tested on macOS build 25G450.

| Component | Version | Hardware or role |
|---|---|---|
| AirportQCA6174 | 0.1.4 | PCI `168c:003e` with Dell subsystem `1028:0310` and matching calibration |
| QCA6174Bluetooth | 0.3.0 | USB `0cf3:e007` with Rome firmware and integrated Bluetooth fixes |
| QCASleepHelper | 0.3.1 | Menu bar app that turns Bluetooth off before sleep and restores it after wake |

Check both PCI IDs and the USB ID before use. Other QCA6174A variants and other macOS versions are unverified.

## Hardware results

Wi-Fi joining, a phone hotspot, forgetting a saved network and sleep/wake worked on the reference laptop. Wi-Fi 0.1.4 fixes the TKIP group key length. On mixed WPA2 with CCMP unicast and TKIP group traffic, the Mac answered a broadcast ARP request and accepted a Windows TCP connection on port 445. Multicast reception and live group rekey still need hardware testing.

Bluetooth audio and wake recovery worked with the helper running. The helper requires a logged-in session and Bluetooth permission. It cannot cover sleep before login.

## Build from source

Use full Xcode 26 with the macOS 26 SDK, command-line tools and Python 3. The reference build used Xcode 26.6. From the project root run `make` or build **Wireless** in the Xcode project. For a different Xcode location, set `DEVELOPER_DIR` to its Contents/Developer directory first.

| Command | Xcode target | Output |
|---|---|---|
| `make wifi` | WiFi | `dist/Kexts/AirportQCA6174.kext` |
| `make bluetooth` | Bluetooth | `dist/Kexts/QCA6174Bluetooth.kext` |
| `make app` | Companion | `dist/QCASleepHelper.app` |

The Bluetooth target downloads the [Lilu 1.7.2 DEBUG SDK](https://github.com/acidanthera/Lilu/releases/tag/1.7.2) and verifies its SHA-256 before extraction. For offline builds place the original archive at `Dependencies/Lilu-1.7.2-DEBUG.zip`. Building leaves the installed system and EFI unchanged.

## Test on a USB EFI

1. Back up the entire EFI and keep a separate bootable fallback. Use an existing working Tahoe configuration and a USB map that exposes the internal Bluetooth port.
2. Copy the required kext bundles from the root of the extracted binary ZIP (or `dist/Kexts` after a local build) into `EFI/OC/Kexts`. Add matching entries to OpenCore’s **Kernel → Add**. Use `Contents/Info.plist` and the executable in each bundle’s `Contents/MacOS` directory. For Bluetooth, load Lilu 1.7.2 before QCA6174Bluetooth. Obtain the runtime Lilu kext separately.
3. Disable competing Wi-Fi drivers for this adapter and standalone BlueToolFixup, QCARomeHCIFix, QCARomePatchRAM and QCARomeBluetoothFixup. Validate the configuration before rebooting.
4. Keep QCASleepHelper.app outside EFI. Launch it in your user session, grant Bluetooth access and enable recovery before sleep. The default wake delay is one second. The app is ad hoc signed and unnotarized. Its login toggle requires a separately configured user LaunchAgent.

## Release files and credits

The binary ZIP contains the two kexts and QCASleepHelper.app. Download the separate [LICENSES.txt](LICENSES.txt) release asset for the license texts and firmware notices. Keep it with the distribution and outside EFI. The matching source ZIP also includes this file.

Thanks to [jonasw8/Ath10kMac](https://github.com/jonasw8/Ath10kMac) and the [zjr-attention/Ath10kMac fork](https://github.com/zjr-attention/Ath10kMac). The fork informed the local Ath10k-TKIP patch for WPA2-Personal with AES-CCMP unicast and TKIP group traffic, tested on a channel 2 network. See [all upstream credits](LICENSES.md).
