#!/usr/bin/env bash
set -Eeuo pipefail

WORK_DIR="/opt/build_image_opi5plus"
SRC_DIR="${WORK_DIR}/src"
ROOTFS_DIR="${WORK_DIR}/rootfs"
MNT_DIR="${WORK_DIR}/mnt"
STATE_DIR="${WORK_DIR}/state"
LOG_FILE="${WORK_DIR}/build_uboot.log"
ERR_FILE="${WORK_DIR}/LAST_ERROR.txt"
IMG_NAME="Kali-OrangePi5Plus-RK3588-1.0-KALI-FULL-HW-UBOOT.img"
IMG_RAW="${WORK_DIR}/${IMG_NAME}"
IMG_ZST="${WORK_DIR}/${IMG_NAME}.zst"
KALI_MIRROR="https://mirror.famaserver.com/kali"

mkdir -p "${WORK_DIR}" "${SRC_DIR}" "${ROOTFS_DIR}" "${MNT_DIR}" "${STATE_DIR}"
cd "${WORK_DIR}"

exec > >(stdbuf -oL -eL tee -a "${LOG_FILE}") 2>&1

on_error() {
    local exit_code=$?
    local line_no=$1
    local cmd="$2"
    {
        echo "=================================================="
        echo "BUILD FAILED AT LINE: ${line_no}"
        echo "EXIT CODE: ${exit_code}"
        echo "FAILED COMMAND: ${cmd}"
        echo "=================================================="
    } | tee "${ERR_FILE}" >&2
    umount -R -l "${MNT_DIR}" 2>/dev/null || true
    umount -R -l "${ROOTFS_DIR}/proc" "${ROOTFS_DIR}/sys" "${ROOTFS_DIR}/dev" 2>/dev/null || true
    losetup -D 2>/dev/null || true
    exit "${exit_code}"
}
trap 'on_error ${LINENO} "${BASH_COMMAND}"' ERR

echo "[1/7] Installing Host Dependencies..."
if [ ! -f "${STATE_DIR}/01_deps.done" ]; then
    export DEBIAN_FRONTEND=noninteractive
    mkdir -p /var/lib/arpwatch && chmod 777 /var/lib/arpwatch
    apt-get update -y
    apt-get install -y --no-install-recommends \
    git build-essential gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
    bison flex libssl-dev libncurses-dev bc device-tree-compiler u-boot-tools \
    debootstrap gdisk parted dosfstools e2fsprogs \
    rsync wget curl ca-certificates cpio kmod zstd python3 python3-pyelftools swig \
    libpython3-dev
    touch "${STATE_DIR}/01_deps.done"
else
    echo "[SKIP] Host dependencies already installed."
fi

echo "[2/7] Cloning Kernel, Firmware, U-Boot & RKBIN Sources..."
if [ ! -f "${STATE_DIR}/02_clone.done" ]; then
    cd "${SRC_DIR}"
    [ -d "linux-orangepi" ] || git clone --depth=1 -b orange-pi-6.1-rk35xx https://github.com/orangepi-xunlong/linux-orangepi.git
    [ -d "orangepi-firmware" ] || git clone --depth=1 https://github.com/orangepi-xunlong/firmware.git                                                      [ -d "u-boot-orangepi" ] || git clone --depth=1 -b v2017.09-rk3588 https://github.com/orangepi-xunlong/u-boot-orangepi.git
    [ -d "rkbin" ] || git clone --depth=1 https://github.com/rockchip-linux/rkbin.git
    touch "${STATE_DIR}/02_clone.done"
else
    echo "[SKIP] Sources already cloned."
fi

