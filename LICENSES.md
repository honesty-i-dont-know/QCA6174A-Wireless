# Licensing and attribution

[LICENSES.txt](LICENSES.txt) contains the combined distribution notices. The original texts are also preserved below in their component directories.

This project combines components with distinct terms. No single license is applied to the entire repository.

* AirportQCA6174 builds on [Xtuber14/AirportQCA](https://github.com/Xtuber14/AirportQCA), [AirportQCA](https://github.com/NavajyotiBayan/AirportQCA) and [jonasw8/Ath10kMac](https://github.com/jonasw8/Ath10kMac).
* The local Ath10k-TKIP patch drew on the [zjr-attention/Ath10kMac fork](https://github.com/zjr-attention/Ath10kMac) for WPA2-Personal with AES-CCMP unicast and TKIP group traffic. The native port adapted the receive sequence checks and uses its own in-kernel handshake. See the [fork’s key and receive handling](https://github.com/zjr-attention/Ath10kMac/blob/6200054c9b8380becb9276a9f2ac6f7572886cf0/src/kext/Ath10kConnection.hpp). Both Ath10kMac projects include the GNU GPL v3.
* AirportQCA6174 includes [GPL v3](AirportQCA6174/LICENSE) and third-party interface declarations with their original notices. See the individual headers in AirportQCA6174/kext/AirportQCA/include.
* QCA6174Bluetooth includes [GPL v2](QCA6174Bluetooth/LICENSE), per-file SPDX notices and [BlueToolFixup terms](QCA6174Bluetooth/kext/QCARomeBluetoothFixup/LICENSE.BlueToolFixup). Based on [QCA Rome](https://github.com/duckducktw/qca-rome-bt-macos), [Helios](https://github.com/akshaynexus/macos_helios300) and [BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM).
* Qualcomm firmware and calibration have separate conditions. Preserve the [Wi-Fi license](AirportQCA6174/firmware/ath10k/LICENSE.QualcommAtheros_ath10k), [WLAN notice](AirportQCA6174/firmware/ath10k/QCA6174/hw3.0/notice_ath10k_firmware-6.txt), [Bluetooth license](QCA6174Bluetooth/firmware/LICENSE.QualcommAtheros_ath10k) and [Bluetooth notice](QCA6174Bluetooth/firmware/NOTICE.qca).
* The companion and its original artwork have no separate public license specified. This document grants no additional rights to those assets.
