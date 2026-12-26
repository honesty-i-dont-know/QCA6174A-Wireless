# QCA6174A Wireless Project

> **AI Disclaimer**. This project is entirely vibecoded using OpenAI's GPT-6.3 Astra model inside a Codex.
> Tested on my machine - Acer Aspire E5-574G.

Experimental native Wi-Fi, Bluetooth drivers and a menu bar companion app for Hackintosh running macOS Tahoe with OpenCore. Tested on macOS 25.7.5 build 25G450.

<img width="321" height="538" alt="Screenshot 2026-12-26 at 6 17 51 PM" src="https://github.com/user-attachments/assets/ed905cdf-c87f-489c-866e-6156a7a35298" />

<img width="460" height="520" alt="Screenshot 2026-12-26 at 6 15 53 PM" src="https://github.com/user-attachments/assets/c2a289a5-9201-4f75-ac8a-177823d9a75a" />


| Component | Version | Hardware or role |
|---|---|---|
| AirportQCA6174 | 0.1.4 | PCI `168c:003e` with Dell subsystem `1028:0310` and matching calibration |
| QCA6174Bluetooth | 0.3.0 | USB `0cf3:e007` with Rome firmware and integrated Bluetooth fixes |
| QCASleepHelper | 0.3.1 | Menu bar app that turns Bluetooth off before sleep and restores it after wake |

Check both PCI IDs and the USB ID before use. Other QCA6174A variants and other macOS versions are unverified.

## Results

Wi-Fi joining, a phone hotspot, forgetting a saved network and sleep/wake worked on the reference laptop. On mixed WPA2 with CCMP unicast and TKIP group traffic, the Mac answered a broadcast ARP request and accepted a Windows TCP connection on port 445.

Successfully joined WPA/WPA2 Personal AES+TKIP 2,4GHz 40MHz (WiFi Router) and phone hotspot WPA2/WPA3 Personal 5GHz (Shows as WPA2 Personal 2,4GHz 20MHz) networks.

Bluetooth audio and wake recovery worked with the helper running. The helper requires a logged-in session and Bluetooth permission. It cannot cover sleep before login.

Location & iCloud services (iMessage, FaceTime audio & video calls, receiving 2FA login code to Apple Account, Find My) works.

Locating other devices on local network.

## What Should Work

- Open/WPA2-Personal with AES/CCMP/TKIP.
- 2,4GHz and 5GHz bands
- 20, 40, 80 Channels.
- PHY Modes:	802.11 a/b/g/n/ac.

<img width="664" height="197" alt="Screenshot 2026-12-26 at 6 25 28 PM" src="https://github.com/user-attachments/assets/525cc600-ce6b-460f-bda0-70949ec12bc2" />

## Build From Source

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

<img width="460" height="399" alt="Screenshot 2026-12-26 at 6 16 02 PM" src="https://github.com/user-attachments/assets/74cb0ca1-89cb-49f3-8e82-260de4b1db6d" />


## Credits

Thanks to [jonasw8/Ath10kMac](https://github.com/jonasw8/Ath10kMac) and the [zjr-attention/Ath10kMac fork](https://github.com/zjr-attention/Ath10kMac). The fork informed the local Ath10k-TKIP patch for WPA2-Personal with AES-CCMP unicast and TKIP group traffic, tested on a channel 2 network. See [all upstream credits](LICENSES.md).
