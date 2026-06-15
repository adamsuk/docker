#!/usr/bin/env python3
"""
Grab a snapshot from go2rtc while a P2P stream is active.
CRITICAL: Never writes the Frigate placeholder image.

Flow:
1. Poll go2rtc API until the stream has a real video source
2. Grab a frame directly from go2rtc RTSP using ffmpeg
3. Save to file

Usage: python3 grab_frigate_snap.py <camera_name> <output_path>
  camera_name: doorbell, driveway, garden
  output_path: /config/www/snapshots/frigate_doorbell.jpg

Returns:
  0 - Success
  2 - Failed to get stream active (timeout)
  3 - Failed to grab frame
"""

import sys
import json
import os
import subprocess
import time
import urllib.request
import urllib.error

FRIGATE_URL = "http://192.168.86.250:5000"
GO2RTC_API_URL = "http://192.168.86.250:1984"
GO2RTC_RTSP_URL = "rtsp://192.168.86.250:8554"

SERIALS = {
    "doorbell": "T8223510243342AA",
    "driveway": "T8B0051124294873",
    "garden": "T8134P2024410983",
}

PLACEHOLDER_SIZE = 51868
MIN_IMAGE_SIZE = 60000  # Above placeholder
MAX_WAIT_FOR_STREAM = 45
CHECK_INTERVAL = 3


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def is_stream_active_in_go2rtc(serial):
    """Check if go2rtc has an active video source (real producer, not dummy 65535)."""
    try:
        req = urllib.request.Request(f"{GO2RTC_API_URL}/api/streams")
        with urllib.request.urlopen(req, timeout=5) as resp:
            streams = json.loads(resp.read().decode())
        
        if serial not in streams:
            return False
        
        stream_info = streams[serial]
        producers = stream_info.get("producers", [])
        
        if not producers:
            return False
        
        real_producers = [p for p in producers if "65535" not in p.get("url", "")]
        if real_producers:
            log(f"  Stream active: {len(real_producers)} real producer(s)")
            return True
        
        return False
    except Exception as e:
        log(f"  Error checking go2rtc: {e}")
        return False


def grab_frame_via_rtsp(serial, output_path, timeout=15):
    """Grab a single frame from go2rtc RTSP using ffmpeg.
    Checks that the result is NOT a placeholder."""
    for src in [
        f"rtsp://127.0.0.1:8554/{serial}",
        f"{GO2RTC_RTSP_URL}/{serial}",
    ]:
        try:
            log(f"  ffmpeg from {src}")
            result = subprocess.run(
                ["ffmpeg", "-rtsp_transport", "tcp", "-i", src,
                 "-frames:v", "1", "-y", output_path,
                 "-loglevel", "error", "-stimeout", "5000000"],
                capture_output=True, text=True, timeout=timeout
            )
            if result.returncode == 0 and os.path.exists(output_path):
                size = os.path.getsize(output_path)
                if size > PLACEHOLDER_SIZE:
                    log(f"  Frame: {size} bytes")
                    return True
                elif size == PLACEHOLDER_SIZE:
                    log(f"  Got PLACEHOLDER ({size}B), deleting")
                    os.remove(output_path)
                else:
                    log(f"  Frame too small ({size}B)")
                    os.remove(output_path)
            else:
                log(f"  ffmpeg failed: {result.stderr.strip()[:100]}")
        except subprocess.TimeoutExpired:
            log(f"  ffmpeg timeout")
        except Exception as e:
            log(f"  ffmpeg error: {e}")
    return False


def main():
    if len(sys.argv) < 3:
        log(f"Usage: {sys.argv[0]} <camera_name> <output_path>")
        sys.exit(2)

    camera = sys.argv[1].lower()
    output_path = sys.argv[2]

    if camera not in SERIALS:
        log(f"Unknown camera: {camera}. Valid: {list(SERIALS.keys())}")
        sys.exit(2)

    serial = SERIALS[camera]
    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    # Preserve existing real image if we fail
    existing_real = False
    if os.path.exists(output_path) and os.path.getsize(output_path) > PLACEHOLDER_SIZE:
        existing_real = True

    log(f"=== Grab snapshot: {camera} ({serial}) ===")

    # Wait for stream to be active in go2rtc
    log("Waiting for active stream in go2rtc...")
    waited = 0
    stream_active = False
    while waited < MAX_WAIT_FOR_STREAM:
        if is_stream_active_in_go2rtc(serial):
            stream_active = True
            log(f"Stream active after {waited}s!")
            break
        time.sleep(CHECK_INTERVAL)
        waited += CHECK_INTERVAL

    if not stream_active:
        log(f"Stream not active within {MAX_WAIT_FOR_STREAM}s")
    else:
        time.sleep(2)  # Let stream stabilize

    # Grab frame
    grabbed = grab_frame_via_rtsp(serial, output_path)

    if grabbed:
        size = os.path.getsize(output_path)
        log(f"SUCCESS: {size} bytes -> {output_path}")
        sys.exit(0)
    else:
        # Try Frigate as last resort
        for url in [
            f"{FRIGATE_URL}/api/{camera}/latest.jpg",
        ]:
            try:
                log(f"  Frigate fallback: {url}")
                req = urllib.request.Request(url)
                with urllib.request.urlopen(req, timeout=10) as resp:
                    data = resp.read()
                    if len(data) > PLACEHOLDER_SIZE:
                        with open(output_path, "wb") as f:
                            f.write(data)
                        log(f"  Frigate fallback: {len(data)} bytes")
                        sys.exit(0)
            except Exception:
                pass

        if existing_real:
            log(f"Failed, but existing real image preserved")
        else:
            log(f"FAILED: No real image captured")
        sys.exit(3)


if __name__ == "__main__":
    main()
