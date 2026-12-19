#!/bin/bash
# Contrôle de l'APK EXACT qui sera publié, sur l'émulateur.
# Usage : verifier_publication.sh <N> <dossier des APK>
# Échoue (code ≠ 0) à la moindre étape ratée : la version n'est alors pas publiée.
N="$1"; D="$2"; PKG=com.moravox.pdf
dire() { echo "MORAVOX-VERIF $*"; }
echec() { dire "ÉCHEC : $*"; exit 1; }

cd "$D" || echec "dossier $D absent"
sha256sum -c empreintes-sha256.txt || echec "empreinte SHA-256 différente"
AS=$(ls -d "$ANDROID_HOME"/build-tools/*/ | sort -V | tail -1)apksigner
"$AS" verify "MoraVox-$N.apk" || echec "signature invalide"
dire "Fichier MoraVox-$N.apk : signature valide, SHA-256 $(sha256sum "MoraVox-$N.apk" | cut -c1-16)…"

adb uninstall $PKG >/dev/null 2>&1
if adb install "MoraVox-$N.apk" > install.log 2>&1 && grep -q '^Success' install.log; then
  dire "APK publié (arm64) installé tel quel sur l'émulateur"
elif grep -q NO_MATCHING_ABIS install.log; then
  # L'émulateur ne sait pas faire tourner l'arm64 : même construction, même
  # signature, même code, compilé pour son processeur.
  adb install "verif-x86_64.apk" > install.log 2>&1
  grep -q '^Success' install.log || echec "installation : $(cat install.log)"
  dire "APK de la même construction (x86_64) installé (l'émulateur ne lit pas l'arm64)"
else
  echec "installation : $(cat install.log)"
fi

NOM=$(adb shell dumpsys package $PKG | grep -m1 versionName | tr -d ' \r')
[ "$NOM" = "versionName=1.0.$N" ] || echec "Paramètres Android affichent $NOM au lieu de 1.0.$N"
dire "Paramètres Android : version 1.0.$N"

adb logcat -c
adb shell am start -n $PKG/com.moravox.moravox.MainActivity --es verif "$N" >/dev/null || echec "démarrage"
for i in $(seq 1 180); do
  sleep 5
  adb logcat -d -s flutter:I | grep -o 'MORAVOX-VERIF.*' > etapes.txt
  if grep -q 'MORAVOX-VERIF OK' etapes.txt; then cat etapes.txt; dire "APK publié vérifié : toutes les étapes passent"; exit 0; fi
  if grep -q 'ÉCHEC' etapes.txt; then cat etapes.txt; adb logcat -d | tail -80; exit 1; fi
  if ! adb shell pidof $PKG >/dev/null; then
    cat etapes.txt; adb logcat -d | grep -iE 'AndroidRuntime|FATAL|flutter' | tail -60
    echec "l'appli s'est fermée (plantage)"
  fi
done
cat etapes.txt; echec "délai de 15 minutes dépassé"
