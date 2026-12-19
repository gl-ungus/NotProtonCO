#!/usr/bin/env python3
# Takes the headers out of an installer package without unpacking the rest of it. The GStreamer
# development package is several gigabytes unpacked, and Wine needs a few hundred files of it.
#
#   pkg-headers.py <package> <destination> <component>...
import lzma
import pathlib
import struct
import subprocess
import sys
import tempfile


def payload(path):
    """The cpio archive inside a pbzx payload, in pieces."""
    with open(path, 'rb') as f:
        if f.read(4) != b'pbzx':
            raise SystemExit(f'{path} is not a pbzx payload')
        f.read(8)
        while head := f.read(16):
            size = struct.unpack('>QQ', head)[1]
            chunk = f.read(size)
            if len(chunk) != size:
                raise SystemExit(f'{path} is cut short')
            yield lzma.decompress(chunk) if chunk.startswith(b'\xfd7zXZ') else chunk


def main(package, destination, components):
    package, destination = pathlib.Path(package).resolve(), pathlib.Path(destination).resolve()
    with tempfile.TemporaryDirectory(dir=destination.parent) as scratch:
        for component in components:
            subprocess.run(['/usr/bin/xar', '-xf', package, f'{component}/Payload'], cwd=scratch, check=True)
            cpio = subprocess.Popen(
                ['/usr/bin/cpio', '-idm', '--quiet', '*.h'], cwd=destination, stdin=subprocess.PIPE)
            for chunk in payload(pathlib.Path(scratch, component, 'Payload')):
                cpio.stdin.write(chunk)
            cpio.stdin.close()
            if cpio.wait():
                raise SystemExit(f'cpio could not unpack {component}')


if __name__ == '__main__':
    if len(sys.argv) < 4:
        raise SystemExit('usage: pkg-headers.py <package> <destination> <component>...')
    main(sys.argv[1], sys.argv[2], sys.argv[3:])
