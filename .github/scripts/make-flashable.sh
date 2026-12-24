#!/bin/bash
# Package the built kernel as an AnyKernel3 flashable zip for S681LN.
#
# Usage: make-flashable.sh <kernelrelease> [outdir]
#   <kernelrelease>  output of `make kernelrelease` (used for the zip
#                    file name, with '/' replaced by '-')
#   [outdir]         kernel O= directory (default: out)
#
# Produces: MIKASA-Ums9230-S681LN-Kernel-<kernelrelease>-flashable.zip in the
# current directory, containing:
#   Image            kernel image (AnyKernel replaces the one in boot.img)
#   dtb              single-entry dt_table wrapping the built ums9230.dtb
#                    (flashed into vendor_boot)
#   dtbo.img         single-entry dt_table wrapping the built S681LN overlay
#                    (flashed into the dtbo partition)
#   banner           ASCII art (anykernel3/banner.txt) + build info, shown
#                    by AnyKernel3 at the start of flashing in TWRP
#   anykernel.sh, META-INF/, tools/   (AnyKernel3 template)
#
# The zip flashes boot (Image), vendor_boot (dtb) and dtbo (dtbo.img).
# No .ko modules are shipped or installed into vendor_dlkm; load modules
# manually with adb/insmod if needed (they are still built and uploaded as
# the kernel-modules artifact).
set -eu

KVER_RAW="${1:?usage: make-flashable.sh <kernelrelease> [outdir]}"
OUTDIR="${2:-out}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
KVER_ZIP="$(printf '%s' "$KVER_RAW" | tr '/' '-')"
ZIP_NAME="MIKASA-Ums9230-S681LN-Kernel-${KVER_ZIP}-flashable.zip"
STAGING="flashable-staging"

IMAGE="$OUTDIR/arch/arm64/boot/Image"
DTB="$OUTDIR/arch/arm64/boot/dts/sprd/ums9230.dtb"
DTBO="$OUTDIR/arch/arm64/boot/dts/sprd/ums9230-s681ln-overlay.dtbo"
for f in "$IMAGE" "$DTB" "$DTBO"; do
  [ -f "$f" ] || { echo "error: $f not found" >&2; exit 1; }
done
command -v zip >/dev/null || { echo "error: zip not found" >&2; exit 1; }
command -v python3 >/dev/null || { echo "error: python3 not found" >&2; exit 1; }

rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -a anykernel3/. "$STAGING/"
# The template ships an empty modules/ placeholder dir; modules are not
# included in the zip, so drop it.
rm -rf "$STAGING/modules"
cp "$IMAGE" "$STAGING/Image"
python3 "$SCRIPT_DIR/mkdt_table.py" "$DTB" "$STAGING/dtb"
python3 "$SCRIPT_DIR/mkdt_table.py" "$DTBO" "$STAGING/dtbo.img"

# Banner shown by AnyKernel3 at the start of flashing in TWRP: the ASCII
# art from anykernel3/banner.txt plus the build info below it.
{
  cat anykernel3/banner.txt
  echo
  cat <<EOF
MIKASA kernel $KVER_RAW (Itel S23+ / S681LN, UMS9230)
Flashes: boot (kernel Image), vendor_boot (S681LN dtb), dtbo (S681LN overlay).
Modules are not included. Back up boot/vendor_boot/dtbo first. TWRP recommended.
EOF
} > "$STAGING/banner"

rm -f "$ZIP_NAME"
(cd "$STAGING" && zip -q -r "../$ZIP_NAME" .)
echo "created $ZIP_NAME (Image + S681LN dtb + dtbo)"
ls -lh "$ZIP_NAME"
