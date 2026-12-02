#!/bin/sh
# Builds godot3/android/build (Godot's custom Gradle template, not committed) from the export templates and applies
# Tahoe Arcade's manifest changes: an Android TV launcher entry, and leanback/touchscreen not required.
# Usage: tools/android_setup.sh /path/to/android_source.zip
set -e
SRC="${1:?path to android_source.zip from the Godot 3.6.3 export templates}"
cd "$(dirname "$0")/.."
rm -rf android/build
mkdir -p android/build
unzip -q "$SRC" -d android/build
echo "3.6.3.stable" > android/.build_version
touch android/.gdignore android/build/.gdignore   # keep Godot from importing the Gradle project as game assets
python3 - android/build/AndroidManifest.xml <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
features = ('    <uses-feature android:name="android.software.leanback" android:required="false" />\n'
            '    <uses-feature android:name="android.hardware.touchscreen" android:required="false" />\n\n')
if 'android.software.leanback' not in s:
    s = s.replace('    <application ', features + '    <application ', 1)
launcher = '                <category android:name="android.intent.category.LAUNCHER" />\n'
if 'LEANBACK_LAUNCHER' not in s:
    assert launcher in s, "LAUNCHER category not found in the template manifest"
    s = s.replace(launcher, launcher + '                <!-- Tahoe Arcade is a TV app: list it on the Android TV home screen -->\n'
                  '                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />\n', 1)
open(p, 'w').write(s)
PY
echo "android/build ready"
