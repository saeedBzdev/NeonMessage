# Changelog

## 1.3.7 — 2026-12-18

### New
- **Per-conversation wallpaper.** In a chat, tap the contact button at the top › **Chat wallpaper** and pick App default, iOS 26, Plain white, Light grey, Dark, Aurora or a picture from your gallery. It applies to that conversation only and is kept across restarts (and in backups). A Dark wallpaper on one chat runs that chat in dark mode, a white or grey one in light mode, so bubbles always stay readable. *App default* removes it again.

### Fixed
- **Locked conversations:** unlocking a chat from a menu now asks for its PIN (before, anyone holding the phone could remove the lock). A locked chat no longer shows its last message in the conversation list, cannot be found by its text in search, and its notifications show only the sender with a generic text and no Copy code button.
- **Locks no longer disappear** when Android gives the conversation a new thread id (for example a chat started from Contacts, or after a restore). New locks follow the phone number; locks made by 1.3.6 keep working.
- **Block and Mute now silence notifications.** Before, a blocked or muted number still produced a notification for every message.
- **Custom wallpaper picture:** picking a new picture no longer deletes the current one before the copy succeeds, so a failed pick cannot leave the app without its wallpaper; the app picture and each chat's picture are stored separately.

فارسی: نسخهٔ ۱.۳.۷ — حالا هر گفتگو می‌تواند پس‌زمینهٔ خودش را داشته باشد: داخل چت روی دکمهٔ مخاطب بالای صفحه بزنید › «پس‌زمینه گفتگو» و پیش‌فرض برنامه، iOS 26، سفید ساده، خاکستری روشن، تیره، شفق نئونی یا یک عکس از گالری را انتخاب کنید. پس‌زمینهٔ تیره آن گفتگو را تیره و سفید/خاکستری آن را روشن نمایش می‌دهد تا پیام‌ها همیشه خوانا باشند.
فارسی: رفع باگ‌ها: برداشتن قفل گفتگو حالا پین می‌خواهد؛ گفتگوی قفل‌شده متن آخرش را در لیست، جستجو و اعلان نشان نمی‌دهد؛ قفل‌ها با تغییر شناسهٔ گفتگو از بین نمی‌روند؛ شماره‌های مسدود یا بی‌صدا دیگر اعلان نمی‌دهند؛ انتخاب عکس پس‌زمینه دیگر قبل از کپی موفق، عکس قبلی را پاک نمی‌کند.

versionCode 12 — installs over 1.3.6 (code 11) and earlier (same signing key).

## 1.3.6 — 2026-12-15

Performance and animation smoothness (GitHub issue #1). The look is unchanged: same Liquid Glass chrome, skins, wallpapers, colours and layout. No new permissions, no new libraries.

### Smoother
- **Faster, consistent screen transitions.** Every screen now opens with the same iOS slide in 0.34 s and closes in 0.3 s (was 0.5 s each way); the edge back-swipe still works and a transition can be reversed mid-way. The conversation list is no longer rebuilt twice during every slide, and its refresh after you come back now runs when the slide is over instead of in the middle of it.
- **Opening a conversation** no longer rebuilds the whole message history in the middle of the slide. Chats you opened recently slide in with their messages already there.
- **Message bubbles:** a message you send, or one you receive while the chat is open, now rises and fades in once from its corner (0.28 s). Opening a chat or scrolling the history never animates bubbles, and a sent bubble stays in place when Android confirms it — only its tick changes.
- **Keyboard and typing:** opening or closing the keyboard no longer rebuilds every visible bubble on each frame, and typing only updates the send button and the character counter.
- **Long conversations:** bubbles keep their identity across reloads (no more re-creating every visible bubble when an SMS arrives in another chat), links / numbers / codes in a bubble are detected once instead of on every rebuild, and removing trashed messages from a long conversation is faster.
- **Micro-interactions:** header and dock buttons, the title pill, attachment tiles and the send button share one subtle press (scale 0.96, quick release) that no longer rebuilds the button; menus grow from their button without the bounce, and alerts and sheets use the same short iOS-style timing.
- **Glass:** blur stays on the fixed glass chrome only, one shared blur per screen; open menus and swiped rows now move a cached layer instead of being redrawn every frame.
- **120 Hz:** on 90 / 120 / 144 Hz phones Neon Message asks for the screen's fastest refresh rate (Android still lowers it in battery saver or when you chose 60 Hz).
- **Remove animations:** with Android's *Remove animations* on, screens and menus only cross-fade briefly and nothing slides, scales or bounces.

فارسی: نسخهٔ ۱.۳.۶ روان‌تر و سریع‌تر است و ظاهر برنامه هیچ تغییری نکرده است. همهٔ صفحه‌ها با یک انیمیشن یکسان و کوتاه‌تر (۰٫۳۴ ثانیه به‌جای ۰٫۵) باز و بسته می‌شوند، کشیدن از لبه برای برگشت همچنان کار می‌کند و لیست گفتگوها دیگر وسط انیمیشن دوباره ساخته نمی‌شود.
فارسی: پیامی که می‌فرستید یا هنگام باز بودن گفتگو دریافت می‌کنید یک‌بار و نرم از گوشهٔ خودش ظاهر می‌شود؛ باز کردن گفتگو و اسکرول تاریخچه هیچ حبابی را متحرک نمی‌کند. باز و بسته شدن کیبورد و تایپ کردن دیگر همهٔ حباب‌ها را از نو نمی‌سازد و گفتگوهای طولانی روان‌تر اسکرول می‌شوند.
فارسی: دکمه‌ها، منوها و برگه‌ها بازخورد لمسی یکسان و ظریف دارند، شیشهٔ مات فقط روی نوارهای ثابت است و در گوشی‌های ۹۰ / ۱۲۰ / ۱۴۴ هرتز برنامه بیشترین نرخ نوسازی صفحه را درخواست می‌کند. با گزینهٔ «حذف پویانمایی‌ها» در اندروید، فقط محو شدن کوتاه باقی می‌ماند.

versionCode 11 — installs over 1.3.5 (code 10) and earlier (same signing key).