echo "[3/7] Configuring & Compiling Full-Hardware Kernel 6.1.99..."
if [ ! -f "${STATE_DIR}/03_compile.done" ]; then
    cd "${SRC_DIR}/linux-orangepi"
    export ARCH=arm64
    export CROSS_COMPILE=aarch64-linux-gnu-

    if [ ! -f ".config" ]; then
        make rockchip_linux_defconfig
    fi

    ./scripts/config --disable CONFIG_LOCALVERSION_AUTO || true
    ./scripts/config --set-str CONFIG_LOCALVERSION "" || true

    ENABLE_OPTS=(
        CONFIG_ROCKCHIP_RKNPU CONFIG_ROCKCHIP_RKNPU_DRM_GEM
        CONFIG_VIDEO_ROCKCHIP_MPP CONFIG_VIDEO_ROCKCHIP_VPU CONFIG_VIDEO_ROCKCHIP_RGA
        CONFIG_DRM_ROCKCHIP CONFIG_ROCKCHIP_DW_HDMI CONFIG_ROCKCHIP_DW_MIPI_DSI
        CONFIG_DRM_PANFROST CONFIG_MALI_MIDGARD CONFIG_MALI_BIFROST CONFIG_SND_SOC_RT5616
        CONFIG_VIDEO_ROCKCHIP_HDMIRX CONFIG_LEDS_TRIGGER_TIMER CONFIG_LEDS_TRIGGER_HEARTBEAT
        CONFIG_USB_XHCI_HCD CONFIG_USB_XHCI_PLATFORM CONFIG_USB_DWC3 CONFIG_USB_DWC3_OF_SIMPLE
        CONFIG_TYPEC CONFIG_TYPEC_TCPM CONFIG_TYPEC_FUSB302 CONFIG_SND_SOC_ES8388
        CONFIG_R8169 CONFIG_STMMAC_ETH CONFIG_PCIE_ROCKCHIP_DW_HOST CONFIG_NVME_CORE CONFIG_BLK_DEV_NVME
        CONFIG_MMC_DW CONFIG_MMC_DW_ROCKCHIP CONFIG_MMC_SDHCI CONFIG_MMC_SDHCI_OF_ARASAN
        CONFIG_I2C_RK3X CONFIG_SPI_ROCKCHIP CONFIG_PWM_ROCKCHIP CONFIG_CAN CONFIG_CAN_ROCKCHIP
        CONFIG_BT CONFIG_BT_HCIBTUSB CONFIG_BT_HCIUART CONFIG_BT_HCIUART_H4 CONFIG_BT_HCIUART_BCM CONFIG_BT_HCIUART_RTL
        CONFIG_CFG80211 CONFIG_CFG80211_WEXT CONFIG_MAC80211 CONFIG_MAC80211_MESH
        CONFIG_IWLWIFI CONFIG_IWLMVM CONFIG_IWLDVM CONFIG_SND_SOC_ROCKCHIP_I2S
        CONFIG_MT7601U CONFIG_MT76x0U CONFIG_MT76x2U CONFIG_MT7921E CONFIG_MT7921U
        CONFIG_ATH9K CONFIG_ATH9K_HTC CONFIG_ATH10K CONFIG_ATH10K_PCI CONFIG_SND_SOC_ROCKCHIP_HDMI
        CONFIG_RT2X00 CONFIG_RT2800USB CONFIG_RTL8187 CONFIG_RTL8XXXU CONFIG_BT_HCIBCM43
        CONFIG_RTW88 CONFIG_RTW88_8822BE CONFIG_RTW88_8822CE CONFIG_RTW88_8821CE CONFIG_RTW89
        CONFIG_BRCMFMAC CONFIG_BRCMFMAC_SDIO CONFIG_BRCMFMAC_USB CONFIG_BT_BCM43438
        CONFIG_USB_SERIAL CONFIG_USB_SERIAL_CH341 CONFIG_USB_SERIAL_CP210X CONFIG_USB_SERIAL_FTDI_SIO
        CONFIG_TUN CONFIG_TAP CONFIG_BRIDGE CONFIG_NETFILTER_ADVANCED CONFIG_IP_NF_IPTABLES
        CONFIG_SQUASHFS CONFIG_OVERLAY_FS CONFIG_FUSE_FS CONFIG_EXFAT_FS CONFIG_NTFS3_FS
        CONFIG_ATM CONFIG_ATM_CLIP CONFIG_ATM_BR2684 CONFIG_PPPOATM CONFIG_USB_ATM CONFIG_USB_CXACRU CONFIG_RFKILL
    )
    for opt in "${ENABLE_OPTS[@]}"; do
        ./scripts/config --enable "${opt}" || true
    done

    sed -i -E 's/^# (CONFIG_[A-Z0-9_]+) is not set$/\1=m/' .config

    DISABLE_OPTS=(CONFIG_DRM_NOUVEAU CONFIG_ROCKCHIP_MINIDUMP CONFIG_MALI_KUTF CONFIG_DMABUF_HEAPS_SRAM CONFIG_STMMAC_UIO)
    for opt in "${DISABLE_OPTS[@]}"; do
        ./scripts/config --disable "${opt}" || true
    done

    make olddefconfig
    for opt in "${DISABLE_OPTS[@]}"; do
        ./scripts/config --disable "${opt}" || true
    done

    sed -i -E "s/^(CONFIG_CXD2880_SPI_DRV|CONFIG_TOUCHSCREEN_FTS|CONFIG_TOUCHSCREEN_PARADE|CONFIG_TOUCHSCREEN_PARADE_BUTTON|CONFIG_TOUCHSCREEN_PARADE_DEBUG|CONFIG_TOUCHSCREEN_PARADE_DEBUG_MDL|CONFIG_TOUCHSCREEN_PARADE_DEVICETREE_SUPPORT|CONFIG_TOUCHSCREEN_PARADE_DEVICE_ACCESS|CONFIG_TOUCHSCREEN_PARADE_I2C|CONFIG_TOUCHSCREEN_PARADE_LOADER|CONFIG_TOUCHSCREEN_PARADE_MT_A|CONFIG_TOUCHSCREEN_PARADE_MT_B|CONFIG_TOUCHSCREEN_PARADE_PROXIMITY|CONFIG_TOUCHSCREEN_PARADE_SPI|CONFIG_TOUCHSCREEN_PARADE_VDEBUG|CONFIG_VIDEO_GS1662|CONFIG_VIDEO_ROCKCHIP_PREISP|CONFIG_TOUCHSCREEN_CYPRESS_CYTTSP5|CONFIG_TOUCHSCREEN_FOCALTECH[A-Z0-9_]*|CONFIG_ROCKCHIP_SECURE_OTP)=m/# \1 is not set/" .config
    sed -i -E "/CONFIG_VIDEO_SC2310/! s/^(CONFIG_VIDEO_SC[0-9A-Z_]+)=m/# \1 is not set/" .config

    sed -i "/max96712/s/^/# /g" drivers/media/i2c/Makefile
    sed -i -E "/(ar2020|ar0822|mis2031|mis4001|max96714|max96722|max96756|og01a10|og02b10|os02k10|os04d10)/s/^/# /g" drivers/media/i2c/Makefile
    sed -i "/rockchip-secure-otp/s/^/# /g" drivers/nvmem/Makefile
    sed -i "/rkflash/s/^/# /g" drivers/Makefile
    sed -i "/rk_nand/s/^/# /g" drivers/Makefile
    sed -i "/lt7911d/s/^/# /g" drivers/misc/Makefile
    sed -i "/rtc-rk630/s/^/# /g" drivers/rtc/Makefile
    sed -i "/sensors/s/^/# /g" drivers/input/Makefile
    sed -i "/display-serdes/s/^/# /g" drivers/mfd/Makefile

    sed -i "/chipone_tddi/s/^/# /g" drivers/input/touchscreen/Makefile
    sed -i "/rockchip_decompress_user/s/^/# /g" drivers/soc/rockchip/Makefile
    sed -i "/\/rga\//s/^/# /g; /rga\\//s/^/# /g" drivers/video/rockchip/Makefile
    sed -i "/isp\//s/^/# /g" drivers/media/platform/rockchip/Makefile
    sed -i "/ispp\//s/^/# /g" drivers/media/platform/rockchip/Makefile
    sed -i "s/.*isp_dvbm.o/video_rkisp-y += isp_dvbm.o/g" drivers/media/platform/rockchip/isp/Makefile
    sed -i "/CONFIG_ROCKCHIP_RGA)/s/^/# /g" drivers/video/rockchip/Makefile
    sed -i "/rk3562_can/s/^/# /g" drivers/net/can/rockchip/Makefile

    scripts/config --enable CONFIG_ROCKCHIP_IOMUX
    scripts/config --disable CONFIG_MFD_RK630
    sed -i '/rk630/s/^/# /g' drivers/mfd/Makefile

    make -j"$(nproc)" ARCH=arm64 KCFLAGS="-Wno-error" Image modules dtbs
    KVER=$(make -s kernelrelease)
    echo "${KVER}" > "${STATE_DIR}/kernel_version.txt"
    touch "${STATE_DIR}/03_compile.done"
