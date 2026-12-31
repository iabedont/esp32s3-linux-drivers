#!/bin/bash
# Compila una imagen xipImage de Linux Xtensa NOMMU para ESP32-S3 integrando:
#   1) Driver nativo SDMMC dw_mmc a 40 MHz + SRAM2 DMA Bounce Buffer (0x3fc90a00)
#   2) Correcciones Block Layer + FAT32 NOMMU sub-page DMA
#   3) (Opcional con --with-usb-hid) Soporte USB OTG DWC2 Peripheral + ConfigFS HID (/dev/hidg0)
#
# Autodetecta automaticamente el toolchain xtensa-esp32s3-elf-gcc y el arbol del kernel
# generados por el contenedor Docker de Linux-on-esp32-S3 en un ordenador limpio.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WITH_HID=0
if [ "${1:-}" = "--with-usb-hid" ]; then
    WITH_HID=1
    shift
fi

OUT_DIR="${OUT_DIR:-$REPO_ROOT/out}"

# 1. Autodetectar el compilador cruzado xtensa-esp32s3-elf-gcc si no esta en PATH
if ! command -v xtensa-esp32s3-elf-gcc >/dev/null 2>&1; then
    for cand in \
        "${TOOLCHAIN_BIN:-}" \
        "$REPO_ROOT/../Linux-on-esp32-S3/build-output/build-buildroot-esp32s3_devkit_c1_16m/host/bin" \
        "$REPO_ROOT/../esp32-linux-build/build/build-buildroot-esp32s3_devkit_c1_16m/host/bin" \
        "$HOME/Linux-on-esp32-S3/build-output/build-buildroot-esp32s3_devkit_c1_16m/host/bin"; do
        if [ -n "$cand" ] && [ -x "$cand/xtensa-esp32s3-elf-gcc" ]; then
            export PATH="$cand:$PATH"
            echo "=== Toolchain autodetectado en: $cand ==="
            break
        fi
    done
fi

if ! command -v xtensa-esp32s3-elf-gcc >/dev/null 2>&1; then
    cat >&2 << 'EOF'
[ERROR] No se encontro 'xtensa-esp32s3-elf-gcc' en este ordenador.
Si estas en un PC limpio, genera primero el entorno base con Docker (solo se hace 1 vez):

  git clone https://github.com/paulneja/Linux-on-esp32-S3.git ../Linux-on-esp32-S3
  cd ../Linux-on-esp32-S3
  docker build -f new-files/toplevel/Dockerfile -t linux-on-esp32s3 .
  mkdir -p build-output
  docker run --rm -v "$(pwd)/build-output:/work/esp32-linux-build/build" linux-on-esp32s3

Una vez termine, vuelve a ejecutar este script y detectara el toolchain automaticamente.
EOF
    exit 1
fi

# 2. Autodetectar el arbol del kernel Linux si LINUX_SRC no fue definido
LINUX_SRC="${LINUX_SRC:-${1:-}}"
if [ -z "$LINUX_SRC" ]; then
    for kglob in \
        "$REPO_ROOT/../Linux-on-esp32-S3/build-output/build-buildroot-esp32s3_devkit_c1_16m/build/linux-"* \
        "$REPO_ROOT/../esp32-linux-build/build/build-buildroot-esp32s3_devkit_c1_16m/build/linux-"*; do
        if [ -d "$kglob/drivers/mmc/host" ]; then
            LINUX_SRC="$kglob"
            echo "=== Arbol del kernel autodetectado en: $LINUX_SRC ==="
            break
        fi
    done
fi

if [ -z "$LINUX_SRC" ] || [ ! -d "$LINUX_SRC/drivers/mmc/host" ]; then
    echo "[ERROR] No se encontro el codigo fuente del kernel Linux." >&2
    echo "Pasa la ruta como argumento o define LINUX_SRC=/ruta/a/linux-esp32s3" >&2
    exit 1
fi

cd "$LINUX_SRC"

echo "=== 1. Instalando driver SDMMC dw_mmc 40MHz y Device Tree ==="
SD_DIR="$REPO_ROOT/sdmmc-dw-mmc-40mhz"
tr -d '\r' < "$SD_DIR/drivers/mmc/host/dw_mmc.c" > drivers/mmc/host/dw_mmc.c
tr -d '\r' < "$SD_DIR/drivers/mmc/host/dw_mmc.h" > drivers/mmc/host/dw_mmc.h
tr -d '\r' < "$SD_DIR/drivers/mmc/host/dw_mmc-pltfm.c" > drivers/mmc/host/dw_mmc-pltfm.c
tr -d '\r' < "$SD_DIR/drivers/mmc/host/dw_mmc-pltfm.h" > drivers/mmc/host/dw_mmc-pltfm.h
tr -d '\r' < "$SD_DIR/drivers/mmc/host/Kconfig" > drivers/mmc/host/Kconfig
tr -d '\r' < "$SD_DIR/dts/gpio-esp32.h" > arch/xtensa/boot/dts/gpio-esp32.h
tr -d '\r' < "$SD_DIR/dts/esp32s3.dtsi" > arch/xtensa/boot/dts/esp32s3.dtsi

if [ "$WITH_HID" -eq 1 ]; then
    tr -d '\r' < "$SD_DIR/dts/esp32s3-devkit-c1-usbhid.dts" > arch/xtensa/boot/dts/esp32s3-devkit-c1.dts
else
    tr -d '\r' < "$SD_DIR/dts/esp32s3-devkit-c1.dts" > arch/xtensa/boot/dts/esp32s3-devkit-c1.dts
fi

bash "$SD_DIR/patches/apply_block_fat32_nommu_fix.sh" "$LINUX_SRC"

if [ ! -f .config ]; then
    cp -f "$REPO_ROOT/usb-otg-hid/config/devkit_c1_16m_linux.config" .config
fi

scripts/config \
    --enable BLOCK \
    --enable PARTITION_ADVANCED \
    --enable MSDOS_PARTITION \
    --enable VFAT_FS \
    --enable FAT_FS \
    --enable NLS_CODEPAGE_437 \
    --enable NLS_ISO8859_1 \
    --enable MMC \
    --enable MMC_BLOCK \
    --enable MMC_DW \
    --enable MMC_DW_PLTFM \
    --disable MMC_SPI \
    --disable CRAMFS_BLOCKDEV \
    --disable MTD_BLOCK \
    --disable IPV6 \
    --disable NETFILTER

OUT_NAME="xipImage-sdmmc"

if [ "$WITH_HID" -eq 1 ]; then
    echo "=== 2. Habilitando USB OTG DWC2 Peripheral + ConfigFS HID (/dev/hidg0) ==="
    scripts/config \
        --enable HAS_DMA \
        --enable HAS_IOMEM \
        --enable USB_SUPPORT \
        --enable USB_GADGET \
        --set-val USB_GADGET_VBUS_DRAW 2 \
        --enable USB_ROLE_SWITCH \
        --enable USB_DWC2 \
        --enable USB_DWC2_PERIPHERAL \
        --enable CONFIGFS_FS \
        --enable USB_CONFIGFS \
        --enable USB_CONFIGFS_F_HID \
        --enable USB_F_HID
    OUT_NAME="xipImage-hid"
fi

make ARCH=xtensa CROSS_COMPILE=xtensa-esp32s3-elf- olddefconfig
echo "=== 3. Compilando xipImage ($OUT_NAME) ==="
make -j"$(nproc)" ARCH=xtensa CROSS_COMPILE=xtensa-esp32s3-elf- xipImage

mkdir -p "$OUT_DIR"
cp -f arch/xtensa/boot/xipImage "$OUT_DIR/$OUT_NAME"
ls -lh "$OUT_DIR/$OUT_NAME"
echo "=== Compilacion finalizada con exito: $OUT_DIR/$OUT_NAME ==="
