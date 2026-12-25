#!/usr/bin/env python3
"""Embed an AA64 rEFInd application in the davinci EDK2 firmware volume.

The pinned davinci fork already contains SimpleInit. SimpleInit can launch an
EFI application directly from an FV by GUID, so this script adds both:

* a FILE APPLICATION entry containing refind_aa64.efi to davinci.fdf.inc; and
* a top-level ``rEFInd`` item to SimpleInit's initial boot configuration.

It deliberately does not register a persistent UEFI boot option, change boot
order, or write anything to a phone. The input EDK2 tree is modified in place;
run it only on a disposable/CI checkout. The operation is idempotent.
"""
from __future__ import annotations

import argparse
import shutil
import struct
from pathlib import Path
from string import Template

REFIND_GUID = "7464ad6b-fdc4-5ad2-a994-433d4fed0af5"
REFIND_GUID_C = "7464AD6B-FDC4-5AD2-A994-433D4FED0AF5"
REFIND_CONF_GUID = "f6084326-7fb4-548a-863c-2b93c6b5c118"
REFIND_CONF_GUID_C = "F6084326-7FB4-548A-863C-2B93C6B5C118"
REFIND_RELATIVE_PATH = "Platform/Xiaomi/sm7150/davinci-refind/refind_aa64.efi"
REFIND_CONF_RELATIVE_PATH = "Platform/Xiaomi/sm7150/davinci-refind/refind.conf"
FDF_MARKER = "// davinci rEFInd application (scripts/integrate-refind.py)"
BOOT_MARKER = FDF_MARKER
REFIND_CONF_CONTENT = """# Embedded davinci rEFInd configuration for a firmware-volume launch.
# The theme and icons are generated inside refind_aa64.efi; no ESP assets are
# required. Exit returns to the SimpleInit menu. If graphics are unavailable,
# InitScreen automatically retains a plain text fallback.
timeout 0
scanfor manual
textonly false
hideui banner
showtools about,exit
"""


def fail(message: str) -> None:
    raise SystemExit(f"ERROR: {message}")


def replace_once(text: str, old: str, new: str, label: str) -> str:
    count = text.count(old)
    if count != 1:
        fail(f"{label}: expected one patch anchor, found {count}")
    return text.replace(old, new, 1)


def validate_aa64_efi(path: Path) -> int:
    """Check PE/COFF machine and EFI-application subsystem without objdump."""
    data = path.read_bytes()
    if len(data) < 0x200 or data[:2] != b"MZ":
        fail(f"rEFInd input is not a PE/COFF file: {path}")
    pe_offset = struct.unpack_from("<I", data, 0x3C)[0]
    if pe_offset + 24 + 70 > len(data) or data[pe_offset : pe_offset + 4] != b"PE\0\0":
        fail(f"rEFInd input has an invalid PE header: {path}")
    machine = struct.unpack_from("<H", data, pe_offset + 4)[0]
    if machine != 0xAA64:
        fail(f"rEFInd input is not AArch64 (COFF machine 0x{machine:04x})")
    optional_offset = pe_offset + 24
    magic = struct.unpack_from("<H", data, optional_offset)[0]
    if magic not in (0x10B, 0x20B):
        fail(f"rEFInd input has an invalid optional-header magic: 0x{magic:04x}")
    # Subsystem is at the same offset in PE32 and PE32+ optional headers.
    subsystem = struct.unpack_from("<H", data, optional_offset + 68)[0]
    if subsystem != 10:  # EFI_IMAGE_SUBSYSTEM_EFI_APPLICATION
        fail(f"rEFInd input is not an EFI application (subsystem {subsystem})")
    return len(data)


