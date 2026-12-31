# Subsistema USB OTG HID Gadget (`/dev/hidg0`) en ESP32-S3 Linux 6.11 NOMMU

Este directorio contiene los **cambios propios de kernel, configuración Kconfig, árbol de dispositivos (Device Tree) e inicialización ConfigFS** desarrollados para habilitar el controlador físico **Synopsys DesignWare USB 2.0 OTG (`dwc2` en `0x60080000`)** en modo **Peripheral / HID Gadget** sobre un **ESP32-S3-WROOM-1 (N16R8)** ejecutando **Linux 6.11 NOMMU**.

---

## 1. ¿Qué Cambios se Realizan y Por Qué Son Indispensables?

En el silicio del **ESP32-S3**, los pines diferenciales físicos **`GPIO 19 (USB_D-)`** y **`GPIO 20 (USB_D+)`** están multiplexados internamente entre dos bloques de hardware completamente distintos:
1. **`acm@60038000` (`esp32s3-acm`):** Periférico fijo *USB-Serial-JTAG* diseñado por Espressif para depuración básica.
2. **`usb@60080000` (`snps,dwc2`):** Controlador completo **USB 2.0 OTG** capaz de emular cualquier clase de dispositivo USB estándar (HID Teclado/Ratón, Mass Storage, RNDIS/ECM, MIDI) mediante el framework **Linux USB Gadget ConfigFS**.

De fábrica, el árbol `Linux-on-esp32-S3` mantiene activo `acm` y deshabilita todo el stack USB del kernel, haciendo imposible exponer dispositivos USB personalizados por el puerto `USB-OTG` de la placa Freenove ESP32-S3 CAM.

### Detalle Técnico de Cada Modificación

#### Cambio 1: Parche Device Tree [`patches/0063-usb-otg-hid-gadget.patch`](./patches/0063-usb-otg-hid-gadget.patch)
Modifica `arch/xtensa/boot/dts/esp32s3-devkit-c1.dts` y `arch/xtensa/boot/dts/esp32s3.dtsi` en tres puntos críticos:

1. **Desactivación de `&acm` (`status = "disabled"`):**
   - *Por qué es importante:* Si `esp32s3-acm` permanece en `"ok"`, retiene el control eléctrico del PHY USB interno sobre `GPIO 19` y `GPIO 20`. Aunque `dwc2` cargue en memoria, el host USB jamás detectará pull-up en `D+` para el gadget OTG.
2. **Activación de `&usb` en modo periférico y eliminación de `phys` (`dr_mode = "peripheral"`):**
   ```dts
   &usb {
       /delete-property/ phys;
       /delete-property/ phy-names;
       dr_mode = "peripheral";
       status = "okay";
   };
   ```
   - *Por qué es importante:* En `esp32s3.dtsi`, el nodo `usb@60080000` referencia `phys = <&usb_phy>` (`compatible = "esp,esp32s3-usb-phy"`). Sin embargo, en el árbol Linux 6.11 Xtensa **no existe ningún driver compilado que haga `probe()` de `esp,esp32s3-usb-phy`**. Si no se eliminan las propiedades `phys` y `phy-names`, el driver `dwc2` aborta indefinidamente su arranque con `-EPROBE_DEFER` esperando un driver PHY inexistente, y `/sys/class/udc` queda vacío.
3. **Eliminación de `console=ttyGS3` en `chosen.bootargs`:**
   - *Por qué es importante:* Al desactivar el gadget serial ACM (`ttyGS3`), conservarlo como consola primaria del kernel en `bootargs` introduce retrasos e intentos fallidos de apertura de TTY durante `init`. Dejar únicamente `console=ttyS0,115200n8` mantiene limpia y determinista la consola física UART0 (`GPIO 43 TX` / `GPIO 44 RX` — puerto `USB-UART` de la Freenove).

---

#### Cambio 2: Configuración del Kernel [`config/usb-hid-gadget.fragment.config`](./config/usb-hid-gadget.fragment.config)
Habilita las dependencias exactas en Linux 6.11 NOMMU (`patches/kernel-config-usb-hid.patch`):

