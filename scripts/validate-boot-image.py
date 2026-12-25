#!/usr/bin/env python3
"""Validate the container and payload of an edk2-msm Android boot image.

The optional --bootshim/--fd/--dtb arguments make the check exact: the
uncompressed payload must be BootShim followed by the selected FD, and the
non-gzip tail must be the selected DTB.  This is structural validation only;
it does not prove that a particular phone will boot the image.
"""
from __future__ import annotations

import argparse
import struct
import sys
import zlib
from pathlib import Path

DTB_MAGIC = b"\xd0\x0d\xfe\xed"
FVH_SIGNATURE = b"_FVH"


def fail(message: str) -> None:
    raise SystemExit(f"ERROR: {message}")


def read_required(path: str | None, label: str) -> bytes | None:
    if path is None:
        return None
    source = Path(path)
    if not source.is_file() or source.stat().st_size == 0:
        fail(f"{label} is missing or empty: {source}")
    return source.read_bytes()


def validate_fd(fd: bytes) -> int:
    """Check the GenFv AArch64 reset vector and firmware-volume header."""
    if len(fd) < 0x50:
        fail("FD is too short for an EFI firmware volume header")
    if fd[0x28:0x2C] != FVH_SIGNATURE:
        fail("FD has no _FVH signature at the standard offset")
    fv_length = struct.unpack_from("<Q", fd, 0x20)[0]
    if fv_length != len(fd):
        fail(f"FD length {len(fd)} does not match FV length {fv_length}")
    if len(fd) == 0 or len(fd) % 0x1000:
        fail("FD size is not a multiple of the 4 KiB block size")
    header_length = struct.unpack_from("<H", fd, 0x30)[0]
    if header_length < 0x48 or header_length > len(fd):
        fail(f"invalid FV header length: {header_length}")

    instruction = struct.unpack_from("<I", fd, 0)[0]
    if instruction & 0xFC000000 != 0x14000000:
        fail("FD does not start with an AArch64 unconditional branch")
    entry_offset = (instruction & 0x03FFFFFF) * 4
    if entry_offset >= len(fd):
        fail(f"FD reset vector points outside the FD: 0x{entry_offset:x}")
    return entry_offset


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", help="Android boot image to validate")
    parser.add_argument("--bootshim", help="expected BootShim.bin")
    parser.add_argument("--fd", help="expected firmware volume FD")
    parser.add_argument("--dtb", help="expected device DTB appended to kernel")
    args = parser.parse_args()

    image_path = Path(args.image)
    data = image_path.read_bytes()
    if len(data) < 2048:
        fail("image is shorter than an Android boot header page")
    if data[:8] != b"ANDROID!":
        fail(f"bad Android boot magic: {data[:8]!r}")

    # Fields shared by Android boot header v0, v1 and v2.
    kernel_size = struct.unpack_from("<I", data, 8)[0]
    ramdisk_size = struct.unpack_from("<I", data, 16)[0]
    page_size = struct.unpack_from("<I", data, 36)[0]
    header_version = struct.unpack_from("<I", data, 40)[0]
    if page_size not in (2048, 4096, 8192, 16384):
        fail(f"unsupported page size: {page_size}")
    if header_version not in (0, 1, 2):
        fail(f"unsupported boot header version: {header_version}")
    if kernel_size == 0:
        fail("kernel payload is empty")
    if page_size + kernel_size > len(data):
        fail("kernel extends beyond the image")

    kernel = data[page_size : page_size + kernel_size]
    # edk2-msm appends the DTB directly after the gzip member.  gzip.decompress()
    # tries to interpret that tail as another member, so use zlib and retain
    # unused_data as the exact DTB boundary.
    decompressor = zlib.decompressobj(16 + zlib.MAX_WBITS)
    try:
        payload = decompressor.decompress(kernel) + decompressor.flush()
    except zlib.error as error:
        fail(f"kernel is not the expected gzip payload: {error}")
    if not decompressor.eof:
        fail("gzip payload is truncated")
    dtb = decompressor.unused_data
    if not dtb.startswith(DTB_MAGIC):
        fail("no DTB found immediately after the gzip stream")
    if len(dtb) < 40:
        fail("appended DTB is too short")
    dtb_size = struct.unpack_from(">I", dtb, 4)[0]
    if dtb_size != len(dtb):
        fail(f"DTB totalsize {dtb_size} does not match appended size {len(dtb)}")

    bootshim = read_required(args.bootshim, "BootShim")
    fd = read_required(args.fd, "FD")
    expected_dtb = read_required(args.dtb, "DTB")
    if expected_dtb is not None and dtb != expected_dtb:
        fail("appended DTB differs from the selected davinci DTB")
    if bootshim is not None and fd is not None:
        expected_payload = bootshim + fd
        if payload != expected_payload:
            fail("decompressed payload is not exactly BootShim.bin + selected FD")
        entry_offset = validate_fd(fd)
    elif bootshim is not None or fd is not None:
        fail("--bootshim and --fd must be supplied together")
    else:
        if len(payload) < 0x1000:
            fail("decompressed BootShim/UEFI payload is unexpectedly small")
        if b"_FVH" not in payload:
            fail("decompressed payload has no UEFI firmware volume (_FVH)")
        if b"EDK2-MSM" not in payload[:256]:
            fail("decompressed payload has no edk2-msm BootShim header")
        entry_offset = None

    print(f"OK: {image_path}")
    print(f"  Android header: v{header_version}, page size {page_size}")
    print(f"  kernel bytes: {kernel_size}; ramdisk bytes: {ramdisk_size}")
    print(f"  BootShim + UEFI payload: {len(payload)} bytes")
    print(f"  davinci DTB: {len(dtb)} bytes at kernel offset {len(kernel) - len(dtb)}")
    if entry_offset is not None:
        print(f"  FD AArch64 reset vector -> 0x{entry_offset:x}")
    print("  NOTE: structural validation only; phone boot test is still required")


if __name__ == "__main__":
    main()
