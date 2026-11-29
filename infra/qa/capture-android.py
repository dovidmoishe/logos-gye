"""Capture matching Logos guest screens from a fresh local debug install on an emulator."""
import argparse
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("emulator", help="adb emulator serial, for example emulator-5554")
parser.add_argument("output", type=Path)
args = parser.parse_args()
if not args.emulator.startswith("emulator-"):
    parser.error("Select a test emulator")
args.output.mkdir(parents=True, exist_ok=True)
adb = ["adb", "-s", args.emulator]
activity = "app.withlogos.mobile.local/app.withlogos.reader.ReaderActivity"
dump = "/data/local/tmp/logos-parity.xml"

def shell(*command):
    return subprocess.check_output(adb + ["shell", *command], text=True, timeout=30)

def find(label):
    shell("uiautomator", "dump", dump)
    root = ET.fromstring(shell("cat", dump))
    matches = [n for n in root.iter("node") if label in (n.get("text"), n.get("content-desc"))
               and n.get("enabled") == "true"]
    return next((n for n in matches if n.get("clickable") == "true"), matches[0] if matches else None)

def tap(label, scroll=False):
    if scroll:
        width, height = map(int, re.findall(r"(\d+)x(\d+)", shell("wm", "size"))[-1])
    for attempt in range(4):
        node = find(label)
        if node is not None:
            left, top, right, bottom = map(int, re.findall(r"\d+", node.get("bounds")))
            center = (top + bottom) // 2
            if not scroll or center < height * .84:
                shell("input", "tap", str((left + right) // 2), str(center))
                time.sleep(.5)
                return
        if scroll and attempt < 3:
            shell("input", "swipe", str(width // 2), str(3 * height // 4),
                  str(width // 2), str(height // 3), "350")
        time.sleep(.25)
    raise RuntimeError(f"Could not reach {label!r}. Start with a fresh Logos local debug install.")

def capture(screen):
    with (args.output / f"android-{screen}.png").open("wb") as output:
        subprocess.run(adb + ["exec-out", "screencap", "-p"], check=True, stdout=output)

shell("am", "start", "-W", "-n", activity)
if find("Continue") is None:
    raise RuntimeError("Use a fresh installation of app.withlogos.mobile.local at its introduction.")
capture("intro1")
tap("Continue")
capture("intro2")
tap("Continue")
capture("intro3")
tap("Finish introduction")
capture("email")
tap("Continue as guest")
tap("Read")
tap("•••")
tap("Offline Psalm 23")
capture("read")
tap("Read chapter")
capture("chapter")
tap("Home")
capture("home")
tap("Check in")
capture("check")
tap("Done")
tap("Settings")
capture("settings")
tap("Dark appearance")
tap("Done")
capture("dark-home")
tap("Read")
capture("dark-read")
tap("Home")
tap("Settings")
tap("Dark appearance")
tap("Done")
tap("Protection")
capture("protection")
tap("Accountability partner", scroll=True)
if find("Preview weekly report") is None:
    raise RuntimeError("Accountability screen did not open")
capture("partners")
tap("Preview weekly report")
capture("preview")
tap("Home")
