from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET

ET.register_namespace("android", "http://schemas.android.com/apk/res/android")
ET.register_namespace("tools", "http://schemas.android.com/tools")

ROOT = Path(".")
ANDROID = ROOT / "android" / "app"
GRADLE = ANDROID / "build.gradle.kts"
if not GRADLE.exists():
    GRADLE = ANDROID / "build.gradle"
if not GRADLE.exists():
    raise SystemExit("Android app Gradle file not found")

text = GRADLE.read_text(encoding="utf-8")

# Godot and libVLC both bundle the Android C++ shared runtime. Keep one
# packaged copy to prevent :app:mergeReleaseNativeLibs duplicate-path failure.
if "libc++_shared.so" not in text:
    if GRADLE.name.endswith(".kts"):
        android_match = re.search(r"android\s*\{", text)
        if not android_match:
            raise SystemExit("Gradle android block not found for native packaging")
        pos = android_match.end()
        text = text[:pos] + """
    packaging {
        jniLibs {
            pickFirsts += setOf(
                "lib/arm64-v8a/libc++_shared.so",
                "lib/armeabi-v7a/libc++_shared.so",
                "lib/x86/libc++_shared.so",
                "lib/x86_64/libc++_shared.so",
                "**/libc++_shared.so",
            )
        }
    }
""" + text[pos:]
    else:
        android_match = re.search(r"android\s*\{", text)
        if not android_match:
            raise SystemExit("Gradle android block not found for native packaging")
        pos = android_match.end()
        text = text[:pos] + """
    packagingOptions {
        jniLibs {
            pickFirst 'lib/arm64-v8a/libc++_shared.so'
            pickFirst 'lib/armeabi-v7a/libc++_shared.so'
            pickFirst 'lib/x86/libc++_shared.so'
            pickFirst 'lib/x86_64/libc++_shared.so'
            pickFirst 'lib/**/libc++_shared.so'
        }
    }
""" + text[pos:]
dep_lines = [
    'implementation("org.godotengine:godot:4.7.2.stable")',
    'implementation("androidx.core:core-splashscreen:1.2.0")',
    'implementation("androidx.fragment:fragment:1.9.1")',
]
if "org.godotengine:godot:4.7.2.stable" not in text:
    match = re.search(r"dependencies\s*\{", text)
    additions = "\n".join("    " + line for line in dep_lines) + "\n"
    if not match:
        text = text.rstrip() + "\n\ndependencies {\n" + additions + "}\n"
    else:
        start_block = match.end()
        depth, end_block = 1, start_block
        while end_block < len(text) and depth:
            if text[end_block] == "{": depth += 1
            elif text[end_block] == "}": depth -= 1
            end_block += 1
        if depth:
            raise SystemExit("Unclosed Gradle dependencies block")
        text = text[:end_block - 1] + additions + text[end_block - 1:]

assets = ANDROID / "src" / "main" / "assets"
assets.mkdir(parents=True, exist_ok=True)
for item in ["project.godot", "scenes", "scripts"]:
    source = ROOT / "godot" / item
    target = assets / item
    if target.is_dir():
        shutil.rmtree(target)
    elif target.exists():
        target.unlink()
    if source.is_dir():
        shutil.copytree(source, target)
    elif source.exists():
        shutil.copy2(source, target)
    else:
        raise SystemExit(f"Missing Godot project item: {source}")

if GRADLE.name.endswith(".kts"):
    if "androidResources {" not in text:
        android_match = re.search(r"android\s*\{", text)
        if not android_match:
            raise SystemExit("Gradle android block not found")
        pos = android_match.end()
        text = text[:pos] + '\n    androidResources {\n        ignoreAssetsPattern = "!.svn:!.git:!.gitignore:!.ds_store:!*.scc:<dir>_*:!CVS:!thumbs.db:!picasa.ini:!*~"\n    }\n' + text[pos:]
else:
    if "ignoreAssetsPattern" not in text:
        android_match = re.search(r"android\s*\{", text)
        if not android_match:
            raise SystemExit("Gradle android block not found")
        pos = android_match.end()
        text = text[:pos] + '\n    androidResources {\n        ignoreAssetsPattern "!.svn:!.git:!.gitignore:!.ds_store:!*.scc:<dir>_*:!CVS:!thumbs.db:!picasa.ini:!*~"\n    }\n' + text[pos:]
