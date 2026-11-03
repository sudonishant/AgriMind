# Pinned native-audio dependency

`flutter_pcm_sound/` is upstream flutter_pcm_sound version 3.3.3 from https://pub.dev/packages/flutter_pcm_sound . Its original LICENSE is preserved in that directory.

The only upstream code/build change is in `android/build.gradle`: `compileSdkVersion` is increased from 33 to 36. Current AndroidX dependencies require a newer compile SDK. This is a source-controlled compatibility fix, not a change to app minSdk, signing, audio behavior or provider access. Keep this directory and the path dependency when rebuilding; do not rely on an edited machine-global pub cache.
