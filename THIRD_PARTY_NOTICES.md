# Third-Party Notices & Credits

This repository would not be possible without the extraordinary work of the Hackintosh and open-source graphics/virtualization communities. All third-party binaries and kexts remain governed by their respective upstream licenses.

| Project | Component(s) | Upstream |
| --- | --- | --- |
| **OpenCorePkg** | `OpenCore.efi`, `BOOTx64.efi`, `OpenRuntime.efi`, `OpenCanopy.efi`, `OpenHfsPlus.efi`, `FirmwareSettingsEntry.efi` | https://github.com/acidanthera/OpenCorePkg |
| **NullArc** | `PhxBringup.kext`, `PhxAccel.kext`, `NMTrust.kext`, `NMTrustList.kext`, `SMCPhxSensor.kext`, `NVMTLDriver.bundle`, `libvulkan_radeon.dylib`, `libnullarc_air_nir.dylib`, `libphxvcnvt.dylib`, `PhxVcnVideoDecoder.bundle` | https://github.com/AgnoyZ/nullarc |
| **AMD Vanilla OpenCore Patches** | Kernel patches for AMD Ryzen Zen 4 (Family `19h`) | https://github.com/AMD-OSX/AMD_Vanilla |
| **Acidanthera Kexts** | `Lilu.kext`, `VirtualSMC.kext`, `SMCBatteryManager.kext`, `RestrictEvents.kext`, `NVMeFix.kext`, `BlueToolFixup.kext`, `BrightnessKeys.kext`, `VoodooPS2Controller.kext`, `VoodooInput.kext` | https://github.com/acidanthera |
| **AirPort_RTW89** | `AirPort_RTW89.kext`, `OwlyAirLinkBridge.kext`, `BroadTek.kext` (Realtek RTL8852BE Wi-Fi + AirDrop/AWDL) | https://github.com/FranciumOS-org/AirPort_RTW89 |
| **OCLP Legacy Wi-Fi / AMFIPass** | `IOSkywalkFamily.kext`, `IO80211FamilyLegacy.kext`, `AMFIPass.kext` | https://github.com/dortania/OpenCore-Legacy-Patcher |
| **SimpleHDA** | `SimpleHDA.kext` (Realtek ALC287 audio on macOS Tahoe) | https://github.com/laobamac/SimpleHDA |
| **RealtekBluetoothFirmware** | `RealtekBluetoothFirmware.kext`, `RealtekBTPatcher.kext` | https://github.com/Nguyen12345tt/RealtekBluetoothFirmware |
| **BTClockFix** | `BTClockFix.kext` (A2DP / AirPods Bluetooth HCI clock fix, adapted for macOS 26.7.4) | https://github.com/hainanSheep/BTClockFix |
| **AMDHV** | `AMDHV.kext` (Native AMD-V / SVM `Hypervisor.framework` provider for Docker/Kiri/VZ) | https://github.com/nofendian17/amdhv |
| **VoodooI2C** | `VoodooI2C.kext`, `VoodooI2CHID.kext` (Synaptics I2C touchpad) | https://github.com/VoodooI2C/VoodooI2C |
| **ECEnabler** | `ECEnabler.kext` (Embedded Controller >8-bit battery fields) | https://github.com/1Revenger1/ECEnabler |
| **ForgedInvariant** | `ForgedInvariant.kext` (AMD TSC synchronization) | https://github.com/ChefKissInc/ForgedInvariant |
| **RealtekRTL8111** | `RealtekRTL8111.kext` (Gigabit Ethernet) | https://github.com/Mieze/RTL8111_driver_for_OS_X |
| **WujieXhciIntx** | `WujieXhciIntx.kext` (AMD Zen 4 XHCI MSI → INTx routing) | Community Zen 4 XHCI fix |
| **Linux Firmware (AMD)** | Radeon 780M (`GFX1103` / `DCN 3.1.4` / `VCN 4.0.2`) microcode binaries | https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git |
