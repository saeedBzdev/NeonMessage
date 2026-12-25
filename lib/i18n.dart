/// Full UI strings for 10 languages:
/// fa (Persian), en (English), ar (Arabic), tr (Turkish), ur (Urdu),
/// ps (Pashto), ku (Kurdish Sorani), ru (Russian), de (German), fr (French).
/// Neon Message is an SMS app (a replacement for Android Messages):
/// threads, contacts, OTP codes and spam — no social features.
/// Usage: final t = Strings.of(localeCode); t.messages ...
///
/// Implementation: fa/ar are inline via _p(en, fa, ar) as before. The seven
/// newer languages are looked up in [_extra], keyed by the exact English
/// string; anything not translated there falls back to English.
class Strings {
  final String code;
  const Strings(this.code);

  static Strings of(String code) => Strings(code);

  /// All supported languages: code, native name, English name.
  static const List<Map<String, String>> languages = [
    {'code': 'fa', 'native': 'فارسی', 'english': 'Persian'},
    {'code': 'en', 'native': 'English', 'english': 'English'},
    {'code': 'ar', 'native': 'العربية', 'english': 'Arabic'},
    {'code': 'tr', 'native': 'Türkçe', 'english': 'Turkish'},
    {'code': 'ur', 'native': 'اردو', 'english': 'Urdu'},
    {'code': 'ps', 'native': 'پښتو', 'english': 'Pashto'},
    {'code': 'ku', 'native': 'کوردیی ناوەندی', 'english': 'Kurdish (Sorani)'},
    {'code': 'ru', 'native': 'Русский', 'english': 'Russian'},
    {'code': 'de', 'native': 'Deutsch', 'english': 'German'},
    {'code': 'fr', 'native': 'Français', 'english': 'French'},
  ];

  bool get isRtl =>
      code == 'fa' || code == 'ar' || code == 'ur' || code == 'ps' || code == 'ku';

  String _p(String en, String fa, String ar) {
    if (code == 'fa') return fa;
    if (code == 'ar') return ar;
    if (code == 'en') return en;
    return _extra[code]?[en] ?? en;
  }

  String get appName => _p('Neon Message', 'نئون مسیج', 'نيون مسج');

  // Tabs / shell
  String get messages => _p('Messages', 'پیام‌ها', 'الرسائل');
  String get contacts => _p('Contacts', 'مخاطب‌ها', 'جهات الاتصال');
  String get settings => _p('Settings', 'تنظیمات', 'الإعدادات');
  String get search => _p('Search messages', 'جستجوی پیامک', 'بحث في الرسائل');
  String get searchContacts =>
      _p('Search contacts', 'جستجوی مخاطب', 'بحث في جهات الاتصال');
  String get newMessage =>
      _p('New message', 'پیامک جدید', 'رسالة جديدة');

  // Thread list / filters
  String get filterAll => _p('All', 'همه', 'الكل');
  String get unread => _p('Unread', 'خوانده‌نشده', 'غير مقروءة');
  String get otpCodes => _p('OTP codes', 'رمزها', 'رموز التحقق');
  String get spam => _p('Spam', 'اسپم', 'المزعجة');
  String get pinned => _p('Pinned', 'سنجاق‌شده', 'مثبّتة');
  String get archived => _p('Archived', 'بایگانی‌شده', 'مؤرشفة');
  String get muted => _p('Muted', 'بی‌صدا', 'صامتة');
  String get noMessages => _p('No messages here yet',
      'هنوز پیامکی اینجا نیست', 'لا رسائل هنا بعد');
  String get noResults => _p('Nothing matches your search',
      'چیزی با جستجویت پیدا نشد', 'لا نتائج مطابقة لبحثك');
  String get today => _p('Today', 'امروز', 'اليوم');
  String get yesterday => _p('Yesterday', 'دیروز', 'أمس');

  // Conversation
  String get messageHint => _p('SMS…', 'پیامک…', 'رسالة SMS…');
  String get smsLabel => 'SMS';
  String get mmsLabel => 'MMS';
  String get sending => _p('Sending…', 'در حال ارسال…', 'جارٍ الإرسال…');
  String get sent => _p('Sent', 'ارسال شد', 'تم الإرسال');
  String get delivered => _p('Delivered', 'تحویل داده شد', 'تم التسليم');
  String get failed => _p('Failed to send', 'ارسال ناموفق بود', 'فشل الإرسال');
  String get statusSending => _p('Sending…', 'در حال ارسال', 'جارٍ الإرسال…');
  String get statusFailed => _p('Failed', 'ناموفق', 'فشل');
  String get tapToRetry =>
      _p('Tap to retry', 'برای ارسال دوباره بزنید', 'اضغط لإعادة المحاولة');
  String get retrySend => _p('Send again', 'ارسال دوباره', 'إعادة الإرسال');
  String get attach => _p('Attach', 'پیوست', 'إرفاق');
  String get attachHint => _p('Next message will be sent as MMS',
      'پیام بعدی به‌صورت MMS ارسال می‌شود',
      'ستُرسل الرسالة التالية كـ MMS');
  String segments(int n) {
    switch (code) {
      case 'fa':
        return '$n بخش';
      case 'ar':
        return n == 1 ? 'جزء واحد' : '$n أجزاء';
      case 'tr':
        return '$n bölüm';
      case 'ur':
        return '$n حصے';
      case 'ps':
        return '$n برخې';
      case 'ku':
        return '$n بەش';
      case 'ru':
        return n == 1 ? '1 часть' : '$n частей';
      case 'de':
        return n == 1 ? '1 Teil' : '$n Teile';
      case 'fr':
        return n == 1 ? '1 partie' : '$n parties';
      default:
        return n == 1 ? '1 segment' : '$n segments';
    }
  }

  String get call => _p('Call', 'تماس', 'اتصال');
  String get conversationDetails =>
      _p('Conversation details', 'جزئیات گفتگو', 'تفاصيل المحادثة');

  // New message / contacts
  String get to => _p('To', 'به', 'إلى');
  String get recipientHint => _p('Name or phone number',
      'نام یا شماره تلفن', 'الاسم أو رقم الهاتف');
  String sendTo(String address) {
    switch (code) {
      case 'fa':
        return 'ارسال پیامک به $address';
      case 'ar':
        return 'إرسال SMS إلى $address';
      case 'tr':
        return '$address numarasına SMS gönder';
      case 'ur':
        return '$address پر SMS بھیجیں';
      case 'ps':
        return '$address ته SMS واستوئ';
      case 'ku':
        return 'SMS بنێرە بۆ $address';
      case 'ru':
        return 'Отправить SMS на $address';
      case 'de':
        return 'SMS an $address senden';
      case 'fr':
        return 'Envoyer un SMS à $address';
      default:
        return 'Send SMS to $address';
    }
  }

  String get allContacts =>
      _p('All contacts', 'همه مخاطب‌ها', 'كل جهات الاتصال');
  String get noContacts => _p('No contacts found',
      'مخاطبی پیدا نشد', 'لم يتم العثور على جهات اتصال');

  // Default SMS app
  String get defaultSmsApp => _p('Default SMS app',
      'برنامه پیش‌فرض پیامک', 'تطبيق SMS الافتراضي');
  String get defaultSmsOn => _p('Neon Message is your default SMS app',
      'نئون مسیج برنامه پیش‌فرض پیامک توست',
      'نيون مسج هو تطبيق SMS الافتراضي');
  String get defaultSmsOff => _p('Neon Message is not the default SMS app yet',
      'نئون مسیج هنوز برنامه پیش‌فرض پیامک نیست',
      'نيون مسج ليس تطبيق SMS الافتراضي بعد');
  String get setAsDefault => _p('Set as default',
      'پیش‌فرضش کن', 'تعيينه افتراضيًا');
  String get defaultSmsHint => _p(
      'As the default SMS app, Neon Message can receive, read and send your text messages.',
      'به‌عنوان برنامه پیش‌فرض پیامک، نئون مسیج می‌تواند پیامک‌هایت را دریافت، خواندن و ارسال کند.',
      'كتطبيق SMS الافتراضي، يمكن لنيون مسج استقبال رسائلك النصية وقراءتها وإرسالها.');

  // Settings
  String get appearance => _p('Appearance', 'ظاهر برنامه', 'المظهر');
  String get theme => _p('Theme', 'تم', 'السمة');
  String get themeLight => _p('Light', 'روشن', 'فاتح');
  String get themeDark => _p('Dark', 'تیره', 'داكن');
  String get themeSystem => _p('System', 'سیستم', 'النظام');
  String get language => _p('Language', 'زبان', 'اللغة');
  String get accentColor => _p('Accent color', 'رنگ اصلی', 'لون التمييز');
  String get glassIntensity =>
      _p('Liquid glass intensity', 'شدت شیشه مایع', 'شدة الزجاج السائل');
  String get glassHint => _p('Blur, shine and transparency of the docks',
      'میزان تاری، درخشش و شفافیت داک‌ها', 'التمويه واللمعان وشفافية الأرصفة');
  String get notifications => _p('Notifications', 'اعلان‌ها', 'الإشعارات');
  String get notifMessages =>
      _p('Message notifications', 'اعلان پیامک‌ها', 'إشعارات الرسائل');
  String get notifSound => _p('Sound', 'صدا', 'الصوت');
  String get notifVibrate => _p('Vibration', 'لرزش', 'الاهتزاز');
  String get messaging => _p('Messaging', 'پیامک‌رسانی', 'المراسلة النصية');
  String get deliveryReports =>
      _p('Delivery reports', 'گزارش تحویل', 'تقارير التسليم');
  String get mmsAutoDownload => _p('Auto-download MMS',
      'دانلود خودکار MMS', 'تنزيل MMS تلقائيًا');
  String get blockSpam => _p('Block spam & unknown senders',
      'مسدودکردن اسپم و فرستنده‌های ناشناس',
      'حظر المزعجة والمرسلين المجهولين');
  String get permissions => _p('Permissions', 'دسترسی‌ها', 'الأذونات');
  String get permDefaultSms => defaultSmsApp;
  String get permSmsRead => _p('Read SMS', 'خواندن پیامک', 'قراءة SMS');
  String get permSmsSend => _p('Send SMS', 'ارسال پیامک', 'إرسال SMS');
  String get permSmsReceive =>
      _p('Receive SMS', 'دریافت پیامک', 'استقبال SMS');
  String get permContacts => contacts;
  String get permNotifications => notifications;
  String get granted => _p('Granted', 'فعال', 'ممنوح');
  String get notGranted => _p('Not granted', 'غیرفعال', 'غير ممنوح');
  String get storage => _p('Storage', 'حافظه', 'التخزين');
  String get storageUsed =>
      _p('Messages & cache', 'پیامک‌ها و کش', 'الرسائل وذاكرة التخزين');
  String get clearCache => _p('Clear cache', 'پاک‌کردن کش', 'مسح ذاكرة التخزين');
  String get cacheCleared =>
      _p('Cache cleared', 'کش پاک شد', 'تم مسح ذاكرة التخزين');
  String get about => _p('About', 'درباره برنامه', 'حول التطبيق');
  String get version => _p('Version 1.0.0', 'نسخه ۱.۰.۰', 'الإصدار ١.٠.٠');
  String get aboutText => _p(
      'Neon Message — an SMS app with an iOS 26 Liquid Glass look, built with Flutter + Kotlin. A replacement for Android Messages.',
      'نئون مسیج — برنامه پیامک با استایل شیشه مایع iOS 26، ساخته‌شده با فلاتر و کوتلین. جایگزین برنامه پیامک اندروید.',
      'نيون مسج — تطبيق SMS بمظهر زجاج iOS 26 السائل، مبني بـ Flutter وKotlin. بديل عن رسائل أندرويد.');

  // Permission sheet
  String get permTitle =>
      _p('Allow access?', 'اجازه دسترسی می‌دهی؟', 'السماح بالوصول؟');
  String permBody(String what) {
    switch (code) {
      case 'fa':
        return 'نئون مسیج می‌خواهد به «$what» دسترسی داشته باشد. هر وقت خواستی می‌توانی از تنظیمات تغییرش بدهی.';
      case 'ar':
        return 'يريد نيون مسج الوصول إلى «$what». يمكنك تغيير هذا في أي وقت من الإعدادات.';
      case 'tr':
        return 'Neon Message, $what erişimi istiyor. Bunu istediğiniz zaman Ayarlar’dan değiştirebilirsiniz.';
      case 'ur':
        return 'Neon Message آپ کے $what تک رسائی چاہتا ہے۔ آپ اسے کسی بھی وقت ترتیبات میں بدل سکتے ہیں۔';
      case 'ps':
        return 'Neon Message ستاسو $what ته لاسرسی غواړي. تاسو کولی شئ دا هر وخت په ترتیباتو کې بدل کړئ.';
      case 'ku':
        return 'Neon Message دەیەوێت دەستڕاگەیشتنی هەبێت بۆ $what. دەتوانیت لە هەر کاتێکدا لە ڕێکخستنەکان بیگۆڕیت.';
      case 'ru':
        return 'Neon Message запрашивает доступ: $what. Вы можете изменить это в любой момент в настройках.';
      case 'de':
        return 'Neon Message möchte auf $what zugreifen. Du kannst dies jederzeit in den Einstellungen ändern.';
      case 'fr':
        return 'Neon Message souhaite accéder à $what. Vous pouvez modifier cela à tout moment dans les réglages.';
      default:
        return 'Neon Message would like to access your $what. You can change this anytime in Settings.';
    }
  }

  String get allow => _p('Allow', 'اجازه بده', 'سماح');
  String get notNow => _p('Not now', 'الان نه', 'ليس الآن');
  String get permGrantedToast =>
      _p('Permission granted', 'دسترسی فعال شد', 'تم منح الإذن');
  String get permDeniedToast =>
      _p('Permission denied', 'دسترسی داده نشد', 'تم رفض الإذن');

