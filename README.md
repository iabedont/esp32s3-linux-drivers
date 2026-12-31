# ESP32-S3 Linux NOMMU Custom Drivers — 40 MHz Native SDMMC & USB OTG HID Gadget

Controladores de hardware, parches de Device Tree (`.dts`/`.dtsi`), fragmentos Kconfig y correcciones del subsistema de bloques para desbloquear **almacenamiento masivo nativo de alta velocidad (`dw_mmc` @ 40 MHz)** e **interfaces periféricas USB OTG reales (`dwc2` + ConfigFS `/dev/hidg0`)** sobre **Linux NOMMU** ejecutándose de forma nativa en el microcontrolador **Espressif ESP32-S3 (`N16R8`)**.

---

## 1. Propósito: ¿Por Qué Existe Este Repositorio y Qué Aporta al Ecosistema IoT?

Ejecutar un kernel **Linux real** directamente sobre un microcontrolador **ESP32-S3** de bajo costo (~5–10 USD) y consumo ultrabajo abre una frontera enorme frente a las placas SBC tradicionales (como Raspberry Pi), que consumen mucha más energía, cuestan varias veces más y sufren corrupción frecuente de sistema raíz ante cortes bruscos de alimentación. En el ESP32-S3, el kernel se ejecuta en sitio (**XIP**) desde Flash de solo lectura (`CramFS`), arrancando de forma determinista incluso en entornos eléctricos hostiles.

Sin embargo, en la imagen base de Linux para ESP32-S3 existían **dos barreras físicas** que limitaban su adopción en despliegues **IoT reales e industriales**:

1. **Almacenamiento restringido (~3.25 MB en Flash) y desgaste de silicio NOR:**  
   Un nodo **Edge IoT** real necesita almacenar gigabytes de telemetría histórica (*data logging*), colas *store-and-forward* cuando se pierde el enlace Wi-Fi, modelos ligeros, bases de datos locales o trazas de diagnóstico sin destruir los ciclos de escritura de la memoria SPI Flash interna. El driver nativo **`dw_mmc` a 40 MHz con DMA en SRAM2 interna** habilita la ranura MicroSD integrada de placas como la Freenove ESP32-S3 CAM con tarjetas de **16 GB / 32 GB+** a velocidad de bus dedicada, liberando por completo el bus SPI general para sensores externos.
