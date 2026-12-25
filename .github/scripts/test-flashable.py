#!/usr/bin/env python3
"""Exercise the packaged AK3 installer on regular files, never block devices."""

import gzip
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import zipfile


def aligned(data):
    return data + bytes(-len(data) % 4096)


def cpio(root, files):
    root.mkdir()
    for name, content in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
    names = ''.join(f'{p.relative_to(root)}\n' for p in sorted(root.rglob('*')))
    return subprocess.check_output(['cpio', '-o', '-H', 'newc'], cwd=root, input=names.encode())


def vendor_image(version, modules, init):
    # Android vendor header v3 or v4 with separate platform, recovery and DLKM.
    dtb = b'original device tree'
    config = b'androidboot.test=1\n'
    table = b''
    ramdisk = gzip.compress(modules)
    if version == 4:
        ramdisk = b''
        for name, kind, content in [(b'', 1, init), (b'recovery', 2, modules), (b'dlkm', 3, modules)]:
            data = subprocess.check_output(['lz4', '-l', '-c'], input=content)
            table += struct.pack('<3I32s64x', len(data), len(ramdisk), kind, name)
            ramdisk += data
    header = struct.pack('<8s5I2048xI16xIIQ', b'VNDRBOOT', version, 4096, 0, 0,
                         len(ramdisk), 0, 2128 if table else 2112, len(dtb), 0)
    if table:
        header += struct.pack('<4I', len(table), 3, 108, len(config))
    return aligned(header) + aligned(ramdisk) + aligned(dtb) + aligned(table) + (aligned(config) if table else b'')


# Replace only partition discovery and block-device operations in the test
# copy. Run the same ARM magiskboot, shell, awk and dd binaries as recovery.
MOCK = r'''
setup_ak() {
  cd "$AKHOME" || exit 1
  SLOT=_a
  BLOCK="$AKHOME/parts/$BLOCK$SLOT"
}
blockdev() {
  [ -f "$2" ] || return 1
  case "$1" in
    --getsize64) wc -c < "$2" ;;
    --setrw) return 0 ;;
    *) return 1 ;;
  esac
}
magiskboot() { qemu-arm "$BIN/magiskboot" "$@"; }
awk() { qemu-arm "$BIN/busybox" awk "$@"; }
dd() {
  case "$2" in
    of="$AKHOME"/parts/*) echo "$1" >> "$AKHOME/writes" ;;
    of="$BOOTIMG") ;;
    *) exit 1 ;;
  esac
  qemu-arm "$BIN/busybox" dd "$@" || return 1
  [ "$1" != if=boot-new.img ] || [ ! -f "$AKHOME/fail-write" ]
}
setup_ak
'''


def check(package, version, failure=None):
    print(f'Checking vendor_boot v{version}: {failure or "normal install"}', flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        package.extractall(root)
        tools = root / 'tools'
        for tool in ('busybox', 'magiskboot'):
            (tools / tool).chmod(0o755)
        core = tools / 'ak3-core.sh'
        original = core.read_text().rstrip()
        assert original.endswith('setup_ak;')
        core.write_text(original.removesuffix('setup_ak;') + MOCK)
        parts = root / 'parts'
        parts.mkdir()
        boot, vendor = parts / 'boot_a', parts / 'vendor_boot_a'
        init = cpio(root / 'platform', {'init.test': b'preserve me'})
        stock = {
            'lib/modules/modules.load': b'zram.ko\nvendor.ko\n',
            'lib/modules/modules.dep': (b'/lib/modules/zram.ko: /lib/modules/zsmalloc.ko\n'
                                        b'/lib/modules/zsmalloc.ko:\n/lib/modules/vendor.ko:\n'),
            'lib/modules/zram.ko': b'old zram',
            'lib/modules/zsmalloc.ko': b'old zsmalloc',
            'lib/modules/vendor.ko': b'board driver',
        }
        if failure == 'missing dependency':
            del stock['lib/modules/zsmalloc.ko']
        modules = cpio(root / 'stock', stock)
        original_vendor = vendor_image(version, modules, init)
        if failure != 'too large':
            original_vendor = original_vendor.ljust(4 << 20, b'\0')
        vendor.write_bytes(original_vendor)
        header = struct.pack('<8s4I16xI', b'ANDROID!', 4096, len(init), 0,
                             1584 if version == 4 else 1580, version)
        original_boot = (aligned(header) + b'K' * 4096 + aligned(init)).ljust(64 << 20, b'\0')
        boot.write_bytes(original_boot)
        if failure == 'boot write':
            (root / 'fail-write').touch()
        result = subprocess.run(['qemu-arm', tools / 'busybox', 'ash', 'anykernel.sh', '1'], cwd=root)
        if failure:
            assert result.returncode != 0
            assert boot.read_bytes() == original_boot and vendor.read_bytes() == original_vendor
            assert (root / 'writes').exists() == (failure == 'boot write')
            return
        result.check_returncode()
        image = (root / 'Image').read_bytes()
        assert boot.read_bytes()[4096:4096 + len(image)] == image
        dest = root / 'verify'
        dest.mkdir()
        result = subprocess.run(['qemu-arm', tools / 'magiskboot', 'unpack', vendor], cwd=dest)
        assert result.returncode in (0, 3)
        assert (dest / 'dtb').read_bytes() == b'original device tree'
        archive = dest / 'ramdisk.cpio'
        if version == 4:
            fragments = dest / 'vendor_ramdisk'
            assert (fragments / 'ramdisk.cpio').read_bytes() == init
            assert (fragments / 'recovery.cpio').read_bytes() == modules
            assert b'androidboot.test=1\n' in vendor.read_bytes()
            archive = fragments / 'dlkm.cpio'
        subprocess.run(['cpio', '-id', '-F', archive], cwd=dest, check=True)
        for name in ('zram.ko', 'zsmalloc.ko'):
            stock['lib/modules/' + name] = (root / 'vendor_modules' / name).read_bytes()
        assert {str(p.relative_to(dest)): p.read_bytes() for p in (dest / 'lib/modules').iterdir()} == stock


with zipfile.ZipFile(sys.argv[1]) as package:
    assert not any(n.endswith(('.dtb', '.dtbo', '.img', '.pem')) for n in package.namelist())
    check(package, 3)
    check(package, 4)
    check(package, 4, 'missing dependency')
    check(package, 3, 'too large')
    check(package, 4, 'boot write')
