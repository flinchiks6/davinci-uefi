#!/usr/bin/env bash
# Build a davinci Android boot image containing BootShim + EDK2 + DTB.
# The source tree is fetched and pinned by .github/workflows/build-davinci.yml.
# This script deliberately never invokes fastboot or writes to a phone.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${1:-$ROOT/build/davinci-edk2}"
DIST="$ROOT/dist/davinci"
EXPECTED_COMMIT="5c81c678e5f8e115e5490ed42778b4b1bf57ad37"
REFIND_EFI="${REFIND_EFI:-}"

if [[ ! -f "$SRC/build.sh" ]]; then
    echo "ERROR: davinci EDK2 source not found at $SRC" >&2
    exit 1
fi
SRC="$(cd "$SRC" && pwd)"
for tool in git python3 make gzip; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required tool not found: $tool" >&2
        exit 1
    fi
done
ACTUAL_COMMIT="$(git -C "$SRC" rev-parse HEAD)"
if [[ "$ACTUAL_COMMIT" != "$EXPECTED_COMMIT" ]]; then
    echo "ERROR: expected pinned EDK2 commit $EXPECTED_COMMIT, got $ACTUAL_COMMIT" >&2
    exit 1
fi

if [[ -n "$REFIND_EFI" ]]; then
    if [[ ! -s "$REFIND_EFI" ]]; then
        echo "ERROR: REFIND_EFI is missing or empty: $REFIND_EFI" >&2
        exit 1
    fi
    python3 "$ROOT/scripts/integrate-refind.py" "$SRC" "$REFIND_EFI"
fi

rm -rf "$DIST"
mkdir -p "$DIST"

echo "==> Building davinci EDK2 and Android boot image"
(
    cd "$SRC"
    ./build.sh --device davinci --outputdir "$DIST"
)

BOOT_IMAGE="$DIST/boot-davinci.img"
FD="$(find "$DIST/workspace" -type f -name 'SM7150_UEFI.fd' -print -quit)"
BOOTSHIM="$SRC/tools/BootShim/BootShim.bin"
DTB="$SRC/Platform/Xiaomi/sm7150/FdtBlob_compat/davinci.dtb"
for required in "$BOOT_IMAGE" "$FD" "$BOOTSHIM" "$DTB"; do
    if [[ ! -s "$required" ]]; then
        echo "ERROR: required build output is missing or empty: $required" >&2
        exit 1
    fi
done

cp "$FD" "$DIST/DAVINCI_UEFI.fd"
cp "$BOOTSHIM" "$DIST/BootShim.bin"
cp "$DTB" "$DIST/davinci.dtb"

REFIND_OUTPUT=""
REFIND_CONF_OUTPUT=""
if [[ -n "$REFIND_EFI" ]]; then
    REFIND_OUTPUT="$DIST/refind_aa64.efi"
    REFIND_CONF_OUTPUT="$DIST/refind.conf"
    cp "$SRC/Platform/Xiaomi/sm7150/davinci-refind/refind_aa64.efi" "$REFIND_OUTPUT"
    cp "$SRC/Platform/Xiaomi/sm7150/davinci-refind/refind.conf" "$REFIND_CONF_OUTPUT"
fi

python3 "$ROOT/scripts/validate-boot-image.py" "$BOOT_IMAGE" \
    --bootshim "$BOOTSHIM" --fd "$FD" --dtb "$DTB"

# The davinci configuration uses the SM7150 0xCE000000 / 0x700000 layout.
# Check the actual output rather than merely copying a file with that name.
if [[ "$(stat -c %s "$FD")" -ne $((0x700000)) ]]; then
    echo "ERROR: unexpected davinci FD size: $(stat -c %s "$FD")" >&2
    exit 1
fi
REFIND_INFO="not embedded"
if [[ -n "$REFIND_OUTPUT" ]]; then
    REFIND_INFO="embedded AA64 rEFInd; Power=Enter and built-in gradient theme; select rEFInd in SimpleInit Boot Menu"
fi
cat > "$DIST/BUILD-INFO.txt" <<EOF
Device: Xiaomi Mi 9T / Redmi K20 (davinci, SM7150)
EDK2 source: https://github.com/hiratazx-playground/edk2-msm-sm7150-davinci
EDK2 commit: $ACTUAL_COMMIT
FD layout: base 0xCE000000, size 0x700000
rEFInd: $REFIND_INFO
Validation: Android header, gzip payload, exact BootShim + FD, exact davinci DTB, SHA-256.
Hardware status: NOT tested on a phone.
For a RAM-only test use: fastboot boot boot-davinci.img
Do not use fastboot flash with this candidate; no partition or slot changes are authorized.
EOF
HASH_FILES=(boot-davinci.img DAVINCI_UEFI.fd BootShim.bin davinci.dtb BUILD-INFO.txt)
if [[ -n "$REFIND_OUTPUT" ]]; then
    HASH_FILES+=(refind_aa64.efi refind.conf)
fi
(
    cd "$DIST"
    sha256sum "${HASH_FILES[@]}" > SHA256SUMS
    sha256sum -c SHA256SUMS
)

echo "==> davinci boot image: $BOOT_IMAGE"
ls -lh "$DIST"
