#!/usr/bin/env bash
#
# Cross-build rEFInd 0.14.2 as an AArch64 UEFI application for the
# Xiaomi Mi 9T / Redmi K20 (codename "davinci").
#
# The source versions are pinned because rEFInd's ARM64 GNU-EFI build
# options changed in GNU-EFI 3.0.17/3.0.18.
#
set -euo pipefail

REFIND_VERSION="0.14.2"
REFIND_COMMIT="cf542da4459ff18535b0ae3a7910af032834e469"
GNU_EFI_COMMIT="2b0c490219f613fdd7f4049799f04bfabd7b1fab" # GNU-EFI 3.0.18
WORKDIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$WORKDIR/build"
DIST="$WORKDIR/dist"
JOBS="$(nproc 2>/dev/null || echo 2)"

for tool in git make file zip mkfs.vfat mcopy mmd mdir sha256sum \
            aarch64-linux-gnu-gcc aarch64-linux-gnu-as aarch64-linux-gnu-ld \
            aarch64-linux-gnu-ar aarch64-linux-gnu-ranlib \
            aarch64-linux-gnu-objcopy aarch64-linux-gnu-objdump; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "ERROR: required tool not found: $tool" >&2
        exit 1
    }
done

echo "==> Building rEFInd ${REFIND_VERSION} for aarch64 (AA64)"
rm -rf "$BUILD" "$DIST"
mkdir -p "$BUILD" "$DIST"

fetch_source() {
    local url="$1"
    local commit="$2"
    local destination="$3"
    echo "    fetching $url at $commit"
    git init -q "$destination"
    git -C "$destination" remote add origin "$url"
    git -C "$destination" fetch -q --depth 1 origin "$commit"
    git -C "$destination" checkout -q --detach FETCH_HEAD
}

# ---- 1. Build only the GNU-EFI libraries needed by rEFInd ------------------
echo "==> Building GNU-EFI 3.0.18 (aarch64)"
GNU_EFI="$BUILD/gnu-efi"
fetch_source "https://github.com/vathpela/gnu-efi.git" "$GNU_EFI_COMMIT" "$GNU_EFI"
# Do not pass SUBDIRS on the command line: command-line variables are
# propagated through MAKEFLAGS and would overwrite lib/Makefile's own
# architecture/runtime subdirectory list. Build only the three required
# GNU-EFI components, not apps.
make -C "$GNU_EFI" -j"$JOBS" \
    ARCH=aarch64 CROSS_COMPILE=aarch64-linux-gnu- \
    PREFIX=/usr DESTDIR="$BUILD/gnu-efi-prefix" \
    lib gnuefi inc

