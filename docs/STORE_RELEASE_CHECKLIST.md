# AgentLink Store Release Readiness Checklist (App Store & Google Play)

> This document tracks both the **engineering compliance items already implemented in this repo** and the **release-time console / signing items** required before submitting `AgentLink` to the Apple App Store, Google Play, or Chinese Android stores.

## 1. Engineering Items Completed in Repository

### iOS (`ios/Runner/`)
- [x] `Info.plist` includes `NSLocalNetworkUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSCameraUsageDescription`, `NSMicrophoneUsageDescription`, and `NSSpeechRecognitionUsageDescription`.
- [ ] Review the current false encryption flag against the actual SSH implementation and target markets.
- [x] `PrivacyInfo.xcprivacy` declares zero tracking (`NSPrivacyTracking = false`), zero collected data (`NSPrivacyCollectedDataTypes = []`), and Required Reason APIs (`UserDefaults CA92.1`, `FileTimestamp C617.1`, `DiskSpace E174.1`).
- [x] App Icon set (`1024x1024` + iPhone/iPad sizes) present in `ios/Runner/Assets.xcassets/AppIcon.appiconset/`.

### Android (`android/app/`)
- [x] `AndroidManifest.xml` declares `INTERNET`, `ACCESS_NETWORK_STATE`, `POST_NOTIFICATIONS`, `RECORD_AUDIO`, `VIBRATE`, `android:allowBackup="false"`, and non-required hardware features (`microphone`, `camera`) so tablets/Chromebooks stay eligible.
- [x] `build.gradle.kts` supports `android/key.properties` release signing + R8 minification/resource shrinking (`proguard-rules.pro`).
- [x] Adaptive launcher icons present (`mipmap-anydpi-v26`, `mipmap-anydpi-v33`, `mdpi`–`xxxhdpi`).

### In-App Compliance & Reviewer UX
- [x] **Interactive Offline Demo Mode** (`演示模式`) built into first-launch onboarding, empty chat state, and Settings -> Help & Onboarding so App Store / Play Store reviewers can test full chat, multi-host switching, model switching, thinking/tool/diff cards without needing an SSH server.
- [x] In-app **Privacy & Security Policy**, **Terms of Service**, **Open Source Licenses**, **Changelog**, and **Local Data Wipe** (`Settings -> Data & Storage`).
- [x] Bilingual (`zh` / `en`) localization with clean fallback.

---

## 2. Release-Time Actions Required Before Submission (Account / Console)

 Use arthur.wang.wsx@gmail.com for support, feedback and privacy requests across the app, pages and store listings.  Apple requires a public privacy policy URL and a user support link. Google Play requires a publicly accessible privacy policy and an accurate Data safety declaration. [Apple App Review](https://developer.apple.com/distribute/app-review/) · [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311)


### A. Signing & Identifiers
1. **Confirm Final Bundle ID / Application ID** (cannot be changed after first upload!):
   - Current Android `applicationId`: `com.arthur.agent_chat_flutter`
   - Current iOS `PRODUCT_BUNDLE_IDENTIFIER`: `com.arthur.agentChatFlutter`
   - Consider unifying to a reverse-domain brand ID (e.g. `com.<yourdomain>.agentlink`) before initial store creation.
2. **Android Upload Keystore**:
   - Generate a release keystore (`keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`).
   - Copy `android/key.properties.example` to `android/key.properties` (kept out of git!) and build `flutter build appbundle --release`.
3. **iOS Signing & Capabilities**:
   - Configure Apple Developer Team, Distribution Certificate, and Provisioning Profile in Xcode (`Runner.xcworkspace`), add `PrivacyInfo.xcprivacy` to the `Runner` target membership if needed, and archive via `flutter build ipa --release`.

### B. Public Legal URLs & Metadata (`lib/core/app_metadata.dart`)
- Host a public HTTPS **Privacy Policy URL** and **Support URL** (required by both Apple App Store Connect and Google Play Console).
- Populate `AppMetadata.homepageUrl`, `AppMetadata.supportEmail`, and (if distributing in Mainland China) `AppMetadata.icpOrLegalNotice` (工信部 App 备案号).

### C. Store Listing Assets
- **Screenshots**:
  - iOS: 6.9" (iPhone 16 Pro Max), 6.5" (iPhone), and 13" iPad Pro if supporting iPad.
  - Android: Phone (16:9 / 9:16), 7" & 10" Tablet, plus 1024×500 Feature Graphic.
- **Recommended 5-Shot Storyboard**:
  1. Midnight Glass Chat Hero + Multi-Model Switcher
  2. Live Streaming Reply with Thinking, Tool Steps & Code Diff Preview
  3. Multi-Host Drawer + Host Filter & Concurrent Sessions
  4. SSH Host & Multi-Agent Discovery / Quick Clone
  5. Remote Workspace Browser + Built-in SSH Terminal

### D. Privacy Declarations
- **Apple App Privacy**: Verify the final build, integrated SDKs, remote service routes and handling of voluntary support requests before submitting the declaration.
- **Google Play Data Safety**:
  - Collects or shares user data: Verify the final distribution configuration and applicable disclosures for services users connect.
  - Data encrypted in transit: Review all enabled network routes, including SSH, gateway and system browser links.
  - User can request data deletion: **Yes** (in-app `Settings -> Data & Storage -> Clear all local chats` and verify credential removal separately).

### E. App Store / Google Play Review Notes Template
> **How to test AgentLink without an SSH server:**
> 1. Launch AgentLink. On the welcome screen, tap **"Try Interactive Demo (Offline)"** (or open **Settings → Help & About → New user guide & demo → Interactive Demo Mode**).
> 2. Demo mode runs completely offline with two simulated private hosts (`Demo Mac Studio` and `Demo GPU Server`), allowing you to test multi-host switching, left-edge conversation drawer, right-edge quick panel, model & reasoning effort switching, streaming replies, tool steps, and diff previews.
> 3. Real SSH connections connect directly from the device to the user's own Mac/Linux hosts (no developer cloud backend, no user account required).
