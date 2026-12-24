# NeonMessage — SMS & MMS App for Android · نئون مسیج 🫧

**NeonMessage — SMS & MMS App for Android:** an iOS 26 "liquid glass" SMS app for Android — a full replacement for the stock Messages app, built with Flutter and Kotlin.

**نئون مسیج (NeonMessage) — برنامهٔ پیامک اندروید:** یک برنامهٔ پیامک iOS 26 با طراحی شیشه‌ای برای اندروید — جایگزین کامل برنامهٔ پیامک پیش‌فرض، ساخته‌شده با Flutter و Kotlin.

🌐 **Website / وب‌سایت:** [saeedbzdev.cv/neon-message](https://saeedbzdev.cv/neon-message/) · [saeedbzdev.github.io](https://saeedbzdev.github.io/)

<p align="center">
  <img src="screenshots/home.png" width="250" alt="Conversation list" />
  <img src="screenshots/chat.png" width="250" alt="Conversation" />
  <img src="screenshots/settings.png" width="250" alt="Display settings" />
</p>

## Features

- 📱 **Real default SMS/MMS app** — reads, receives and sends your real text messages once it is set as the default SMS app (Android's SMS role), with all the receivers and services Android requires.
- 🫧 **iOS 26 liquid-glass UI** — floating glass header pill and bottom dock with backdrop blur and specular highlights, and **3 skins**: Liquid Glass, Minimal and Neon.
- ⚡ **Smooth by design** — one quick iOS slide for every screen, bubbles that rise in only when a message is sent or received, no rebuilds while the keyboard moves, subtle press feedback on every glass control, and the screen's highest refresh rate (90 / 120 / 144 Hz) where the phone allows it. *Remove animations* is respected.
- 🖼️ **Wallpapers** — iOS 26, plain white, light grey, dark, aurora, or any picture from your gallery, for the whole app or **per conversation** (tap the contact button in a chat › Chat wallpaper).
- 🎨 **4 app icons** — blue, purple, dark and green, switchable from Settings › Display.
- ✅ **Sent and delivered ticks** — clock while sending, ✓ Sent, ✓✓ Delivered (with delivery reports on) and a red ! for failed messages, tap to retry.
- 🔊 **Send sounds** — Swoosh, Pop, Bubble, Chime or Glass (original synthesized sounds), or Off; silent / Do Not Disturb is respected.
- ⏰ **Scheduled send** — write a message now, send it later.
- 📎 **Attachments panel** — photos, camera, audio and quick-text favorites.
- 🔔 **Notification actions** — Reply, Mark as read and Delete right from the notification; messages with a one-time code get a **Copy code** button instead of Reply.
- 📥 **Incoming MMS** — pictures, audio and text are downloaded through Android's MMS service on the SIM they arrived on (auto-download, or "Tap to download"), with automatic retries.
- 📝 **Drafts** — unsent text is kept per conversation and shown in the list as a red "Draft:" line, like iOS.
- 👉 **Swipe actions** — swipe a conversation to Pin / Mark as read or unread, or the other way to Archive / Delete (mirrored in RTL).
- 💾 **Offline backup & restore** — Settings › Backup writes all SMS and MMS (with attachments) plus your settings into one .zip file you pick, and restores it with duplicate detection.
- 📶 **Dual SIM** — choose the SIM card when sending; replies from a notification go out on the SIM the message arrived on.
- 🔐 **PIN lock** — for the whole app and for individual conversations; a locked chat hides its text in the list, in search and in notifications, and unlocking it asks for the PIN (only a salted hash is stored, never the PIN).
- 🛡️ **Spam and OTP filters** — All / Unread / Codes / Spam filters, with one-time codes, phone numbers and links detected and tappable.
- 🌍 **10 languages** — English, Persian (full RTL), Arabic, Turkish, Urdu, Pashto, Central Kurdish, Russian, German and French.
- Also: trash with restore, blocked contacts, bubble styles, font and font-size choice, Gregorian / Solar Hijri / Lunar Hijri dates, light / dark / system theme.

What changed in each version: [CHANGELOG.md](CHANGELOG.md) (English + فارسی).

## Requirements

- Android **7.0 (API 24) or newer**
- **arm64** device (the release APK is built for `arm64-v8a`)

## Install

1. Download the latest `NeonMessage-…-arm64.apk` from the [Releases](../../releases) page.
2. Open it on your phone and allow installing from this source if Android asks.
3. Launch Neon Message and accept **Set as default SMS app**. Android only lets the default SMS app read and send your messages.

> If you installed an older debug build, uninstall it once before installing a release build. The signing keys differ, so Android will not update over it.

## Build from source

```bash
flutter pub get
flutter build apk --release --target-platform android-arm64
```

The APK ends up in `build/app/outputs/flutter-apk/app-release.apk`. Tests: `flutter test` (Dart) and `cd android && ./gradlew :app:testDebugUnitTest` (Kotlin: MMS PDU parser, OTP extraction, backup codec). A plain source build is signed with the debug key; the APKs on the Releases page are signed with the Neon Message release key. The GitHub Actions workflow in `.github/workflows/build.yml` builds the same APK on every push.

## Privacy

- The app does **not** request the `INTERNET` permission (checked in the release APK's manifest). It cannot send your data anywhere.
- No analytics, no ads, no trackers, no accounts.
- Your messages stay in Android's own SMS/MMS database on your phone. MMS go through Android's system MMS service and your carrier, like any SMS app.

## Known limits

- **Incoming MMS** need Neon Message to be the default SMS app and mobile data for the carrier's MMS service (Android routes it over the MMS APN, also while on Wi-Fi). Messages that expired on the carrier's server cannot be downloaded. In group MMS, your own number is only removed from the conversation when Android reports it.
- Android shows at most three notification buttons, so a one-time-code notification has **Copy code · Mark as read · Delete** (no Reply).
- **Restore** writes into Android's SMS database, so it needs Neon Message to be the default SMS app. PINs are never part of a backup.
- An MMS can carry **one attachment**.
- Lunar Hijri dates use the arithmetic (Kuwaiti) calendar and can be ±1 day off sighting-based calendars.
- Pashto and Central Kurdish translations are best effort.

## Author

**saeedBzdev** — [GitHub](https://github.com/saeedBzdev) · [Telegram](https://t.me/neonappsupdate)
