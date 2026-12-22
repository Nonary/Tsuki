#!/usr/bin/env python3
"""Recreate the unsigned Moonlight Collection tables and descriptor source."""
import argparse
import json
from pathlib import Path
import struct

LUT = "post-process/luma-lut/1"
PAD = "controller/face-map/1"


def shadow_lift(i, bits):
    # A smooth bump between nominal video black and the upper midtones. Preserve
    # the floor in full- and limited-range streams. Derivative is always positive
    # before rounding; the curve rejoins identity with a matching slope at high.
    low, high = 16 << (bits - 8), 192 << (bits - 8)
    if not low < i < high:
        return i
    d = (high - low) ** 2
    return i + ((i - low) * (high - i) ** 2 + d // 2) // d


def evening_paper(i, bits):
    # Soft highlight shoulder. No abrupt white clip, no shadow crush; at full
    # strength nominal 8-bit white (235) lands at 194. Not a colour temperature LUT.
    knee = 96 << (bits - 8)
    if i <= knee:
        return i
    d = 3 * ((1 << bits) - 1 - knee)
    return i - ((i - knee) ** 2 + d // 2) // d


def lut(curve):
    return (bytes(curve(i, 8) for i in range(256))
            + struct.pack("<1024H", *(curve(i, 10) for i in range(1024))))


def create(directory):
    directory.mkdir()
    plugins = []

    def add(plugin_id, name, description, details, icon, contract, payload, settings=None):
        plugin_id = "moonlight." + plugin_id
        descriptor = {
            "id": plugin_id, "name": name, "description": description, "details": details,
            "publisher": "Moonlight 7", "version": "1.0.0", "icon": icon,
            "category": "Input" if contract == PAD else "Video", "contract": contract,
            "platforms": ["windows"] if contract == PAD else [],
            "dependencies": [], "conflicts": [], "settings": settings or [],
        }
        plugins.append(descriptor)
        folder = directory / plugin_id
        folder.mkdir()
        header = f"moonlight7-module/1\n{contract}\n{plugin_id}\n".encode("ascii")
        (folder / "module.m7").write_bytes(header + payload)

    add("shadow-lift", "Shadow Lift", "Bring out details in dim corridors without bleaching bright skies.",
        "Lifts the darker midtones of the streamed image, leaving the black floor and highlights alone. "
        "Use a low strength if a scene already has clear shadow detail.", "brightness_5", LUT, lut(shadow_lift),
        [{"key": "strength", "label": "Lift strength", "help": "0 keeps the original image. 100 applies the full lift.",
          "kind": "integer", "default": 70, "min": 0, "max": 100, "choices": []}])
    add("evening", "Evening Paper", "Soften bright menus and snowy scenes for low-light play.",
        "A gentle shoulder in the luma curve rolls off bright whites without crushing shadows. "
        "It changes the stream image, not your display brightness or colour temperature.",
        "brightness_3", LUT, lut(evening_paper))
    add("southpaw", "Southpaw Face Layout", "Mirror the left and right buttons of the face cluster on Windows.",
        "Physical X sends B and physical B sends X. A and Y stay in place. "
        "Sticks, triggers and the local disconnect shortcut are unchanged. Game prompts still use the game's original labels.",
        "sports_esports", PAD, bytes([0, 2, 1, 3]))
    catalog = {"name": "Moonlight Collection",
               "description": "Video and controller tools bundled with Moonlight 7. Available offline.",
               "plugins": plugins}
    (directory / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="NEW unsigned source directory")
    create(parser.parse_args().directory)
