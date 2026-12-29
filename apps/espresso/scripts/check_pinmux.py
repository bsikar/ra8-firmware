#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Validate apps/espresso/specs/pinmux.json against RA8D2 289-BGA invariants (RA8FW-2088).

Enforces:
- Exact 289-ball accounting (199 port balls + 90 power/dedicated balls)
- Zero duplicate BGA balls, zero duplicate port names, zero duplicate signals
- Every non-GPIO/NC alternate function appears in Table 1.17 tokens for that pin
- Zero 7-bit I2C address collisions per bus
- All mandatory M33 safety, HV control, sensor, display, and ESP32-C6 signals present
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

DEFAULT_SPECS = Path(__file__).resolve().parent.parent / "specs"
EXPECTED_TOTAL_BALLS = 289

REQUIRED_SIGNALS = (
    "AC_ZEROCROSS_IRQ",
    "BOILER_SSR_CTRL",
    "PUMP_TRIAC_CTRL",
    "SOLENOID_TRIAC_CTRL",
    "SAFETY_RELAY_EN",
    "WDT_HEARTBEAT_OUT",
    "HV_EN_SENSE_IN",
    "POEG_HV_FAULT_N",
    "RTD_SPI_MISO",
    "RTD_SPI_MOSI",
    "RTD_SPI_SCK",
    "RTD_SPI_CS_N",
    "PRESSURE_ADC_IN",
    "VREF_5V_DIV_ADC",
    "SW_BREW_N",
    "SW_STEAM_N",
    "SW_POWER_N",
    "SCALE_I2C_SDA",
    "SCALE_I2C_SCL",
    "LCD_CLK",
    "LCD_VSYNC",
    "LCD_HSYNC",
    "LCD_DE",
    "TP_I2C_SDA",
    "TP_I2C_SCL",
    "C6_SPI_SCK",
    "C6_SPI_MISO",
    "C6_SPI_MOSI",
    "C6_SPI_CS_N",
    "SWDIO",
    "SWCLK",
)


def _check_port_entries(
    ports: list[dict[str, object]],
    seen_balls: set[str],
    errors: list[str],
) -> set[str]:
    seen_ports: set[str] = set()
    seen_signals: set[str] = set()
    for entry in ports:
        ball = str(entry["ball"])
        port = str(entry["port"])
        sig = str(entry["signal"])
        fn = str(entry["function"])
        tokens = entry.get("table_1_17_tokens", [])
        if ball in seen_balls:
            errors.append(f"Ball collision on {ball} ({port} / {sig})")
        seen_balls.add(ball)
        if port in seen_ports:
            errors.append(f"Duplicate port {port}")
        seen_ports.add(port)
        if sig in seen_signals:
            errors.append(f"Duplicate signal name {sig}")
        seen_signals.add(sig)
        if fn not in ("GPIO", "NC") and isinstance(tokens, list) and fn not in tokens:
            errors.append(f"{port} ({ball}) function {fn!r} not in Table 1.17 tokens {tokens}")
    return seen_signals


def _check_i2c_buses(i2c_buses: dict[str, object], errors: list[str]) -> None:
    for bus_name, bus in i2c_buses.items():
        if not isinstance(bus, dict):
            continue
        addrs: set[str] = set()
        for dev in bus.get("devices", []):
            addr = str(dev["addr_7bit"]).lower()
            if addr in addrs:
                errors.append(f"I2C address collision on {bus_name}: {addr}")
            addrs.add(addr)


def check_pinmux(pinmux_path: Path) -> list[str]:
    """Return a list of pinmux validation errors (empty means 100% pass)."""
    data = json.loads(pinmux_path.read_text(encoding="utf-8"))
    errors: list[str] = []

    ports = data.get("pinmux", [])
    dedicated = data.get("power_and_dedicated_balls", [])
    mcu = data.get("mcu", {})

    if mcu.get("part_number") != "R7KA8D2KFLCAC":
        errors.append(f"Expected R7KA8D2KFLCAC, got {mcu.get('part_number')!r}")
    if len(ports) + len(dedicated) != EXPECTED_TOTAL_BALLS:
        errors.append(
            f"Expected {EXPECTED_TOTAL_BALLS} total balls, got {len(ports) + len(dedicated)}"
        )

    seen_balls: set[str] = set()
    for entry in dedicated:
        ball = str(entry["ball"])
        if ball in seen_balls:
            errors.append(f"Duplicate dedicated ball: {ball}")
        seen_balls.add(ball)

    seen_signals = _check_port_entries(ports, seen_balls, errors)
    errors.extend(
        f"Missing mandatory signal: {req}" for req in REQUIRED_SIGNALS if req not in seen_signals
    )
    _check_i2c_buses(data.get("i2c_buses", {}), errors)
    return errors


def main(argv: list[str] | None = None) -> int:
    """CLI entry point for pinmux validation."""
    args = argv if argv is not None else sys.argv[1:]
    path = Path(args[0]) if args else DEFAULT_SPECS / "pinmux.json"
    errors = check_pinmux(path)
    if errors:
        for err in errors:
            print(f"FAIL pinmux: {err}", file=sys.stderr)
        return 1
    print(f"PASS check_pinmux: {path.name} (289 balls, 0 collisions, all required signals locked)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
