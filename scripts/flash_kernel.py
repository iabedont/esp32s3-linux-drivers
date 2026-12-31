#!/usr/bin/env python3
"""
Utilidad para flashear una imagen xipImage compilada en la partición MTD 'linux' (0x140000) del ESP32-S3.

Uso:
  python scripts/flash_kernel.py COM3 out/xipImage-hid
"""
import argparse
import os
import subprocess
import sys

parser = argparse.ArgumentParser(description="Flashea xipImage en ESP32-S3 (offset 0x140000)")
parser.add_argument("port", help="Puerto serial (ej. COM3 o /dev/ttyUSB0)")
parser.add_argument("image", help="Ruta al archivo xipImage compilado")
parser.add_argument("--baud", default="2000000", help="Baudrate (por defecto: 2000000)")
args = parser.parse_args()

if not os.path.exists(args.image):
    print(f"Error: no existe {args.image}")
    sys.exit(1)

cmd = [
    sys.executable, "-m", "esptool",
    "--chip", "esp32s3",
    "-p", args.port,
    "-b", str(args.baud),
    "--before", "default-reset",
    "--after", "hard-reset",
    "write-flash",
    "0x140000", args.image,
]
sys.exit(subprocess.run(cmd).returncode)
