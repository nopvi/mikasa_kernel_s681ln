# Mikasa kernel for itel S681LN

Linux kernel source for the itel S23 Plus (S681LN) and Unisoc UMS9230. The device configuration is `mikasa_defconfig` under `arch/arm64/configs`.

## Build

With an ARM64 kernel toolchain installed, configure and build the kernel:

```sh
make ARCH=arm64 mikasa_defconfig
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j"$(nproc)"
```

The output image is written under `arch/arm64/boot`. Use the matching Android boot image layout and device tree when packaging it for the phone.

## License

Linux kernel sources are covered by the GPL-2.0-only license, with exceptions and per-file terms noted in the source. See `COPYING` and file headers.
