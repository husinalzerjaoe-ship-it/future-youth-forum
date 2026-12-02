#!/usr/bin/env python3
"""Add optional Android TV / Google TV launcher support to the generated Flutter app."""
from pathlib import Path
import xml.etree.ElementTree as ET

manifest = Path("android/app/src/main/AndroidManifest.xml")
if not manifest.is_file():
    raise SystemExit("AndroidManifest.xml was not generated")

ET.register_namespace("android", "http://schemas.android.com/apk/res/android")
android = "{http://schemas.android.com/apk/res/android}"
tree = ET.parse(manifest)
root = tree.getroot()

def ensure_feature(name: str) -> None:
    for item in root.findall("uses-feature"):
        if item.get(android + "name") == name:
            item.set(android + "required", "false")
            return
    ET.SubElement(root, "uses-feature", {
        android + "name": name,
        android + "required": "false",
    })

# Keep the APK installable on phones and TVs; neither capability is mandatory.
ensure_feature("android.software.leanback")
ensure_feature("android.hardware.touchscreen")

app = root.find("application")
if app is None:
    raise SystemExit("Android application element is missing")

activity = next(
    (item for item in app.findall("activity")
     if item.get(android + "name") in (".MainActivity", "com.futureyouth.forum.MainActivity")),
    None,
)
if activity is None:
    raise SystemExit("MainActivity is missing from AndroidManifest.xml")

# Add the Android TV launcher entry without replacing the regular phone launcher.
has_tv_launcher = any(
    category.get(android + "name") == "android.intent.category.LEANBACK_LAUNCHER"
    for intent in activity.findall("intent-filter")
    for category in intent.findall("category")
)
if not has_tv_launcher:
    intent = ET.SubElement(activity, "intent-filter")
    ET.SubElement(intent, "action", {android + "name": "android.intent.action.MAIN"})
    ET.SubElement(intent, "category", {android + "name": "android.intent.category.LEANBACK_LAUNCHER"})

tree.write(manifest, encoding="utf-8", xml_declaration=True)
print("Configured optional Leanback launcher and non-touch TV install support.")
