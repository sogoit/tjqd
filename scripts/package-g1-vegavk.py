#!/usr/bin/env python3
"""Package a build as an AdrenoTools-style driver zip for the Dimensity 9500.

usage:
    package-g1-vegavk.py UPSTREAM_ZIP OUT_DIR VARIANT BUILD_INFO [LABEL]

UPSTREAM_ZIP is any mali-panvk driver zip built by the JimVulkan build.sh
(meta.json + libvulkan_panfrost.so + NOTICE.txt).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys
import zipfile
from pathlib import Path
from typing import NoReturn

ROOT = Path(__file__).resolve().parent.parent
LIBRARY = "libvulkan_panfrost.so"
VARIANTS = ("theirs", "ours", "vegavk", "r11")


def die(message: str) -> NoReturn:
    sys.exit("error: " + message)


def check_aarch64_elf(data: bytes) -> None:
    if len(data) < 0x40 or data[:4] != b"\x7fELF":
        die("%s is not an ELF file" % LIBRARY)
    if data[4] != 2 or data[5] != 1:
        die("%s is not a 64-bit little-endian ELF file" % LIBRARY)
    machine = struct.unpack_from("<H", data, 0x12)[0]
    if machine != 183:  # EM_AARCH64
        die("%s is not AArch64 (e_machine=%d)" % (LIBRARY, machine))


def variant_name(variant: str) -> str:
    names = {
        "theirs": "G1UltraVK theirs D9500 (r11 + VegaVK 1.2.3-exp, conflict -> VegaVK)",
        "ours": "G1UltraVK ours D9500 (r11 + VegaVK 1.2.3-exp, conflict -> r11)",
        "vegavk": "G1UltraVK vegavk D9500 (VegaVK 1.2.3-exp baseline, r10 + patches)",
        "r11": "G1UltraVK r11 D9500 (JimVulkan r11 baseline)",
    }
    return names[variant]


def make_readme(variant: str, build_info: str) -> str:
    return """G1UltraVK CI candidate — {variant}
====================================

This is an experimental, CI-built Vulkan driver zip for the MediaTek
Dimensity 9500 (MT6993, Mali-G1-Ultra MC12) on the stock mali_kbase.

Variant: {variant}

Source: JimVulkan/mali-panvk (Mesa 27.0.0-devel) + VegaVK 1.2.3-exp patch
series, assembled by the G1UltraVK CI workflow. See BUILD_INFO.txt.

Install (Elden Native / Banana Native / other AdrenoTools-zip loaders):
  1. Copy this zip to the phone.
  2. In the app: Performance -> GPU driver -> install a driver from a zip.
  3. Pick the new driver entry (the name starts with "G1UltraVK").
  4. Restart the app / container.
  5. Keep the old VegaVK driver installed for A/B: do not delete it.

This is NOT a Magisk module and does not replace the system Vulkan driver.
Requirements: Android 12+ (API 31+), arm64.

Build info:
{build_info}
""".format(variant=variant, build_info=build_info.strip())


def main() -> None:
    parser = argparse.ArgumentParser(description="Package a G1UltraVK CI candidate.")
    parser.add_argument("upstream_zip", type=Path)
    parser.add_argument("out_dir", type=Path)
    parser.add_argument("variant", choices=VARIANTS)
    parser.add_argument("build_info", type=Path)
    parser.add_argument("label", nargs="?", default="27.0.0-devel")
    args = parser.parse_args()

    with zipfile.ZipFile(args.upstream_zip) as upstream:
        names = set(upstream.namelist())
        for required in ("meta.json", LIBRARY, "NOTICE.txt"):
            if required not in names:
                die("upstream zip is missing %s" % required)
        upstream_meta = json.loads(upstream.read("meta.json").decode("utf-8"))
        library = upstream.read(LIBRARY)
        notice = upstream.read("NOTICE.txt")

    check_aarch64_elf(library)

    meta = json.loads((ROOT / "config" / "meta.json").read_text(encoding="utf-8"))
    # Keep a monotonically meaningful integer if upstream provides one.
    pv = upstream_meta.get("packageVersion")
    if isinstance(pv, int) and not isinstance(pv, bool) and pv >= 1:
        meta["packageVersion"] = pv
    elif isinstance(pv, str) and pv.isdigit():
        meta["packageVersion"] = int(pv)
    meta["name"] = variant_name(args.variant)
    meta["description"] = (
        "PanVK Vulkan driver for MediaTek Dimensity 9500 (Mali-G1-Ultra MC12); "
        "G1UltraVK CI variant %s. r11 G1-Ultra support + VegaVK 1.2.3-exp "
        "performance patches (see BUILD_INFO.txt)." % args.variant
    )
    meta["driverVersion"] = (
        "Vulkan 1.4.363" if args.variant == "vegavk" else "Vulkan 1.4.370"
    )

    name = meta["name"]
    if "/" in name or "\\" in name:
        die("meta.name must not contain a path separator: %r" % name)
    if meta.get("libraryName") != LIBRARY:
        die("config/meta.json libraryName must be %s" % LIBRARY)
    if not isinstance(meta.get("minApi"), int) or meta["minApi"] < 31:
        die("config/meta.json minApi must be an integer >= 31")

    build_info = args.build_info.read_text(encoding="utf-8")
    args.out_dir.mkdir(parents=True, exist_ok=True)
    out_path = args.out_dir / ("G1UltraVK-%s-%s.zip" % (args.variant, args.label))

    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED) as package:
        package.writestr("meta.json", json.dumps(meta, indent=2) + "\n")
        package.writestr(LIBRARY, library)
        package.writestr("NOTICE.txt", notice)
        package.writestr("README.txt", make_readme(args.variant, build_info))
        package.writestr("BUILD_INFO.txt", build_info)

    digest = hashlib.sha256(out_path.read_bytes()).hexdigest()
    checksum = out_path.with_name(out_path.name + ".sha256")
    checksum.write_text("%s  %s\n" % (digest, out_path.name), encoding="utf-8")

    print("packaged %s" % out_path)
    print("sha256   %s" % digest)
    print("library  %d bytes (AArch64 ELF)" % len(library))


if __name__ == "__main__":
    main()
