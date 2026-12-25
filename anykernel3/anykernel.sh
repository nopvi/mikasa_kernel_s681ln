### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers (template: https://github.com/osm0sis/AnyKernel3)
## MIKASA kernel for Itel S23+ (S681LN) / Unisoc UMS9230 by anothernop

# global properties
properties() { '
kernel.string=MIKASA Kernel for Itel S23+ (S681LN) UMS9230 by anothernop
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=S681LN
device.name2=itel-S681LN
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

# Prepare vendor_boot first. do.modules stays off: the generic AK3 module
# installer targets mounted filesystems instead of the vendor ramdisk.
BLOCK=vendor_boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

. tools/vendor-modules.sh || abort "Cannot load vendor_boot installer."

payload="$AKHOME/vendor_modules"
[ -s "$AKHOME/Image" ] && [ -s "$payload/modules.list" ] || abort "Missing kernel or modules."
(cd "$payload" && sha256sum -c SHA256SUMS >/dev/null) || abort "Module checksum failed."

target_slot=$SLOT
vendor_block=$BLOCK
read_partition vendor_boot VNDRBOOT
patch_vendor_ramdisks
# Keep the kernel outside vendor_boot. Magiskboot preserves the original
# DTB, bootconfig and compression of each vendor ramdisk fragment.
cd "$SPLITIMG" || abort "Missing vendor_boot components."
magiskboot repack "$BOOTIMG" "$AKHOME/vendor-patched.img" || abort "Cannot repack vendor_boot."
cd "$AKHOME" || exit 1
check_image vendor-patched.img VNDRBOOT
mv "$BOOTIMG" vendor-original.img || abort "Cannot save original vendor_boot."

BLOCK=boot
reset_ak
read_partition boot 'ANDROID!'
[ -s "$SPLITIMG/kernel" ] || abort "No kernel found in boot."
[ -f "$SPLITIMG/ramdisk.cpio" ] || NO_MAGISK_CHECK=1
build_boot
check_image boot-new.img 'ANDROID!'

# Neither partition is written until both images have passed preflight.
blockdev --setrw "$vendor_block" && blockdev --setrw "$BLOCK" || abort "Partitions are read-only."
ui_print "Writing vendor_boot$target_slot..."
if ! write_checked vendor-patched.img "$vendor_block"; then
  restore_partition vendor-original.img "$vendor_block"
  abort "vendor_boot write failed. Boot was not changed."
fi
ui_print "Writing boot$target_slot..."
if ! write_checked boot-new.img "$BLOCK"; then
  restore_partition boot.img "$BLOCK"
  restore_partition vendor-original.img "$vendor_block"
  abort "Boot write failed. Check the restore messages before rebooting."
fi
ui_print "Verified boot and vendor_boot."
