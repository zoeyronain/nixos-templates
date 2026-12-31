"""monitor-light COLOR [logo|number|power|all]: the lights on the back of the AW3426DW.

The monitor's USB light controller refuses everything on Linux. OpenRGB's message for the
AW3225QF is a plain DDC/CI message in a USB wrapper, and the monitor takes it over the
video cable as well.
"""
import fcntl, glob, os, sys, time

MODEL = b"AW3426DW"
ZONES = {"logo": 0x01, "number": 0x02, "power": 0x08, "all": 0x0B}
COLORS = {"off": "000000", "white": "ffffff", "red": "ff0000", "green": "00ff00", "blue": "0000ff",
          "purple": "8000ff", "pink": "ff40a0", "cyan": "00ffff", "yellow": "ffc000", "orange": "ff5000"}
I2C_SLAVE = 0x0703


def message(zone, rgb):
    body = bytes([0x51, 0x87, 0xD0, 0x04, zone, *rgb, 0x64])
    check = 0x6E
    for byte in body:
        check ^= byte
    return body + bytes([check])


def buses():
    """The graphics cards' buses that lead to the monitor (never the RAM's SMBus)."""
    for path in sorted(glob.glob("/sys/bus/i2c/devices/i2c-*")):
        with open(path + "/name") as f:
            if not f.read().startswith(("NVIDIA i2c adapter", "AMDGPU")):
                continue
        try:
            fd = os.open("/dev/" + os.path.basename(path), os.O_RDWR)
        except OSError:
            continue
        try:
            fcntl.ioctl(fd, I2C_SLAVE, 0x50)
            os.write(fd, b"\0")
            if MODEL in os.read(fd, 128):
                fcntl.ioctl(fd, I2C_SLAVE, 0x37)
                yield fd
        except OSError:
            pass
        os.close(fd)


def main():
    args = sys.argv[1:]
    zone = args[1] if len(args) > 1 else "all"
    color = COLORS.get(args[0].lower(), args[0].lstrip("#")) if args else ""
    try:
        rgb = bytes.fromhex(color)
    except ValueError:
        rgb = b""
    if len(args) > 2 or len(rgb) != 3 or zone not in ZONES:
        sys.exit(f"monitor-light COLOR [{'|'.join(ZONES)}]\nCOLOR: ff8800, or {', '.join(COLORS)}")
    for fd in buses():
        try:
            os.write(fd, message(ZONES[zone], rgb))
            time.sleep(0.06)  # the pause DDC/CI wants between messages
            return
        except OSError:
            continue
    sys.exit("The monitor did not answer on any video cable.")


if __name__ == "__main__":
    main()