  String get demoNote => _p('Demo data — set Neon Message as the default SMS app to see your real messages',
      'داده نمایشی — نئون مسیج را برنامه پیش‌فرض پیامک کن تا پیامک‌های واقعی‌ات را ببینی',
      'بيانات تجريبية — اجعل نيون مسج تطبيق SMS الافتراضي لرؤية رسائلك الحقيقية');

  // ---- Personalization / icons / font / dates ----
  String get personalization => _p('Personalization', 'شخصی‌سازی', 'التخصيص');
  String get iconTheme => _p('Icon theme', 'تم آیکن‌ها', 'سمة الأيقونات');
  String get iconTheme1 =>
      _p('Liquid glass 3D', 'شیشه مایع سه‌بعدی', 'زجاج سائل ثلاثي الأبعاد');
  String get iconTheme2 =>
      _p('Frosted minimal', 'مات مینیمال', 'مصنفر بسيط');
  String get iconTheme3 => _p('Neon glow', 'درخشش نئونی', 'توهج نيون');
  String get iconTheme4 => _p('iOS 26 clear glass', 'شیشه شفاف iOS 26',
      'زجاج شفاف iOS 26');
  String get iconTheme5 => _p('Pastel soft', 'پاستلی ملایم', 'باستيل ناعم');
  String get appIcon => _p('App icon', 'آیکن برنامه', 'أيقونة التطبيق');
  String get appIconBlue => _p('Blue', 'آبی', 'أزرق');
  String get appIconPurple => _p('Purple', 'بنفش', 'بنفسجي');
  String get appIconDark => _p('Dark', 'تیره', 'داكن');
  String get appIconGreen => _p('Green', 'سبز', 'أخضر');
  String get appIconHint => _p(
      'The launcher may take a few seconds to show the new icon.',
      'ممکن است چند ثانیه طول بکشد تا لانچر آیکن جدید را نشان دهد.',
      'قد يستغرق المشغّل بضع ثوانٍ لعرض الأيقونة الجديدة.');
  String get appIconFailed => _p("Couldn't change the icon",
      'تغییر آیکن ممکن نشد', 'تعذّر تغيير الأيقونة');
  String get iconSize => _p('Icon size', 'اندازه آیکن‌ها', 'حجم الأيقونات');
  String get font => _p('Font', 'فونت', 'الخط');
  String get fontSize => _p('Font size', 'اندازه فونت', 'حجم الخط');
  String get customFont => _p('Custom font', 'فونت دلخواه', 'خط مخصص');
  String get chooseCustomFont =>
      _p('Choose custom font', 'انتخاب فونت دلخواه', 'اختيار خط مخصص');
  String get dateFormat => _p('Date format', 'قالب تاریخ', 'تنسيق التاريخ');
  String get dateSolar => _p('Solar (Jalali)', 'شمسی (جلالی)', 'شمسي (جلالي)');
  String get dateLunar => _p('Lunar (Hijri)', 'قمری (هجری)', 'قمري (هجري)');
  String get dateGregorian => _p('Gregorian', 'میلادی', 'ميلادي');

  // ---- Bubble style ----
  String get bubbleStyle => _p('Bubble style', 'سبک حباب پیام', 'نمط الفقاعة');
  String get bubbleGlass => _p('Glass', 'شیشه‌ای', 'زجاجي');
  String get bubbleSolid => _p('Solid', 'توپر', 'مصمت');
  String get bubbleOutline => _p('Outline', 'خطی', 'مخطط');
  String get bubbleTail => _p('Bubble tail', 'دم حباب', 'ذيل الفقاعة');
  String get plainWhite =>
      _p('Plain white background', 'پس‌زمینه سفید ساده', 'خلفية بيضاء بسيطة');
  String get bubbleRadius =>
      _p('Bubble corner radius', 'گردی گوشه حباب', 'استدارة زوايا الفقاعة');

  // ---- Lock screen / number display / text color ----
  String get lockScreen => _p('Lock screen', 'صفحه قفل', 'شاشة القفل');
  String get lockShowAll => _p('Show sender and text',
      'نمایش فرستنده و متن', 'إظهار المرسل والنص');
  String get lockSenderOnly =>
      _p('Show sender only', 'فقط فرستنده', 'إظهار المرسل فقط');
  String get lockHidden => _p('Hide content', 'پنهان‌کردن محتوا', 'إخفاء المحتوى');
  String get showNumber => _p('Show number', 'نمایش شماره', 'إظهار الرقم');
  String get showNumberTop => _p('At the top', 'بالای پیام', 'في الأعلى');
  String get showNumberInText => _p('In the text', 'داخل متن', 'داخل النص');
  String get textColor => _p('Text color', 'رنگ متن', 'لون النص');

  // ---- Sending settings ----
  String get sendingSettings =>
      _p('Sending settings', 'تنظیمات ارسال', 'إعدادات الإرسال');
  String get sendWithEnter =>
      _p('Send with Enter', 'ارسال با Enter', 'الإرسال بزر Enter');
  String get sendSound => _p('Send sound', 'صدای ارسال', 'صوت الإرسال');
  String get soundOff => _p('Off', 'خاموش', 'إيقاف');
  String soundName(String id) => switch (id) {
        'swoosh' => _p('Swoosh', 'سوش', 'سوش'),
        'pop' => _p('Pop', 'پاپ', 'فرقعة'),
        'bubble' => _p('Bubble', 'حباب', 'فقاعة'),
        'chime' => _p('Chime', 'زنگوله', 'رنين'),
        'glass' => _p('Glass', 'شیشه', 'زجاج'),
        _ => soundOff,
      };
  String get sendSoundHint => _p('Tap a sound to hear it',
      'برای شنیدن هر صدا رویش بزنید', 'اضغط على صوت لسماعه');
  String get phoneSilent => _p('Phone is on silent or Do Not Disturb',
      'گوشی بی‌صدا یا در حالت مزاحم نشوید است',
      'الهاتف في الوضع الصامت أو عدم الإزعاج');
  String get charCounter =>
      _p('Character counter', 'شمارنده نویسه‌ها', 'عدّاد الأحرف');
  String get stripDiacritics =>
      _p('Remove diacritics', 'حذف اعراب و نشانه‌ها', 'إزالة التشكيل');
  String get longAsMms => _p('Send long messages as MMS',
      'ارسال پیام‌های بلند به‌صورت MMS', 'إرسال الرسائل الطويلة كـ MMS');
  String get groupAsMms => _p('Send group messages as MMS',
      'ارسال پیام‌های گروهی به‌صورت MMS', 'إرسال رسائل المجموعة كـ MMS');
  String get simCard => _p('SIM card', 'سیم‌کارت', 'شريحة SIM');
  String get chooseSim => _p('Choose SIM', 'انتخاب سیم‌کارت', 'اختيار الشريحة');
  String get defaultSim =>
      _p('Default SIM', 'سیم‌کارت پیش‌فرض', 'الشريحة الافتراضية');

  // ---- Blocked / trash ----
  String get blockedContacts =>
      _p('Blocked contacts', 'مخاطب‌های مسدود', 'جهات الاتصال المحظورة');
  String get trash => _p('Trash', 'سطل زباله', 'سلة المهملات');
  String get trashEmpty => _p('Trash is empty', 'سطل زباله خالی است', 'السلة فارغة');
  String get restore => _p('Restore', 'بازیابی', 'استعادة');
  String get deleteForever =>
      _p('Delete forever', 'حذف برای همیشه', 'حذف نهائي');
  String get emptyTrash =>
      _p('Empty trash', 'خالی‌کردن سطل زباله', 'إفراغ السلة');
  String get deletedToTrash =>
      _p('Moved to trash', 'به سطل زباله منتقل شد', 'نُقل إلى السلة');
  String get restored => _p('Restored', 'بازیابی شد', 'تمت الاستعادة');
  String get permanentDeleteConfirm => _p(
      'Delete permanently? This cannot be undone.',
      'برای همیشه حذف شود؟ این کار برگشت‌پذیر نیست.',
      'حذف نهائيًا؟ لا يمكن التراجع عن هذا.');
  String get messageDeleted =>
      _p('Message deleted', 'پیام حذف شد', 'تم حذف الرسالة');
  String get deleteFailed => _p(
      "Couldn't delete the message",
      'حذف پیام ناموفق بود',
      'فشل حذف الرسالة');

  // ---- Message actions ----
  String get copy => _p('Copy', 'کپی', 'نسخ');
  String get copied => _p('Copied', 'کپی شد', 'تم النسخ');
  String get forward => _p('Forward', 'بازارسال', 'إعادة توجيه');
  String get delete => _p('Delete', 'حذف', 'حذف');
  String get selectText => _p('Select text', 'انتخاب متن', 'تحديد النص');
  String get selectPartHint => _p('Tap words to select part of the message',
      'برای انتخاب بخشی از پیام روی کلمه‌ها بزن',
      'انقر على الكلمات لتحديد جزء من الرسالة');
  String get pin => _p('Pin', 'سنجاق', 'تثبيت');
  String get unpin => _p('Unpin', 'برداشتن سنجاق', 'إلغاء التثبيت');
  String get mute => _p('Mute', 'بی‌صدا', 'كتم');
  String get unmute => _p('Unmute', 'باصدا', 'إلغاء الكتم');
  String get block => _p('Block', 'مسدود', 'حظر');
  String get unblock => _p('Unblock', 'رفع مسدودی', 'إلغاء الحظر');
  String get lockConversation =>
      _p('Lock conversation', 'قفل گفتگو', 'قفل المحادثة');
  String get unlockConversation =>
      _p('Unlock conversation', 'بازکردن قفل گفتگو', 'فتح قفل المحادثة');
  String get conversationLocked =>
      _p('Conversation locked', 'گفتگو قفل است', 'المحادثة مقفلة');
  String get chatWallpaper =>
      _p('Chat wallpaper', 'پس‌زمینه گفتگو', 'خلفية المحادثة');
  String get wpAppDefault =>
      _p('App default', 'پیش‌فرض برنامه', 'افتراضي التطبيق');
  String get chatWallpaperHint => _p(
      'Only for this conversation',
      'فقط برای همین گفتگو',
      'لهذه المحادثة فقط');
  String get otpCopied => _p('OTP code copied', 'رمز کپی شد', 'تم نسخ رمز التحقق');
  String get numberCopied =>
      _p('Number copied', 'شماره کپی شد', 'تم نسخ الرقم');
  String get linkCopied => _p('Link copied', 'لینک کپی شد', 'تم نسخ الرابط');
  String get openLink => _p('Open link', 'بازکردن لینک', 'فتح الرابط');

  // ---- App lock / security ----
  String get appLock => _p('App lock', 'قفل برنامه', 'قفل التطبيق');
  String get setPin => _p('Set PIN', 'تنظیم پین', 'تعيين رمز PIN');
  String get enterPin => _p('Enter PIN', 'پین را وارد کن', 'أدخل رمز PIN');
  String get wrongPin => _p('Wrong PIN', 'پین اشتباه است', 'رمز PIN خاطئ');
  String get removePin => _p('Remove PIN', 'حذف پین', 'إزالة رمز PIN');
  String get security => _p('Security', 'امنیت', 'الأمان');

  // ---- iOS 26 redesign (home dock, filter popup, skins, wallpapers) ----
  String get allMessages => _p('All Messages', 'همه پیام‌ها', 'كل الرسائل');
  String get serviceMessages =>
      _p('Service & banks', 'خدماتی و بانکی', 'الخدمات والبنوك');
  String get filterBy => _p('Filter by', 'فیلتر بر اساس', 'التصفية حسب');
  String get folders => _p('Folders', 'پوشه‌ها', 'المجلدات');
  String get foldersHint => _p(
      'Choose which folders appear in the home tab bar. Long-press a tab to open these settings.',
      'انتخاب کنید کدام پوشه‌ها در نوار بالای صفحه اصلی باشند. برای باز کردن این تنظیمات، روی یک پوشه نگه دارید.',
      'اختر المجلدات التي تظهر في شريط الصفحة الرئيسية. اضغط مطولاً على مجلد لفتح هذه الإعدادات.');
  String get addFolder =>
      _p('Add folder', 'افزودن پوشه', 'إضافة مجلد');
  String get editFolder =>
      _p('Edit folder', 'ویرایش پوشه', 'تعديل المجلد');
  String get folderName =>
      _p('Folder name', 'نام پوشه', 'اسم المجلد');
  String get folderKeywords => _p(
      'Sender keywords (comma-separated)',
      'کلمات کلیدی فرستنده (با کاما جدا شود)',
      'كلمات مفتاحية للمرسل (مفصولة بفواصل)');
  String get folderKeywordsHint => _p(
      "Messages whose sender name or number contains any keyword land in this folder.",
      'پیام‌هایی که نام یا شماره فرستنده‌شان یکی از این کلمات را داشته باشند وارد این پوشه می‌شوند.',
      'الرسائل التي يحتوي اسم المرسل أو رقمه على أي كلمة مفتاحية تدخل هذا المجلد.');
  String get tabStyle =>
      _p('Tab style', 'سبک تب‌ها', 'نمط علامات التبويب');
  String get tabIconOnly => _p('Icon only', 'فقط آیکون', 'أيقونة فقط');
  String get tabTextOnly => _p('Text only', 'فقط متن', 'نص فقط');
  String get tabIconAndText =>
      _p('Icon & text', 'آیکون و متن', 'أيقونة ونص');
  String get searchShort => _p('Search', 'جستجو', 'بحث');
  String get markRead =>
      _p('Mark as read', 'علامت خوانده‌شده', 'تعليم كمقروءة');
  String get archive => _p('Archive', 'بایگانی', 'أرشفة');
  String get unarchive =>
      _p('Unarchive', 'خارج از بایگانی', 'إلغاء الأرشفة');
  String get markSpam =>
      _p('Mark as spam', 'علامت اسپم', 'وضع علامة مزعج');
  String get notSpam => _p('Not spam', 'اسپم نیست', 'ليست مزعجة');
  String get copyNumber => _p('Copy number', 'کپی شماره', 'نسخ الرقم');
  String get send => _p('Send', 'ارسال', 'إرسال');
  String get display => _p('Display', 'نمایش', 'العرض');
  String get skin => _p('Skin', 'پوسته', 'المظهر العام');
  String get skinLiquid => _p('Liquid Glass', 'شیشه مایع', 'الزجاج السائل');
  String get skinMinimal => _p('Minimal', 'مینیمال', 'بسيط');
  String get skinNeon => _p('Neon', 'نئون', 'نيون');
  String get wallpaper => _p('Wallpaper', 'پس‌زمینه', 'الخلفية');
  String get wpIos26 => _p('iOS 26', 'iOS 26', 'iOS 26');
  String get wpWhite => _p('Plain white', 'سفید ساده', 'أبيض سادة');
  String get wpGrey => _p('Light grey', 'خاکستری روشن', 'رمادي فاتح');
  String get wpDark => _p('Dark', 'تیره', 'داكن');
  String get wpAurora => _p('Aurora', 'شفق نئونی', 'الشفق');
  String get wpGallery =>
      _p('From gallery', 'انتخاب از گالری', 'من المعرض');
  String get themeForcedHint => _p(
      'The current skin or wallpaper sets light/dark for you',
      'پوسته یا پس‌زمینه فعلی روشن/تیره را خودش تعیین می‌کند',
      'المظهر أو الخلفية الحالية تحدد الوضع الفاتح/الداكن');
  String get bubbles => _p('Message bubbles', 'حباب پیام‌ها', 'فقاعات الرسائل');
  String get bubbleIos => _p('iMessage', 'آی‌مسیج', 'آي مسج');
  String get bubbleGradient => _p('Gradient', 'گرادیان', 'متدرج');
  String get on => _p('On', 'روشن', 'مفعّل');
  String get noBlocked => _p('No blocked numbers',
      'هیچ شماره‌ای مسدود نشده', 'لا توجد أرقام محظورة');

