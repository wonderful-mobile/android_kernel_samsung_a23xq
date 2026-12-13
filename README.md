# Linux 6.1.145 for Samsung Galaxy A23 5G (`a23xq` / `SM6375`)

Linux **6.1.145** kernel and out-of-tree Qualcomm/Motorola/Samsung module source tree ported for **Samsung Galaxy A23 5G (`a23xq`, Qualcomm SM6375)**.

## Highlights & Status

- **Target OS:** One UI 6.1 (Android 14)
- **Kernel Version:** `6.1.145-android14-0-a23xq`
- **Security:** **SELinux `Enforcing`** 
- **Root Status:** **Unrooted**

## Supported Touchscreen
- **Display & Touchscreen Support (`r00` – `r10` board revisions):**
  - **LXS (`lxs_ts_spi`) / ('CSO_5bf260') :** Verified and working
  - **TD4375 BOE & Tianma (`ovt_tcm`):** Verified and working.
  - **Novatek NT36672C  (`nvt_ts_spi`):** Unsupported / Untested due to lack of a hardware tester.                                                                                                                                                                                                                               ### How to Check Your Display / Touchscreen Panel Before Flashing

Run this command via **ADB** (or in **TWRP** Terminal):

adb shell cat /sys/class/lcd/panel/lcd_type


## Working Hardware & Features
- **120Hz Display & GPU:** Qualcomm MSM DRM display driver (`display/`) & Adreno KGSL (`graphics/`) with tuned GPU idle timer
- **Camera:** 50MP Quad Rear Camera + Front Camera + Video recording (`mmi-w1uos/camera/`, `cci_intf`, `msm-mmrm`)
- **Hardware Video Decode/Encode:** Qualcomm Venus video driver (`mmi-w1uos/video/`)
- **Audio:** Media playback, Speaker protection (`TAS256x`), Voice calls, Ringtones & Notifications (`techpack/audio/`)
- **Connectivity:** 5G / VoNR (`dataipa/`, `datarmnet/`, `datarmnet-ext/`), Wi-Fi (`wlan/`), Bluetooth (`bt/`), NFC (`sec_nfc`)
- **Biometrics & Sensors:** Fingerprint (`FPC1020`, `Goodix`, `GW3x`), `isg6320` SAR/motion, Samsung vibrator & flash LED

## Flashing Guide (via TWRP)

### Prerequisites
- Unlocked bootloader on **Samsung Galaxy A23 5G  running **One UI 6.1 (Android 14)**.
- **TWRP Recovery** installed.
- **Backup** your existing `boot`, `dtbo`, `vendor_boot`, and `vendor` partitions in TWRP before flashing.

### Step-by-Step Instructions
1. **Download & Extract:** Download the release archive and extract the 4 partition image files onto your phone's internal storage or SD card:
   - `boot.img`
   - `dtbo.img`
   - `vendor_boot.img`
   - `vendor.img`
2. **Boot into TWRP:** Power off the phone, plug in a USB cable, and hold **Volume Up + Power** until TWRP loads.
3. **Flash Each Image to Its Matching Partition:**
   - Tap **Install** → **Install Image** (bottom-right button).
   - Select **`boot.img`** → choose **`Boot`** → swipe to flash.
   - Select **`dtbo.img`** → choose **`DTBO`** → swipe to flash.
   - Select **`vendor_boot.img`** → choose **`Vendor Boot`** → swipe to flash.
   - Select **`vendor.img`** → choose **`Vendor`** → swipe to flash.
4. **Reboot:** Tap **Reboot** → **System**. *(Note: The very first boot after flashing a new `vendor.img` may perform a single automatic userspace restart while SELinux policies and APEX modules synchronize—do not interrupt it.)*

  
## Repository Structure

```text
.
├── kernel/       # Linux 6.1.145 core, a23xq DTS (r00-r10), a23xq.config, sec_input, techpack/audio
├── display/      # Qualcomm MSM DRM / SDE display driver
├── dsp/          # Qualcomm CDSP / FastRPC drivers
├── graphics/     # Qualcomm Adreno KGSL GPU driver
├── mmi-w1uos/    # Camera, Video, BT, WLAN, DataIPA, DataRMNet, MMRM & shared modules
├── peripherals   # Symlink -> mmi-w1uos/motorola-kernel-modules/legacy/fogos
└── securemsm/    # TrustZone SCM / QSEECOM / QCEDEV / QRNG drivers
```

## Building from Source

### Prerequisites
- Linux x86_64 host with **LLVM/Clang 18** (`clang`, `ld.lld`, `llvm-ar`, `llvm-nm`, `llvm-strip`, `llvm-objcopy`), `pahole`, `dtc`, `fdtoverlay`, `fdtput`, `bc`, `bison`, `flex`, `perl`, `make`, `python3`, `libclang`.

### Configure & Build Kernel, DTB, and DTBO

```bash
export PATH=/usr/lib/llvm-18/bin:$PATH
export ARCH=arm64
export LLVM=1
export LLVM_IAS=1

mkdir -p out/kernel

bash kernel/scripts/kconfig/merge_config.sh -m -O out/kernel \
    kernel/arch/arm64/configs/gki_defconfig \
    kernel/arch/arm64/configs/vendor/blair_GKI.config \
    kernel/arch/arm64/configs/vendor/ext_config/moto-blair.config \
    kernel/arch/arm64/configs/vendor/ext_config/a23xq.config

make -C kernel O=../out/kernel -j"$(nproc)" LOCALVERSION= olddefconfig
make -C kernel O=../out/kernel -j"$(nproc)" LOCALVERSION= \
    Image modules \
    vendor/qcom/blair-samsung-a23xq-base.dtb \
    samsung/a23/a23xq/dtbo.img
```

### Build Out-of-Tree Techpack / Vendor Modules

```bash
# Example for out-of-tree modules (peripherals, graphics, display, securemsm, dsp, camera, video, bt, wlan, dataipa, datarmnet)
make -C kernel O=../out/kernel M=../graphics KGSL_PATH="$(pwd)/graphics" KERNEL_SRC="$(pwd)/kernel" CONFIG_QCOM_KGSL=m modules
make -C kernel O=../out/kernel M=../display DISPLAY_ROOT="$(pwd)/display" KERNEL_SRC="$(pwd)/kernel" CONFIG_DRM_MSM=m modules
```