else
    echo "[SKIP] Kernel already compiled."
    cd "${SRC_DIR}/linux-orangepi"
    KVER=$(make -s kernelrelease)
    echo "${KVER}" > "${STATE_DIR}/kernel_version.txt"
fi

echo "[4/7] Compiling Official U-Boot Bootloader (idbloader.img & u-boot.itb)..."
if [ ! -f "${STATE_DIR}/04_uboot.done" ]; then
    cd "${SRC_DIR}/u-boot-orangepi"
    export ARCH=arm64
    export CROSS_COMPILE=aarch64-linux-gnu-
    DDR_BIN=$(find "${SRC_DIR}/rkbin/bin/rk35" -name "rk3588_ddr_lp4_2112MHz_lp5_2400MHz_*.bin" | sort | tail -n 1)
    BL31_ELF=$(find "${SRC_DIR}/rkbin/bin/rk35" -name "rk3588_bl31_*.elf" | sort | tail -n 1)
    make orangepi_5_plus_defconfig
    make -j"$(nproc)" BL31="${BL31_ELF}" KCFLAGS="-Wno-error=enum-int-mismatch -Wno-error" spl/u-boot-spl.bin u-boot.dtb u-boot.itb
    ./tools/mkimage -n rk3588 -T rksd -d "${DDR_BIN}:spl/u-boot-spl.bin" "${WORK_DIR}/idbloader.img"
    cp -f u-boot.itb "${WORK_DIR}/u-boot.itb"
    touch "${STATE_DIR}/04_uboot.done"
