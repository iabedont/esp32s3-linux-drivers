#!/bin/bash
# Instala todos los parches y servicios propios de USB OTG HID Gadget (/dev/hidg0)
# sobre un clon limpio de Linux-on-esp32-S3 (Buildroot + Linux 6.11 NOMMU).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET_BUILDROOT="${1:-}"

if [ -z "$TARGET_BUILDROOT" ] || [ ! -d "$TARGET_BUILDROOT/new-files/board/espressif/esp32s3" ]; then
    echo "Uso: $0 /ruta/a/Linux-on-esp32-S3" >&2
    exit 1
fi

BOARD_DIR="$TARGET_BUILDROOT/new-files/board/espressif/esp32s3"

echo "=== 1. Copiando parche Device Tree 0063-usb-otg-hid-gadget.patch ==="
cp -f "$REPO_ROOT/usb-otg-hid/patches/0063-usb-otg-hid-gadget.patch" \
      "$BOARD_DIR/patches/linux/0063-usb-otg-hid-gadget.patch"

echo "=== 2. Instalando demonio ConfigFS HID S48usbhid en rootfs_overlay ==="
mkdir -p "$BOARD_DIR/rootfs_overlay/etc/init.d"
cp -f "$REPO_ROOT/usb-otg-hid/rootfs_overlay/etc/init.d/S48usbhid" \
      "$BOARD_DIR/rootfs_overlay/etc/init.d/S48usbhid"
chmod 755 "$BOARD_DIR/rootfs_overlay/etc/init.d/S48usbhid"

echo "=== 3. Aplicando configuracion Kconfig USB Gadget DWC2 + ConfigFS HID ==="
if git -C "$TARGET_BUILDROOT" apply --check "$REPO_ROOT/usb-otg-hid/patches/kernel-config-usb-hid.patch" 2>/dev/null; then
    git -C "$TARGET_BUILDROOT" apply "$REPO_ROOT/usb-otg-hid/patches/kernel-config-usb-hid.patch"
else
    echo "Aviso: aplicando devkit_c1_16m_linux.config completo..."
    cp -f "$REPO_ROOT/usb-otg-hid/config/devkit_c1_16m_linux.config" "$BOARD_DIR/devkit_c1_16m_linux.config"
fi

echo "=== 4. Aplicando permisos ejecutables de S48usbhid en prepare-home.sh ==="
if ! grep -q "S48usbhid" "$BOARD_DIR/prepare-home.sh"; then
    git -C "$TARGET_BUILDROOT" apply "$REPO_ROOT/usb-otg-hid/patches/buildroot-prepare-home-usbhid.patch"
fi

echo "=== Integracion USB OTG HID completada en $TARGET_BUILDROOT ==="
