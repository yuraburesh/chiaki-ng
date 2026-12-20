#!/usr/bin/env python3
"""AnyPlay: перевірка тонкої вібрації DualSense через Bluetooth (без PS5 і без програми AnyPlay).

Надсилає в джойстик той самий звіт HID 0x32, що й програма (gui/src/anyplaybthaptics.cpp): три короткі серії
клацань, як при гортанні телефону в GTA VI, потім рівне гудіння двома способами запису відліків. Так видно,
чи джойстик приймає звіт і який запис правильний.

Запуск (джойстик під'єднано через Bluetooth, програму AnyPlay закрито):
    python3 -m pip install --user hidapi
    python3 tools/anyplay_dualsense_bt_test.py

Формат звіту з відкритого дослідження SAxense (https://github.com/egormanga/SAxense).
"""
import math
import sys
import time
import zlib

try:
    import hid
except ImportError:
    sys.exit("Потрібен модуль hidapi: python3 -m pip install --user hidapi")

SONY = 0x054C
PRODUCTS = (0x0CE6, 0x0DF2)
RATE = 3000
PER_REPORT = 64            # відліки (32 стерео-кадри)
PERIOD = PER_REPORT / 2 / RATE


def build_report(samples, counter):
    r = bytearray(141)
    r[0] = 0x32
    r[2] = 0x91
    r[3] = 7
    r[4] = 0xFE
    r[9] = 0xFF
    r[10] = counter & 0xFF
    r[11] = 0x92
    r[12] = PER_REPORT
    r[13:13 + PER_REPORT] = bytes(samples)
    crc = zlib.crc32(b"\xa2" + bytes(r[:137])) & 0xFFFFFFFF
    r[137:141] = crc.to_bytes(4, "little")
    return bytes(r)


def find_device():
    for d in hid.enumerate(SONY, 0):
        if d["product_id"] in PRODUCTS and d.get("interface_number", -1) <= 0:
            return d
    return None


def play(dev, values, unsigned, counter):
    """values: список (ліва, права) від -1 до 1 при 3000 Гц."""
    flat = []
    for left, right in values:
        for v in (left, right):
            s = max(-128, min(127, int(round(v * 127))))
            flat.append((s + 128) if unsigned else (s & 0xFF))
    while len(flat) % PER_REPORT:
        flat.append(128 if unsigned else 0)
    nxt = time.perf_counter()
    for i in range(0, len(flat), PER_REPORT):
        dev.write(build_report(flat[i:i + PER_REPORT], counter))
        counter += 1
        nxt += PERIOD
        time.sleep(max(0.0, nxt - time.perf_counter()))
    return counter


def clicks(count, gap_s=0.12, click_ms=12, hz=220):
    out = []
    n_click = int(RATE * click_ms / 1000)
    n_gap = int(RATE * gap_s)
    for _ in range(count):
        for i in range(n_click):
            env = math.sin(math.pi * i / n_click)
            v = env * math.sin(2 * math.pi * hz * i / RATE)
            out.append((v, v))
        out.extend([(0.0, 0.0)] * n_gap)
    return out


def buzz(seconds=1.0, hz=120, level=0.6):
    n = int(RATE * seconds)
    return [(level * math.sin(2 * math.pi * hz * i / RATE),) * 2 for i in range(n)]


def main():
    info = find_device()
    if not info:
        sys.exit("DualSense через Bluetooth не знайдено. Під'єднай джойстик через Bluetooth і закрий AnyPlay.")
    dev = hid.device()
    dev.open_path(info["path"])
    print("Знайдено:", info.get("product_string") or "DualSense")
    counter = 0
    tests = [
        ("1. Дрібні клацання (як гортання телефону)", clicks(8), False),
        ("2. Рівне гудіння, спосіб А", buzz(), False),
        ("3. Рівне гудіння, спосіб Б", buzz(), True),
    ]
    for title, values, unsigned in tests:
        print(title)
        time.sleep(1.0)
        try:
            counter = play(dev, values, unsigned, counter)
        except OSError as e:
            sys.exit(f"Джойстик не прийняв звіт: {e}")
    dev.close()
    print("Готово. Скажи, що відчув у тестах 1, 2 і 3 (і чи було гудіння в 3 рівним, як у 2).")


if __name__ == "__main__":
    main()
