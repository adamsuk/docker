#!/usr/bin/env python3
"""Grab a frame from go2rtc RTSP while P2P is active.
Called by automations after P2P stream is started.

1. Immediately try ffmpeg from go2rtc RTSP
2. If no frame, poll go2rtc API for active stream (up to 30s)
3. Fall back to Frigate API

Returns 0 on success, 3 on failure.
"""

import sys, json, os, subprocess, time, urllib.request

FRIGATE_URL = "http://192.168.86.250:5000"
GO2RTC_API_URL = "http://192.168.86.250:1984"
GO2RTC_RTSP = "rtsp://127.0.0.1:8554"

SERIALS = {
    "doorbell": "T8223510243342AA",
    "driveway": "T8B0051124294873",
    "garden": "T8134P2024410983",
}

PLACEHOLDER = 51868  # Frigate's "no stream" image size


def log(m):
    print(m, file=sys.stderr, flush=True)


def grab_rtsp(serial, out, timeout=10):
    """Grab a single frame from go2rtc RTSP."""
    for src in [f"{GO2RTC_RTSP}/{serial}", f"rtsp://192.168.86.250:8554/{serial}"]:
        try:
            r = subprocess.run(["ffmpeg", "-rtsp_transport", "tcp", "-i", src,
                                "-frames:v", "1", "-y", out, "-loglevel", "error",
                                "-stimeout", str(timeout * 1000000)],
                               capture_output=True, text=True, timeout=timeout + 2)
            if r.returncode == 0 and os.path.exists(out):
                sz = os.path.getsize(out)
                if sz > PLACEHOLDER:
                    log(f"  RTSP grab: {sz}B from {src}")
                    return True
                log(f"  Placeholder ({sz}B)")
                os.remove(out)
        except Exception as e:
            log(f"  ffmpeg error: {e}")
    return False


def go2rtc_has_stream(serial):
    """Check if go2rtc has a real video source."""
    try:
        req = urllib.request.Request(f"{GO2RTC_API_URL}/api/streams")
        with urllib.request.urlopen(req, timeout=5) as resp:
            streams = json.loads(resp.read().decode())
        info = streams.get(serial, {})
        producers = info.get("producers", [])
        for p in producers:
            if "65535" not in p.get("url", ""):
                return True
    except:
        pass
    return False


def frigate_fallback(cam, out):
    """Try Frigate API as last resort."""
    try:
        for url in [f"{FRIGATE_URL}/api/{cam}/latest.jpg",
                    f"{FRIGATE_URL}/api/{cam}/snapshot.jpg"]:
            log(f"  Frigate fallback: {url}")
            req = urllib.request.Request(url)
            with urllib.request.urlopen(req, timeout=10) as resp:
                data = resp.read()
                if len(data) > PLACEHOLDER:
                    open(out, "wb").write(data)
                    log(f"  Frigate: {len(data)}B")
                    return True
    except:
        pass
    return False


def main():
    if len(sys.argv) < 3:
        log(f"Usage: {sys.argv[0]} <camera> <output>")
        sys.exit(2)

    camera = sys.argv[1].lower()
    output = sys.argv[2]
    serial = SERIALS.get(camera)

    if not serial:
        log(f"Unknown camera: {camera}")
        sys.exit(2)

    os.makedirs(os.path.dirname(output), exist_ok=True)
    log(f"=== Grab: {camera} ({serial}) ===")

    # Step 1: Try RTSP immediately (P2P should be active)
    if grab_rtsp(serial, output):
        log(f"SUCCESS: {os.path.getsize(output)}B")
        sys.exit(0)

    # Step 2: Poll go2rtc for up to 30s
    log("Waiting for stream in go2rtc...")
    for i in range(10):
        if go2rtc_has_stream(serial):
            log(f"  Stream active at {i*3}s")
            time.sleep(2)
            if grab_rtsp(serial, output):
                log(f"SUCCESS: {os.path.getsize(output)}B")
                sys.exit(0)
            break
        time.sleep(3)

    # Step 3: Frigate fallback
    if frigate_fallback(camera, output):
        log(f"SUCCESS (fallback): {os.path.getsize(output)}B")
        sys.exit(0)

    log("FAILED: No image captured")
    sys.exit(3)


if __name__ == "__main__":
    main()