else
    echo "[SKIP] U-Boot already compiled."
fi

echo "[5/7] Building Kali Linux ARM64 RootFS with Full GNOME Desktop..."
if [ ! -f "${STATE_DIR}/05_rootfs.done" ]; then
    if [ ! -f "${ROOTFS_DIR}/usr/bin/apt-get" ]; then
        rm -rf "${ROOTFS_DIR:?}/"*
        debootstrap --arch=arm64 --foreign kali-rolling "${ROOTFS_DIR}" "${KALI_MIRROR}"
        mount -t proc /proc "${ROOTFS_DIR}/proc"
        mount --rbind /sys "${ROOTFS_DIR}/sys"
        mount --rbind /dev "${ROOTFS_DIR}/dev"
        chroot "${ROOTFS_DIR}" /debootstrap/debootstrap --second-stage
    fi

    mount -t proc /proc "${ROOTFS_DIR}/proc" 2>/dev/null || true
    mount --rbind /sys "${ROOTFS_DIR}/sys" 2>/dev/null || true
    mount --rbind /dev "${ROOTFS_DIR}/dev" 2>/dev/null || true

    cat <<EOF > "${ROOTFS_DIR}/etc/apt/sources.list"
deb ${KALI_MIRROR} kali-rolling main contrib non-free non-free-firmware
EOF

    echo "kali-opi5plus" > "${ROOTFS_DIR}/etc/hostname"
    cat <<EOF > "${ROOTFS_DIR}/etc/hosts"
127.0.0.1   localhost
127.0.1.1   kali-opi5plus
EOF

    chroot "${ROOTFS_DIR}" /bin/bash -ec '
    export DEBIAN_FRONTEND=noninteractive
    dpkg --configure -a || true
    mkdir -p /var/lib/arpwatch && chmod 777 /var/lib/arpwatch
    apt-get update

    apt-get install -y --no-install-recommends \
        kali-linux-core kali-desktop-gnome gdm3 \
        network-manager openssh-server sudo locales tzdata \
        xorg xserver-xorg-video-fbdev tightvncserver dbus-x11 \
        wireless-tools wpasupplicant iw aircrack-ng rfkill bluez \
        htop nano curl wget net-tools pciutils usbutils parted \
        cloud-guest-utils kali-linux-large \
        exploitdb-bin-sploits exploitdb-papers \
        br2684ctl ppp pppoeconf initramfs-tools

    test -x /usr/sbin/update-initramfs

    sed -i "s/# en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/" /etc/locale.gen
    locale-gen
    apt-get clean