| Símbolo Kconfig | Valor | Por qué es necesario |
| :--- | :--- | :--- |
| `CONFIG_HAS_DMA` / `CONFIG_HAS_IOMEM` | `y` | En `arch/xtensa` con `MMU=n`, muchos controladores Synopsys están ocultos tras `depends on HAS_DMA && HAS_IOMEM`. Sin habilitarlos explícitamente, `CONFIG_USB_DWC2` ni siquiera es seleccionable. |
| `CONFIG_USB_SUPPORT` / `CONFIG_USB_GADGET` | `y` | Activa el framework UDC (*USB Device Controller*) del kernel Linux. |
| `CONFIG_USB_DWC2` / `CONFIG_USB_DWC2_PERIPHERAL` | `y` | Compila el controlador Synopsys DesignWare OTG específicamente en rol de dispositivo periférico (ahorrando cientos de KB de código XIP frente al modo Host/Dual-Role innecesario). |
| `CONFIG_CONFIGFS_FS` / `CONFIG_USB_CONFIGFS` | `y` | Permite definir descriptores USB (VID, PID, strings, endpoints) dinámicamente desde espacio de usuario en `/sys/kernel/config/usb_gadget` sin recompilar módulos C. |
| `CONFIG_USB_CONFIGFS_F_HID` / `CONFIG_USB_F_HID` | `y` | Habilita la función estándar USB HID y crea automáticamente el nodo de caracteres **`/dev/hidg0`** al enlazar el UDC. |

---

#### Cambio 3: Servicio de Arranque ConfigFS [`rootfs_overlay/etc/init.d/S48usbhid`](./rootfs_overlay/etc/init.d/S48usbhid)
Script POSIX ligero compatible con BusyBox `sh` (y permiso `0755` asegurado en `patches/buildroot-prepare-home-usbhid.patch`):
1. Monta `configfs` en `/sys/kernel/config` si aún no está montado.
2. Verifica la presencia real de un controlador UDC en `/sys/class/udc` (ej. `60080000.usb`). Si se arrancó un kernel sin soporte USB, sale limpiamente con código `0` sin bloquear el inicio.
3. Crea el gadget `/sys/kernel/config/usb_gadget/labhid` con protocolo **USB 2.0 Boot Keyboard** (`protocol=1`, `subclass=1`, `report_length=8`).
4. Inyecta el **Report Descriptor HID estándar de 63 bytes** codificado en Base64 (`BQEJBqEBBQcZ4CnnFQAlAXUBlQiBApUBdQiBA5UFdQEFCBkBKQWBApUDdQGBA8A=`), que define:
   - Byte 0: Bitmask de teclas modificadoras (`LCtrl`, `LShift`, `LAlt`, `LGUI/Win`, etc.).
   - Byte 1: Reservado (`0x00`).
   - Bytes 2..7: Hasta 6 códigos de tecla simultáneos (6KRO) + reporte de salida de 5 bits para LEDs (`NumLock`, `CapsLock`, `ScrollLock`).
5. Enlaza `functions/hid.usb0` en `configs/c.1/` y escribe el nombre del UDC en `$G/UDC`, momento en el que el kernel enumera el teclado ante el host USB conectado y expone **`/dev/hidg0`**.

---

#### Cambio 4: Controlador de Espacio de Usuario [`userspace/hid_inject.py`](./userspace/hid_inject.py)
Diseñado específicamente para **MicroPython en arquitectura NOMMU** (consumo mínimo de RAM, sin librerías externas):
- Traduce cadenas ASCII y macros entre llaves (`{ENTER}`, `{TAB}`, `{ESC}`, `{CTRL+C}`, `{CTRL+ALT+T}`, `{WIN+R}`) en tramas binarias HID de 8 bytes enviadas a `/dev/hidg0` seguidas de su trama de liberación (`0x00 * 8`) con cadencia controlada de `12 ms`.
- **Control de Seguridad de Laboratorio:** Exige bandera explícita de armado (`--arm-LAB-HID-2026`), limita la longitud a 128 caracteres y escribe una entrada de auditoría inmutable en formato **Syslog RFC 5424** por cada ejecución.

---

## 2. Verificación en Vivo en el ESP32-S3

Una vez flasheado el kernel con este parche y conectado el puerto **USB-OTG** de la placa Freenove a un equipo o máquina virtual de laboratorio:

```sh
# 1. Confirmar que el UDC Synopsys DWC2 está activo
ls -l /sys/class/udc/
# -> 60080000.usb

# 2. Verificar el estado del servicio S48usbhid y el nodo /dev/hidg0
/etc/init.d/S48usbhid status
ls -l /dev/hidg0
# -> crw------- 1 root root 243, 0 /dev/hidg0

# 3. Prueba controlada de emisión HID
micropython /home/storage/system/tools/hid_inject.py --arm-LAB-HID-2026 "LAB-ESP32-OK{ENTER}"
```
