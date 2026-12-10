# Neon Message — نئون مسیج 🫧

برنامه **پیامک (SMS/MMS)** جایگزین برنامه پیامک اندروید، با استایل **iOS 26 Liquid Glass (modern glass icon tiles with coloured shadows in the docks and menus — `GlassIcon`)** — داک شناور شیشه‌ای بالا و داک شناور شیشه‌ای پایین، ساخته‌شده با **Flutter (Dart) + Kotlin**.

An **SMS/MMS app** that replaces the stock Android Messages app, in **iOS 26 Liquid Glass** style — floating glass dock at the top and floating glass dock at the bottom, built with **Flutter (Dart) + Kotlin**.

> این برنامه پیام‌رسان اینترنتی نیست: کانال، تب کشف و وضعیت آنلاین ندارد. پیامک واقعی گوشی را می‌خواند و می‌فرستد — وقتی برنامه پیش‌فرض پیامک باشد و دسترسی‌ها داده شده باشند. بدون دسترسی/پیش‌فرض‌بودن، داده نمایشی نشان می‌دهد.
> This is not an internet messenger: no channels, no Discover tab, no online status. It reads and sends real SMS once it is the default SMS app with permissions granted; otherwise it shows demo data.

## ویژگی‌ها / Features

- 🫧 **داک بالا و داک پایین** شناور و جدا از لبه‌های صفحه، شیشه مایع با بلور پس‌زمینه (BackdropFilter)، هایلایت لبه‌ای براق (specular) و سایه نرم — دقیقاً حس iOS 26
  Floating top & bottom liquid-glass docks, detached from the screen edges, with backdrop blur, specular edge highlights and soft shadows
- 💬 تب‌های **پیام‌ها / مخاطب‌ها / تنظیمات**؛ فیلترهای همه / خوانده‌نشده / رمزها (OTP) / اسپم
  Tabs: **Messages / Contacts / Settings**; filters: All / Unread / OTP codes / Spam
- ✉️ لیست رشته‌های پیامک (نام یا شماره، پیش‌نمایش، سنجاق/بایگانی/بی‌صدا، بج خوانده‌نشده) + صفحه گفتگو با برچسب SMS/MMS، وضعیت ارسال/تحویل، شمارنده کاراکتر و بخش پیامک
  SMS thread list (name or number, preview, pinned/archived/muted, unread badge) + conversation with SMS/MMS labels, sent/delivered status, character & segment counter
- 🆕 صفحه پیامک جدید با فیلد گیرنده (نام یا شماره) و انتخاب از مخاطب‌ها
  New-message screen with recipient field and contact picker
- 📱 **برنامه پیش‌فرض پیامک**: درخواست نقش ROLE_SMS (اندروید ۱۰+) با بازگشت به روش قدیمی، خواندن صندوق ورودی از Telephony provider، ارسال با SmsManager، گیرنده‌های SMS/MMS و سرویس HeadlessSmsSendService طبق الزامات اندروید
  **Default SMS app**: ROLE_SMS request (Android 10+, legacy fallback), inbox reading via the Telephony provider, sending via SmsManager, SMS/MMS receivers + HeadlessSmsSendService per Android requirements
- 🔐 **شیت دسترسی شیشه‌ای** (پیش‌فرض پیامک / خواندن و ارسال پیامک / مخاطب‌ها / اعلان‌ها) که از طریق MethodChannel کوتلین، دیالوگ واقعی سیستم را باز می‌کند
  Glass permission sheet (default SMS / read & send SMS / contacts / notifications) triggering the real system dialogs via a Kotlin MethodChannel
- ⚙️ تنظیمات کامل: وضعیت برنامه پیش‌فرض پیامک + دکمه درخواست، تم روشن/تیره/سیستم، زبان فارسی/English/العربية با RTL کامل، رنگ اصلی (۶ رنگ)، اسلایدر شدت شیشه مایع، اعلان‌ها، گزارش تحویل، دانلود خودکار MMS، مسدودکردن اسپم/ناشناس، حافظه، درباره
  Full settings: default-SMS status + request button, light/dark/system theme, fa/en/ar with full RTL, 6 accent colors, liquid-glass intensity slider, notifications, delivery reports, MMS auto-download, block spam/unknown, storage, about
- 💾 تنظیمات با SharedPreferences در سمت کوتلین ذخیره می‌شوند
  Settings persist via Kotlin SharedPreferences
- 🔤 فونت وزیرمتن داخل برنامه باندل شده (Regular/Bold/ExtraBold)
  Vazirmatn font bundled (Regular/Bold/ExtraBold)
