#!/usr/bin/env python3
"""Extract an AMD iGPU's VBIOS from the host's ACPI VFCT table, for a VM.

An APU's graphics has no option ROM of its own: the firmware publishes the VBIOS in the
VFCT ACPI table, which amdgpu reads first. A VM doesn't get that table, and handing QEMU
the image as `romfile=` isn't enough under SeaBIOS: the guest kernel reads the shadow
copy at 0xc0000 instead, which is SeaBIOS's own VGA BIOS. So this writes two files:

  vbios-<vid>-<did>.rom            the raw image (for vfio-pci romfile=)
  vfct-<vid>-<did>-guest.bin       a VFCT table holding only that image, re-addressed to
                                   the device's address in the guest (-acpitable file=)

  sudo python3 -I scripts/extract-igpu-vbios.py 1002:13c0 /var/lib/incus-desktop [--guest-addr 00:06.0]

The guest address must match the vfio-pci device's bus/addr in hosts/incus/desktop.nix.

Layout (same walk as Linux's amdgpu_acpi_vfct_bios()): 36-byte ACPI header (checksum
byte at 9), 16-byte UUID, u32 VBIOSImageOffset at 52, u32 Lib1ImageOffset at 56,
4 reserved u32 (76 bytes in all); then a chain of image headers
{u32 bus, dev, fn; u16 vendor, device, ssvid, ssid; u32 revision, length} each
followed by `length` bytes of image.
"""
import argparse
import os
import struct
import sys

VFCT = "/sys/firmware/acpi/tables/VFCT"
HDR = struct.Struct("<IIIHHHHII")
TABLE_HEAD = 76  # ACPI header + UUID + 2 offsets + 4 reserved


def write(path: str, data: bytes) -> None:
    with open(path, "wb") as f:
        f.write(data)
    os.chmod(path, 0o644)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("id", help="vendor:device, e.g. 1002:13c0")
    ap.add_argument("outdir")
    ap.add_argument("--guest-addr", default="00:06.0", help="bus:dev.fn in the guest (default 00:06.0)")
    a = ap.parse_args()

    want_vendor, want_device = (int(x, 16) for x in a.id.split(":"))
    gbus, rest = a.guest_addr.split(":")
    gdev, gfn = rest.split(".")
    gbus, gdev, gfn = int(gbus, 16), int(gdev, 16), int(gfn)

    with open(VFCT, "rb") as f:
        tbl = f.read()
    if tbl[:4] != b"VFCT":
        sys.exit(f"{VFCT}: not a VFCT table")

    offset = struct.unpack_from("<I", tbl, 52)[0]
    found = []
    while offset + HDR.size <= len(tbl):
        bus, dev, fn, vendor, device, ssvid, ssid, rev, length = HDR.unpack_from(tbl, offset)
        image = tbl[offset + HDR.size : offset + HDR.size + length]
        found.append(f"{bus:02x}:{dev:02x}.{fn} {vendor:04x}:{device:04x} {length} bytes")
        if length == 0 or len(image) != length:
            break
        if (vendor, device) == (want_vendor, want_device):
            if image[:2] != b"\x55\xaa":
                sys.exit("image found but it has no 55AA option-ROM signature")
            os.makedirs(a.outdir, exist_ok=True)
            name = f"{vendor:04x}-{device:04x}"

            rom = os.path.join(a.outdir, f"vbios-{name}.rom")
            write(rom, image)
            print(f"wrote {rom}: {length} bytes from host {bus:02x}:{dev:02x}.{fn}")

            # Guest table: original header + UUID, image right after the 76-byte head,
            # no Lib1 image, new address, new length and checksum.
            head = bytearray(tbl[:TABLE_HEAD])
            struct.pack_into("<II", head, 52, TABLE_HEAD, 0)
            body = HDR.pack(gbus, gdev, gfn, vendor, device, ssvid, ssid, rev, length) + image
            out = bytearray(head + body)
            struct.pack_into("<I", out, 4, len(out))
            out[9] = 0
            out[9] = (-sum(out)) & 0xFF
            assert sum(out) & 0xFF == 0
            vfct = os.path.join(a.outdir, f"vfct-{name}-guest.bin")
            write(vfct, bytes(out))
            print(f"wrote {vfct}: {len(out)} bytes, image at guest {gbus:02x}:{gdev:02x}.{gfn}")
            return
        offset += HDR.size + length

    sys.exit(f"no image for {a.id} in VFCT; images: {', '.join(found) or 'none'}")


if __name__ == "__main__":
    main()
