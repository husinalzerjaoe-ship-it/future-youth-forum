from pathlib import Path
import xml.etree.ElementTree as ET

manifest = Path("android/app/src/main/AndroidManifest.xml")
activity_file = Path("android/app/src/main/kotlin/com/futureyouth/forum/MainActivity.kt")
if not manifest.is_file() or not activity_file.is_file():
    raise SystemExit("Generated Android manifest or MainActivity is missing")

ET.register_namespace("android", "http://schemas.android.com/apk/res/android")
android = "{http://schemas.android.com/apk/res/android}"
tree = ET.parse(manifest)
root = tree.getroot()
app = root.find("application")
if app is None:
    raise SystemExit("Android application element is missing")
activity = next((a for a in app.findall("activity")
                 if a.get(android + "name") in (".MainActivity", "com.futureyouth.forum.MainActivity")), None)
if activity is None:
    raise SystemExit("MainActivity is missing")

# Register as a plain-text share target without changing the launcher filters.
found = False
for intent in activity.findall("intent-filter"):
    actions = [x.get(android + "name") for x in intent.findall("action")]
    cats = [x.get(android + "name") for x in intent.findall("category")]
    types = [x.get(android + "mimeType") for x in intent.findall("data")]
    if "android.intent.action.SEND" in actions and "text/plain" in types:
        found = True
        break
if not found:
    intent = ET.SubElement(activity, "intent-filter")
    ET.SubElement(intent, "action", {android + "name": "android.intent.action.SEND"})
    ET.SubElement(intent, "category", {android + "name": "android.intent.category.DEFAULT"})
    ET.SubElement(intent, "data", {android + "mimeType": "text/plain"})
ET.indent(tree, space="    ")
tree.write(manifest, encoding="utf-8", xml_declaration=True)

source = activity_file.read_text(encoding="utf-8")
if "loveverse/share-events" not in source:
    source = source.replace(
        "import io.flutter.plugin.common.MethodChannel",
        "import io.flutter.plugin.common.MethodChannel\nimport io.flutter.plugin.common.EventChannel"
    )
    source = source.replace(
        "class MainActivity : AudioServiceActivity() {",
        """class MainActivity : AudioServiceActivity() {
    private var sharedText: String? = null
    private var shareSink: EventChannel.EventSink? = null

    private fun readSharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        return intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        sharedText = readSharedText(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        sharedText = readSharedText(intent)
        sharedText?.let { shareSink?.success(it) }
    }
"""
    )
    marker = '        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "future_youth/godot")'
    channels = """        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "loveverse/share")
            .setMethodCallHandler { call, result ->
                if (call.method == "getInitialSharedText") {
                    result.success(sharedText)
                    sharedText = null
                } else {
                    result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "loveverse/share-events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    shareSink = events
                    sharedText?.let {
                        shareSink?.success(it)
                        sharedText = null
                    }
                }
                override fun onCancel(arguments: Any?) { shareSink = null }
            })

"""
    if marker not in source:
        raise SystemExit("Could not locate existing Godot MethodChannel insertion point")
    source = source.replace(marker, channels + marker, 1)
    activity_file.write_text(source, encoding="utf-8")

print("Configured LoveVerse as an Android text-share target for DM1 links.")