def patch_fdf(source: Path) -> None:
    fdf = source / "Platform/Xiaomi/sm7150/davinci.fdf.inc"
    if not fdf.is_file():
        fail(f"davinci FDF include is missing: {fdf}")
    text = fdf.read_text()
    if FDF_MARKER in text:
        required = (
            REFIND_GUID_C,
            REFIND_RELATIVE_PATH,
            REFIND_CONF_GUID_C,
            REFIND_CONF_RELATIVE_PATH,
        )
        if any(item not in text for item in required):
            fail("rEFInd FDF marker exists but its application/config is incomplete")
        return
    if REFIND_GUID_C in text.upper() or REFIND_CONF_GUID_C in text.upper():
        fail("a rEFInd FV GUID is already used without the integration marker")
    block = f"""
{FDF_MARKER}
FILE APPLICATION = {REFIND_GUID_C} {{
  SECTION PE32 = {REFIND_RELATIVE_PATH}
  SECTION UI = "rEFInd"
}}

FILE FREEFORM = {REFIND_CONF_GUID_C} {{
  SECTION RAW = {REFIND_CONF_RELATIVE_PATH}
  SECTION UI = "refind.conf"
}}
"""
    fdf.write_text(text.rstrip() + "\n" + block)


def patch_simpleinit(source: Path) -> None:
    bootdef = source / "GPLDrivers/Library/SimpleInit/src/boot/bootdef.c"
    if not bootdef.is_file():
        fail(f"SimpleInit boot definition is missing: {bootdef}")
    text = bootdef.read_text()
    if BOOT_MARKER in text:
        if "EXTRA_EFI_FV_GUID" not in text or REFIND_GUID not in text:
            fail("rEFInd SimpleInit marker exists but its configuration is incomplete")
        return

    anchor = '#define EXTRA_ARG(val)((keyval*[]){&KV("arg",(val)),NULL})'
    macro = anchor + '\n#define EXTRA_EFI_FV_GUID(val)((keyval*[]){&KV("efi_fv_guid",(val)),NULL})'
    text = replace_once(text, anchor, macro, "SimpleInit extra-argument macro")

    # Replace the opening of the Enter Simple Init element with a complete
    # rEFInd element followed by the original Enter Simple Init opening.
    # BOOT_EFI + efi_fv_guid is implemented by SimpleInit src/boot/efi.c and
    # needs no persistent Boot#### variable or PlatformBootManager changes.
    anchor = """\t},{
\t\t.valid=true,
\t\t.cfg={
\t\t\t.mode=BOOT_SIMPLE_INIT,"""
    addition = Template("""\t},{
\t\t.valid=true,
\t\t.cfg={
\t\t\t$marker
\t\t\t.mode=BOOT_EFI,
\t\t\t.ident="davinci-refind",
\t\t\t.desc="rEFInd",
\t\t\t.save=false,.replace=false,
\t\t\t.show=true,.enabled=true
\t\t},.args=EXTRA_EFI_FV_GUID("$guid")
\t},{
\t\t.valid=true,
\t\t.cfg={
\t\t\t.mode=BOOT_SIMPLE_INIT,""").substitute(marker=BOOT_MARKER, guid=REFIND_GUID)
    text = replace_once(text, anchor, addition, "SimpleInit rEFInd boot item")
    if BOOT_MARKER not in text or '.ident="davinci-refind"' not in text:
        fail("internal error: SimpleInit rEFInd item was not inserted")
    bootdef.write_text(text)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", help="pinned davinci EDK2 source checkout")
    parser.add_argument("refind_efi", help="AA64 refind_aa64.efi to embed")
    args = parser.parse_args()
    source = Path(args.source).resolve()
    refind = Path(args.refind_efi).resolve()
    if not source.is_dir():
        fail(f"EDK2 source directory does not exist: {source}")
    if not refind.is_file() or refind.stat().st_size == 0:
        fail(f"rEFInd EFI input is missing or empty: {refind}")
    size = validate_aa64_efi(refind)

    destination = source / REFIND_RELATIVE_PATH
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(refind, destination)
    if destination.stat().st_size != size:
        fail("copied rEFInd EFI size does not match the input")
    (source / REFIND_CONF_RELATIVE_PATH).write_text(REFIND_CONF_CONTENT)

    patch_fdf(source)
    patch_simpleinit(source)
    print(f"OK: embedded {size}-byte AA64 rEFInd application in {source}")
    print(f"  FV GUID: {REFIND_GUID}")
    print("  SimpleInit menu item: rEFInd")


if __name__ == "__main__":
    main()