2. **Puerto físico USB-OTG desaprovechado en Linux:**  
   Al liberar y activar el controlador **Synopsys `dwc2` en modo periférico con ConfigFS**, el ESP32-S3 deja de depender exclusivamente de Wi-Fi o UART y pasa a comportarse como un **dispositivo USB programable por Linux** (`/dev/hidg0` y extensible a CDC-ECM/RNDIS o Mass Storage). En aplicaciones IoT e industria esto habilita:
   - **Automatización y KVM IP de bajo consumo (*Out-of-Band Management*)** para equipamiento industrial o servidores legados sin red ni agentes instalables.
   - **Puentes inteligentes Wi-Fi &harr; USB** controlados por scripts POSIX/MicroPython estándar.
   - **Sondas portátiles de auditoría física, diagnóstico en campo y laboratorios académicos** de protocolos USB/HID con trazabilidad completa (implementación completa de referencia disponible en [**`iabedont/cyber-esp32`**](https://github.com/iabedont/cyber-esp32)).

---

## 2. Créditos y Reconocimientos al Proyecto Base (Upstream)

Este repositorio se construye sobre el trabajo excepcional de la comunidad de código abierto que hizo posible ejecutar Linux nativo en arquitectura Xtensa ESP32-S3:

- **[`paulneja/Linux-on-esp32-S3`](https://github.com/paulneja/Linux-on-esp32-S3) y [`paulneja/linux-esp32s3`](https://github.com/paulneja/linux-esp32s3) (`paulneja`):** Repositorio base de referencia sobre el cual se desarrollaron y validaron estos parches. Provee la arquitectura dual-core funcional (Core 0 ejecutando el adaptador de red Wi-Fi/BLE en ESP-IDF y Core 1 ejecutando Linux NOMMU XIP), la infraestructura Buildroot lista para producción y el subsistema de intercambio de bancos de memoria para `fork()` (`forkbank`).
- **Max Filippov ([`jcmvbkbc`](https://github.com/jcmvbkbc)):** Autor principal del port del kernel Linux para arquitectura Xtensa ESP32/ESP32-S3 (`linux-xtensa`), las ramas `buildroot` FDPIC para Xtensa y la adaptación IPC de `esp-hosted`.
- **Comunidad Linux Kernel, Buildroot y Espressif Systems:** Por los controladores base `Synopsys DesignWare` (`dw_mmc`, `dwc2`) y documentación de registros TRM del ESP32-S3. Consulta [`NOTICE`](./NOTICE) y [`LICENSE`](./LICENSE) para el detalle completo de atribuciones GPL.

---

## 3. Especificaciones del Hardware Utilizado y Capacidades del ESP32-S3

Los mapeos de registros MMIO, señales de la matriz GPIO, divisores PLL y direcciones físicas de SRAM DMA están diseñados y verificados sobre el siguiente hardware:

| Componente / Parámetro | Modelo y Especificación Exacta | Capacidades y Rol en Linux NOMMU |
| :--- | :--- | :--- |
| **Placa de Desarrollo** | **Freenove ESP32-S3-WROOM CAM (`FNK0085`)** | Doble conector USB Type-C (**USB-UART** CH343 + **USB-OTG nativo**), ranura MicroSD trasera integrada, header DVP cámara, LED `GPIO 2` y LED RGB WS2812 (`GPIO 48`). |
| **Módulo SoC / SiP** | **Espressif `ESP32-S3-WROOM-1` (`N16R8`)** | Variante con **16 MB Flash (`N16`)** + **8 MB PSRAM Octal (`R8`)**. |
| **Procesador (CPU)** | **Xtensa® Dual-Core 32-bit LX7** (`arch/xtensa`) | Hasta **240 MHz** (escalable 80 / 160 / 240 MHz), arquitectura **NOMMU** (*No Memory Management Unit*), Caché L1 (**32 KB I-Cache + 32 KB D-Cache**). Core 0: firmware Wi-Fi/IPC; Core 1: Kernel Linux `6.11.0-forkbank`. |
| **Memoria PSRAM (`R8`)** | **8 MB Octal SPI PSRAM** (`0x3d800000` – `0x3dffffff`) | Bus Octal de alta velocidad reservado en `GPIO 35, 36, 37`. Provee **~7.58 MB (`7768 KB`)** de RAM al espacio de usuario y `tmpfs`. **No accesible directamente por IDMAC periférico.** |
| **Memoria Flash (`N16`)** | **16 MB SPI NOR Flash** (`0x42000000` – `0x42ffffff`) | Mapeada vía `mtd-rom` (`physmap`). Ejecuta el kernel Linux en modo **XIP (*eXecute-In-Place*)** desde el offset `0x140000` sin ocupar RAM con el código del kernel. |
| **Memoria SRAM Interna** | **512 KB On-Chip SRAM** (`SRAM0 / SRAM1 / SRAM2`) | Bus interno con soporte **DMA determinista**. La región `0x3fc90980` – `0x3fc90dff` en `SRAM2` aloja el anillo de descriptores IDMAC y el *bounce buffer* DMA. |
| **Controlador SDMMC** | **Synopsys DesignWare MSHC (`dw_mmc`)** | MMIO `0x60028000` (IRQ `30 / 17`), reloj **40 MHz High-Speed** (PLL 160 MHz / 4) enrutado por GPIO Matrix a `GPIO 38 (CMD)`, `GPIO 39 (CLK)` y `GPIO 40 (D0)`. Probado con **MicroSDHC 16 GB UHS-I FAT32** (`~1.84 MB/s` lectura). |
| **Controlador USB OTG** | **Synopsys DesignWare USB 2.0 OTG (`snps,dwc2`)** | MMIO `0x60080000` (IRQ `38 / 13`), Full-Speed **12 Mbps** sobre `GPIO 19 (USB_D-)` y `GPIO 20 (USB_D+)` en modo `peripheral` con `ConfigFS` (`/dev/hidg0`). |
| **Conectividad & Cripto HW** | **Wi-Fi 802.11 b/g/n 2.4 GHz** (`espsta0`) + **TRNG** | Interfaz de red compartida vía IPC (`esp32-wifi-shmem`) y generador físico de números aleatorios `esp32-trng` (`0x6003507c`). |
| **Refrigeración Recomendada** | **Disipador Aluminio + Cooler Centrífugo 5V DC** | Conectado a `Pin 20 (5V)` y `Pin 40 (GND)` para mantener **31.5 °C – 33.0 °C** bajo carga continua a 240 MHz. |

---

## 4. Flujograma de Integración y Ejecución de los Drivers en el Silicio

El siguiente flujograma muestra tanto el **flujo de compilación e inyección sobre el árbol base** como el **flujo de ejecución en tiempo real dentro del ESP32-S3 NOMMU** para ambos controladores:

```mermaid
flowchart TD
    START(["Inicio: Arbol Base paulneja/Linux-on-esp32-S3"]) --> PATCH_SD["Integra sdmmc-dw-mmc-40mhz: dw_mmc-pltfm.c + dw_mmc.c + Parche Block/FAT32"]
    PATCH_SD --> WANT_HID{"¿Habilitar tambien USB OTG HID Gadget?"}

    WANT_HID -->|"Si (--with-usb-hid)"| PATCH_USB["Aplica 0063-usb-otg-hid-gadget.patch + Kconfig DWC2 Peripheral + S48usbhid"]
    WANT_HID -->|"Solo MicroSD"| BUILD_XIP["Compila Kernel Linux 6.11 Xtensa XIP (xipImage)"]
    PATCH_USB --> BUILD_XIP

    BUILD_XIP --> FLASH["esptool flashea xipImage en particion MTD linux (0x140000)"]
    FLASH --> BOOT(["Arranque en Freenove ESP32-S3-WROOM-1 N16R8"])

    BOOT --> BUS_SD["Subsistema SDMMC (0x60028000)"]
    BOOT --> BUS_USB["Subsistema USB OTG (0x60080000)"]

    BUS_SD --> IOMUX["IOMUX + GPIO Matrix enruta GPIO 38 (CMD), 39 (CLK), 40 (D0) @ 40 MHz PLL"]
    IOMUX --> BOUNCE["Transferencia I/O pasa por Bounce Buffer DMA en SRAM2 interna (0x3fc90a00)"]
    BOUNCE --> FAT_OK["bdi->io_pages >= 1 evita division por cero y monta /dev/mmcblk0p1 (16 GB FAT32)"]

    BUS_USB --> ACM_OFF["&acm desactivado libera pads diferenciales GPIO 19 (D-) y GPIO 20 (D+)"]
    ACM_OFF --> DWC2_OK["dwc2 inicia en modo peripheral sin bloqueo -EPROBE_DEFER y crea UDC 60080000.usb"]
    DWC2_OK --> UDC_CHK{"S48usbhid: ¿Existe UDC en /sys/class/udc?"}
    UDC_CHK -->|"Si"| HID_DEV["Monta ConfigFS, carga Report Descriptor Boot Keyboard (8 B) y expone /dev/hidg0"]
    UDC_CHK -->|"No"| SKIP_HID["Finaliza limpio sin bloquear el arranque"]
```

- **Documentación profunda de USB OTG HID:** [`usb-otg-hid/README.md`](./usb-otg-hid/README.md)
- **Documentación profunda de SDMMC 40 MHz + DMA:** [`sdmmc-dw-mmc-40mhz/README.md`](./sdmmc-dw-mmc-40mhz/README.md)

---

## 5. Pasos de Implementación Desde Cero (En un Ordenador Limpio)

> **Importante para quien empieza desde cero:** El compilador cruzado `xtensa-esp32s3-elf-gcc` (con ABI FDPIC y `uClibc-ng` para Linux NOMMU) **no existe en `apt` ni `brew`**; debe generarse mediante el contenedor reproducible de `Linux-on-esp32-S3`. A continuación tienes el flujo completo partiendo de un ordenador totalmente limpio (Windows con Docker Desktop / WSL2 o Linux).

### Paso 0: Requisitos en tu Ordenador

1. **Git**, **Docker** (Docker Desktop en Windows/macOS o `docker.io` en Linux) y **Python 3** con `esptool` (`pip install esptool`).
2. Al menos **25 GB de espacio libre en disco** para la primera compilación del toolchain Xtensa + Buildroot.
3. Una placa **ESP32-S3 N16R8** (16 MB Flash + 8 MB PSRAM Octal, ej. *Freenove ESP32-S3-WROOM CAM*) y una **MicroSD formateada en FAT32 (MBR)**.

---

### Paso 1: Clonar Ambos Repositorios en una Misma Carpeta de Trabajo

Abre una terminal Linux o WSL2 (Ubuntu) y clona ambos proyectos uno junto al otro:

```bash
mkdir -p ~/esp32s3-workspace && cd ~/esp32s3-workspace

# 1. Clonar el proyecto base upstream
git clone https://github.com/paulneja/Linux-on-esp32-S3.git

# 2. Clonar estos drivers personalizados
git clone https://github.com/iabedont/esp32s3-linux-drivers.git
```

---

### Paso 2: Generar el Toolchain Xtensa y el Árbol Base con Docker (Solo 1 Vez)

Primero inyectamos el subsistema **USB OTG HID** en el árbol de `Linux-on-esp32-S3` y lanzamos su contenedor oficial Debian 12, el cual descarga y compila automáticamente `xtensa-esp32s3-elf-gcc`, Buildroot, ESP-IDF y el kernel Linux sin requerir librerías especiales en tu sistema anfitrión:

```bash
# 1. Aplicar los parches USB OTG HID sobre Linux-on-esp32-S3
cd ~/esp32s3-workspace/esp32s3-linux-drivers
chmod +x scripts/*.sh sdmmc-dw-mmc-40mhz/patches/*.sh
./scripts/apply_usb_hid_to_buildroot.sh ../Linux-on-esp32-S3

# 2. Construir el entorno completo dentro de Docker (la primera vez tarda ~1-2 horas por el toolchain)
cd ~/esp32s3-workspace/Linux-on-esp32-S3
docker build -f new-files/toplevel/Dockerfile -t linux-on-esp32s3 .
mkdir -p build-output
docker run --rm -v "$(pwd)/build-output:/work/esp32-linux-build/build" linux-on-esp32s3
```

> **Nota para placas nuevas de fábrica:** Si tu ESP32-S3 nunca ha tenido Linux instalado, empaqueta y flashea primero una vez la imagen base completa en `0x0` siguiendo `./make-images.sh ./build-output` (o flasheando `images/linux-esp32s3-native-full.bin` de `Linux-on-esp32-S3`) para crear las particiones `bootloader`, `network_adapter`, `rootfs`, `etc` y `home`.

---

### Paso 3: Compilar el Kernel XIP (`xipImage`) con SDMMC 40 MHz + USB OTG HID

Una vez generado `build-output/`, el script [`scripts/build_xip_kernel.sh`](./scripts/build_xip_kernel.sh) **autodetecta automáticamente** tanto el compilador `xtensa-esp32s3-elf-gcc` como el árbol del kernel Linux dentro de `../Linux-on-esp32-S3/build-output/` y recompila el kernel en **menos de 30 segundos**:

```bash
cd ~/esp32s3-workspace/esp32s3-linux-drivers

# Opción A: Solo driver nativo MicroSD dw_mmc @ 40 MHz -> ./out/xipImage-sdmmc
./scripts/build_xip_kernel.sh

# Opción B (Recomendada): Kernel unificado MicroSD 40 MHz + USB OTG HID (/dev/hidg0) -> ./out/xipImage-hid
./scripts/build_xip_kernel.sh --with-usb-hid
```

*(Si ya tenías tu propio árbol de kernel y toolchain en otra ruta, puedes pasarlos explícitamente con `TOOLCHAIN_BIN=/ruta/bin LINUX_SRC=/ruta/linux ./scripts/build_xip_kernel.sh --with-usb-hid`).*

---

### Paso 4: Flashear el Kernel Compilado en el ESP32-S3 (`0x140000`)

Conecta el cable USB de datos al puerto **`UART`** de tu placa ESP32-S3 (`COM3` en Windows o `/dev/ttyACM0` / `/dev/ttyUSB0` en Linux) y escribe el nuevo kernel en `0x140000` (esto no borra tu configuración Wi-Fi ni tus datos de `/home`):

```bash
python scripts/flash_kernel.py COM3 out/xipImage-hid
```

Si actualizaste únicamente el kernel sobre una imagen previa que no incluía el servicio de arranque USB HID, cópialo una vez por SCP (`-O` requerido por Dropbear):

```bash
scp -O usb-otg-hid/rootfs_overlay/etc/init.d/S48usbhid <SSH_USER>@<IP_ESP32>:/etc/init.d/S48usbhid
scp -O usb-otg-hid/userspace/hid_inject.py <SSH_USER>@<IP_ESP32>:/home/hid_inject.py
ssh <SSH_USER>@<IP_ESP32> "chmod 755 /etc/init.d/S48usbhid /home/hid_inject.py && /etc/init.d/S03keepconfig save && sync"
```

---

### Paso 5: Verificar en Vivo los Drivers en el ESP32-S3

Conéctate por consola serial (`115200 8N1`) o SSH y comprueba ambos controladores:

```sh
# 1. Confirmar que el driver SDMMC a 40 MHz detectó la MicroSD y montar FAT32
dmesg | grep -iE "dw_mmc|mmcblk"
# Esperado: ESP32-S3 SDMMC GPIO38/39/40 matrix & 40MHz clock ready
#           mmcblk0: mmc0:aaaa SD16G 14.8 GiB

mkdir -p /home/storage/system
mount -t vfat /dev/mmcblk0p1 /home/storage/system
df -h /home/storage/system

# 2. Confirmar que el controlador DWC2 registró el UDC y creó /dev/hidg0
/etc/init.d/S48usbhid start
ls -l /sys/class/udc/          # -> 60080000.usb
ls -l /dev/hidg0               # -> crw------- 1 root root 243, 0 /dev/hidg0

# 3. Conectar el puerto físico USB-OTG a un equipo de laboratorio y probar emisión HID
micropython /home/hid_inject.py --arm-LAB-HID-2026 "IOT-HID-READY{ENTER}"
```

---

## 6. Estructura del Repositorio

```text
esp32s3-linux-drivers/
├── README.md                                      # Propósito IoT, créditos upstream, specs HW y guía paso a paso
├── NOTICE                                         # Atribuciones detalladas de proyectos upstream y licencias
├── LICENSE                                        # Licencia GNU GPL v3.0
├── usb-otg-hid/
│   ├── README.md                                  # Análisis técnico de GPIO19/20, -EPROBE_DEFER y ConfigFS HID
│   ├── patches/
│   │   ├── 0063-usb-otg-hid-gadget.patch          # Parche Device Tree (esp32s3-devkit-c1.dts y esp32s3.dtsi)
│   │   ├── kernel-config-usb-hid.patch            # Parche sobre devkit_c1_16m_linux.config
│   │   └── buildroot-prepare-home-usbhid.patch    # Permisos de ejecución en prepare-home.sh
│   ├── config/
│   │   ├── usb-hid-gadget.fragment.config         # Fragmento modular Kconfig
│   │   └── devkit_c1_16m_linux.config             # Defconfig completo validado para ESP32-S3 16 MB
│   ├── rootfs_overlay/etc/init.d/S48usbhid        # Servicio init ConfigFS para /dev/hidg0
│   └── userspace/hid_inject.py                    # Emisor MicroPython de reportes HID de 8 bytes con auditoría
├── sdmmc-dw-mmc-40mhz/
│   ├── README.md                                  # Análisis técnico de GPIO Matrix, SRAM2 Bounce DMA y FAT32 fix
│   ├── drivers/mmc/host/                          # dw_mmc.c, dw_mmc-pltfm.c, headers, Kconfig y Makefile
│   ├── drivers/irqchip/irq-esp32-intc.c           # Controlador de interrupciones Xtensa ESP32-S3
│   ├── dts/                                       # esp32s3.dtsi, esp32s3-devkit-c1.dts, gpio-esp32.h
│   └── patches/apply_block_fat32_nommu_fix.sh     # Parche blk-settings.c / fatent.c (bdi->io_pages >= 1)
└── scripts/
    ├── apply_usb_hid_to_buildroot.sh              # Integrador automático sobre un clon de Linux-on-esp32-S3
    ├── build_xip_kernel.sh                        # Compilador directo de xipImage (SDMMC y/o USB HID)
    └── flash_kernel.py                            # Utilidad esptool para flashear xipImage en 0x140000
```
