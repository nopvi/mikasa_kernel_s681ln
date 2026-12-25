# Mikasa kernel for itel S681LN

Linux kernel source for the itel S23 Plus (S681LN) and Unisoc UMS9230. The device configuration is `mikasa_defconfig` under `arch/arm64/configs`.

## Build

With an ARM64 kernel toolchain installed, configure and build the kernel:

```sh
make ARCH=arm64 mikasa_defconfig
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)"
```

The output image is written under `arch/arm64/boot`. Use the matching Android boot image layout and device tree when packaging it for the phone.

## Flashable ZIP (S681LN)

Back up **both `boot` and `vendor_boot`** for the target slot before flashing.
Use the inner `*-flashable.zip` from the `flashable-zip-MIKASA-…` Actions
artifact in recovery. Restoring the previous kernel also requires restoring
its matching `vendor_boot` backup.

The installer checks for `vendor_boot` header v4 before and after repacking.
It aborts before writing either partition if the version differs.
It repacks the device's `boot` with the new `Image` and updates
existing `lib/modules/*.ko` files in the vendor ramdisk using stripped,
signed modules from that build. It keeps the original `modules.load` and
`modules.dep`, skipping modules that introduce dependencies missing from
the board's load graph. A separate recovery fragment, `vendor_dlkm`, the
device tree and `dtbo` are left alone. A module loaded later from
`vendor_dlkm` can therefore still be the stock version.

The installer checks both images before writing. If no modules match, it
aborts. It reads both writes back and attempts to restore the original
images on a write failure. These checks cannot guarantee module ABI
compatibility or recover from a power loss.

## License

Linux kernel sources are covered by the GPL-2.0-only license, with exceptions and per-file terms noted in the source. See `COPYING` and file headers.