- 🎨 **شخصی‌سازی**: هر ۵ تم آیکون (۱ شیشه مایع سه‌بعدی، ۲ فروستد مینیمال، ۳ نئون درخشان، ۴ شیشه شفاف iOS 26، ۵ پاستلی نرم — **پیش‌فرض مدل ۵**) + اندازه آیکون، انتخاب فونت (وزیرمتن باندل + فونت‌های سیستمی + **فونت شخصی** با انتخاب فایل از گوشی)، اندازه فونت، **فرمت تاریخ شمسی/قمری/میلادی**، استایل حباب پیام (شیشه‌ای/ساده/خطی/گرادیانی + دم حباب + گردی)، نمایش در صفحه قفل (همه/فقط فرستنده/پنهان)، نمایش شماره بالا یا داخل متن، رنگ متن
  **Personalization**: all 5 icon themes (1 liquid-glass 3D, 2 frosted minimal, 3 neon glow, 4 iOS 26 clear glass, 5 pastel soft — **model 5 is the default**) + icon size, font choice (bundled Vazirmatn + system fonts + **custom font file picker**), font size, **Solar Hijri / Lunar Hijri / Gregorian date format**, bubble styles (glass/solid/outline/gradient + tail + corner radius), lock-screen display (all/sender only/hidden), number at top or in text, text color
- 🌍 **۱۰ زبان**: فارسی، English، العربية، Türkçe، اردو، پښتو، کوردیی ناوەندی، Русский، Deutsch، Français — با RTL برای fa/ar/ur/ps/ku
  **10 languages** with RTL handling for fa/ar/ur/ps/ku
- 👆 **منوی پاپ‌آپ با نگه‌داشتن** روی پیام (کپی، انتخاب بخشی از متن، بازارسال، حذف به زباله‌دان، حذف همیشگی) و روی مخاطب/گفتگو (سنجاق، بی‌صدا، قفل گفتگو، مسدودکردن، حذف)
  **Long-press popup menus** on messages (copy, select part of text, forward, delete to trash, permanent delete) and on contacts/threads (pin, mute, lock conversation, block, delete)
- 🔎 **تشخیص هوشمند** رمز یکبارمصرف، شماره تلفن و لینک داخل پیامک — هایلایت و قابل لمس (لمس رمز/شماره = کپی، لمس لینک = باز کردن)
  **Smart detection** of OTP codes, phone numbers and links — highlighted and tappable
- 🗑️ **زباله‌دان** برای پیام‌های حذف‌شده (بازیابی + حذف همیشگی + خالی‌کردن) و صفحه **مخاطب‌های مسدودشده** (رفع مسدودی)
  **Trash** for deleted messages (restore / permanent delete / empty) and a **blocked contacts** screen with unblock
- 🔐 **رمز قفل برنامه و قفل هر گفتگو** (PIN) — فقط هش نمک‌دار SHA-256 در کوتلین ذخیره می‌شود، نه خود رمز
  **App PIN lock and per-conversation PIN lock** — only a salted SHA-256 hash is stored natively, never the plain PIN
- ✉️ **تنظیمات ارسال**: ارسال با کلید اینتر، صدا هنگام ارسال، گزارش تحویل، شمارشگر نویسه‌ها، حذف نشانه‌های حروف لاتین هنگام ارسال (é→e)، پیام طولانی/گروهی در قالب فرا پیام (MMS)، **انتخاب سیم‌کارت** موقع ارسال (دو سیم‌کارت، SubscriptionManager)
  **Sending settings**: send with Enter, send sound, delivery reports, character counter, strip Latin diacritics (é→e), long/group messages as MMS, **SIM card selection** when sending (dual SIM via SubscriptionManager)

- 🖼️ **آیکن قابل انتخاب برنامه** (۱.۳.۰): تنظیمات › نمایش › آیکن برنامه — آبی (پیش‌فرض)، بنفش، تیره، سبز؛ با activity-alias و PackageManager.setComponentEnabledSetting. لانچر ممکن است چند ثانیه طول بکشد تا به‌روز شود.
  **Selectable app icon** (1.3.0): Settings › Display › App icon — blue (default), purple, dark, green; activity-alias switching. The launcher may take a few seconds to update.
- 🔔 **دکمه‌های اعلان** (۱.۳.۰): پاسخ مستقیم از اعلان (با همان سیم‌کارتی که پیام رسیده)، خوانده شد، حذف — وقتی برنامه پیش‌فرض پیامک است.
  **Notification actions** (1.3.0): inline Reply (sent on the SIM the SMS arrived on), Mark as read, Delete — when Neon Message is the default SMS app. Delete removes the message the notification shows; Mark as read marks the whole thread.
- ⚡ **کارایی** (۱.۳.۰): یک BackdropGroup برای هر صفحه (یک بار بلور به‌جای یکی برای هر دکمه)، سقف sigma=24، سایه‌های ارزان برای ردیف‌ها، والپیپر شفق در یک CustomPaint، جست‌وجو با تأخیر ۱۵۰ms.
  **Performance** (1.3.0): one BackdropGroup per screen (one backdrop capture/blur instead of one per pill), sigma capped at 24, cheap list shadows, aurora wallpaper in one CustomPaint, 150 ms search debounce.

