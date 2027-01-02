# SH Metro Toolbox (申通工具箱) R8 / ProGuard Rules

# Preserve Kotlin metadata & kotlinx.serialization serializers
-keepattributes *Annotation*, InnerClasses, Signature, EnclosingMethod
-dontnote kotlinx.serialization.AnnotationsKt

# Keep serializers & Companion objects for all @Serializable models
-keep,includedescriptorclasses class com.shmetro.toolbox.data.**$$serializer { *; }
-keepclassmembers class com.shmetro.toolbox.data.** {
    *** Companion;
}
-keepclasseswithmembers class com.shmetro.toolbox.data.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep class com.shmetro.toolbox.data.** { *; }

# Keep kotlinx.serialization runtime entrypoints
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-if @kotlinx.serialization.Serializable class **
-keepclassmembers class <1> {
    static <1>$Companion Companion;
}
-if @kotlinx.serialization.Serializable class ** {
    static **$* *;
}
-keepclassmembers class <2>$<3> {
    kotlinx.serialization.KSerializer serializer(...);
}

# Keep enum values/valueOf used by serializers and Compose UI
-keepclassmembers enum * {
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Keep readable stacktraces if an unexpected error ever occurs
-keepattributes SourceFile,LineNumberTable
