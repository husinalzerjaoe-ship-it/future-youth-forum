#!/usr/bin/env python3
"""Give the standalone TV APK its own Android package id and launcher label."""
from pathlib import Path

candidates = [Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")]
gradle = next((p for p in candidates if p.is_file()), None)
if gradle is None:
    raise SystemExit("Android app Gradle file not found")
content = gradle.read_text()
if "applicationIdSuffix" not in content:
    marker = "defaultConfig {"
    if marker not in content:
        raise SystemExit("Could not find defaultConfig in Android Gradle file")
    suffix = '        applicationIdSuffix = ".tv"' if gradle.suffix == ".kts" else '        applicationIdSuffix ".tv"'
    content = content.replace(marker, marker + "\n" + suffix, 1)
gradle.write_text(content)

manifest = Path("android/app/src/main/AndroidManifest.xml")
if not manifest.is_file():
    raise SystemExit("AndroidManifest.xml not found")
xml = manifest.read_text()
if 'android:label="LoveVerse"' in xml:
    xml = xml.replace('android:label="LoveVerse"', 'android:label="عالم الأفلام والرياضة"', 1)
else:
    raise SystemExit("Expected LoveVerse launcher label was not found")
manifest.write_text(xml)
print("Configured separate LoveVerse TV package (.tv) and launcher label.")