  // ---- Generic ----
  String get cancel => _p('Cancel', 'لغو', 'إلغاء');
  String get confirm => _p('Confirm', 'تأیید', 'تأكيد');
  String get save => _p('Save', 'ذخیره', 'حفظ');
  String get done => _p('Done', 'تمام', 'تم');


  // ---- v1.2: attachment panel, MMS, timed send, card radius ----
  String get emoticon => _p('Emoticon', 'شکلک', 'رموز تعبيرية');
  String get contactTile => _p('Contact', 'مخاطب', 'جهة اتصال');
  String get pictures => _p('Pictures', 'تصاویر', 'الصور');
  String get takePhoto => _p('Take photo', 'گرفتن عکس', 'التقاط صورة');
  String get favorites => _p('Favorites', 'برگزیده‌ها', 'المفضلة');
  String get timed => _p('Timed', 'زمان‌دار', 'موقوت');
  String get subject => _p('Subject', 'موضوع', 'الموضوع');
  String get audio => _p('Audio', 'صدا', 'صوت');
  String get smsMms => _p('SMS / MMS', 'SMS / MMS', 'SMS / MMS');
  String get keyboard => _p('Keyboard', 'صفحه‌کلید', 'لوحة المفاتيح');
  String get attachment => _p('Attachment', 'پیوست', 'مرفق');
  String get picture => _p('Picture', 'تصویر', 'صورة');
  String get removeAttachment => _p('Remove', 'حذف', 'إزالة');
  String get noFavorites => _p('No favorites yet. Add a quick text below.',
      'هنوز برگزیده‌ای نیست. یک متن سریع اضافه کنید.',
      'لا توجد مفضلة بعد. أضف نصًا سريعًا أدناه.');
  String get addFavorite => _p('Add favorite', 'افزودن برگزیده', 'إضافة إلى المفضلة');
  String get favoriteHint => _p('Quick text', 'متن سریع', 'نص سريع');
  String get removeFavorite => _p('Remove favorite', 'حذف برگزیده', 'إزالة من المفضلة');
  String get scheduleSend => _p('Schedule send', 'زمان‌بندی ارسال', 'جدولة الإرسال');
  String scheduledAt(String when) =>
      _p('Sends at $when', 'ارسال در $when', 'يُرسل في $when');
  String get scheduledMessages =>
      _p('Scheduled', 'زمان‌بندی‌شده', 'مجدولة');
  String get scheduleSet => _p('Message scheduled', 'پیام زمان‌بندی شد', 'تمت جدولة الرسالة');
  String get scheduleFailed => _p('Could not schedule the message',
      'زمان‌بندی پیام انجام نشد', 'تعذّرت جدولة الرسالة');
  String get scheduleTextOnly => _p('Timed sending works for text SMS only',
      'ارسال زمان‌دار فقط برای پیامک متنی است',
      'الإرسال الموقوت للرسائل النصية فقط');
  String get scheduleInPast => _p('Pick a time in the future',
      'زمانی در آینده انتخاب کنید', 'اختر وقتًا في المستقبل');
  String get scheduleMayDelay => _p('Android may delay it by a few minutes',
      'ممکن است اندروید آن را چند دقیقه دیرتر بفرستد',
      'قد يؤخره أندرويد بضع دقائق');
  String get scheduleNotSent => _p('Not sent', 'ارسال نشد', 'لم يُرسل');
  String get cancelSchedule => _p('Cancel scheduled message',
      'لغو پیام زمان‌بندی‌شده', 'إلغاء الرسالة المجدولة');
  String get subjectHint => _p('Subject (MMS)', 'موضوع (MMS)', 'الموضوع (MMS)');
  String get attachmentTooLarge => _p('Attachment is too large for MMS',
      'پیوست برای MMS خیلی بزرگ است', 'المرفق كبير جدًا لرسالة MMS');
  String get mmsFailed => _p('MMS could not be sent',
      'MMS ارسال نشد', 'تعذّر إرسال MMS');
  String get cameraUnavailable => _p('No camera app available',
      'برنامه دوربین در دسترس نیست', 'لا يوجد تطبيق كاميرا');
  String get defaultSmsNowSet => _p('Done! Neon Message is now your default SMS app',
      'انجام شد! نئون مسیج اکنون برنامه پیش‌فرض پیامک شماست',
      'تم! نيون مسج الآن تطبيق SMS الافتراضي');
  String get cardRadius =>
      _p('Card corner radius', 'گردی گوشه کارت‌ها', 'استدارة زوايا البطاقات');
  String get smsOnlyNow => _p('Next message will be sent as SMS',
      'پیام بعدی به‌صورت SMS ارسال می‌شود', 'ستُرسل الرسالة التالية كـ SMS');


  // ---- 1.3.5: drafts, swipe actions, MMS download, backup, about ----
  String get draft => _p('Draft',
      'پیش‌نویس', 'مسودة');
  String get markUnread => _p('Mark as unread',
      'علامت خوانده‌نشده', 'تمييز كغير مقروءة');
  String get deleteConversationTitle => _p('Delete this conversation?',
      'این گفتگو حذف شود؟', 'حذف هذه المحادثة؟');
  String get deleteConversationBody => _p('Its messages move to Trash. You can restore them from Settings › Messaging › Trash.',
      'پیام‌هایش به سطل زباله می‌روند. می‌توانید از تنظیمات › پیام‌رسانی › سطل زباله بازگردانید.', 'تنتقل رسائلها إلى المهملات. يمكنك استعادتها من الإعدادات › المراسلة › المهملات.');
  String get mmsTapToDownload => _p('Tap to download',
      'برای دانلود بزنید', 'اضغط للتنزيل');
  String get mmsDownloading => _p('Downloading…',
      'در حال دانلود…', 'جارٍ التنزيل…');
  String get mmsDownloadFailed => _p('Download failed · Tap to retry',
      'دانلود ناموفق بود · دوباره بزنید', 'فشل التنزيل · اضغط لإعادة المحاولة');
  String get mmsExpired => _p('This MMS expired on the carrier\'s server',
      'مهلت این MMS در سرور اپراتور تمام شده است', 'انتهت صلاحية رسالة MMS هذه على خادم المشغّل');
  String get mmsMessage => _p('MMS message',
      'پیام MMS', 'رسالة MMS');
  String get copyCode => _p('Copy code',
      'کپی کد', 'نسخ الرمز');
  String get backup => _p('Backup',
      'پشتیبان‌گیری', 'النسخ الاحتياطي');
  String get backupExport => _p('Back up messages',
      'پشتیبان‌گیری از پیام‌ها', 'نسخ الرسائل احتياطيًا');
  String get backupImport => _p('Restore from backup',
      'بازیابی از پشتیبان', 'الاستعادة من نسخة احتياطية');
  String get backupHint => _p('All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included. ⚠ Warning / هشدار: the backup file is NOT encrypted — anyone with the file can read your messages. Store it somewhere safe. / فایل پشتیبان رمزنگاری نمی‌شود؛ هرکس فایل را داشته باشد می‌تواند پیام‌هایتان را بخواند. آن را در جای امن نگه دارید.',
      'همه پیامک‌ها و MMSها (با عکس و صدا) و تنظیمات شما در یک فایل ‎.zip‎ که خودتان انتخاب می‌کنید ذخیره می‌شود. آفلاین کار می‌کند و چیزی آپلود نمی‌شود. رمزهای قفل هرگز ذخیره نمی‌شوند. ⚠ هشدار: فایل پشتیبان رمزنگاری نمی‌شود؛ هرکس فایل را داشته باشد می‌تواند پیام‌هایتان را بخواند. آن را در جای امن نگه دارید.', 'تُحفظ كل رسائل SMS وMMS (مع الصور والصوت) وإعداداتك في ملف ‎.zip‎ واحد تختاره. يعمل دون إنترنت ولا يُرفع شيء. لا تُضمَّن رموز PIN أبدًا. ⚠ تحذير: ملف النسخة الاحتياطية غير مُشفَّر؛ من يملك الملف يستطيع قراءة رسائلك. احفظه في مكان آمن.');
  String get backupReading => _p('Reading messages…',
      'در حال خواندن پیام‌ها…', 'جارٍ قراءة الرسائل…');
  String get backupWriting => _p('Writing backup file…',
      'در حال نوشتن فایل پشتیبان…', 'جارٍ كتابة ملف النسخة…');
  String get backupRestoring => _p('Restoring messages…',
      'در حال بازیابی پیام‌ها…', 'جارٍ استعادة الرسائل…');
  String backupDone(int a, int b) =>
      _p('Backed up {a} SMS and {b} MMS',
          '{a} پیامک و {b} MMS پشتیبان‌گیری شد',
          'تم نسخ {a} رسالة SMS و{b} MMS').replaceAll('{a}', '$a').replaceAll('{b}', '$b');
  String restoreDone(int a, int b, int c) =>
      _p('Restored {a} SMS and {b} MMS · {c} duplicates skipped',
          '{a} پیامک و {b} MMS بازیابی شد · {c} تکراری رد شد',
          'تمت استعادة {a} SMS و{b} MMS · تخطي {c} مكررة').replaceAll('{a}', '$a').replaceAll('{b}', '$b').replaceAll('{c}', '$c');
  String get backupFailed => _p('Backup failed',
      'پشتیبان‌گیری ناموفق بود', 'فشل النسخ الاحتياطي');
  String get restoreFailed => _p('Restore failed',
      'بازیابی ناموفق بود', 'فشلت الاستعادة');
  String get restoreNeedsDefault => _p('Set Neon Message as the default SMS app to restore messages',
      'برای بازیابی پیام‌ها، نئون مسیج را برنامه پیش‌فرض پیامک کنید', 'اجعل نيون مسج تطبيق SMS الافتراضي لاستعادة الرسائل');
  String get backupInvalid => _p('This file is not a Neon Message backup',
      'این فایل پشتیبان نئون مسیج نیست', 'هذا الملف ليس نسخة احتياطية من نيون مسج');
  String get restoreConfirmTitle => _p('Restore from this backup?',
      'از این پشتیبان بازیابی شود؟', 'الاستعادة من هذه النسخة؟');
  String get restoreConfirmBody => _p('Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.',
      'پیام‌های فعلی گوشی می‌مانند و تکراری‌ها رد می‌شوند. تنظیمات شما با تنظیمات پشتیبان جایگزین می‌شود.', 'تبقى الرسائل الموجودة على الهاتف وتُتخطى المكررة. تُستبدل إعداداتك بإعدادات النسخة.');
  String get sourceCode => _p('Source code',
      'کد منبع', 'الشيفرة المصدرية');
  String get versionLabel => _p('Version',
      'نسخه', 'الإصدار');

