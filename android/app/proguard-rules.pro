# ML Kit : seul le modèle « latin » est embarqué ; les autres alphabets
# (chinois, devanagari, japonais, coréen) sont référencés par le plugin
# mais volontairement absents.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**

# ML Kit et ses composants sont créés par réflexion (noms écrits dans le
# manifeste) : R8 ne doit ni les renommer ni les retirer, sinon la lecture
# des pages-images plante dans l'APK publié (NullPointerException à l'import).
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_text_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.firebase.components.** { *; }
-keep class com.google_mlkit_commons.** { *; }
-keep class com.google_mlkit_text_recognition.** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }
