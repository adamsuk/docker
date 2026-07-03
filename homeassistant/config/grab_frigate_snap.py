#!/usr/bin/env python3
"""Grab Frigate snapshot fast. No hanging. Exits in < 5 seconds."""
import sys, os, subprocess, urllib.request, json

SERIALS = {"doorbell":"T8223510243342AA","driveway":"T8B0051124294873","garden":"T8134P2024410983"}
PLACEHOLDER = 51868

def log(m): print(m, file=sys.stderr, flush=True)

def stream_active(serial):
    for url in ["http://127.0.0.1:1984/api/streams", "http://192.168.86.250:1984/api/streams"]:
        try:
            with urllib.request.urlopen(url, timeout=2) as r:
                streams = json.loads(r.read().decode())
                for p in streams.get(serial, {}).get("producers", []):
                    if "65535" not in p.get("url", ""):
                        return True
        except: pass
    return False

def grab_rtsp(serial, out):
    src = f"rtsp://127.0.0.1:8554/{serial}"
    try:
        r = subprocess.run(["ffmpeg", "-rtsp_transport", "tcp", "-stimeout", "3000000",
            "-i", src, "-frames:v", "1", "-y", out, "-loglevel", "error"],
            capture_output=True, text=True, timeout=5)
        if r.returncode == 0 and os.path.exists(out) and os.path.getsize(out) > PLACEHOLDER:
            log(f"RTSP: {os.path.getsize(out)}B")
            return True
        if os.path.exists(out): os.remove(out)
    except: pass
    return False

def grab_frigate_api(cam, out):
    for url in [f"http://192.168.86.250:5000/api/{cam}/latest.jpg",
                f"http://127.0.0.1:5000/api/{cam}/latest.jpg"]:
        try:
            with urllib.request.urlopen(url, timeout=3) as r:
                d = r.read()
                if len(d) > PLACEHOLDER:
                    open(out,"wb").write(d)
                    log(f"Frigate: {len(d)}B")
                    return True
        except: pass
    return False

def main():
    camera = sys.argv[1].lower(); output = sys.argv[2]
    serial = SERIALS.get(camera)
    if not serial: log(f"Unknown: {camera}"); sys.exit(2)
    os.makedirs(os.path.dirname(output), exist_ok=True)
    log(f"=== Grab: {camera} ===")
    if stream_active(serial) and grab_rtsp(serial, output): sys.exit(0)
    if grab_frigate_api(camera, output): sys.exit(0)
    if grab_rtsp(serial, output): sys.exit(0)
    log("FAILED"); sys.exit(3)

if __name__ == "__main__":
    main()
