# Driver Nativo MicroSD SDMMC a 40 MHz (`dw_mmc`) + Bounce Buffer SRAM2 DMA

Este directorio contiene el código fuente modificado del controlador **Synopsys DesignWare Mobile Storage Host (`dw_mmc` / `dw_mmc-pltfm`)**, los árboles de dispositivos (`.dts` / `.dtsi`) y las correcciones del subsistema de bloques/FAT32 desarrollados para habilitar la ranura MicroSD integrada en la placa **Freenove ESP32-S3-WROOM CAM (N16R8)** bajo **Linux 6.11 NOMMU**.

---

## 1. ¿Por Qué Fallaba el Soporte MicroSD Estándar y Por Qué Son Críticos Estos Cambios?

### Problema 1: Ceguera Física del Driver `mmc_spi`
Las imágenes estándar de Linux para ESP32-S3 solo configuran `drivers/mmc/host/mmc_spi.c` sobre el bus `SPI2` (`GPIO 10..13`). Sin embargo, en la placa **Freenove ESP32-S3 CAM (FNK0085)** la ranura física MicroSD soldada en la cara inferior está cableada directamente al bus SDMMC nativo:
- **`GPIO 38`** &rarr; `SD_CMD` (Línea bidireccional de comandos)
- **`GPIO 39`** &rarr; `SD_CLK` (Reloj de alta velocidad)
- **`GPIO 40`** &rarr; `SD_D0` (Línea bidireccional de datos 1-bit)
- **Pin `DAT3 / CS`** &rarr; **Soldado permanentemente a `3.3V`** (carece de línea Chip Select controlable, por lo que **es físicamente imposible inicializar la tarjeta en modo SPI**).

### Solución 1: Inicialización de IOMUX, Matriz GPIO y Reloj PLL de 40 MHz (`dw_mmc-pltfm.c`)
Se añadió el identificador `compatible = "esp,esp32s3-dw-mshc"` y la rutina `dw_mci_esp32s3_priv_init()`:
1. **IOMUX (`0x60009000`):** Configura drive strength de `40 mA`, entrada habilitada (`IE`) y pull-up débil interno (`WPU`) en `GPIO 38` y `GPIO 40`, y salida de `40 mA` en `GPIO 39`.
2. **GPIO Matrix (`0x60004000`):** Enruta las señales periféricas internas del Slot 0 del host SDMMC:
   - Señal `178` (`SDHOST_CCMD_IN_1 / OUT_1`) &harr; `GPIO 38`
   - Señal `172` (`SDHOST_CCLK_OUT_1`) &rarr; `GPIO 39`
   - Señal `180` (`SDHOST_CDATA_IN_10 / OUT_10`) &harr; `GPIO 40`
   - Señales `194` (`CARD_DETECT_N_1`), `196` (`WRITE_PRT_1`) y `198` (`CARD_INT_N_1`) conectadas a niveles constantes de hardware (`0x3c` / `0x38`) en la matriz para simular presencia permanente sin requerir pines físicos de detección.
3. **Reloj High-Speed de 40 MHz (`host->regs + 0x800`):** Escribe `0x00866201` en el registro de reloj específico de Espressif al final del espacio MMIO `0x60028000`, seleccionando divisor `160 MHz PLL / 4 = 40 MHz` con desfase de muestreo de 90°.

---

### Problema 2: Colapso de DMA (`IDMAC`) sobre PSRAM Octal y Flash XIP en NOMMU
En Linux NOMMU en el ESP32-S3 (`N16R8`), toda la memoria dinámica de procesos y caché de páginas reside en la **PSRAM Octal externa de 8 MB (`0x3d800000`)**, mientras que las constantes del kernel residen en **Flash XIP (`0x42000000`)**.
El motor DMA interno (`IDMAC`) del bloque Synopsys `dw_mmc` solo tiene acceso al bus AXI/AHB de la **SRAM interna del SoC (`0x3fc88000` – `0x3fcf0000`)**. Intentar pasarle descriptores o punteros `scatterlist` ubicados en PSRAM provoca fallos silenciosos de DMA, corrupción de datos o pánicos de bus.

### Solución 2: Bounce Buffer Determinista en SRAM2 Interna (`dw_mmc.c`)
En `drivers/mmc/host/dw_mmc.c` se definió una región fija en **SRAM2 interna con capacidad DMA**:
- `ESP32S3_IDMAC_DESC_ADDR = 0x3fc90980UL` (Anillo de descriptores IDMAC en SRAM interna).
- `ESP32S3_IDMAC_BUF_ADDR  = 0x3fc90a00UL` (Buffer de rebote DMA contiguo de `1024` bytes / 2 sectores).
- Antes de iniciar una escritura SD, el driver copia el bloque desde PSRAM hacia `0x3fc90a00`; al completar una lectura por interrupción DMA, copia desde `0x3fc90a00` hacia el `scatterlist` en PSRAM. Resultado: **0 errores de CRC/DMA y ~1.84 MB/s sostenidos de lectura real**.

---

### Problema 3: `Unhandled division by 0 in kernel` al Montar o Ejecutar `df` en FAT32
En Linux 6.11, `block/blk-settings.c` calcula las páginas de readahead del dispositivo con desplazamiento entero:
```c
bdi->io_pages = lim->max_sectors >> PAGE_SECTORS_SHIFT;
```
Con páginas de `4096` bytes (`PAGE_SECTORS = 8`) y un `max_req_size` de `1024` bytes (`max_sectors = 2`), la expresión `2 >> 3` da **`0`**. Cuando el driver VFAT (`fs/fat/fatent.c:fat_ra_init`) calcula `rounddown(ra_pages, sb->s_bdi->io_pages)`, la arquitectura Xtensa ejecuta una instrucción `remu` con divisor `0`, provocando un **Kernel Panic inmediato** en el primer `df -h`.

### Solución 3: Parche Sub-Page Block Limits & FAT32 FSInfo (`patches/apply_block_fat32_nommu_fix.sh`)
1. Permite límites `max_hw_sectors >= 1` y `max_segment_size >= 512` en `blk-settings.c`.
2. Garantiza matemáticamente `bdi->io_pages = max_t(unsigned int, 1, lim->max_sectors >> PAGE_SECTORS_SHIFT)`.
3. Añade guarda `if (sb->s_bdi->io_pages && ...)` en `fs/fat/fatent.c` y habilita el uso inmediato de conteo de clústeres libres del sector `FSInfo` en `fs/fat/inode.c` (`df -h` responde en `< 2 ms` sobre tarjetas de 16 GB sin recorrer toda la tabla FAT en RAM).
