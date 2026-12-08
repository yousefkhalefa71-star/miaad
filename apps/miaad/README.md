# miaad_student

A new Flutter project.

## Android app

- Built and published by `.github/workflows/android.yml` on every change to the app:
  https://github.com/yousefkhalefa71-star/miaad/releases/latest/download/miaad.apk
- Package `com.miaad.app` (can't change once students install it).
- Signing key: GitHub secrets `MIAAD_KEYSTORE_BASE64` and `MIAAD_KEYSTORE_PASSWORD`. Every update needs
  the same key, so keep a copy outside GitHub. Without them the workflow only builds, it doesn't publish.
- The app tells students when a newer release exists (`newAndroidVersionProvider`).
- Phone notifications need the Android app id from Firebase (project maiiid → Android app `com.miaad.app`)
  in `AppConfig.firebaseAndroidAppId`.
