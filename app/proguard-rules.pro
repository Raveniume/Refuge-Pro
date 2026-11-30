# Flutter's Android embedding locates this generated entry point by reflection
# before the Dart isolate starts. Its JNI plugins must be registered at startup.
-keep class io.flutter.plugins.GeneratedPluginRegistrant {
    public static void registerWith(io.flutter.embedding.engine.FlutterEngine);
}
