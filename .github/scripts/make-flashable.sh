#!/bin/bash
# Package the Image and Kbuild's stripped, signed modules for AnyKernel3.
set -euo pipefail

KVER_RAW="${1:?usage: make-flashable.sh <kernelrelease> <outdir> <modlib>}"
OUTDIR="${2:?missing kernel output directory}"
MODLIB="${3:?missing Kbuild module staging directory}"
KVER_ZIP="$(printf '%s' "$KVER_RAW" | tr '/' '-')"
ZIP_NAME="MIKASA-Ums9230-S681LN-Kernel-${KVER_ZIP}-flashable.zip"
STAGING="flashable-staging"

IMAGE="$OUTDIR/arch/arm64/boot/Image"
die() { echo "error: $*" >&2; exit 1; }
[[ -s "$IMAGE" ]] || die "missing $IMAGE"
[[ -s "$MODLIB/modules.order" ]] || die "empty module list"

# kmod 29 can return metadata for a host built-in (e.g. zsmalloc) even
# with an explicit .ko path. Keep its module lookup inside the staging tree.
module_field() { modinfo -b "$MODLIB" -F "$1" "$2"; }

rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -a anykernel3/. "$STAGING/"
# AK3's generic modules/ installer writes to mounted filesystems. Keep the
# payload separate so it can only be used by the vendor_boot installer.
rm -rf "$STAGING/modules"
cp "$IMAGE" "$STAGING/Image"
payload="$STAGING/vendor_modules"
mkdir "$payload"
while IFS= read -r path; do
  ko="$MODLIB/$path"
  name="${path##*/}"
  [[ -s "$ko" && "$name" =~ ^[[:alnum:]_+-]+\.ko$ ]] || die "invalid module: $path"
  [[ ! -e "$payload/$name" ]] || die "duplicate module name: $name"
  vermagic=$(module_field vermagic "$ko")
  [[ -n "$vermagic" ]] || die "missing vermagic: $name"
  [[ $vermagic == "$KVER_RAW "* ]] ||
    die "release mismatch: $name (expected '$KVER_RAW', got '${vermagic%% *}')"
  [[ -n $(module_field sig_id "$ko") ]] || die "unsigned module: $name"
  deps=$(module_field depends "$ko")
  printf '%s %s\n' "$name" "${deps//,/ }" >> "$payload/modules.list"
  cp "$ko" "$payload/$name"
done < "$MODLIB/modules.order"
[[ -s "$payload/modules.list" ]] || die "no modules staged"
count=$(wc -l < "$payload/modules.list")
(cd "$payload" && sha256sum modules.list *.ko > SHA256SUMS)

# Banner shown by AnyKernel3 at the start of flashing in TWRP: the ASCII
# art from anykernel3/banner.txt plus the build info below it.
{
  cat anykernel3/banner.txt
  echo
  cat <<EOF
MIKASA kernel $KVER_RAW (Itel S23+ / S681LN, UMS9230)
Flashes boot (Image) and updates matching modules in vendor_boot.
$count signed modules supplied. Keeps vendor_dlkm, DTB and DTBO intact.
Back up both boot and vendor_boot before flashing.
EOF
} > "$STAGING/banner"

rm -f "$ZIP_NAME"
(cd "$STAGING" && zip -q -r "../$ZIP_NAME" .)
echo "created $ZIP_NAME (Image + $count vendor_boot module candidates)"
ls -lh "$ZIP_NAME"
