"""Debounce the left button of a worn mouse switch.

Grabs the real mouse and re-emits it as "G903 Debounced". A left release is
held back for HOLD seconds: if the button is pressed again within that time it
was contact bounce, so both events are dropped and the button stays down. This
covers phantom double clicks as well as drags that let go on their own.
"""
import select
import sys
import time

from evdev import InputDevice, UInput, ecodes

HOLD = 0.040  # seconds; raise if bounces still get through (check with evtest)


def main(path):
    dev = InputDevice(path)
    ui = UInput.from_device(dev, name="G903 Debounced")
    dev.grab()
    release_at = None  # when to send the held-back release

    def send_release():
        ui.write(ecodes.EV_KEY, ecodes.BTN_LEFT, 0)
        ui.syn()

    while True:
        timeout = None
        if release_at is not None:
            timeout = max(0, release_at - time.monotonic())

        if not select.select([dev.fd], [], [], timeout)[0]:
            send_release()
            release_at = None
            continue

        for ev in dev.read():
            if ev.type == ecodes.EV_KEY and ev.code == ecodes.BTN_LEFT:
                if ev.value == 0:
                    release_at = time.monotonic() + HOLD
                    continue
                if release_at is not None:
                    bounce = time.monotonic() < release_at
                    release_at = None
                    if bounce:
                        continue
                    send_release()
            ui.write_event(ev)

        # Steady mouse movement keeps select() from timing out.
        if release_at is not None and time.monotonic() >= release_at:
            send_release()
            release_at = None


main(sys.argv[1])
