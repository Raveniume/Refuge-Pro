pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.PREFER_SETTINGS)
    repositories {
        google()
        mavenCentral()
        maven("https://storage.googleapis.com/download.flutter.io")
    }
}

rootProject.name = "RefugeNext"
include(":app")

val flutterInclude = file("flutter_chrome/.android/include_flutter.groovy")
check(flutterInclude.isFile) { "Prepare the Flutter module with flutter pub get in flutter_chrome before building Refuge Pro." }
apply(from = flutterInclude)
