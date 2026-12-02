#!/usr/bin/env python3
"""Give the standalone TV APK its own Android package id and launcher label."""
from pathlib import Path
import re

candidates = [Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")]
gradle = next((p for p in candidates if p.is_file()), None)
if gradle is None:
    raise SystemExit("Android app Gradle file not found")
content = gradle.read_text()
if gradle.suffix == ".kts":
    if "applicationIdSuffix" not in content:
        content, count = re.subn(r"(defaultConfig\\s*\\{)", r'\\1\\n        applicationIdSuffix = ".tv"', content, count=1)
        if count != 1:
            raise SystemExit("Could not add TV applicationIdSuffix to Gradle Kotlin DSL")
else:
    if "applicationIdSuffix" not in content:
        content, count = re.subn(r"(defaultConfig\\s*\\{)", r'\\1\\n        applicationIdSuffix ".tv"', content, count=1)
        if count != 1:
            raise SystemExit("Could not add TV applicationIdSuffix to Gradle")
gradle.write_text(content)

manifest = Path("android/app/src/main/AndroidManifest.xml")
if not manifest.is_file():
    raise SystemExit("AndroidManifest.xml not found")
xml = manifest.read_text()
xml = re.sub(r'android:label="[^"]+"', 'android:label="LoveVerse TV"', xml, count=1)
manifest.write_text(xml)
print("Configured separate LoveVerse TV package (.tv) and launcher label.")
