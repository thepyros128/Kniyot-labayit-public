"""Android adjustments after `flutter create`: Hebrew app name, Internet access,
signing with the fixed key (otherwise the phone would refuse updates)."""
import re
import shutil
import sys
from pathlib import Path

OFFLINE = False

root = Path(__file__).resolve().parent.parent
android = root / "android"
manifest = android / "app" / "src" / "main" / "AndroidManifest.xml"
m = manifest.read_text(encoding="utf-8")
m = re.sub(r'android:label="[^"]*"', 'android:label="קניות לבית"', m, count=1)
if OFFLINE:
    m = re.sub(r'\s*<uses-permission android:name="android.permission.INTERNET"\s*/>', "", m)
elif "android.permission.INTERNET" not in m:
    m = m.replace("<application", '<uses-permission android:name="android.permission.INTERNET"/>\n    <application', 1)
# Security: no Android/Google backup of the app data (sign-in token included), and on
# Android 12+ no copy of the data to another phone either (cloud backup and device transfer).
if "android:allowBackup" not in m:
    m = m.replace("<application", '<application android:allowBackup="false" android:fullBackupContent="false"'
                  ' android:dataExtractionRules="@xml/data_extraction_rules"', 1)
manifest.write_text(m, encoding="utf-8")
rules_dir = android / "app" / "src" / "main" / "res" / "xml"
rules_dir.mkdir(parents=True, exist_ok=True)
_domains = "".join(f'<exclude domain="{d}" path="."/>' for d in ("root", "file", "database", "sharedpref", "external"))
(rules_dir / "data_extraction_rules.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<data-extraction-rules>'
    f"<cloud-backup>{_domains}</cloud-backup><device-transfer>{_domains}</device-transfer>"
    "</data-extraction-rules>\n", encoding="utf-8")

for gradle in (android / "app" / "build.gradle.kts", android / "app" / "build.gradle"):
    if gradle.exists():
        g = gradle.read_text(encoding="utf-8")
        new_id = "com.example.kniyot"
        g = re.sub(r'applicationId\s*=?\s*"[^"]+"',
                   (f'applicationId = "{new_id}"' if gradle.suffix == ".kts" else f'applicationId "{new_id}"'), g)
        gradle.write_text(g, encoding="utf-8")

# Signing: only if the key is present (it is never in the public repository).
# Without a key, the release APK is signed with the debug key.
if (root / "ci" / "key.properties").exists() and (root / "ci" / "upload-keystore.jks").exists():
    shutil.copy(root / "ci" / "upload-keystore.jks", android / "app" / "upload-keystore.jks")
    shutil.copy(root / "ci" / "key.properties", android / "key.properties")

    kts = android / "app" / "build.gradle.kts"
    groovy = android / "app" / "build.gradle"
    if kts.exists():
        g = kts.read_text(encoding="utf-8")
        if "keystoreProperties" not in g:
            g = ("import java.util.Properties\nimport java.io.FileInputStream\n\n" + g)
            g = g.replace("android {", '''val keystoreProperties = Properties()
    val keystorePropertiesFile = rootProject.file("key.properties")
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(FileInputStream(keystorePropertiesFile))
    }

    android {
        signingConfigs {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }''', 1)
            g = g.replace('signingConfig = signingConfigs.getByName("debug")',
                          'signingConfig = signingConfigs.getByName("release")')
        kts.write_text(g, encoding="utf-8")
        print("build.gradle.kts modified")
    elif groovy.exists():
        g = groovy.read_text(encoding="utf-8")
        if "keystoreProperties" not in g:
            g = g.replace("android {", '''def keystoreProperties = new Properties()
    def keystorePropertiesFile = rootProject.file('key.properties')
    if (keystorePropertiesFile.exists()) {
        keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
    }

    android {
        signingConfigs {
            release {
                keyAlias keystoreProperties['keyAlias']
                keyPassword keystoreProperties['keyPassword']
                storeFile file(keystoreProperties['storeFile'])
                storePassword keystoreProperties['storePassword']
            }
        }''', 1)
            g = g.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
        groovy.write_text(g, encoding="utf-8")
        print("build.gradle modified")
    else:
        raise SystemExit("build.gradle file not found")
    print(m[:0] + "manifest modified")
else:
    print("no signing key (ci/key.properties): debug signing")

# "lintVital" analysis disabled: it crashes on the image_picker module (lint bug),
# unrelated to the application.
for rootgradle in (android / "build.gradle.kts", android / "build.gradle"):
    if rootgradle.exists():
        g = rootgradle.read_text(encoding="utf-8")
        if "lintVital" not in g:
            g += """

subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
"""
            rootgradle.write_text(g, encoding="utf-8")
            print("lintVital disabled in", rootgradle.name)
        break
