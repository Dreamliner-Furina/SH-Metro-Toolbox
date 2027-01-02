# Preserve Flutter engine, plugin channels, and app native capture/location components under R8.
-keep class com.shmetro.toolbox.** { *; }
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**
-dontwarn com.google.errorprone.annotations.**
-dontwarn org.codehaus.mojo.animal_sniffer.**