'
    cd "${SRC_DIR}/linux-orangepi"
    make ARCH=arm64 INSTALL_MOD_PATH="${ROOTFS_DIR}" modules_install
    mkdir -p "${ROOTFS_DIR}/lib/firmware"
    cp -rf "${SRC_DIR}/orangepi-firmware/"* "${ROOTFS_DIR}/lib/firmware/" 2>/dev/null || true

    if [ -f "${WORK_DIR}/cxacru-fw.bin" ]; then
        cp -f "${WORK_DIR}/cxacru-fw.bin" "${ROOTFS_DIR}/lib/firmware/cxacru-fw.bin"
    elif [ -f "${SRC_DIR}/cxacru-fw.bin" ]; then
        cp -f "${SRC_DIR}/cxacru-fw.bin" "${ROOTFS_DIR}/lib/firmware/cxacru-fw.bin"
    fi

    mkdir -p "${ROOTFS_DIR}/etc/udev/rules.d"
    cat <<'UDEV_EOF' > "${ROOTFS_DIR}/etc/udev/rules.d/99-symphony-adsl.rules"
ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0ee8", ATTR{idProduct}=="cb06", RUN+="/sbin/modprobe cxacru", RUN+="/bin/sh -c 'echo 0ee8 cb06 > /sys/bus/usb/drivers/cxacru/new_id'"
UDEV_EOF

    mkdir -p "${ROOTFS_DIR}/etc/X11/xorg.conf.d"
    cat <<EOF > "${ROOTFS_DIR}/etc/X11/xorg.conf.d/20-fbdev.conf"
Section "Device"
    Identifier  "Rockchip FBDEV"
    Driver      "fbdev"
    Option      "fbdev" "/dev/fb0"
EndSection
EOF

    chroot "${ROOTFS_DIR}" /bin/bash -ec "
        id -u cloner &>/dev/null || useradd -m -G sudo,video,audio,render,input,netdev,plugdev,dialout -s /bin/bash cloner
        echo 'root:farzad' | chpasswd
        echo 'cloner:farzad' | chpasswd
        echo 'cloner ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/cloner
        chmod 0440 /etc/sudoers.d/cloner
        mkdir -p /home/cloner/.vnc
        echo farzad | vncpasswd -f > /home/cloner/.vnc/passwd
        chmod 600 /home/cloner/.vnc/passwd
        chown -R cloner:cloner /home/cloner/.vnc
        systemctl enable NetworkManager ssh gdm3 bluetooth 2>/dev/null || true
    "

    umount -R -l "${ROOTFS_DIR}/proc" "${ROOTFS_DIR}/sys" "${ROOTFS_DIR}/dev" 2>/dev/null || true
    touch "${STATE_DIR}/05_rootfs.done"
else
    echo "[SKIP] Kali RootFS already built."
fi

echo "[6/7] Creating 13GB U-Boot Image (p1=BOOT 1G, p2=EFI 512M, p3=Root 10.5G, p4=Swap ~1G)..."
cd "${WORK_DIR}"
KVER=$(cat "${STATE_DIR}/kernel_version.txt")
rm -f "${IMG_RAW}"
truncate -s 13G "${IMG_RAW}"

sgdisk --zap-all "${IMG_RAW}"
sgdisk -n 1:32768:+1024M   -t 1:8300 -c 1:"BOOT"      "${IMG_RAW}"
sgdisk -n 2:0:+512M        -t 2:EF00 -c 2:"EFI"       "${IMG_RAW}"
sgdisk -n 3:0:+10752M      -t 3:8300 -c 3:"KALI_ROOT" "${IMG_RAW}"
sgdisk -n 4:0:0            -t 4:8200 -c 4:"KALI_SWAP" "${IMG_RAW}"

dd if="${WORK_DIR}/idbloader.img" of="${IMG_RAW}" seek=64    conv=notrunc,fsync status=none
dd if="${WORK_DIR}/u-boot.itb"    of="${IMG_RAW}" seek=16384 conv=notrunc,fsync status=none

