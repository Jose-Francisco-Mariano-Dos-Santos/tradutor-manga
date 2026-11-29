# Regras do R8 (build release e profile).
#
# O ML Kit cria seus componentes por reflexão (ComponentRegistrar). Sem estas
# regras o R8 remove os construtores e o plugin de tradução nem se registra:
# "Error registering plugin google_mlkit_translation" / "NoSuchMethodException
# ...NaturalLanguageTranslateRegistrar.<init>". O teste de integração roda em
# profile com o R8 ligado justamente para pegar isso.
-keep class com.google.mlkit.** { *; }
-keep class com.google.android.gms.internal.mlkit_** { *; }
-keep class com.google.android.odml.** { *; }
-keep class com.google_mlkit_** { *; }
-keep class * implements com.google.firebase.components.ComponentRegistrar { <init>(); }
-keep class * implements com.google.mlkit.common.sdkinternal.** { <init>(); }

# Devanágari não é usado (o plugin referencia a classe só em compileOnly).
-dontwarn com.google.mlkit.vision.text.devanagari.**