> ⚠️ محدودیت‌های صادقانه: ارسال واقعی MMS هنوز اسکلت است (گزینه‌های «فرا پیام» پرچم را به لایه کوتلین می‌فرستند ولی ارسال از مسیر SMS انجام می‌شود)؛ دریافت MMS هم اسکلت است. تاریخ قمری با الگوریتم حسابی (کویتي) محاسبه می‌شود و ممکن است ±۱ روز با تقویم رؤیت هلال فرق داشته باشد. ترجمه‌های پشتو/سورانی بهترین تلاش‌اند و بازبینی گویشور بومی می‌خواهند. بیلد و تست روی گوشی هنوز انجام نشده.
> Honest limits: real MMS sending is still a skeleton (the as-MMS flags reach the Kotlin layer but sending falls back to the SMS path); MMS receiving is a skeleton too. Lunar Hijri dates use the arithmetic (Kuwaiti) algorithm and may differ ±1 day from sighting-based calendars. Pashto/Sorani translations are best-effort. Not yet built or device-tested.
- 📦 بدون هیچ پکیج خارجی (فقط flutter_localizations) — بیلد تمیز و سبک
  Zero third-party pub dependencies (only flutter_localizations)

## ساختار / Structure

```
neon-message-app/
├── lib/
│   ├── main.dart        # UI فلاتر: داک‌ها، شیشه مایع، رشته‌های پیامک، تنظیمات
│   ├── i18n.dart        # متن‌ها به ۱۰ زبان
│   └── dates.dart       # تبدیل تاریخ شمسی/قمری/میلادی
├── assets/fonts/        # Vazirmatn
├── android/
│   └── app/src/main/
│       ├── kotlin/com/saeedbz/neonmessage/
│       │   ├── MainActivity.kt          # کانال‌های دسترسی/تنظیمات/SMS
│       │   ├── SmsReceiver.kt           # دریافت پیامک (SMS_DELIVER)
│       │   ├── DeliveryReceiver.kt      # گزارش تحویل (اسکلت)
│       │   ├── MmsReceiver.kt           # دریافت MMS (WAP_PUSH_DELIVER)
│       │   └── HeadlessSmsSendService.kt# پاسخ سریع (RESPOND_VIA_MESSAGE)
│       ├── AndroidManifest.xml          # دسترسی‌ها و کامپوننت‌های پیش‌فرض پیامک
│       └── res/                         # آیکن تطبیقی، تم لانچر روشن/تیره
├── .github/workflows/build.yml   # بیلد APK با GitHub Actions
├── pubspec.yaml
└── screenshots/         # پیش‌نمایش‌های رندرشده از دیزاین
```

## بیلد / Build

### محلی / Local

```bash
flutter pub get
flutter run                 # روی گوشی/امولاتور
flutter build apk --release --target-platform android-arm64
```

### GitHub Actions (پیشنهادی)

سورس را در ریپوی **Neon-message** پوش کن؛ ورک‌فلوی `.github/workflows/build.yml` خودش APK ریلیز (arm64) می‌سازد و به‌عنوان Artifact آپلود می‌کند. از تب Actions هم می‌توانی دستی اجراش کنی (workflow_dispatch).

Push the source to the **Neon-message** repo; `.github/workflows/build.yml` builds a release arm64 APK and uploads it as an artifact. You can also run it manually from the Actions tab.

> ⚠️ امضای ریلیز فعلاً با کلید دیباگ است تا بیلد بدون تنظیمات اضافه کار کند. برای انتشار واقعی، keystore خودت را بگذار و در `android/app/build.gradle.kts` بخش signing را عوض کن.
> Release signing uses the debug key so the build works out of the box. For a real release, add your own keystore and update the signing config in `android/app/build.gradle.kts`.

> ⚠️ نقش برنامه پیش‌فرض پیامک و خواندن صندوق ورودی واقعی فقط روی گوشی واقعی قابل تست است؛ روی امولاتور بدون سیم‌کارت پیامک واقعی نمی‌رسد.
> The default-SMS role and real inbox reading can only be tested on a real phone; an emulator without a SIM receives no real SMS.

## نکته درباره اسکرین‌شات‌ها / About the screenshots

اسکرین‌شات‌های پوشه `screenshots/` رندر پیش‌نمایش دیزاین‌اند (HTML/CSS با همان رنگ‌ها و چیدمان برنامه)، نه عکس از امولاتور — چون روی این ماشین فلاتر اجرا نمی‌شود. ظاهر برنامه روی گوشی همین است.
The images in `screenshots/` are design preview renders (HTML/CSS matching the app's exact layout/colors), not emulator captures — Flutter cannot run on the build VM. The on-device look is the same.