GRADLE.write_text(text, encoding="utf-8")

manifest = ANDROID / "src" / "main" / "AndroidManifest.xml"
tree = ET.parse(manifest)
root = tree.getroot()
ns = "{http://schemas.android.com/apk/res/android}"
app = root.find("application")
if app is None:
    raise SystemExit("Android application element not found")

embedding_meta = next(
    (node for node in app.findall("meta-data")
     if node.get(ns + "name") == "flutterEmbedding"),
    None,
)
if embedding_meta is None:
    ET.SubElement(app, "meta-data", {ns + "name": "flutterEmbedding", ns + "value": "2"})
else:
    embedding_meta.set(ns + "value", "2")

main_activity = None
for activity in app.findall("activity"):
    name = activity.get(ns + "name", "")
    if name in (".MainActivity", "com.futureyouth.forum.MainActivity",
                "com.ryanheise.audioservice.AudioServiceActivity"):
        activity.set(ns + "name", ".MainActivity")
        activity.set(ns + "configChanges",
            "orientation|keyboardHidden|keyboard|screenSize|smallestScreenSize|locale|layoutDirection|fontScale|screenLayout|density|uiMode")
        activity.set(ns + "hardwareAccelerated", "true")
        activity.set(ns + "windowSoftInputMode", "adjustResize")
        main_activity = activity
        break
if main_activity is None:
    raise SystemExit("Flutter .MainActivity declaration not found in generated AndroidManifest.xml")

if not any(a.get(ns + "name") == ".GodotGameActivity" for a in app.findall("activity")):
    ET.SubElement(app, "activity", {
        ns + "name": ".GodotGameActivity",
        ns + "exported": "false",
        ns + "screenOrientation": "fullUser",
        ns + "configChanges": "layoutDirection|locale|orientation|keyboardHidden|screenSize|smallestScreenSize|density|keyboard|navigation|screenLayout|uiMode",
        ns + "theme": "@android:style/Theme.Material.Light.NoActionBar",
    })
ET.indent(tree, space="    ")
tree.write(manifest, encoding="utf-8", xml_declaration=True)

written_root = ET.parse(manifest).getroot()
written_app = written_root.find("application")
written_embedding = next(
    (node for node in written_app.findall("meta-data")
     if node.get(ns + "name") == "flutterEmbedding"), None
) if written_app is not None else None
if written_embedding is None or written_embedding.get(ns + "value") != "2":
    raise SystemExit("Android manifest does not expose Flutter embedding v2 correctly")

kotlin_dir = ANDROID / "src" / "main" / "kotlin" / "com" / "futureyouth" / "forum"
kotlin_dir.mkdir(parents=True, exist_ok=True)
(kotlin_dir / "MainActivity.kt").write_text("""package com.futureyouth.forum

import android.app.DownloadManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Environment
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "future_youth/godot")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openGame" -> {
                        startActivity(Intent(this, GodotGameActivity::class.java))
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.futureyouth.forum/downloads")
            .setMethodCallHandler { call, result ->
                if (call.method != "downloadFile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val url = call.argument<String>("url") ?: throw IllegalArgumentException("Missing URL")
                    val fileName = (call.argument<String>("fileName") ?: "forum-download")
                        .replace(Regex("[^A-Za-z0-9._-]"), "_")
                    val request = DownloadManager.Request(Uri.parse(url))
                        .setTitle(fileName)
                        .setDescription("تنزيل من ملتقى شباب المستقبل")
                        .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                        .setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, fileName)
                        .setAllowedOverMetered(true)
                        .setAllowedOverRoaming(false)
                    val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                    result.success(manager.enqueue(request))
                } catch (error: Exception) {
                    result.error("DOWNLOAD_FAILED", error.message, null)
                }
            }
    }
}
""", encoding="utf-8")
(kotlin_dir / "GodotGameActivity.kt").write_text("""package com.futureyouth.forum

import org.godotengine.godot.GodotActivity

/** Native Godot runtime screen bundled inside Future Youth Forum. */
class GodotGameActivity : GodotActivity()
""", encoding="utf-8")

print("Configured Flutter MainActivity with audio_service, Godot launch and native downloads channels.")
