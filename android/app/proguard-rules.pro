# R8 rules for the release build.

# flutter_local_notifications stores scheduled alarms with Gson; keep the generic types it reads back,
# or scheduled reminders crash / vanish after a reboot in release builds.
-keepattributes Signature
-keepattributes *Annotation*
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-dontwarn com.google.gson.**

# Home-screen widgets and MainActivity are referenced from the manifest (kept automatically); keep our package
# anyway so the method-channel names and widget providers are never renamed.
-keep class com.shomoymoto.app.** { *; }
