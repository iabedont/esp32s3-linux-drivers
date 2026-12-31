#!/bin/bash
# Aplica las correcciones del subsistema de bloques y FAT32 en Linux 6.11 NOMMU
# requeridas cuando un controlador MMC opera con transferencias DMA sub-pagina (1024 B < PAGE_SIZE 4096 B).
set -euo pipefail

LINUX_TREE="${1:-.}"

if [ ! -f "$LINUX_TREE/block/blk-settings.c" ]; then
    echo "Error: '$LINUX_TREE' no parece la raiz de un arbol de codigo fuente del kernel Linux." >&2
    exit 1
fi

echo "=== Aplicando parches Block Layer + FAT32 NOMMU sub-page DMA en $LINUX_TREE ==="

# 1. Permitir max_hw_sectors < PAGE_SECTORS (8) y max_segment_size < PAGE_SIZE (4096)
sed -i 's/lim->max_hw_sectors < PAGE_SECTORS/lim->max_hw_sectors < 1/g' "$LINUX_TREE/block/blk-settings.c"
sed -i 's/lim->max_segment_size < PAGE_SIZE/lim->max_segment_size < 512/g' "$LINUX_TREE/block/blk-settings.c"

# 2. Garantizar bdi->io_pages >= 1 para erradicar division por cero (remu) en rounddown() de FAT32
sed -i 's/bdi->io_pages = lim->max_sectors >> PAGE_SECTORS_SHIFT;/bdi->io_pages = max_t(unsigned int, 1, lim->max_sectors >> PAGE_SECTORS_SHIFT);/g' "$LINUX_TREE/block/blk-settings.c"

# 3. Guarda defensiva adicional en fs/fat/fatent.c y lectura directa del sector FSInfo en FAT32
sed -i 's/if (ra_pages > sb->s_bdi->io_pages)/if (sb->s_bdi->io_pages \&\& ra_pages > sb->s_bdi->io_pages)/g' "$LINUX_TREE/fs/fat/fatent.c"
sed -i 's/if (sbi->options.usefree)/if (1 || sbi->options.usefree)/g' "$LINUX_TREE/fs/fat/inode.c"

echo "=== Correcciones Block/FAT32 aplicadas correctamente ==="