LOOP=$(losetup -fP --show "${IMG_RAW}")
mkfs.ext4 -F -L "BOOT" "${LOOP}p1"
mkfs.vfat -F 32 -n "EFI" "${LOOP}p2"
mkfs.ext4 -F -L "KALI_ROOT" "${LOOP}p3"
mkswap -L "KALI_SWAP" "${LOOP}p4"

UUID_BOOT=$(blkid -s UUID -o value "${LOOP}p1")
UUID_EFI=$(blkid -s UUID -o value "${LOOP}p2")
UUID_ROOT=$(blkid -s UUID -o value "${LOOP}p3")
UUID_SWAP=$(blkid -s UUID -o value "${LOOP}p4")

umount -R -l "${MNT_DIR}" 2>/dev/null || true
mount "${LOOP}p3" "${MNT_DIR}"
mkdir -p "${MNT_DIR}/boot"
mount "${LOOP}p1" "${MNT_DIR}/boot"
mkdir -p "${MNT_DIR}/boot/efi"
mount "${LOOP}p2" "${MNT_DIR}/boot/efi"

echo "Syncing Kali RootFS into p3..."
rsync -aHAX --info=progress2 "${ROOTFS_DIR}/" "${MNT_DIR}/"

cd "${SRC_DIR}/linux-orangepi"
cp arch/arm64/boot/Image "${MNT_DIR}/boot/vmlinuz-${KVER}"
cp .config "${MNT_DIR}/boot/config-${KVER}"
cp System.map "${MNT_DIR}/boot/System.map-${KVER}"
mkdir -p "${MNT_DIR}/boot/dtbs/${KVER}/rockchip"
cp -rf arch/arm64/boot/dts/rockchip/*.dtb "${MNT_DIR}/boot/dtbs/${KVER}/rockchip/"
cp -f arch/arm64/boot/dts/rockchip/rk3588-orangepi-5-plus.dtb "${MNT_DIR}/boot/dtbs/${KVER}/rockchip/"

mount -t proc /proc "${MNT_DIR}/proc"
mount --rbind /sys "${MNT_DIR}/sys"
mount --rbind /dev "${MNT_DIR}/dev"
chroot "${MNT_DIR}" /usr/sbin/update-initramfs -c -k "${KVER}"

umount -R -l "${MNT_DIR}/proc" "${MNT_DIR}/sys" "${MNT_DIR}/dev" 2>/dev/null || true

mkdir -p "${MNT_DIR}/boot/extlinux"
cat <<EOF > "${MNT_DIR}/boot/extlinux/extlinux.conf"
timeout 30
default Kali-OPI5Plus-6.1

label Kali-OPI5Plus-6.1
    kernel /vmlinuz-${KVER}
    initrd /initrd.img-${KVER}
    fdt /dtbs/${KVER}/rockchip/rk3588-orangepi-5-plus.dtb
    append root=UUID=${UUID_ROOT} rw rootwait console=ttyS2,1500000 console=tty1 video=HDMI-A-1:1920x1080@60 cgroup_enable=cpuset cgroup_memory=1 cgroup_enable=memory swapaccount=1
EOF

cat <<EOF > "${MNT_DIR}/etc/fstab"
UUID=${UUID_ROOT}   /           ext4    defaults,noatime,errors=remount-ro  0   1
UUID=${UUID_BOOT}   /boot       ext4    defaults,noatime                    0   2
UUID=${UUID_EFI}    /boot/efi   vfat    umask=0077                          0   1
UUID=${UUID_SWAP}   none        swap    sw                                  0   0
EOF

sync
umount -R -l "${MNT_DIR}"
losetup -d "${LOOP}"

echo "[7/7] Compressing Final Image with ZSTD & Cleaning Raw Image..."
cd "${WORK_DIR}"
rm -f "${IMG_ZST}"
zstd -T0 -6 --sparse "${IMG_RAW}" -o "${IMG_ZST}"
rm -f "${IMG_RAW}"

echo "=================================================="
echo "SUCCESS! Full-Hardware Kali U-Boot Image Ready:"
ls -lh "${IMG_ZST}"
echo "User: root & cloner | Password: farzad | VNC Password: farzad"
echo "=================================================="
