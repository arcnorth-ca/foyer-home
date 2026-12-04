#!/usr/bin/env python3
"""Small fixes to the Android project that `flutter create` makes (the GitHub build runs this).
  - minSdk 26 (Android 8), the oldest tablets worth wall-mounting
  - release builds don't stop on lint warnings
  - the QR code scanner (ZXing, which works without Google Play services) for the token
Usage: python3 tools/patch_android.py <project-path>"""
import os
import re
import sys

proj = sys.argv[1] if len(sys.argv) > 1 else '.'
app = os.path.join(proj, 'android', 'app')
path = os.path.join(app, 'build.gradle.kts')
if not os.path.exists(path):
    path = os.path.join(app, 'build.gradle')
s = open(path).read()
if path.endswith('.kts'):
    s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 26', s, count=1)
    if 'checkReleaseBuilds' not in s:
        s = s.replace('android {', 'android {\n    lint {\n        checkReleaseBuilds = false\n        abortOnError = false\n    }', 1)
else:
    s = re.sub(r'minSdkVersion\s+[^\n]+', 'minSdkVersion 26', s, count=1)
    s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 26', s, count=1)
    if 'checkReleaseBuilds' not in s:
        s = s.replace('android {', 'android {\n    lintOptions {\n        checkReleaseBuilds false\n        abortOnError false\n    }', 1)
if 'zxing-android-embedded' not in s:
    if path.endswith('.kts'):
        s += '\ndependencies {\n    implementation("com.journeyapps:zxing-android-embedded:4.3.0")\n}\n'
    else:
        s += "\ndependencies {\n    implementation 'com.journeyapps:zxing-android-embedded:4.3.0'\n}\n"
open(path, 'w').write(s)
print('Patched', path)