  // ---- Translations for tr / ur / ps / ku / ru / de / fr ----
  // Keyed by the exact English string passed to _p. Missing keys fall
  // back to English (mainly the long about/demo paragraphs).
  static const Map<String, Map<String, String>> _extra = {
    'tr': {
      'Draft': 'Taslak',
      'Mark as unread': 'Okunmadı olarak işaretle',
      'Delete this conversation?': 'Bu konuşma silinsin mi?',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'Mesajları Çöp Kutusu\'na taşınır. Ayarlar › Mesajlaşma › Çöp Kutusu\'ndan geri yükleyebilirsiniz.',
      'Tap to download': 'İndirmek için dokunun',
      'Downloading…': 'İndiriliyor…',
      'Download failed · Tap to retry': 'İndirilemedi · Tekrar denemek için dokunun',
      'This MMS expired on the carrier\'s server': 'Bu MMS\'in operatör sunucusundaki süresi doldu',
      'MMS message': 'MMS mesajı',
      'Copy code': 'Kodu kopyala',
      'Backup': 'Yedekleme',
      'Back up messages': 'Mesajları yedekle',
      'Restore from backup': 'Yedekten geri yükle',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'Tüm SMS ve MMS\'ler (resim ve seslerle) ve ayarlarınız seçtiğiniz tek bir .zip dosyasına kaydedilir. Çevrimdışı çalışır, hiçbir şey yüklenmez. PIN\'ler asla dahil edilmez.',
      'Reading messages…': 'Mesajlar okunuyor…',
      'Writing backup file…': 'Yedek dosyası yazılıyor…',
      'Restoring messages…': 'Mesajlar geri yükleniyor…',
      'Backed up {a} SMS and {b} MMS': '{a} SMS ve {b} MMS yedeklendi',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS ve {b} MMS geri yüklendi · {c} kopya atlandı',
      'Backup failed': 'Yedekleme başarısız',
      'Restore failed': 'Geri yükleme başarısız',
      'Set Neon Message as the default SMS app to restore messages': 'Mesajları geri yüklemek için Neon Message\'ı varsayılan SMS uygulaması yapın',
      'This file is not a Neon Message backup': 'Bu dosya bir Neon Message yedeği değil',
      'Restore from this backup?': 'Bu yedekten geri yüklensin mi?',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'Telefondaki mesajlar kalır, kopyalar atlanır. Ayarlarınız yedektekilerle değiştirilir.',
      'Source code': 'Kaynak kodu',
      'Version': 'Sürüm',
      'Messages': 'Mesajlar', 'Contacts': 'Kişiler', 'Settings': 'Ayarlar',
      'Search messages': 'Mesajlarda ara', 'Search contacts': 'Kişilerde ara',
      'New message': 'Yeni mesaj', 'All': 'Tümü', 'Unread': 'Okunmamış',
      'OTP codes': 'Doğrulama kodları', 'Spam': 'Spam', 'Pinned': 'Sabitlenmiş',
      'Archived': 'Arşivlenmiş', 'Muted': 'Sessize alınmış',
      'No messages here yet': 'Henüz burada mesaj yok',
      'Nothing matches your search': 'Aramanızla eşleşen bir şey yok',
      'Today': 'Bugün', 'Yesterday': 'Dün', 'Sending…': 'Gönderiliyor…',
      'Sent': 'Gönderildi', 'Delivered': 'Teslim edildi',
      'Failed to send': 'Gönderilemedi', 'Attach': 'Ekle',
      'Failed': 'Başarısız', 'Send again': 'Tekrar gönder', 'Off': 'Kapalı',
      'Next message will be sent as MMS': 'Sonraki mesaj MMS olarak gönderilecek',
      'Call': 'Ara', 'Conversation details': 'Konuşma ayrıntıları',
      'To': 'Kime', 'Name or phone number': 'Ad veya telefon numarası',
      'All contacts': 'Tüm kişiler', 'No contacts found': 'Kişi bulunamadı',
      'Default SMS app': 'Varsayılan SMS uygulaması',
      'Neon Message is your default SMS app': 'Neon Message varsayılan SMS uygulamanız',
      'Neon Message is not the default SMS app yet': 'Neon Message henüz varsayılan SMS uygulaması değil',
      'Set as default': 'Varsayılan yap',
      'Appearance': 'Görünüm', 'Theme': 'Tema', 'Light': 'Açık',
      'Dark': 'Koyu', 'System': 'Sistem', 'Language': 'Dil',
      'Accent color': 'Vurgu rengi',
      'Liquid glass intensity': 'Sıvı cam yoğunluğu',
      'Blur, shine and transparency of the docks': 'Dockların bulanıklığı, parlaklığı ve şeffaflığı',
      'Notifications': 'Bildirimler',
      'Message notifications': 'Mesaj bildirimleri', 'Sound': 'Ses',
      'Vibration': 'Titreşim', 'Messaging': 'Mesajlaşma',
      'Delivery reports': 'Teslim raporları',
      'Auto-download MMS': 'MMS otomatik indir',
      'Block spam & unknown senders': 'Spam ve bilinmeyen gönderenleri engelle',
      'Permissions': 'İzinler', 'Read SMS': 'SMS okuma',
      'Send SMS': 'SMS gönderme', 'Receive SMS': 'SMS alma',
      'Granted': 'Verildi', 'Not granted': 'Verilmedi',
      'Storage': 'Depolama', 'Messages & cache': 'Mesajlar ve önbellek',
      'Clear cache': 'Önbelleği temizle', 'Cache cleared': 'Önbellek temizlendi',
      'About': 'Hakkında', 'Version 1.0.0': 'Sürüm 1.0.0',
      'Allow access?': 'Erişime izin verilsin mi?', 'Allow': 'İzin ver',
      'Not now': 'Şimdi değil', 'Permission granted': 'İzin verildi',
      'Permission denied': 'İzin reddedildi',
      'Personalization': 'Kişiselleştirme', 'Icon theme': 'Simge teması',
      'Liquid glass 3D': 'Sıvı cam 3B', 'Frosted minimal': 'Buzlu minimal',
      'Neon glow': 'Neon parlama', 'iOS 26 clear glass': 'iOS 26 şeffaf cam',
      'Pastel soft': 'Pastel yumuşak', 'Icon size': 'Simge boyutu',
      'Font': 'Yazı tipi', 'Font size': 'Yazı boyutu',
      'Custom font': 'Özel yazı tipi',
      'Choose custom font': 'Özel yazı tipi seç',
      'Date format': 'Tarih biçimi', 'Solar (Jalali)': 'Güneş (Celali)',
      'Lunar (Hijri)': 'Ay (Hicri)', 'Gregorian': 'Miladi',
      'Bubble style': 'Baloncuk stili', 'Glass': 'Cam', 'Solid': 'Düz',
      'Outline': 'Kontur', 'Bubble tail': 'Baloncuk kuyruğu',
      'Bubble corner radius': 'Baloncuk köşe yarıçapı',
      'Lock screen': 'Kilit ekranı',
      'Show sender and text': 'Göndereni ve metni göster',
      'Show sender only': 'Yalnızca göndereni göster',
      'Hide content': 'İçeriği gizle', 'Show number': 'Numarayı göster',
      'At the top': 'Üstte', 'In the text': 'Metnin içinde',
      'Text color': 'Metin rengi', 'Sending settings': 'Gönderme ayarları',
      'Send with Enter': 'Enter ile gönder', 'Send sound': 'Gönderme sesi',
      'Character counter': 'Karakter sayacı',
      'Remove diacritics': 'Aksan işaretlerini kaldır',
      'Send long messages as MMS': 'Uzun mesajları MMS olarak gönder',
      'Send group messages as MMS': 'Grup mesajlarını MMS olarak gönder',
      'SIM card': 'SIM kart', 'Choose SIM': 'SIM seç',
      'Default SIM': 'Varsayılan SIM',
      'Blocked contacts': 'Engellenen kişiler', 'Trash': 'Çöp kutusu',
      'Trash is empty': 'Çöp kutusu boş', 'Restore': 'Geri yükle',
      'Delete forever': 'Kalıcı olarak sil', 'Empty trash': 'Çöpü boşalt',
      'Moved to trash': 'Çöpe taşındı', 'Restored': 'Geri yüklendi',
      'Delete permanently? This cannot be undone.': 'Kalıcı olarak silinsin mi? Bu geri alınamaz.',
      'Message deleted': 'Mesaj silindi', 'Copy': 'Kopyala',
      'Copied': 'Kopyalandı', 'Forward': 'İlet', 'Delete': 'Sil',
      'Select text': 'Metni seç',
      'Tap words to select part of the message': 'Mesajın bir bölümünü seçmek için kelimelere dokunun',
      'Pin': 'Sabitle', 'Unpin': 'Sabitlemeyi kaldır',
      'Mute': 'Sessize al', 'Unmute': 'Sesi aç', 'Block': 'Engelle',
      'Unblock': 'Engeli kaldır', 'Lock conversation': 'Konuşmayı kilitle',
      'Unlock conversation': 'Konuşma kilidini aç',
      'Chat wallpaper': 'Sohbet arka planı', 'App default': 'Uygulama varsayılanı',
      'Only for this conversation': 'Yalnızca bu konuşma için',
      'Conversation locked': 'Konuşma kilitli',
      'OTP code copied': 'Doğrulama kodu kopyalandı',
      'Number copied': 'Numara kopyalandı', 'Link copied': 'Bağlantı kopyalandı',
      'Open link': 'Bağlantıyı aç', 'App lock': 'Uygulama kilidi',
      'Set PIN': 'PIN belirle', 'Enter PIN': 'PIN girin',
      'Wrong PIN': 'Yanlış PIN', 'Remove PIN': 'PIN kaldır',
      'Security': 'Güvenlik', 'Cancel': 'İptal', 'Confirm': 'Onayla',
      'Save': 'Kaydet', 'Done': 'Bitti',
    },
    'ur': {
      'Draft': 'مسودہ',
      'Mark as unread': 'نہ پڑھا ہوا نشان زد کریں',
      'Delete this conversation?': 'یہ گفتگو حذف کریں؟',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'اس کے پیغامات ردی میں چلے جائیں گے۔ ترتیبات › پیغام رسانی › ردی سے بحال کر سکتے ہیں۔',
      'Tap to download': 'ڈاؤن لوڈ کے لیے ٹیپ کریں',
      'Downloading…': 'ڈاؤن لوڈ ہو رہا ہے…',
      'Download failed · Tap to retry': 'ڈاؤن لوڈ ناکام · دوبارہ کوشش کے لیے ٹیپ کریں',
      'This MMS expired on the carrier\'s server': 'اس MMS کی میعاد آپریٹر کے سرور پر ختم ہو گئی',
      'MMS message': 'MMS پیغام',
      'Copy code': 'کوڈ کاپی کریں',
      'Backup': 'بیک اپ',
      'Back up messages': 'پیغامات کا بیک اپ لیں',
      'Restore from backup': 'بیک اپ سے بحال کریں',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'تمام SMS اور MMS (تصاویر اور آڈیو سمیت) اور آپ کی ترتیبات آپ کی منتخب کردہ ایک ‎.zip‎ فائل میں محفوظ ہوتی ہیں۔ آف لائن کام کرتا ہے، کچھ اپ لوڈ نہیں ہوتا۔ PIN کبھی شامل نہیں ہوتے۔',
      'Reading messages…': 'پیغامات پڑھے جا رہے ہیں…',
      'Writing backup file…': 'بیک اپ فائل لکھی جا رہی ہے…',
      'Restoring messages…': 'پیغامات بحال ہو رہے ہیں…',
      'Backed up {a} SMS and {b} MMS': '{a} SMS اور {b} MMS کا بیک اپ ہو گیا',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS اور {b} MMS بحال ہوئے · {c} دہرائے گئے چھوڑ دیے',
      'Backup failed': 'بیک اپ ناکام',
      'Restore failed': 'بحالی ناکام',
      'Set Neon Message as the default SMS app to restore messages': 'پیغامات بحال کرنے کے لیے Neon Message کو ڈیفالٹ SMS ایپ بنائیں',
      'This file is not a Neon Message backup': 'یہ فائل Neon Message بیک اپ نہیں ہے',
      'Restore from this backup?': 'اس بیک اپ سے بحال کریں؟',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'فون پر موجود پیغامات رہیں گے، دہرائے گئے چھوڑ دیے جائیں گے۔ آپ کی ترتیبات بیک اپ والی سے بدل جائیں گی۔',
      'Source code': 'سورس کوڈ',
      'Version': 'ورژن',
      'Messages': 'پیغامات', 'Contacts': 'رابطے', 'Settings': 'ترتیبات',
      'Search messages': 'پیغامات تلاش کریں', 'Search contacts': 'رابطے تلاش کریں',
      'New message': 'نیا پیغام', 'All': 'تمام', 'Unread': 'غیر پڑھے ہوئے',
      'OTP codes': 'تصدیقی کوڈز', 'Spam': 'اسپام', 'Pinned': 'پن شدہ',
      'Archived': 'محفوظ شدہ', 'Muted': 'خاموش',
      'No messages here yet': 'ابھی یہاں کوئی پیغام نہیں',
      'Nothing matches your search': 'آپ کی تلاش سے کچھ نہیں ملا',
      'Today': 'آج', 'Yesterday': 'کل', 'Sending…': 'بھیجا جا رہا ہے…',
      'Sent': 'بھیج دیا گیا', 'Delivered': 'پہنچ گیا',
      'Failed to send': 'بھیجنا ناکام رہا', 'Attach': 'منسلک کریں',
      'Failed': 'ناکام', 'Send again': 'دوبارہ بھیجیں', 'Off': 'بند',
      'Next message will be sent as MMS': 'اگلا پیغام MMS کے طور پر بھیجا جائے گا',
      'Call': 'کال', 'Conversation details': 'گفتگو کی تفصیلات',
      'To': 'بنام', 'Name or phone number': 'نام یا فون نمبر',
      'All contacts': 'تمام رابطے', 'No contacts found': 'کوئی رابطہ نہیں ملا',
      'Default SMS app': 'طے شدہ SMS ایپ',
      'Neon Message is your default SMS app': 'Neon Message آپ کی طے شدہ SMS ایپ ہے',
      'Neon Message is not the default SMS app yet': 'Neon Message ابھی طے شدہ SMS ایپ نہیں ہے',
      'Set as default': 'طے شدہ بنائیں',
      'Appearance': 'ظاہری شکل', 'Theme': 'تھیم', 'Light': 'روشن',
      'Dark': 'تاریک', 'System': 'سسٹم', 'Language': 'زبان',
      'Accent color': 'نمایاں رنگ',
      'Liquid glass intensity': 'مائع شیشے کی شدت',
      'Blur, shine and transparency of the docks': 'ڈاکس کی دھندلاہٹ، چمک اور شفافیت',
      'Notifications': 'اطلاعات',
      'Message notifications': 'پیغام کی اطلاعات', 'Sound': 'آواز',
      'Vibration': 'ارتعاش', 'Messaging': 'پیغام رسانی',
      'Delivery reports': 'ترسیل کی رپورٹس',
      'Auto-download MMS': 'MMS خودکار ڈاؤن لوڈ',
      'Block spam & unknown senders': 'اسپام اور نامعلوم بھیجنے والوں کو روکیں',
      'Permissions': 'اجازتیں', 'Read SMS': 'SMS پڑھنا',
      'Send SMS': 'SMS بھیجنا', 'Receive SMS': 'SMS وصول کرنا',
      'Granted': 'دی گئی', 'Not granted': 'نہیں دی گئی',
      'Storage': 'اسٹوریج', 'Messages & cache': 'پیغامات اور کیشے',
      'Clear cache': 'کیشے صاف کریں', 'Cache cleared': 'کیشے صاف ہو گیا',
      'About': 'تعارف', 'Version 1.0.0': 'ورژن 1.0.0',
      'Allow access?': 'رسائی کی اجازت دیں؟', 'Allow': 'اجازت دیں',
      'Not now': 'ابھی نہیں', 'Permission granted': 'اجازت مل گئی',
      'Permission denied': 'اجازت نہیں ملی',
      'Personalization': 'ذاتی ترتیب', 'Icon theme': 'آئیکن تھیم',
      'Liquid glass 3D': 'مائع شیشہ 3D', 'Frosted minimal': 'دھندلا سادہ',
      'Neon glow': 'نیون چمک', 'iOS 26 clear glass': 'iOS 26 شفاف شیشہ',
      'Pastel soft': 'نرم پیسٹل', 'Icon size': 'آئیکن کا سائز',
      'Font': 'فونٹ', 'Font size': 'فونٹ کا سائز',
      'Custom font': 'حسب منشا فونٹ',
      'Choose custom font': 'حسب منشا فونٹ چنیں',
      'Date format': 'تاریخ کی شکل', 'Solar (Jalali)': 'شمسی (جلالی)',
      'Lunar (Hijri)': 'قمری (ہجری)', 'Gregorian': 'عیسوی',
      'Bubble style': 'بلبلے کا انداز', 'Glass': 'شیشہ', 'Solid': 'ٹھوس',
      'Outline': 'خاکہ', 'Bubble tail': 'بلبلے کی دم',
      'Bubble corner radius': 'بلبلے کے کونے کی گولائی',
      'Lock screen': 'لاک اسکرین',
      'Show sender and text': 'بھیجنے والا اور متن دکھائیں',
      'Show sender only': 'صرف بھیجنے والا دکھائیں',
      'Hide content': 'مواد چھپائیں', 'Show number': 'نمبر دکھائیں',
      'At the top': 'اوپر', 'In the text': 'متن میں',
      'Text color': 'متن کا رنگ', 'Sending settings': 'بھیجنے کی ترتیبات',
      'Send with Enter': 'Enter سے بھیجیں', 'Send sound': 'بھیجنے کی آواز',
      'Character counter': 'حروف کا شمار',
      'Remove diacritics': 'اعراب ہٹائیں',
      'Send long messages as MMS': 'لمبے پیغامات MMS کے طور پر بھیجیں',
      'Send group messages as MMS': 'گروپ پیغامات MMS کے طور پر بھیجیں',
      'SIM card': 'سم کارڈ', 'Choose SIM': 'سم چنیں',
      'Default SIM': 'طے شدہ سم',
      'Blocked contacts': 'روکے گئے رابطے', 'Trash': 'ردی کی ٹوکری',
      'Trash is empty': 'ردی کی ٹوکری خالی ہے', 'Restore': 'بحال کریں',
      'Delete forever': 'ہمیشہ کے لیے حذف کریں', 'Empty trash': 'ٹوکری خالی کریں',
      'Moved to trash': 'ٹوکری میں منتقل ہو گیا', 'Restored': 'بحال ہو گیا',
      'Delete permanently? This cannot be undone.': 'مستقل طور پر حذف کریں؟ یہ واپس نہیں ہو سکتا۔',
      'Message deleted': 'پیغام حذف ہو گیا', 'Copy': 'نقل کریں',
      'Copied': 'نقل ہو گیا', 'Forward': 'آگے بھیجیں', 'Delete': 'حذف کریں',
      'Select text': 'متن منتخب کریں',
      'Tap words to select part of the message': 'پیغام کا حصہ منتخب کرنے کے لیے الفاظ پر ٹیپ کریں',
      'Pin': 'پن کریں', 'Unpin': 'پن ہٹائیں',
      'Mute': 'خاموش کریں', 'Unmute': 'آواز بحال کریں', 'Block': 'روکیں',
      'Unblock': 'روک ہٹائیں', 'Lock conversation': 'گفتگو مقفل کریں',
      'Unlock conversation': 'گفتگو کا قفل کھولیں',
      'Chat wallpaper': 'گفتگو کا پس منظر', 'App default': 'ایپ کا طے شدہ',
      'Only for this conversation': 'صرف اس گفتگو کے لیے',
      'Conversation locked': 'گفتگو مقفل ہے',
      'OTP code copied': 'تصدیقی کوڈ نقل ہو گیا',
      'Number copied': 'نمبر نقل ہو گیا', 'Link copied': 'لنک نقل ہو گیا',
      'Open link': 'لنک کھولیں', 'App lock': 'ایپ لاک',
      'Set PIN': 'PIN مقرر کریں', 'Enter PIN': 'PIN درج کریں',
      'Wrong PIN': 'غلط PIN', 'Remove PIN': 'PIN ہٹائیں',
      'Security': 'حفاظت', 'Cancel': 'منسوخ کریں', 'Confirm': 'تصدیق کریں',
      'Save': 'محفوظ کریں', 'Done': 'ہو گیا',
    },
    'ps': {
      'Draft': 'مسوده',
      'Mark as unread': 'نالوستل په نښه کړئ',
      'Delete this conversation?': 'دا خبرې اترې ړنګې شي؟',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'پیغامونه یې کثافاتو ته ځي. له ترتیباتو › پیغام رسونې › کثافاتو څخه یې بیرته راوستلی شئ.',
      'Tap to download': 'د ښکته کولو لپاره ټک وکړئ',
      'Downloading…': 'ښکته کېږي…',
      'Download failed · Tap to retry': 'ښکته نه شو · بیا هڅې ته ټک وکړئ',
      'This MMS expired on the carrier\'s server': 'د دې MMS موده د شرکت پر سرور پای ته رسېدلې',
      'MMS message': 'MMS پیغام',
      'Copy code': 'کوډ کاپي کړئ',
      'Backup': 'بیک اپ',
      'Back up messages': 'د پیغامونو بیک اپ واخلئ',
      'Restore from backup': 'له بیک اپ څخه بیرته راوستل',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'ټول SMS او MMS (له انځورونو او غږ سره) او ستاسو ترتیبات په یوه ‎.zip‎ فایل کې خوندي کېږي چې تاسو یې ټاکئ. بې انټرنېټه کار کوي، هېڅ شی نه پورته کېږي. PIN هېڅکله نه شاملېږي.',
      'Reading messages…': 'پیغامونه لوستل کېږي…',
      'Writing backup file…': 'د بیک اپ فایل لیکل کېږي…',
      'Restoring messages…': 'پیغامونه بیرته راځي…',
      'Backed up {a} SMS and {b} MMS': 'د {a} SMS او {b} MMS بیک اپ واخیستل شو',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS او {b} MMS بیرته راغلل · {c} تکراري پرېښودل شول',
      'Backup failed': 'بیک اپ ناکام شو',
      'Restore failed': 'بیرته راوستل ناکام شو',
      'Set Neon Message as the default SMS app to restore messages': 'د پیغامونو د راوستلو لپاره Neon Message ډیفالټ SMS اپ کړئ',
      'This file is not a Neon Message backup': 'دا فایل د Neon Message بیک اپ نه دی',
      'Restore from this backup?': 'له دې بیک اپ څخه بیرته راوستل؟',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'په تلیفون کې موجود پیغامونه پاتې کېږي، تکراري پرېښودل کېږي. ستاسو ترتیبات د بیک اپ په ترتیباتو بدلېږي.',
      'Source code': 'سرچینه کوډ',
      'Version': 'نسخه',
      'Messages': 'پیغامونه', 'Contacts': 'اړیکې', 'Settings': 'ترتیبات',
      'Search messages': 'پیغامونه ولټوئ', 'Search contacts': 'اړیکې ولټوئ',
      'New message': 'نوی پیغام', 'All': 'ټول', 'Unread': 'نه لوستل شوي',
      'OTP codes': 'د تایید کوډونه', 'Spam': 'سپام', 'Pinned': 'پین شوي',
      'Archived': 'ارشیف شوي', 'Muted': 'غلی شوي',
      'No messages here yet': 'دلته تر اوسه پیغام نشته',
      'Nothing matches your search': 'ستاسو له لټون سره څه ونه موندل شول',
      'Today': 'نن', 'Yesterday': 'پرون', 'Sending…': 'لیږل کیږي…',
      'Sent': 'ولیږل شو', 'Delivered': 'ورسید',
      'Failed to send': 'لیږل ناکام شول', 'Attach': 'ضمیمه کړئ',
      'Failed': 'ناکام', 'Send again': 'بیا ولیږئ', 'Off': 'بند',
      'Next message will be sent as MMS': 'راتلونکی پیغام به د MMS په توګه ولیږل شي',
      'Call': 'زنګ', 'Conversation details': 'د خبرو جزئیات',
      'To': 'ته', 'Name or phone number': 'نوم یا د تلیفون شمیره',
      'All contacts': 'ټولې اړیکې', 'No contacts found': 'هیڅ اړیکه ونه موندل شوه',
      'Default SMS app': 'د SMS ډیفالټ اپلیکیشن',
      'Neon Message is your default SMS app': 'Neon Message ستاسو د SMS ډیفالټ اپلیکیشن دی',
      'Neon Message is not the default SMS app yet': 'Neon Message تر اوسه د SMS ډیفالټ اپلیکیشن نه دی',
      'Set as default': 'ډیفالټ یې کړئ',
      'Appearance': 'بڼه', 'Theme': 'تم', 'Light': 'روښانه',
      'Dark': 'تیاره', 'System': 'سیسټم', 'Language': 'ژبه',
      'Accent color': 'اصلي رنګ',
      'Liquid glass intensity': 'د مایع ښیښې شدت',
      'Blur, shine and transparency of the docks': 'د ډاکونو تیاره والی، ځلا او شفافیت',
      'Notifications': 'خبرتیاوې',
      'Message notifications': 'د پیغام خبرتیاوې', 'Sound': 'غږ',
      'Vibration': 'لړزه', 'Messaging': 'پیغام لیږل',
      'Delivery reports': 'د رسولو راپورونه',
      'Auto-download MMS': 'MMS په اتومات ډول ډاونلوډ کړئ',
      'Block spam & unknown senders': 'سپام او نامعلوم لیږونکي بند کړئ',
      'Permissions': 'اجازې', 'Read SMS': 'SMS لوستل',
      'Send SMS': 'SMS لیږل', 'Receive SMS': 'SMS ترلاسه کول',
      'Granted': 'ورکړل شوې', 'Not granted': 'نه ده ورکړل شوې',
      'Storage': 'زیرمه', 'Messages & cache': 'پیغامونه او کیش',
      'Clear cache': 'کیش پاک کړئ', 'Cache cleared': 'کیش پاک شو',
      'About': 'په اړه', 'Version 1.0.0': 'نسخه 1.0.0',
      'Allow access?': 'لاسرسي ته اجازه ورکوئ؟', 'Allow': 'اجازه ورکړئ',
      'Not now': 'اوس نه', 'Permission granted': 'اجازه ورکړل شوه',
      'Permission denied': 'اجازه رد شوه',
      'Personalization': 'شخصي کول', 'Icon theme': 'د ایکن تم',
      'Liquid glass 3D': 'مایع ښیښه 3D', 'Frosted minimal': 'تیاره ساده',
      'Neon glow': 'نیون ځلا', 'iOS 26 clear glass': 'iOS 26 روښانه ښیښه',
      'Pastel soft': 'نرم پاسټل', 'Icon size': 'د ایکن اندازه',
      'Font': 'فونټ', 'Font size': 'د فونټ اندازه',
      'Custom font': 'خپل فونټ',
      'Choose custom font': 'خپل فونټ وټاکئ',
      'Date format': 'د نیټې بڼه', 'Solar (Jalali)': 'لمریز (جلالي)',
      'Lunar (Hijri)': 'سپوږمیز (هجري)', 'Gregorian': 'میلادي',
      'Bubble style': 'د بلبل سټایل', 'Glass': 'ښیښه', 'Solid': 'کلک',
      'Outline': 'څنډه', 'Bubble tail': 'د بلبل لکۍ',
      'Bubble corner radius': 'د بلبل د کونج ګردوالی',
      'Lock screen': 'د قفل سکرین',
      'Show sender and text': 'لیږونکی او متن وښایاست',
      'Show sender only': 'یوازې لیږونکی وښایاست',
      'Hide content': 'منځپانګه پټه کړئ', 'Show number': 'شمیره وښایاست',
      'At the top': 'په سر کې', 'In the text': 'په متن کې',
      'Text color': 'د متن رنګ', 'Sending settings': 'د لیږلو ترتیبات',
      'Send with Enter': 'په Enter سره ولیږئ', 'Send sound': 'د لیږلو غږ',
      'Character counter': 'د تورو شمیرونکی',
      'Remove diacritics': 'اعراب لرې کړئ',
      'Send long messages as MMS': 'اوږده پیغامونه د MMS په توګه ولیږئ',
      'Send group messages as MMS': 'ډله ایز پیغامونه د MMS په توګه ولیږئ',
      'SIM card': 'سیم کارت', 'Choose SIM': 'سیم وټاکئ',
      'Default SIM': 'ډیفالټ سیم',
      'Blocked contacts': 'بندې شوې اړیکې', 'Trash': 'کثافات',
      'Trash is empty': 'کثافات خالي دي', 'Restore': 'بیا رغول',
      'Delete forever': 'د تل لپاره ړنګ کړئ', 'Empty trash': 'کثافات خالي کړئ',
      'Moved to trash': 'کثافاتو ته ولیږدول شو', 'Restored': 'بیا ورغول شو',
      'Delete permanently? This cannot be undone.': 'په دایمي توګه ړنګ شي؟ دا بیرته نه راګرځي.',
      'Message deleted': 'پیغام ړنګ شو', 'Copy': 'کاپي کړئ',
      'Copied': 'کاپي شو', 'Forward': 'مخ ته ولیږئ', 'Delete': 'ړنګ کړئ',
      'Select text': 'متن وټاکئ',
      'Tap words to select part of the message': 'د پیغام د یوې برخې ټاکلو لپاره په ټکو ټک وکړئ',
      'Pin': 'پین کړئ', 'Unpin': 'پین لرې کړئ',
      'Mute': 'غلی کړئ', 'Unmute': 'غږ فعال کړئ', 'Block': 'بند کړئ',
      'Unblock': 'بند لرې کړئ', 'Lock conversation': 'خبرې قفل کړئ',
      'Unlock conversation': 'د خبرو قفل خلاص کړئ',
      'Chat wallpaper': 'د خبرو شالید', 'App default': 'د اپ ډیفالټ',
      'Only for this conversation': 'یوازې د دې خبرو لپاره',
      'Conversation locked': 'خبرې قفل دي',
      'OTP code copied': 'د تایید کوډ کاپي شو',
      'Number copied': 'شمیره کاپي شوه', 'Link copied': 'لینک کاپي شو',
      'Open link': 'لینک خلاص کړئ', 'App lock': 'د اپلیکیشن قفل',
      'Set PIN': 'PIN وټاکئ', 'Enter PIN': 'PIN دننه کړئ',
      'Wrong PIN': 'غلط PIN', 'Remove PIN': 'PIN لرې کړئ',
      'Security': 'امنیت', 'Cancel': 'لغوه کړئ', 'Confirm': 'تایید کړئ',
      'Save': 'خوندي کړئ', 'Done': 'بشپړ شو',
    },
    'ku': {
      'Draft': 'ڕەشنووس',
      'Mark as unread': 'وەک نەخوێندراوە نیشان بدە',
      'Delete this conversation?': 'ئەم گفتوگۆیە بسڕدرێتەوە؟',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'نامەکانی دەچنە سەتڵی خۆڵ. دەتوانیت لە ڕێکخستنەکان › نامەگۆڕینەوە › سەتڵی خۆڵ بیانگەڕێنیتەوە.',
      'Tap to download': 'بۆ داگرتن دەست لێ بدە',
      'Downloading…': 'دادەگیرێت…',
      'Download failed · Tap to retry': 'داگرتن سەرکەوتوو نەبوو · دووبارە دەست لێ بدە',
      'This MMS expired on the carrier\'s server': 'ماوەی ئەم MMS ـە لە ڕاژەکاری کۆمپانیاکە بەسەرچووە',
      'MMS message': 'نامەی MMS',
      'Copy code': 'کۆدەکە کۆپی بکە',
      'Backup': 'پاشەکەوت',
      'Back up messages': 'پاشەکەوتکردنی نامەکان',
      'Restore from backup': 'گەڕاندنەوە لە پاشەکەوت',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'هەموو SMS و MMS ـەکان (لەگەڵ وێنە و دەنگ) و ڕێکخستنەکانت لە یەک فایلی ‎.zip‎ دا پاشەکەوت دەکرێن کە خۆت هەڵیدەبژێریت. بێ ئینتەرنێت کار دەکات و هیچ شتێک بار ناکرێت. PIN هەرگیز تێدا نییە.',
      'Reading messages…': 'نامەکان دەخوێندرێنەوە…',
      'Writing backup file…': 'فایلی پاشەکەوت دەنووسرێت…',
      'Restoring messages…': 'نامەکان دەگەڕێنرێنەوە…',
      'Backed up {a} SMS and {b} MMS': '{a} SMS و {b} MMS پاشەکەوت کران',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS و {b} MMS گەڕێنرانەوە · {c} دووبارە تێپەڕێنران',
      'Backup failed': 'پاشەکەوت سەرکەوتوو نەبوو',
      'Restore failed': 'گەڕاندنەوە سەرکەوتوو نەبوو',
      'Set Neon Message as the default SMS app to restore messages': 'بۆ گەڕاندنەوەی نامەکان، Neon Message بکە بە بەرنامەی بنەڕەتی SMS',
      'This file is not a Neon Message backup': 'ئەم فایلە پاشەکەوتی Neon Message نییە',
      'Restore from this backup?': 'لەم پاشەکەوتە بگەڕێنرێتەوە؟',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'نامەکانی ئێستای مۆبایل دەمێننەوە و دووبارەکان تێدەپەڕێنرێن. ڕێکخستنەکانت بە هی پاشەکەوتەکە دەگۆڕدرێن.',
      'Source code': 'کۆدی سەرچاوە',
      'Version': 'وەشان',
      'Messages': 'پەیامەکان', 'Contacts': 'پەیوەندییەکان', 'Settings': 'ڕێکخستنەکان',
      'Search messages': 'گەڕان لە پەیامەکان', 'Search contacts': 'گەڕان لە پەیوەندییەکان',
      'New message': 'پەیامی نوێ', 'All': 'هەموو', 'Unread': 'نەخوێندراوە',
      'OTP codes': 'کۆدەکانی پشتڕاستکردنەوە', 'Spam': 'سپام', 'Pinned': 'چەسپێنراوە',
      'Archived': 'ئەرشیفکراوە', 'Muted': 'بێدەنگکراوە',
      'No messages here yet': 'هێشتا لێرە پەیام نییە',
      'Nothing matches your search': 'هیچ شتێک لەگەڵ گەڕانەکەت ناگونجێت',
      'Today': 'ئەمڕۆ', 'Yesterday': 'دوێنێ', 'Sending…': 'دەنێردرێت…',
      'Sent': 'نێردرا', 'Delivered': 'گەیشت',
      'Failed to send': 'ناردن سەرکەوتوو نەبوو', 'Attach': 'هاوپێچ بکە',
      'Failed': 'سەرنەکەوت', 'Send again': 'دووبارە ناردن', 'Off': 'کوژاوە',
      'Next message will be sent as MMS': 'پەیامی داهاتوو وەک MMS دەنێردرێت',
      'Call': 'پەیوەندی', 'Conversation details': 'وردەکاری گفتوگۆ',
      'To': 'بۆ', 'Name or phone number': 'ناو یان ژمارەی تەلەفۆن',
      'All contacts': 'هەموو پەیوەندییەکان', 'No contacts found': 'هیچ پەیوەندییەک نەدۆزرایەوە',
      'Default SMS app': 'ئەپی بنەڕەتی SMS',
      'Neon Message is your default SMS app': 'Neon Message ئەپی بنەڕەتی SMS ـەکەتە',
      'Neon Message is not the default SMS app yet': 'Neon Message هێشتا ئەپی بنەڕەتی SMS نییە',
      'Set as default': 'بیکە بە بنەڕەتی',
      'Appearance': 'ڕووکار', 'Theme': 'بابەت', 'Light': 'ڕووناک',
      'Dark': 'تاریک', 'System': 'سیستەم', 'Language': 'زمان',
      'Accent color': 'ڕەنگی سەرەکی',
      'Liquid glass intensity': 'توندی شووشەی شل',
      'Blur, shine and transparency of the docks': 'تەڵخی، درەوشانەوە و شەفافیەتی دۆکەکان',
      'Notifications': 'ئاگادارکردنەوەکان',
      'Message notifications': 'ئاگادارکردنەوەی پەیام', 'Sound': 'دەنگ',
      'Vibration': 'لەرینەوە', 'Messaging': 'پەیام ناردن',
      'Delivery reports': 'ڕاپۆرتی گەیشتن',
      'Auto-download MMS': 'MMS بە خۆکارانە دابەزێنە',
      'Block spam & unknown senders': 'سپام و نێرەری نەناسراو بلۆک بکە',
      'Permissions': 'مۆڵەتەکان', 'Read SMS': 'خوێندنەوەی SMS',
      'Send SMS': 'ناردنی SMS', 'Receive SMS': 'وەرگرتنی SMS',
      'Granted': 'دراوە', 'Not granted': 'نەدراوە',
      'Storage': 'هەڵگرتن', 'Messages & cache': 'پەیامەکان و کاش',
      'Clear cache': 'کاش پاک بکەرەوە', 'Cache cleared': 'کاش پاککرایەوە',
      'About': 'دەربارە', 'Version 1.0.0': 'وەشان 1.0.0',
      'Allow access?': 'مۆڵەتی دەستڕاگەیشتن دەدەیت؟', 'Allow': 'مۆڵەت بدە',
      'Not now': 'ئێستا نا', 'Permission granted': 'مۆڵەت درا',
      'Permission denied': 'مۆڵەت ڕەتکرایەوە',
      'Personalization': 'تایبەتکردن', 'Icon theme': 'بابەتی ئایکۆن',
      'Liquid glass 3D': 'شووشەی شلی 3D', 'Frosted minimal': 'مات سادە',
      'Neon glow': 'درەوشانەوەی نیۆن', 'iOS 26 clear glass': 'شووشەی شەفافی iOS 26',
      'Pastel soft': 'پاستێلی نەرم', 'Icon size': 'قەبارەی ئایکۆن',
      'Font': 'فۆنت', 'Font size': 'قەبارەی فۆنت',
      'Custom font': 'فۆنتی تایبەت',
      'Choose custom font': 'فۆنتی تایبەت هەڵبژێرە',
      'Date format': 'شێوازی بەروار', 'Solar (Jalali)': 'هەتاوی (جەلالی)',
      'Lunar (Hijri)': 'مانگی (کۆچی)', 'Gregorian': 'زایینی',
      'Bubble style': 'ستایلی بڵق', 'Glass': 'شووشە', 'Solid': 'پڕ',
      'Outline': 'هێڵی', 'Bubble tail': 'کلکی بڵق',
      'Bubble corner radius': 'خڕی گۆشەی بڵق',
      'Lock screen': 'شاشەی قوفڵ',
      'Show sender and text': 'نێرەر و دەق پیشان بدە',
      'Show sender only': 'تەنها نێرەر پیشان بدە',
      'Hide content': 'ناوەڕۆک بشارەوە', 'Show number': 'ژمارە پیشان بدە',
      'At the top': 'لە سەرەوە', 'In the text': 'لە دەقەکەدا',
      'Text color': 'ڕەنگی دەق', 'Sending settings': 'ڕێکخستنی ناردن',
      'Send with Enter': 'بە Enter بنێرە', 'Send sound': 'دەنگی ناردن',
      'Character counter': 'ژمێرەری پیتەکان',
      'Remove diacritics': 'نیشانەکان لاببە',
      'Send long messages as MMS': 'پەیامە درێژەکان وەک MMS بنێرە',
      'Send group messages as MMS': 'پەیامی گرووپ وەک MMS بنێرە',
      'SIM card': 'سیم کارت', 'Choose SIM': 'سیم هەڵبژێرە',
      'Default SIM': 'سیمی بنەڕەتی',
      'Blocked contacts': 'پەیوەندی بلۆککراوەکان', 'Trash': 'زبلدان',
      'Trash is empty': 'زبلدان بەتاڵە', 'Restore': 'گەڕاندنەوە',
      'Delete forever': 'بۆ هەمیشە بسڕەوە', 'Empty trash': 'زبلدان بەتاڵ بکە',
      'Moved to trash': 'گوازرایەوە بۆ زبلدان', 'Restored': 'گەڕێنرایەوە',
      'Delete permanently? This cannot be undone.': 'بە یەکجاری بسڕدرێتەوە؟ ئەمە ناگەڕێتەوە.',
      'Message deleted': 'پەیام سڕایەوە', 'Copy': 'کۆپی بکە',
      'Copied': 'کۆپی کرا', 'Forward': 'بینێرە بۆ پێشەوە', 'Delete': 'بسڕەوە',
      'Select text': 'دەق هەڵبژێرە',
      'Tap words to select part of the message': 'بۆ هەڵبژاردنی بەشێک لە پەیامەکە دەست لە وشەکان بدە',
      'Pin': 'بچەسپێنە', 'Unpin': 'چەسپاندن لاببە',
      'Mute': 'بێدەنگ بکە', 'Unmute': 'دەنگ بکەرەوە', 'Block': 'بلۆک بکە',
      'Unblock': 'بلۆک لاببە', 'Lock conversation': 'گفتوگۆ قوفڵ بکە',
      'Unlock conversation': 'قوفڵی گفتوگۆ بکەرەوە',
      'Chat wallpaper': 'باکگراوندی گفتوگۆ', 'App default': 'بنەڕەتی ئەپ',
      'Only for this conversation': 'تەنها بۆ ئەم گفتوگۆیە',
      'Conversation locked': 'گفتوگۆ قوفڵە',
      'OTP code copied': 'کۆدی پشتڕاستکردنەوە کۆپی کرا',
      'Number copied': 'ژمارە کۆپی کرا', 'Link copied': 'بەستەر کۆپی کرا',
      'Open link': 'بەستەر بکەرەوە', 'App lock': 'قوفڵی ئەپ',
      'Set PIN': 'PIN دابنێ', 'Enter PIN': 'PIN بنووسە',
      'Wrong PIN': 'PIN هەڵەیە', 'Remove PIN': 'PIN لاببە',
      'Security': 'ئاسایش', 'Cancel': 'هەڵوەشاندنەوە', 'Confirm': 'پشتڕاست بکەرەوە',
      'Save': 'پاشەکەوت بکە', 'Done': 'تەواو',
    },
    'ru': {
      'Draft': 'Черновик',
      'Mark as unread': 'Отметить как непрочитанное',
      'Delete this conversation?': 'Удалить этот разговор?',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'Сообщения переместятся в корзину. Восстановить их можно в Настройки › Сообщения › Корзина.',
      'Tap to download': 'Нажмите, чтобы загрузить',
      'Downloading…': 'Загрузка…',
      'Download failed · Tap to retry': 'Не загружено · Нажмите, чтобы повторить',
      'This MMS expired on the carrier\'s server': 'Срок хранения MMS на сервере оператора истёк',
      'MMS message': 'MMS-сообщение',
      'Copy code': 'Копировать код',
      'Backup': 'Резервная копия',
      'Back up messages': 'Сохранить сообщения',
      'Restore from backup': 'Восстановить из копии',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'Все SMS и MMS (с фото и аудио) и настройки сохраняются в один выбранный вами .zip-файл. Работает офлайн, ничего не выгружается. PIN-коды не сохраняются.',
      'Reading messages…': 'Чтение сообщений…',
      'Writing backup file…': 'Запись файла копии…',
      'Restoring messages…': 'Восстановление сообщений…',
      'Backed up {a} SMS and {b} MMS': 'Сохранено: {a} SMS и {b} MMS',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': 'Восстановлено: {a} SMS и {b} MMS · пропущено дубликатов: {c}',
      'Backup failed': 'Не удалось создать копию',
      'Restore failed': 'Не удалось восстановить',
      'Set Neon Message as the default SMS app to restore messages': 'Чтобы восстановить сообщения, сделайте Neon Message приложением SMS по умолчанию',
      'This file is not a Neon Message backup': 'Это не резервная копия Neon Message',
      'Restore from this backup?': 'Восстановить из этой копии?',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'Сообщения на телефоне останутся, дубликаты пропускаются. Настройки заменятся настройками из копии.',
      'Source code': 'Исходный код',
      'Version': 'Версия',
      'Messages': 'Сообщения', 'Contacts': 'Контакты', 'Settings': 'Настройки',
      'Search messages': 'Поиск сообщений', 'Search contacts': 'Поиск контактов',
      'New message': 'Новое сообщение', 'All': 'Все', 'Unread': 'Непрочитанные',
      'OTP codes': 'Коды подтверждения', 'Spam': 'Спам', 'Pinned': 'Закреплённые',
      'Archived': 'В архиве', 'Muted': 'Без звука',
      'No messages here yet': 'Здесь пока нет сообщений',
      'Nothing matches your search': 'Ничего не найдено по вашему запросу',
      'Today': 'Сегодня', 'Yesterday': 'Вчера', 'Sending…': 'Отправка…',
      'Sent': 'Отправлено', 'Delivered': 'Доставлено',
      'Failed to send': 'Не удалось отправить', 'Attach': 'Прикрепить',
      'Failed': 'Ошибка', 'Send again': 'Отправить снова', 'Off': 'Выкл.',
      'Next message will be sent as MMS': 'Следующее сообщение будет отправлено как MMS',
      'Call': 'Позвонить', 'Conversation details': 'Сведения о беседе',
      'To': 'Кому', 'Name or phone number': 'Имя или номер телефона',
      'All contacts': 'Все контакты', 'No contacts found': 'Контакты не найдены',
      'Default SMS app': 'Приложение SMS по умолчанию',
      'Neon Message is your default SMS app': 'Neon Message — ваше приложение SMS по умолчанию',
      'Neon Message is not the default SMS app yet': 'Neon Message пока не является приложением SMS по умолчанию',
      'Set as default': 'Сделать по умолчанию',
      'Appearance': 'Внешний вид', 'Theme': 'Тема', 'Light': 'Светлая',
      'Dark': 'Тёмная', 'System': 'Системная', 'Language': 'Язык',
      'Accent color': 'Акцентный цвет',
      'Liquid glass intensity': 'Интенсивность жидкого стекла',
      'Blur, shine and transparency of the docks': 'Размытие, блеск и прозрачность доков',
      'Notifications': 'Уведомления',
      'Message notifications': 'Уведомления о сообщениях', 'Sound': 'Звук',
      'Vibration': 'Вибрация', 'Messaging': 'Сообщения',
      'Delivery reports': 'Отчёты о доставке',
      'Auto-download MMS': 'Автозагрузка MMS',
      'Block spam & unknown senders': 'Блокировать спам и неизвестных отправителей',
      'Permissions': 'Разрешения', 'Read SMS': 'Чтение SMS',
      'Send SMS': 'Отправка SMS', 'Receive SMS': 'Получение SMS',
      'Granted': 'Разрешено', 'Not granted': 'Не разрешено',
      'Storage': 'Хранилище', 'Messages & cache': 'Сообщения и кэш',
      'Clear cache': 'Очистить кэш', 'Cache cleared': 'Кэш очищен',
      'About': 'О приложении', 'Version 1.0.0': 'Версия 1.0.0',
      'Allow access?': 'Разрешить доступ?', 'Allow': 'Разрешить',
      'Not now': 'Не сейчас', 'Permission granted': 'Разрешение дано',
      'Permission denied': 'Разрешение отклонено',
      'Personalization': 'Персонализация', 'Icon theme': 'Тема значков',
      'Liquid glass 3D': 'Жидкое стекло 3D', 'Frosted minimal': 'Матовый минимализм',
      'Neon glow': 'Неоновое свечение', 'iOS 26 clear glass': 'Прозрачное стекло iOS 26',
      'Pastel soft': 'Мягкая пастель', 'Icon size': 'Размер значков',
      'Font': 'Шрифт', 'Font size': 'Размер шрифта',
      'Custom font': 'Свой шрифт',
      'Choose custom font': 'Выбрать свой шрифт',
      'Date format': 'Формат даты', 'Solar (Jalali)': 'Солнечный (Джалали)',
      'Lunar (Hijri)': 'Лунный (Хиджра)', 'Gregorian': 'Григорианский',
      'Bubble style': 'Стиль пузырька', 'Glass': 'Стекло', 'Solid': 'Сплошной',
      'Outline': 'Контур', 'Bubble tail': 'Хвостик пузырька',
      'Bubble corner radius': 'Скругление углов пузырька',
      'Lock screen': 'Экран блокировки',
      'Show sender and text': 'Показывать отправителя и текст',
      'Show sender only': 'Показывать только отправителя',
      'Hide content': 'Скрывать содержимое', 'Show number': 'Показывать номер',
      'At the top': 'Сверху', 'In the text': 'В тексте',
      'Text color': 'Цвет текста', 'Sending settings': 'Настройки отправки',
      'Send with Enter': 'Отправлять по Enter', 'Send sound': 'Звук отправки',
      'Character counter': 'Счётчик символов',
      'Remove diacritics': 'Убирать диакритику',
      'Send long messages as MMS': 'Длинные сообщения как MMS',
      'Send group messages as MMS': 'Групповые сообщения как MMS',
      'SIM card': 'SIM-карта', 'Choose SIM': 'Выбрать SIM',
      'Default SIM': 'SIM по умолчанию',
      'Blocked contacts': 'Заблокированные контакты', 'Trash': 'Корзина',
      'Trash is empty': 'Корзина пуста', 'Restore': 'Восстановить',
      'Delete forever': 'Удалить навсегда', 'Empty trash': 'Очистить корзину',
      'Moved to trash': 'Перемещено в корзину', 'Restored': 'Восстановлено',
      'Delete permanently? This cannot be undone.': 'Удалить навсегда? Это действие нельзя отменить.',
      'Message deleted': 'Сообщение удалено', 'Copy': 'Копировать',
      'Copied': 'Скопировано', 'Forward': 'Переслать', 'Delete': 'Удалить',
      'Select text': 'Выбрать текст',
      'Tap words to select part of the message': 'Нажимайте слова, чтобы выбрать часть сообщения',
      'Pin': 'Закрепить', 'Unpin': 'Открепить',
      'Mute': 'Без звука', 'Unmute': 'Включить звук', 'Block': 'Заблокировать',
      'Unblock': 'Разблокировать', 'Lock conversation': 'Заблокировать беседу',
      'Unlock conversation': 'Разблокировать беседу',
      'Chat wallpaper': 'Фон чата', 'App default': 'Как в приложении',
      'Only for this conversation': 'Только для этой беседы',
      'Conversation locked': 'Беседа заблокирована',
      'OTP code copied': 'Код подтверждения скопирован',
      'Number copied': 'Номер скопирован', 'Link copied': 'Ссылка скопирована',
      'Open link': 'Открыть ссылку', 'App lock': 'Блокировка приложения',
      'Set PIN': 'Установить PIN', 'Enter PIN': 'Введите PIN',
      'Wrong PIN': 'Неверный PIN', 'Remove PIN': 'Удалить PIN',
      'Security': 'Безопасность', 'Cancel': 'Отмена', 'Confirm': 'Подтвердить',
      'Save': 'Сохранить', 'Done': 'Готово',
    },
    'de': {
      'Draft': 'Entwurf',
      'Mark as unread': 'Als ungelesen markieren',
      'Delete this conversation?': 'Diese Unterhaltung löschen?',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'Die Nachrichten landen im Papierkorb. Wiederherstellen unter Einstellungen › Nachrichten › Papierkorb.',
      'Tap to download': 'Zum Herunterladen tippen',
      'Downloading…': 'Wird geladen…',
      'Download failed · Tap to retry': 'Download fehlgeschlagen · Tippen zum Wiederholen',
      'This MMS expired on the carrier\'s server': 'Diese MMS ist auf dem Server des Anbieters abgelaufen',
      'MMS message': 'MMS-Nachricht',
      'Copy code': 'Code kopieren',
      'Backup': 'Sicherung',
      'Back up messages': 'Nachrichten sichern',
      'Restore from backup': 'Aus Sicherung wiederherstellen',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'Alle SMS und MMS (mit Bildern und Audio) plus Ihre Einstellungen landen in einer .zip-Datei Ihrer Wahl. Funktioniert offline, nichts wird hochgeladen. PINs sind nie enthalten.',
      'Reading messages…': 'Nachrichten werden gelesen…',
      'Writing backup file…': 'Sicherungsdatei wird geschrieben…',
      'Restoring messages…': 'Nachrichten werden wiederhergestellt…',
      'Backed up {a} SMS and {b} MMS': '{a} SMS und {b} MMS gesichert',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS und {b} MMS wiederhergestellt · {c} Duplikate übersprungen',
      'Backup failed': 'Sicherung fehlgeschlagen',
      'Restore failed': 'Wiederherstellung fehlgeschlagen',
      'Set Neon Message as the default SMS app to restore messages': 'Zum Wiederherstellen Neon Message als Standard-SMS-App festlegen',
      'This file is not a Neon Message backup': 'Diese Datei ist keine Neon-Message-Sicherung',
      'Restore from this backup?': 'Aus dieser Sicherung wiederherstellen?',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'Nachrichten auf dem Telefon bleiben, Duplikate werden übersprungen. Ihre Einstellungen werden durch die der Sicherung ersetzt.',
      'Source code': 'Quellcode',
      'Version': 'Version',
      'Messages': 'Nachrichten', 'Contacts': 'Kontakte', 'Settings': 'Einstellungen',
      'Search messages': 'Nachrichten suchen', 'Search contacts': 'Kontakte suchen',
      'New message': 'Neue Nachricht', 'All': 'Alle', 'Unread': 'Ungelesen',
      'OTP codes': 'Bestätigungscodes', 'Spam': 'Spam', 'Pinned': 'Angeheftet',
      'Archived': 'Archiviert', 'Muted': 'Stumm',
      'No messages here yet': 'Noch keine Nachrichten hier',
      'Nothing matches your search': 'Nichts entspricht deiner Suche',
      'Today': 'Heute', 'Yesterday': 'Gestern', 'Sending…': 'Wird gesendet…',
      'Sent': 'Gesendet', 'Delivered': 'Zugestellt',
      'Failed to send': 'Senden fehlgeschlagen', 'Attach': 'Anhängen',
      'Failed': 'Fehlgeschlagen', 'Send again': 'Erneut senden', 'Off': 'Aus',
      'Next message will be sent as MMS': 'Die nächste Nachricht wird als MMS gesendet',
      'Call': 'Anrufen', 'Conversation details': 'Unterhaltungsdetails',
      'To': 'An', 'Name or phone number': 'Name oder Telefonnummer',
      'All contacts': 'Alle Kontakte', 'No contacts found': 'Keine Kontakte gefunden',
      'Default SMS app': 'Standard-SMS-App',
      'Neon Message is your default SMS app': 'Neon Message ist deine Standard-SMS-App',
      'Neon Message is not the default SMS app yet': 'Neon Message ist noch nicht die Standard-SMS-App',
      'Set as default': 'Als Standard festlegen',
      'Appearance': 'Aussehen', 'Theme': 'Design', 'Light': 'Hell',
      'Dark': 'Dunkel', 'System': 'System', 'Language': 'Sprache',
      'Accent color': 'Akzentfarbe',
      'Liquid glass intensity': 'Intensität des Flüssigglases',
      'Blur, shine and transparency of the docks': 'Unschärfe, Glanz und Transparenz der Docks',
      'Notifications': 'Benachrichtigungen',
      'Message notifications': 'Nachrichtenbenachrichtigungen', 'Sound': 'Ton',
      'Vibration': 'Vibration', 'Messaging': 'Nachrichten',
      'Delivery reports': 'Zustellberichte',
      'Auto-download MMS': 'MMS automatisch herunterladen',
      'Block spam & unknown senders': 'Spam und unbekannte Absender blockieren',
      'Permissions': 'Berechtigungen', 'Read SMS': 'SMS lesen',
      'Send SMS': 'SMS senden', 'Receive SMS': 'SMS empfangen',
      'Granted': 'Erteilt', 'Not granted': 'Nicht erteilt',
      'Storage': 'Speicher', 'Messages & cache': 'Nachrichten und Cache',
      'Clear cache': 'Cache leeren', 'Cache cleared': 'Cache geleert',
      'About': 'Über die App', 'Version 1.0.0': 'Version 1.0.0',
      'Allow access?': 'Zugriff erlauben?', 'Allow': 'Erlauben',
      'Not now': 'Nicht jetzt', 'Permission granted': 'Berechtigung erteilt',
      'Permission denied': 'Berechtigung verweigert',
      'Personalization': 'Personalisierung', 'Icon theme': 'Symbolthema',
      'Liquid glass 3D': 'Flüssigglas 3D', 'Frosted minimal': 'Matt minimal',
      'Neon glow': 'Neonleuchten', 'iOS 26 clear glass': 'iOS 26 Klarglas',
      'Pastel soft': 'Sanftes Pastell', 'Icon size': 'Symbolgröße',
      'Font': 'Schriftart', 'Font size': 'Schriftgröße',
      'Custom font': 'Eigene Schriftart',
      'Choose custom font': 'Eigene Schriftart wählen',
      'Date format': 'Datumsformat', 'Solar (Jalali)': 'Solar (Dschalali)',
      'Lunar (Hijri)': 'Lunar (Hidschra)', 'Gregorian': 'Gregorianisch',
      'Bubble style': 'Sprechblasenstil', 'Glass': 'Glas', 'Solid': 'Voll',
      'Outline': 'Kontur', 'Bubble tail': 'Sprechblasenende',
      'Bubble corner radius': 'Eckenradius der Sprechblase',
      'Lock screen': 'Sperrbildschirm',
      'Show sender and text': 'Absender und Text anzeigen',
      'Show sender only': 'Nur Absender anzeigen',
      'Hide content': 'Inhalt ausblenden', 'Show number': 'Nummer anzeigen',
      'At the top': 'Oben', 'In the text': 'Im Text',
      'Text color': 'Textfarbe', 'Sending settings': 'Sende-Einstellungen',
      'Send with Enter': 'Mit Enter senden', 'Send sound': 'Sendeton',
      'Character counter': 'Zeichenzähler',
      'Remove diacritics': 'Diakritika entfernen',
      'Send long messages as MMS': 'Lange Nachrichten als MMS senden',
      'Send group messages as MMS': 'Gruppennachrichten als MMS senden',
      'SIM card': 'SIM-Karte', 'Choose SIM': 'SIM wählen',
      'Default SIM': 'Standard-SIM',
      'Blocked contacts': 'Blockierte Kontakte', 'Trash': 'Papierkorb',
      'Trash is empty': 'Papierkorb ist leer', 'Restore': 'Wiederherstellen',
      'Delete forever': 'Endgültig löschen', 'Empty trash': 'Papierkorb leeren',
      'Moved to trash': 'In den Papierkorb verschoben', 'Restored': 'Wiederhergestellt',
      'Delete permanently? This cannot be undone.': 'Endgültig löschen? Dies kann nicht rückgängig gemacht werden.',
      'Message deleted': 'Nachricht gelöscht', 'Copy': 'Kopieren',
      'Copied': 'Kopiert', 'Forward': 'Weiterleiten', 'Delete': 'Löschen',
      'Select text': 'Text auswählen',
      'Tap words to select part of the message': 'Tippe auf Wörter, um einen Teil der Nachricht auszuwählen',
      'Pin': 'Anheften', 'Unpin': 'Lösen',
      'Mute': 'Stumm schalten', 'Unmute': 'Stummschaltung aufheben', 'Block': 'Blockieren',
      'Unblock': 'Blockierung aufheben', 'Lock conversation': 'Unterhaltung sperren',
      'Unlock conversation': 'Unterhaltung entsperren',
      'Chat wallpaper': 'Chat-Hintergrund', 'App default': 'App-Standard',
      'Only for this conversation': 'Nur für diese Unterhaltung',
      'Conversation locked': 'Unterhaltung gesperrt',
      'OTP code copied': 'Bestätigungscode kopiert',
      'Number copied': 'Nummer kopiert', 'Link copied': 'Link kopiert',
      'Open link': 'Link öffnen', 'App lock': 'App-Sperre',
      'Set PIN': 'PIN festlegen', 'Enter PIN': 'PIN eingeben',
      'Wrong PIN': 'Falsche PIN', 'Remove PIN': 'PIN entfernen',
      'Security': 'Sicherheit', 'Cancel': 'Abbrechen', 'Confirm': 'Bestätigen',
      'Save': 'Speichern', 'Done': 'Fertig',
    },
    'fr': {
      'Draft': 'Brouillon',
      'Mark as unread': 'Marquer comme non lu',
      'Delete this conversation?': 'Supprimer cette conversation ?',
      'Its messages move to Trash. You can restore them from Settings › Messaging › Trash.': 'Les messages vont dans la corbeille. Restaurez-les via Réglages › Messagerie › Corbeille.',
      'Tap to download': 'Touchez pour télécharger',
      'Downloading…': 'Téléchargement…',
      'Download failed · Tap to retry': 'Échec · Touchez pour réessayer',
      'This MMS expired on the carrier\'s server': 'Ce MMS a expiré sur le serveur de l\'opérateur',
      'MMS message': 'Message MMS',
      'Copy code': 'Copier le code',
      'Backup': 'Sauvegarde',
      'Back up messages': 'Sauvegarder les messages',
      'Restore from backup': 'Restaurer une sauvegarde',
      'All SMS and MMS (with pictures and audio) plus your settings go into one .zip file you choose. Works offline — nothing is uploaded. PINs are never included.': 'Tous les SMS et MMS (avec images et audio) et vos réglages sont enregistrés dans un fichier .zip de votre choix. Fonctionne hors ligne, rien n\'est envoyé. Les codes PIN ne sont jamais inclus.',
      'Reading messages…': 'Lecture des messages…',
      'Writing backup file…': 'Écriture du fichier…',
      'Restoring messages…': 'Restauration des messages…',
      'Backed up {a} SMS and {b} MMS': '{a} SMS et {b} MMS sauvegardés',
      'Restored {a} SMS and {b} MMS · {c} duplicates skipped': '{a} SMS et {b} MMS restaurés · {c} doublons ignorés',
      'Backup failed': 'Échec de la sauvegarde',
      'Restore failed': 'Échec de la restauration',
      'Set Neon Message as the default SMS app to restore messages': 'Définissez Neon Message comme application SMS par défaut pour restaurer',
      'This file is not a Neon Message backup': 'Ce fichier n\'est pas une sauvegarde Neon Message',
      'Restore from this backup?': 'Restaurer depuis cette sauvegarde ?',
      'Messages already on this phone stay; duplicates are skipped. Your settings are replaced by the ones in the backup.': 'Les messages déjà présents restent, les doublons sont ignorés. Vos réglages sont remplacés par ceux de la sauvegarde.',
      'Source code': 'Code source',
      'Version': 'Version',
      'Messages': 'Messages', 'Contacts': 'Contacts', 'Settings': 'Réglages',
      'Search messages': 'Rechercher des messages', 'Search contacts': 'Rechercher des contacts',
      'New message': 'Nouveau message', 'All': 'Tout', 'Unread': 'Non lus',
      'OTP codes': 'Codes de vérification', 'Spam': 'Indésirables', 'Pinned': 'Épinglés',
      'Archived': 'Archivés', 'Muted': 'En sourdine',
      'No messages here yet': 'Aucun message ici pour le moment',
      'Nothing matches your search': 'Rien ne correspond à votre recherche',
      'Today': 'Aujourd’hui', 'Yesterday': 'Hier', 'Sending…': 'Envoi…',
      'Sent': 'Envoyé', 'Delivered': 'Distribué',
      'Failed to send': 'Échec de l’envoi', 'Attach': 'Joindre',
      'Failed': 'Échec', 'Send again': 'Renvoyer', 'Off': 'Désactivé',
      'Next message will be sent as MMS': 'Le prochain message sera envoyé en MMS',
      'Call': 'Appeler', 'Conversation details': 'Détails de la conversation',
      'To': 'À', 'Name or phone number': 'Nom ou numéro de téléphone',
      'All contacts': 'Tous les contacts', 'No contacts found': 'Aucun contact trouvé',
      'Default SMS app': 'Application SMS par défaut',
      'Neon Message is your default SMS app': 'Neon Message est votre application SMS par défaut',
      'Neon Message is not the default SMS app yet': 'Neon Message n’est pas encore l’application SMS par défaut',
      'Set as default': 'Définir par défaut',
      'Appearance': 'Apparence', 'Theme': 'Thème', 'Light': 'Clair',
      'Dark': 'Sombre', 'System': 'Système', 'Language': 'Langue',
      'Accent color': 'Couleur d’accent',
      'Liquid glass intensity': 'Intensité du verre liquide',
      'Blur, shine and transparency of the docks': 'Flou, brillance et transparence des docks',
      'Notifications': 'Notifications',
      'Message notifications': 'Notifications de messages', 'Sound': 'Son',
      'Vibration': 'Vibration', 'Messaging': 'Messagerie',
      'Delivery reports': 'Accusés de réception',
      'Auto-download MMS': 'Télécharger automatiquement les MMS',
      'Block spam & unknown senders': 'Bloquer les indésirables et expéditeurs inconnus',
      'Permissions': 'Autorisations', 'Read SMS': 'Lire les SMS',
      'Send SMS': 'Envoyer des SMS', 'Receive SMS': 'Recevoir des SMS',
      'Granted': 'Accordée', 'Not granted': 'Non accordée',
      'Storage': 'Stockage', 'Messages & cache': 'Messages et cache',
      'Clear cache': 'Vider le cache', 'Cache cleared': 'Cache vidé',
      'About': 'À propos', 'Version 1.0.0': 'Version 1.0.0',
      'Allow access?': 'Autoriser l’accès ?', 'Allow': 'Autoriser',
      'Not now': 'Pas maintenant', 'Permission granted': 'Autorisation accordée',
      'Permission denied': 'Autorisation refusée',
      'Personalization': 'Personnalisation', 'Icon theme': 'Thème des icônes',
      'Liquid glass 3D': 'Verre liquide 3D', 'Frosted minimal': 'Dépoli minimal',
      'Neon glow': 'Lueur néon', 'iOS 26 clear glass': 'Verre clair iOS 26',
      'Pastel soft': 'Pastel doux', 'Icon size': 'Taille des icônes',
      'Font': 'Police', 'Font size': 'Taille de la police',
      'Custom font': 'Police personnalisée',
      'Choose custom font': 'Choisir une police personnalisée',
      'Date format': 'Format de date', 'Solar (Jalali)': 'Solaire (Jalali)',
      'Lunar (Hijri)': 'Lunaire (Hégire)', 'Gregorian': 'Grégorien',
      'Bubble style': 'Style de bulle', 'Glass': 'Verre', 'Solid': 'Plein',
      'Outline': 'Contour', 'Bubble tail': 'Queue de bulle',
      'Bubble corner radius': 'Arrondi des coins de la bulle',
      'Lock screen': 'Écran verrouillé',
      'Show sender and text': 'Afficher l’expéditeur et le texte',
      'Show sender only': 'Afficher seulement l’expéditeur',
      'Hide content': 'Masquer le contenu', 'Show number': 'Afficher le numéro',
      'At the top': 'En haut', 'In the text': 'Dans le texte',
      'Text color': 'Couleur du texte', 'Sending settings': 'Réglages d’envoi',
      'Send with Enter': 'Envoyer avec Entrée', 'Send sound': 'Son d’envoi',
      'Character counter': 'Compteur de caractères',
      'Remove diacritics': 'Supprimer les diacritiques',
      'Send long messages as MMS': 'Envoyer les longs messages en MMS',
      'Send group messages as MMS': 'Envoyer les messages de groupe en MMS',
      'SIM card': 'Carte SIM', 'Choose SIM': 'Choisir la SIM',
      'Default SIM': 'SIM par défaut',
      'Blocked contacts': 'Contacts bloqués', 'Trash': 'Corbeille',
      'Trash is empty': 'La corbeille est vide', 'Restore': 'Restaurer',
      'Delete forever': 'Supprimer définitivement', 'Empty trash': 'Vider la corbeille',
      'Moved to trash': 'Déplacé vers la corbeille', 'Restored': 'Restauré',
      'Delete permanently? This cannot be undone.': 'Supprimer définitivement ? Cette action est irréversible.',
      'Message deleted': 'Message supprimé', 'Copy': 'Copier',
      'Copied': 'Copié', 'Forward': 'Transférer', 'Delete': 'Supprimer',
      'Select text': 'Sélectionner le texte',
      'Tap words to select part of the message': 'Touchez les mots pour sélectionner une partie du message',
      'Pin': 'Épingler', 'Unpin': 'Désépingler',
      'Mute': 'Mettre en sourdine', 'Unmute': 'Réactiver le son', 'Block': 'Bloquer',
      'Unblock': 'Débloquer', 'Lock conversation': 'Verrouiller la conversation',
      'Unlock conversation': 'Déverrouiller la conversation',
      'Chat wallpaper': 'Fond de la discussion', 'App default': 'Par défaut de l\'app',
      'Only for this conversation': 'Uniquement pour cette conversation',
      'Conversation locked': 'Conversation verrouillée',
      'OTP code copied': 'Code de vérification copié',
      'Number copied': 'Numéro copié', 'Link copied': 'Lien copié',
      'Open link': 'Ouvrir le lien', 'App lock': 'Verrouillage de l’application',
      'Set PIN': 'Définir le code PIN', 'Enter PIN': 'Saisir le code PIN',
      'Wrong PIN': 'Code PIN incorrect', 'Remove PIN': 'Supprimer le code PIN',
      'Security': 'Sécurité', 'Cancel': 'Annuler', 'Confirm': 'Confirmer',
      'Save': 'Enregistrer', 'Done': 'Terminé',
    },
  };
}
