#!/usr/bin/env python3
"""Save Eufy camera snapshot - fallback method using Frigate API.
Not used by automations (they use camera.snapshot directly).
Kept for manual testing / CLI use.

Usage: python3 save_eufy_snap.py <camera_name> <output_path>
"""

import sys, os, subprocess, urllib.request

SERIALS = {
    "doorbell": "T8223510243342AA",
    "driveway": "T8B0051124294873",
    "garden": "T8134P2024410983",
}
PLACEHOLDER = 51868
MIN_SIZE = 60000


def log(m):
    print(m, file=sys.stderr, flush=True)


def main():
    if len(sys.argv) < 3:
        log(f"Usage: {sys.argv[0]} <camera> <output>")
        sys.exit(2)

    camera = sys.argv[1].lower()
    output = sys.argv[2]
    serial = SERIALS.get(camera)
    if not serial:
        log(f"Unknown: {camera}")
        sys.exit(2)

    os.makedirs(os.path.dirname(output), exist_ok=True)
    log(f"=== Save: {camera} ===")

    # Method 1: Try go2rtc RTSP
    for src in [f"rtsp://127.0.0.1:8554/{serial}"]:
        try:
            r = subprocess.run(["ffmpeg", "-rtsp_transport", "tcp", "-i", src,
                               "-frames:v", "1", "-y", output, "-loglevel", "error",
                               "-stimeout", "10000000"],
                              capture_output=True, text=True, timeout=12)
            if r.returncode == 0 and os.path.exists(output):
                sz = os.path.getsize(output)
                if sz > PLACEHOLDER:
                    log(f"RTSP: {sz}B")
                    sys.exit(0)
                os.remove(output)
        except:
            pass

    # Method 2: Frigate API
    for url in [f"http://192.168.86.250:5000/api/{camera}/latest.jpg"]:
        try:
            with urllib.request.urlopen(url, timeout=10) as r:
                data = r.read()
                if len(data) > MIN_SIZE:
                    open(output, "wb").write(data)
                    log(f"Frigate: {len(data)}B")
                    sys.exit(0)
        except:
            pass

    log("FAILED")
    sys.exit(2)


if __name__ == "__main__":
    main()
