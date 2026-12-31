#!/usr/bin/env micropython
import os
import sys
import time

ARM = "--arm-LAB-HID-2026"
DEV = "/dev/hidg0"
AUDIT = "/home/storage/system/audit/access.log"

KEYS = {
    'a': (0x00, 0x04), 'b': (0x00, 0x05), 'c': (0x00, 0x06), 'd': (0x00, 0x07),
    'e': (0x00, 0x08), 'f': (0x00, 0x09), 'g': (0x00, 0x0a), 'h': (0x00, 0x0b),
    'i': (0x00, 0x0c), 'j': (0x00, 0x0d), 'k': (0x00, 0x0e), 'l': (0x00, 0x0f),
    'm': (0x00, 0x10), 'n': (0x00, 0x11), 'o': (0x00, 0x12), 'p': (0x00, 0x13),
    'q': (0x00, 0x14), 'r': (0x00, 0x15), 's': (0x00, 0x16), 't': (0x00, 0x17),
    'u': (0x00, 0x18), 'v': (0x00, 0x19), 'w': (0x00, 0x1a), 'x': (0x00, 0x1b),
    'y': (0x00, 0x1c), 'z': (0x00, 0x1d),
    '1': (0x00, 0x1e), '2': (0x00, 0x1f), '3': (0x00, 0x20), '4': (0x00, 0x21),
    '5': (0x00, 0x22), '6': (0x00, 0x23), '7': (0x00, 0x24), '8': (0x00, 0x25),
    '9': (0x00, 0x26), '0': (0x00, 0x27),
    '!': (0x02, 0x1e), '@': (0x02, 0x1f), '#': (0x02, 0x20), '$': (0x02, 0x21),
    '%': (0x02, 0x22), '&': (0x02, 0x24), '*': (0x02, 0x25), '(': (0x02, 0x26),
    ')': (0x02, 0x27), '_': (0x02, 0x2d), '+': (0x02, 0x2e),
    '\n': (0x00, 0x28), ' ': (0x00, 0x2c), '-': (0x00, 0x2d), '=': (0x00, 0x2e),
    ';': (0x00, 0x33), ':': (0x02, 0x33), "'": (0x00, 0x34), '"': (0x02, 0x34),
    ',': (0x00, 0x36), '.': (0x00, 0x37), '/': (0x00, 0x38), '?': (0x02, 0x38),
    '|': (0x02, 0x31), '\\': (0x00, 0x31),
}

MACROS = {
    'ENTER': (0x00, 0x28),
    'ESC': (0x00, 0x29),
    'BACKSPACE': (0x00, 0x2a),
    'TAB': (0x00, 0x2b),
    'SPACE': (0x00, 0x2c),
    'CTRL+C': (0x01, 0x06),
    'CTRL+L': (0x01, 0x0f),
    'CTRL+ALT+T': (0x05, 0x17),
    'WIN+R': (0x08, 0x15),
}


def auditEvent(msg):
    try:
        with open(AUDIT, 'a') as f:
            f.write('<134>1 2026-11-29T00:00:00Z cyber-esp32 csuite-hid - - [audit@esp32 %s]\n' % msg)
    except:
        pass


def tokenize(text):
    tokens = []
    i = 0
    n = len(text)
    while i < n:
        if text[i] == '{':
            end = text.find('}', i + 1)
            if end != -1:
                m = text[i + 1:end].upper()
                if m in MACROS:
                    tokens.append(MACROS[m])
                    i = end + 1
                    continue
        ch = text[i]
        if 'A' <= ch <= 'Z':
            low = chr(ord(ch) + 32)
            if low in KEYS:
                tokens.append((0x02, KEYS[low][1]))
        elif ch in KEYS:
            tokens.append(KEYS[ch])
        i += 1
    return tokens


def inject(text):
    text = text[:128]
    try:
        os.stat(DEV)
    except:
        return False, 'Gadget HID no activo: %s ausente' % DEV
    reports = tokenize(text)
    dev = open(DEV, 'wb')
    empty = bytes((0, 0, 0, 0, 0, 0, 0, 0))
    ok = 0
    for mod, key in reports:
        dev.write(bytes((mod, 0, key, 0, 0, 0, 0, 0)))
        time.sleep(0.012)
        dev.write(empty)
        time.sleep(0.012)
        ok += 1
    dev.close()
    return True, 'eventos=%d texto=%s' % (ok, text[:48])


if __name__ == '__main__':
    if len(sys.argv) < 3 or str(sys.argv[1]) != ARM:
        print('{"status":"error","message":"Se requiere %s y un texto"}' % ARM)
        sys.exit(2)
    payload = str(sys.argv[2])
    ok, msg = inject(payload)
    auditEvent('hid_inject ' + msg)
    if ok:
        print('{"status":"ok","message":"%s"}' % msg.replace('"', "'"))
    else:
        print('{"status":"error","message":"%s"}' % msg.replace('"', "'"))
    sys.exit(0 if ok else 4)
