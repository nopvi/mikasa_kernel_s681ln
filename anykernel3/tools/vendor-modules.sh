# S681LN installer helpers. Sourced by AnyKernel3's BusyBox ash.
read_partition() {
  local size
  [ "$SLOT" = "$target_slot" ] && [ "${BLOCK##*/}" = "$1$target_slot" ] ||
    abort "Unexpected partition or slot: $BLOCK"
  size=$(blockdev --getsize64 "$BLOCK") || abort "Cannot get size of $BLOCK."
  split_boot
  check_image "$BOOTIMG" "$2" "$size"
}

check_image() {
  # The bundled magiskboot pads repacked images to the original size.
  local expected_size="${3-$(wc -c < "$BOOTIMG")}"
  [ -s "$1" ] && [ "$(head -c 8 "$1")" = "$2" ] &&
    [ "$(wc -c < "$1")" -eq "$expected_size" ] ||
    abort "Invalid size or header for $1. No partitions written."
  if [ "$2" = VNDRBOOT ]; then
    # The little-endian header_version follows the 8-byte vendor magic.
    [ "$(od -An -tu4 -j8 -N4 "$1")" -eq 4 ] ||
      abort "S681LN requires vendor_boot header v4. No partitions written."
  fi
}

write_checked() {
  dd if="$1" of="$2" bs=1048576 conv=fsync && cmp -s "$1" "$2"
}

restore_partition() {
  if write_checked "$1" "$2"; then
    ui_print "Restored $2."
  else
    ui_print "RESTORE FAILED: $2. Restore your backup before rebooting!"
  fi
}

# Use the installed Android dependency graph as a whitelist. Never install
# alternative board drivers, change modules.load, or introduce a dependency
# the device's modprobe does not already load for this module.
select_modules() {
  awk -v logfile="$AKHOME/kept-modules" '
    function base(s) { sub(/^.*\//, "", s); return s }
    function canonical(s) { sub(/\.ko$/, "", s); gsub(/-/, "_", s); return s }
    FILENAME == ARGV[1] {
      if ($1 ~ /^-/ && $NF ~ /^lib\/modules\/[a-zA-Z0-9_+-]+\.ko$/)
        present[base($NF)] = 1
      next
    }
    FILENAME == ARGV[2] {
      mod = base($1); sub(/:$/, "", mod)
      known[mod] = 1
      for (i = 2; i <= NF; i++) {
        dep = base($i)
        if (dep in present) allowed[mod ":" canonical(dep)] = 1
      }
      next
    }
    ($1 in present) && ($1 in known) {
      for (i = 2; i <= NF; i++) {
        if (!allowed[$1 ":" canonical($i)]) {
          print "Keeping stock " $1 ": needs " $i >> logfile
          next
        }
      }
      print $1
    }
  ' "$AKHOME/ramdisk.list" "$AKHOME/stock.dep" "$payload/modules.list" > "$AKHOME/selected" ||
    abort "Cannot match vendor_boot modules."
}

patch_vendor_ramdisks() {
  local archive fragment ko total=0
  # A v4 vendor ramdisk can be split into platform, recovery and DLKM
  # fragments. Edit only existing files inside the CPIO.
  for archive in "$SPLITIMG/ramdisk.cpio" "$SPLITIMG"/vendor_ramdisk/*.cpio; do
    [ -s "$archive" ] || continue
    fragment=${archive##*/}
    fragment=${fragment%.cpio}
    case "$archive" in
      */vendor_ramdisk/*)
        [ "$fragment" = recovery ] && continue
        [ "$fragment" = ramdisk ] && fragment=''
        grep -Fq "name=[$fragment] type=[recovery]" "$SPLITIMG/infotmp" && continue
        ;;
    esac
    magiskboot cpio "$archive" 'exists lib/modules/modules.dep' || continue
    magiskboot cpio "$archive" 'ls -r' > "$AKHOME/ramdisk.list" || abort "Cannot list $archive."
    magiskboot cpio "$archive" "extract lib/modules/modules.dep $AKHOME/stock.dep" ||
      abort "Cannot read modules.dep."
    select_modules
    set --
    while IFS= read -r ko; do
      [ -s "$payload/$ko" ] || abort "Missing module: $ko"
      set -- "$@" "add 0644 lib/modules/$ko $payload/$ko"
    done < "$AKHOME/selected"
    [ "$#" -gt 0 ] || continue
    ui_print "Updating $# modules in ${archive##*/}..."
    magiskboot cpio "$archive" "$@" || abort "Cannot update $archive."
    total=$((total + $#))
  done
  [ ! -f "$AKHOME/kept-modules" ] || cat "$AKHOME/kept-modules" >&2
  [ "$total" -gt 0 ] || abort "No matching vendor_boot modules. No partitions written."
}