GNU_OBJ="$GNU_EFI/aarch64"
GNUEFI_PREFIX="$BUILD/gnu-efi-prefix/usr"
EFIINC="$GNUEFI_PREFIX/include/efi"
GNUEFI_LIBDIR="$GNUEFI_PREFIX/lib"
mkdir -p "$EFIINC" "$GNUEFI_LIBDIR"
cp "$GNU_EFI"/inc/*.h "$EFIINC/"
cp -r "$GNU_EFI/inc/protocol" "$EFIINC/"
cp -r "$GNU_EFI/inc/aarch64" "$EFIINC/"
cp "$GNU_OBJ/lib/libefi.a" "$GNUEFI_LIBDIR/"
cp "$GNU_OBJ/gnuefi/libgnuefi.a" "$GNU_OBJ/gnuefi/crt0-efi-aarch64.o" \
   "$GNUEFI_LIBDIR/"
cp "$GNU_EFI/gnuefi/elf_aarch64_efi.lds" "$GNUEFI_LIBDIR/"
for required in \
    "$EFIINC/efi.h" "$EFIINC/efilib.h" "$EFIINC/aarch64/efibind.h" \
    "$GNUEFI_LIBDIR/libefi.a" "$GNUEFI_LIBDIR/libgnuefi.a" \
    "$GNUEFI_LIBDIR/crt0-efi-aarch64.o" "$GNUEFI_LIBDIR/elf_aarch64_efi.lds"; do
    [ -f "$required" ] || { echo "ERROR: missing GNU-EFI file: $required" >&2; exit 1; }
done

# ---- 2. Fetch the pinned rEFInd source ------------------------------------
echo "==> Fetching rEFInd ${REFIND_VERSION} source"
REFIND_DIR="$BUILD/refind-src"
fetch_source "https://github.com/RefindPlusRepo/rEFInd.git" "$REFIND_COMMIT" "$REFIND_DIR"
grep -q "REFIND_VERSION L\"${REFIND_VERSION}\"" "$REFIND_DIR/include/version.h" || {
    echo "ERROR: unexpected rEFInd source version" >&2
    exit 1
}

# Apply the repository-owned davinci changes to the pristine pinned source.
# Keeping this as a patch makes the input provenance and rebuild reproducible.
REFIND_PATCH="$WORKDIR/patches/refind-davinci-theme-and-power.patch"
if [ ! -s "$REFIND_PATCH" ]; then
    echo "ERROR: required rEFInd patch is missing: $REFIND_PATCH" >&2
    exit 1
fi
echo "==> Applying davinci rEFInd theme and Power-key patch"
git -C "$REFIND_DIR" apply --check "$REFIND_PATCH"
git -C "$REFIND_DIR" apply "$REFIND_PATCH"

# ---- 3. Build rEFInd and its libraries ------------------------------------
# Do not use the top-level gnuefi target: it also builds gptsync and filesystem
# drivers, which are not needed for the initial davinci boot-menu artifact.
echo "==> Building rEFInd libraries and refind_aa64.efi"
REFIND_MAKE_VARS=(
    MAKEWITH=GNUEFI
    ARCH=aarch64
    GNUEFI_ARM64_TARGET_SUPPORT=y
    OMIT_SBAT=1
    CC=aarch64-linux-gnu-gcc
    AS=aarch64-linux-gnu-as
    LD=aarch64-linux-gnu-ld
    AR=aarch64-linux-gnu-ar
    RANLIB=aarch64-linux-gnu-ranlib
    OBJCOPY=aarch64-linux-gnu-objcopy
    EFIINC="$EFIINC"
    GNUEFILIB="$GNUEFI_LIBDIR"
    EFILIB="$GNUEFI_LIBDIR"
    EFICRT0="$GNUEFI_LIBDIR"
)
for component in libeg mok gzip EfiLib refind; do
    echo "    building $component"
    # Upstream's AA64 distribution build uses -j1; keep cross-builds serial.
    make -C "$REFIND_DIR/$component" -j1 "${REFIND_MAKE_VARS[@]}"
done

REFIND_EFI="$REFIND_DIR/refind/refind_aa64.efi"
[ -f "$REFIND_EFI" ] || { echo "ERROR: refind_aa64.efi was not produced" >&2; exit 1; }

# Verify the actual PE/COFF header, not just the filename.
echo "==> Validating AA64 EFI application"
file "$REFIND_EFI"
aarch64-linux-gnu-objdump -f "$REFIND_EFI" | grep 'architecture: aarch64' >/dev/null
aarch64-linux-gnu-objdump -x "$REFIND_EFI" | grep -i 'EFI application' >/dev/null
cp "$REFIND_EFI" "$DIST/refind_aa64.efi"

# ---- 4. Assemble a ready-to-copy ESP tree ---------------------------------
echo "==> Assembling ESP tree"
ESP="$DIST/esp"
mkdir -p "$ESP/EFI/BOOT" "$ESP/EFI/refind"
cp "$REFIND_EFI" "$ESP/EFI/BOOT/BOOTAA64.EFI"
cp "$REFIND_EFI" "$ESP/EFI/refind/refind_aa64.efi"

CONF_SOURCE="$REFIND_DIR/refind.conf-sample"
if [ -f "$WORKDIR/refind.conf" ]; then
    CONF_SOURCE="$WORKDIR/refind.conf"
fi

# rEFInd looks for its configuration and icons next to the loaded binary.
# Provide both the normal EFI/refind installation and the fallback EFI/BOOT
# installation so either entry point has a usable menu.
for target_dir in "$ESP/EFI/refind" "$ESP/EFI/BOOT"; do
    mkdir -p "$target_dir/icons" "$target_dir/drivers_aa64"
    cp -r "$REFIND_DIR/icons/." "$target_dir/icons/"
    cp "$CONF_SOURCE" "$target_dir/refind.conf"
    cp "$REFIND_DIR/refind.conf-sample" "$target_dir/refind.conf-sample"
done
cp "$REFIND_DIR/refind.conf-sample" "$DIST/refind.conf-sample"
cp "$REFIND_DIR/LICENSE.txt" "$DIST/LICENSE-rEFInd.txt"
cp "$REFIND_DIR/COPYING.txt" "$DIST/COPYING-rEFInd.txt"

# The ZIP root is the ESP root: extracting it yields EFI/BOOT and EFI/refind.
(
    cd "$ESP"
    zip -r -q "$DIST/refind-davinci-esp.zip" EFI
)

# A small FAT32 image is convenient for testing with fastboot/USB tools.
# 128 MiB is enough for rEFInd, icons, and a Linux kernel/initramfs.
ESP_IMG="$DIST/esp.img"
mkfs.vfat -C -F 32 -n REFIND "$ESP_IMG" 131072 >/dev/null

# Copy files individually. Some mtools releases have a recursive-mcopy
# directory regression; explicit mmd/mcopy operations are deterministic.
while IFS= read -r -d '' dir; do
    rel="${dir#"$ESP"/}"
    mmd -i "$ESP_IMG" "::/$rel" >/dev/null
done < <(find "$ESP" -mindepth 1 -type d -print0)
while IFS= read -r -d '' source_file; do
    rel="${source_file#"$ESP"/}"
    mcopy -i "$ESP_IMG" "$source_file" "::/$rel" >/dev/null
done < <(find "$ESP" -type f -print0)
mdir -i "$ESP_IMG" ::/EFI/BOOT/BOOTAA64.EFI >/dev/null
mdir -i "$ESP_IMG" ::/EFI/refind/refind.conf >/dev/null

(
    cd "$DIST"
    sha256sum refind_aa64.efi refind-davinci-esp.zip esp.img > SHA256SUMS
)

echo "==> DONE. Artifacts in $DIST:"
ls -lh "$DIST"
