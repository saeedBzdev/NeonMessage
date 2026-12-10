# Neon Message 🫧

**An iOS 26 "liquid glass" SMS app for Android — a full replacement for the stock Messages app, built with Flutter and Kotlin.**

<p align="center">
  <img src="screenshots/home.png" width="250" alt="Conversation list" />
  <img src="screenshots/chat.png" width="250" alt="Conversation" />
  <img src="screenshots/settings.png" width="250" alt="Display settings" />
</p>

## Features

- 📱 **Real default SMS/MMS app** — reads, receives and sends your real text messages once it is set as the default SMS app (Android's SMS role), with all the receivers and services Android requires.
- 🫧 **iOS 26 liquid-glass UI** — floating glass header pill and bottom dock with backdrop blur and specular highlights, and **3 skins**: Liquid Glass, Minimal and Neon.
- 🖼️ **Wallpapers** — iOS 26, plain white, light grey, dark, aurora, or any picture from your gallery.
- 🎨 **4 app icons** — blue, purple, dark and green, switchable from Settings › Display.
- ✅ **Sent and delivered ticks** — clock while sending, ✓ Sent, ✓✓ Delivered (with delivery reports on) and a red ! for failed messages, tap to retry.
- 🔊 **Send sounds** — Swoosh, Pop, Bubble, Chime or Glass (original synthesized sounds), or Off; silent / Do Not Disturb is respected.
- ⏰ **Scheduled send** — write a message now, send it later.
- 📎 **Attachments panel** — photos, camera, audio and quick-text favorites.
- 🔔 **Notification actions** — Reply, Mark as read and Delete right from the notification.
- 📶 **Dual SIM** — choose the SIM card when sending; replies from a notification go out on the SIM the message arrived on.
- 🔐 **PIN lock** — for the whole app and for individual conversations (only a salted hash is stored, never the PIN).
- 🛡️ **Spam and OTP filters** — All / Unread / Codes / Spam filters, with one-time codes, phone numbers and links detected and tappable.
- 🌍 **10 languages** — English, Persian (full RTL), Arabic, Turkish, Urdu, Pashto, Central Kurdish, Russian, German and French.
- Also: trash with restore, blocked contacts, bubble styles, font and font-size choice, Gregorian / Solar Hijri / Lunar Hijri dates, light / dark / system theme.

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

The APK ends up in `build/app/outputs/flutter-apk/app-release.apk`. A plain source build is signed with the debug key; the APKs on the Releases page are signed with the Neon Message release key. The GitHub Actions workflow in `.github/workflows/build.yml` builds the same APK on every push.

## Privacy

- The app does **not** request the `INTERNET` permission (checked in the release APK's manifest). It cannot send your data anywhere.
- No analytics, no ads, no trackers, no accounts.
- Your messages stay in Android's own SMS/MMS database on your phone. MMS go through Android's system MMS service and your carrier, like any SMS app.

## Known limits

- Downloading **incoming MMS** is not supported yet.
- An MMS can carry **one attachment**.
- Lunar Hijri dates use the arithmetic (Kuwaiti) calendar and can be ±1 day off sighting-based calendars.
- Pashto and Central Kurdish translations are best effort.

## Author

**saeedBzdev** — [GitHub](https://github.com/saeedBzdev) · [Telegram](https://t.me/saeedbzdev)

This project was built with AI assistance (Hark).
