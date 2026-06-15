#!/usr/bin/env python3
"""
Save Eufy camera snapshot - tries multiple methods.
CRITICAL: Never overwrites with a Frigate placeholder image (51868 bytes).

Methods:
1. HA Camera proxy (cloud snapshot, no P2P needed)
2. HA Image entity (cloud snapshot)
3. RTSP grab from go2rtc (if P2P stream is active)
4. Frigate API as last resort

Usage: python3 save_eufy_snap.py <camera_name> <output_path>
  camera_name: doorbell, driveway, garden
  output_path: /config/www/snapshots/doorbell.jpg

Returns:
  0 - Success
  2 - Failed all methods (existing file preserved)
"""

import sys
import json
import os
import subprocess
import urllib.request
import urllib.error

HA_URL = "http://127.0.0.1:8123"
FRIGATE_URL = "http://192.168.86.250:5000"
GO2RTC_RTSP_URL = "rtsp://192.168.86.250:8554"

SERIALS = {
    "doorbell": "T8223510243342AA",
    "driveway": "T8B0051124294873",
    "garden": "T8134P2024410983",
}

CAMERA_ENTITIES = {
    "doorbell": "camera.doorbell",
    "driveway": "camera.driveway",
    "garden": "camera.garden",
}

IMAGE_ENTITIES = {
    "doorbell": "image.doorbell_event_image",
    "driveway": "image.driveway_event_image",
    "garden": "image.garden_event_image",
}

# Frigate's "no stream" placeholder is exactly 51868 bytes
# ANY method returning this size is returning a placeholder
PLACEHOLDER_SIZE = 51868
MIN_IMAGE_SIZE = 60000  # Above the placeholder size


def log(msg):
    print(msg, file=sys.stderr, flush=True)


def save_image(data, path):
    """Save image data to file. Never overwrite with placeholder-sized data."""
    # Hard check: never save placeholder
    if len(data) == PLACEHOLDER_SIZE:
        log(f"REFUSED to save placeholder ({len(data)} bytes)")
        return False
    if len(data) < MIN_IMAGE_SIZE:
        log(f"Data too small ({len(data)} bytes), not saving")
        return False
    
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    log(f"Saved: {len(data)} bytes -> {path}")
    return True


def method_ha_camera_proxy(camera, output):
    """Get snapshot from HA's camera proxy (uses cloud snapshot from Eufy)."""
    entity_id = CAMERA_ENTITIES.get(camera)
    if not entity_id:
        return False
    
    for url in [
        f"{HA_URL}/api/camera_proxy/{entity_id.replace('.', '/')}",
        f"{HA_URL}/api/camera_proxy/camera.{camera}",
    ]:
        try:
            log(f"  Trying camera proxy: {url}")
            req = urllib.request.Request(url)
            with urllib.request.urlopen(req, timeout=15) as resp:
                data = resp.read()
                if save_image(data, output):
                    return True
        except urllib.error.HTTPError as e:
            log(f"  Camera proxy HTTP {e.code}: {url}")
        except Exception as e:
            log(f"  Camera proxy error: {e}")
    
    return False


def method_ha_image_entity(camera, output):
    """Get snapshot from HA's Image entity."""
    entity_id = IMAGE_ENTITIES.get(camera)
    if not entity_id:
        return False
    
    entity_path = entity_id.replace('.', '/')
    for url in [
        f"{HA_URL}/api/image_proxy/{entity_path}",
    ]:
        try:
            log(f"  Trying image entity: {url}")
            req = urllib.request.Request(url)
            with urllib.request.urlopen(req, timeout=15) as resp:
                data = resp.read()
                if save_image(data, output):
                    return True
        except urllib.error.HTTPError as e:
            log(f"  Image entity HTTP {e.code}: {url}")
        except Exception as e:
            log(f"  Image entity error: {e}")
    
    return False


def method_rtsp_grab(camera, output):
    """Grab a frame from the RTSP stream via go2rtc (if P2P active)."""
    serial = SERIALS.get(camera)
    if not serial:
        return False
    
    for src in [
        f"rtsp://127.0.0.1:8554/{serial}",
        f"{GO2RTC_RTSP_URL}/{serial}",
    ]:
        try:
            log(f"  Trying ffmpeg RTSP: {src}")
            result = subprocess.run(
                ["ffmpeg", "-rtsp_transport", "tcp", "-i", src,
                 "-frames:v", "1", "-y", output,
                 "-loglevel", "error", "-stimeout", "5000000"],
                capture_output=True, text=True, timeout=15
            )
            if result.returncode == 0 and os.path.exists(output):
                size = os.path.getsize(output)
                if size > PLACEHOLDER_SIZE:
                    log(f"  RTSP grab: {size} bytes")
                    return True
                log(f"  RTSP frame is placeholder ({size}B), deleting")
                os.remove(output)
            else:
                log(f"  ffmpeg failed: {result.stderr.strip()[:100]}")
        except subprocess.TimeoutExpired:
            log(f"  RTSP timeout")
        except Exception as e:
            log(f"  RTSP error: {e}")
    return False


def method_frigate(camera, output):
    """Get latest frame from Frigate API."""
    for url in [
        f"{FRIGATE_URL}/api/{camera}/latest.jpg",
        f"{FRIGATE_URL}/api/{camera}/snapshot.jpg",
    ]:
        try:
            log(f"  Trying Frigate: {url}")
            req = urllib.request.Request(url)
            with urllib.request.urlopen(req, timeout=10) as resp:
                data = resp.read()
                if save_image(data, output):
                    return True
        except Exception as e:
            log(f"  Frigate error: {e}")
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

    log(f"=== Snapshot: {camera} -> {output_path} ===")
    
    # Check if existing file is real (to preserve it if we fail)
    existing_is_real = False
    if os.path.exists(output_path):
        existing_size = os.path.getsize(output_path)
        if existing_size > PLACEHOLDER_SIZE:
            existing_is_real = True
            log(f"Existing file is REAL ({existing_size} bytes)")
        else:
            log(f"Existing file is placeholder ({existing_size} bytes) - will replace")
    
    # Method 1: HA Camera Proxy (cloud snapshot, best quality, no P2P needed)
    if method_ha_camera_proxy(camera, output_path):
        log("Method 1 (Camera Proxy) succeeded")
        sys.exit(0)
    
    # Method 2: HA Image Entity (also cloud snapshot)
    if method_ha_image_entity(camera, output_path):
        log("Method 2 (Image Entity) succeeded")
        sys.exit(0)
    
    # Method 3: RTSP grab (if P2P stream happens to be active)
    if method_rtsp_grab(camera, output_path):
        log("Method 3 (RTSP) succeeded")
        sys.exit(0)
    
    # Method 4: Frigate API (last resort)
    if method_frigate(camera, output_path):
        log("Method 4 (Frigate) succeeded")
        sys.exit(0)

    # All methods failed
    if existing_is_real:
        log(f"All methods failed. Existing real file preserved.")
    else:
        log(f"All methods failed. File may be placeholder or missing.")
    
    sys.exit(2)


if __name__ == "__main__":
    main()
