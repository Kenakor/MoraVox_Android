#!/bin/bash
# Installe l'APK de publication (release, comme celui de Kena) sur l'émulateur
# et vérifie qu'il démarre. Le test de lecture, lui, tourne en mode debug :
# sans ce contrôle, un APK qui refuse de s'installer pourrait être publié.
set -o pipefail
flutter build apk --release --target-platform android-x64 2>&1 | tail -5 || exit 1
APK=build/app/outputs/flutter-apk/app-release.apk
adb uninstall com.moravox.pdf >/dev/null 2>&1
echo "MORAVOX-TEST Installation de l'APK de publication ($(du -m "$APK" | cut -f1) Mo) :"
adb install "$APK" 2>&1 | tee install.log
grep -q "^Success" install.log || { echo "MORAVOX-TEST ÉCHEC installation : $(cat install.log)"; exit 1; }
adb shell monkey -p com.moravox.pdf -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 20
if adb shell pidof com.moravox.pdf >/dev/null; then
  echo "MORAVOX-TEST APK de publication installé et démarré sans plantage"
else
  echo "MORAVOX-TEST ÉCHEC : l'APK de publication s'installe mais ne démarre pas"
  adb logcat -d | grep -iE "AndroidRuntime|FATAL|flutter" | tail -40
  exit 1
fi
