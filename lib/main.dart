import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'dates.dart';
import 'i18n.dart';

/// Neon Message — a replacement for Android Messages (the SMS app),
/// dressed in iOS 26 Liquid Glass: floating glass docks top and bottom,
/// glass permission sheet, dark/light/system, fa/en/ar with RTL.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
  ));
  SmsBridge.init();
  runApp(const NeonMessageApp());
}

// ---------------------------------------------------------------------------
// Native bridges (Kotlin side: MainActivity.kt)
// ---------------------------------------------------------------------------

/// Runtime permissions, requested through Kotlin (ActivityCompat).
/// Names: sms_read | sms_send | sms_receive | contacts | notifications
/// (Kotlin maps each name to its Android permission).
class PermissionBridge {
  static const _bridge = MethodChannel('neon_message/permissions');

  static Future<bool> request(String name) async {
    try {
      return await _bridge.invokeMethod<bool>('request', {'name': name}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> check(String name) async {
    try {
      return await _bridge.invokeMethod<bool>('check', {'name': name}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// SMS role + telephony access, implemented in Kotlin.
///
/// As the default SMS app (RoleManager ROLE_SMS) Neon Message may read the
/// SMS provider, receive incoming texts and send new ones. Every call
/// degrades to a safe demo fallback when the native side is absent
/// (preview host, role not granted yet), so the UI always works.
class SmsBridge {
  static const _bridge = MethodChannel('neon_message/sms');

  /// Fires whenever the Android SMS provider changes (new incoming text,
  /// a sent text written to the Sent box, read flags...).
  static final changes = StreamController<void>.broadcast();
  static void init() {
    _bridge.setMethodCallHandler((call) async {
      if (call.method == 'smsChanged') changes.add(null);
      return null;
    });
  }

  static Future<List<Map<String, Object?>>> _list(String method,
      [Map<String, Object?>? args]) async {
    try {
      final raw = await _bridge.invokeListMethod<Object?>(method, args);
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map) item.map((k, v) => MapEntry(k.toString(), v)),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Every SMS of one conversation, oldest first.
  static Future<List<Map<String, Object?>>> getMessages(
          int threadId, String address) =>
      _list('getMessages', {'threadId': threadId, 'address': address});

  /// Phone contacts that have a number: {name, number}.
  static Future<List<Map<String, Object?>>> getContacts() =>
      _list('getContacts');

  static Future<void> markRead(int threadId) async {
    try {
      await _bridge.invokeMethod('markRead', {'threadId': threadId});
    } catch (_) {}
  }

  /// Permanently deletes matching SMS from the provider (default app only).
  static Future<void> deleteSms(String address, String body) async {
    try {
      await _bridge.invokeMethod('deleteSms', {'address': address, 'body': body});
    } catch (_) {}
  }

  /// True when Neon Message currently holds the default SMS app role.
  static Future<bool> isDefaultSmsApp() async {
    try {
      return await _bridge.invokeMethod<bool>('isDefaultSmsApp') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Asks Android to make Neon Message the default SMS app
  /// (system role-request dialog). Resolves to the resulting state.
  static Future<bool> requestDefaultSmsApp() async {
    try {
      return await _bridge.invokeMethod<bool>('requestDefaultSmsApp') ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Real SMS threads from the provider. Each map carries:
  /// address (String), name (String, may be empty), body (String, last
  /// message preview), date (int epoch millis or String), unread (int).
  /// Empty list when unavailable — the caller keeps demo data.
  static Future<List<Map<String, Object?>>> getThreads() async {
    try {
      final raw = await _bridge.invokeListMethod<Object?>('getThreads');
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            item.map((k, v) => MapEntry(k.toString(), v)),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Sends one SMS via SmsManager. False when the native side is missing,
  /// the role is not held, or sending failed. [subscriptionId] picks the
  /// SIM (-1 = system default), [deliveryReport] asks Android for a
  /// delivery PendingIntent, [asMms] flags long/group messages that the
  /// user wants sent as MMS (native MMS send is still a skeleton — the
  /// Kotlin side falls back to the SMS path and says so in its comments).
  static Future<bool> sendSms(String address, String text,
      {int subscriptionId = -1,
      bool deliveryReport = false,
      bool asMms = false}) async {
    try {
      return await _bridge.invokeMethod<bool>('sendSms', {
            'address': address,
            'text': text,
            'subscriptionId': subscriptionId,
            'deliveryReport': deliveryReport,
            'asMms': asMms,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Active SIM cards from SubscriptionManager (dual-SIM picker).
  /// Empty when unavailable; the UI then shows demo SIMs in previews.
  static Future<List<SimCard>> getSims() async {
    try {
      final raw = await _bridge.invokeListMethod<Object?>('getSims');
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item is Map)
            SimCard(
              subscriptionId:
                  (item['subscriptionId'] as num?)?.toInt() ?? -1,
              slot: (item['slot'] as num?)?.toInt() ?? 0,
              carrier: '${item['carrier'] ?? ''}',
              number: '${item['number'] ?? ''}',
              displayName: '${item['displayName'] ?? ''}',
            ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      return await _bridge.invokeMethod<bool>('openUrl', {'url': url}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// One SIM card (dual-SIM sending).
class SimCard {
  final int subscriptionId;
  final int slot;
  final String carrier;
  final String number;
  final String displayName;
  const SimCard(
      {required this.subscriptionId,
      required this.slot,
      this.carrier = '',
      this.number = '',
      this.displayName = ''});
  String get label => displayName.isNotEmpty
      ? displayName
      : (carrier.isNotEmpty ? carrier : 'SIM ${slot + 1}');
}

/// Settings persistence through Kotlin SharedPreferences.
class SettingsBridge {
  static const _bridge = MethodChannel('neon_message/settings');

  static Future<Map<String, Object?>> loadAll() async {
    try {
      final raw = await _bridge.invokeMapMethod<String, Object?>('getAll');
      return raw ?? {};
    } on PlatformException {
      return {};
    } on MissingPluginException {
      return {};
    }
  }

  static Future<void> save(String key, Object value) async {
    try {
      await _bridge.invokeMethod('set', {'key': key, 'value': value});
    } on PlatformException {
      // Settings still apply for this session.
    } on MissingPluginException {
      // Non-Android host: keep in-memory only.
    }
  }

  // PIN lock: only a salted SHA-256 hash is stored natively, never the
  // plain PIN. Scope is 'app' or a thread id.
  static Future<bool> setPin(String scope, String pin) async {
    try {
      return await _bridge.invokeMethod<bool>(
              'setPin', {'scope': scope, 'pin': pin}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> verifyPin(String scope, String pin) async {
    try {
      return await _bridge.invokeMethod<bool>(
              'verifyPin', {'scope': scope, 'pin': pin}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<bool> hasPin(String scope) async {
    try {
      return await _bridge.invokeMethod<bool>('hasPin', {'scope': scope}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> clearPin(String scope) async {
    try {
      await _bridge.invokeMethod('clearPin', {'scope': scope});
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
    }
  }

  /// Native document picker for a custom font file. Kotlin copies the
  /// picked file into app storage and returns {path, name}.
  static Future<Map<String, String>?> pickFont() async {
    try {
      final raw =
          await _bridge.invokeMapMethod<String, Object?>('pickFont');
      if (raw == null) return null;
      return {
        'path': '${raw['path'] ?? ''}',
        'name': '${raw['name'] ?? ''}',
      };
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

// ---------------------------------------------------------------------------
// App state
// ---------------------------------------------------------------------------

class AppSettings extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.system;
  String language = 'fa'; // fa | en | ar | tr | ur | ps | ku | ru | de | fr
  int accentIndex = 0;
  double glass = 0.75; // liquid-glass intensity 0..1
  bool notifMessages = true;
  bool notifSound = true;
  bool notifVibrate = false;
  bool deliveryReports = true;
  bool mmsAutoDownload = true;
  bool blockSpam = true;

  // --- Personalization (Saeed's list, 9 Dec) ---
  /// Icon theme 0..4 = models 1..5; Saeed chose model 5 (pastel soft)
  /// as the default, all five stay selectable.
  int iconTheme = 4;
  double iconScale = 1.0;
  String fontFamily = 'Vazirmatn';
  String customFontName = '';
  String customFontPath = '';
  double fontScale = 1.0;
  String dateFormat = 'solar'; // solar (شمسی) | lunar (قمری) | gregorian
  int bubbleStyle = 0; // 0 glass, 1 solid, 2 outline, 3 gradient
  bool bubbleTail = true;
  bool plainWhite = false; // plain white background instead of the glass wallpaper
  double bubbleRadius = 22;
  int lockScreenMode = 0; // 0 show all, 1 sender only, 2 hidden
  bool showNumberAtTop = true; // false: number inside the message area
  int textColorIndex = -1; // -1 = automatic

  // --- Sending ---
  bool sendWithEnter = false;
  bool sendSound = true;
  bool showCharCounter = true;
  bool stripDiacritics = false;
  bool longAsMms = false;
  bool groupAsMms = false;
  int defaultSimId = -1;

  // --- Security / lists ---
  bool appLock = false;
  Set<String> blockedAddresses = {};
  Set<String> lockedThreadIds = {};

  static const accents = <Color>[
    Color(0xFF0A84FF), // iOS blue
    Color(0xFFBF5AF2), // purple
    Color(0xFFFF375F), // pink/red
    Color(0xFF30D158), // green
    Color(0xFFFF9F0A), // orange
    Color(0xFF64D2FF), // cyan
  ];

  /// Ready fonts: Vazirmatn is bundled; the rest are Android system
  /// families (no download needed). A custom file can be picked too.
  static const readyFonts = <(String, String)>[
    ('Vazirmatn', 'وزیرمتن'),
    ('sans-serif', 'System Sans'),
    ('sans-serif-condensed', 'System Condensed'),
    ('serif', 'Serif'),
    ('monospace', 'Monospace'),
    ('cursive', 'Cursive'),
  ];

  static const textColors = <Color>[
    Color(0xFF1C1C1E),
    Color(0xFFFFFFFF),
    Color(0xFF0A84FF),
    Color(0xFFBF5AF2),
    Color(0xFFFF375F),
    Color(0xFF30D158),
    Color(0xFFFF9F0A),
  ];

  Color get accent => accents[accentIndex % accents.length];
  Strings get t => Strings.of(language);

  Color? get customTextColor => textColorIndex < 0
      ? null
      : textColors[textColorIndex % textColors.length];

  Future<void> load() async {
    final m = await SettingsBridge.loadAll();
    themeMode = switch (m['themeMode']) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    language = (m['language'] as String?) ?? language;
    accentIndex = (m['accentIndex'] as num?)?.toInt() ?? accentIndex;
    glass = (m['glass'] as num?)?.toDouble() ?? glass;
    notifMessages = (m['notifMessages'] as bool?) ?? notifMessages;
    notifSound = (m['notifSound'] as bool?) ?? notifSound;
    notifVibrate = (m['notifVibrate'] as bool?) ?? notifVibrate;
    deliveryReports = (m['deliveryReports'] as bool?) ?? deliveryReports;
    mmsAutoDownload = (m['mmsAutoDownload'] as bool?) ?? mmsAutoDownload;
    blockSpam = (m['blockSpam'] as bool?) ?? blockSpam;
    iconTheme = (m['iconTheme'] as num?)?.toInt() ?? iconTheme;
    iconScale = (m['iconScale'] as num?)?.toDouble() ?? iconScale;
    fontFamily = (m['fontFamily'] as String?) ?? fontFamily;
    customFontName = (m['customFontName'] as String?) ?? customFontName;
    customFontPath = (m['customFontPath'] as String?) ?? customFontPath;
    fontScale = (m['fontScale'] as num?)?.toDouble() ?? fontScale;
    dateFormat = (m['dateFormat'] as String?) ?? dateFormat;
    bubbleStyle = (m['bubbleStyle'] as num?)?.toInt() ?? bubbleStyle;
    bubbleTail = (m['bubbleTail'] as bool?) ?? bubbleTail;
    plainWhite = (m['plainWhite'] as bool?) ?? plainWhite;
    kPlainWhite = plainWhite;
    bubbleRadius = (m['bubbleRadius'] as num?)?.toDouble() ?? bubbleRadius;
    lockScreenMode =
        (m['lockScreenMode'] as num?)?.toInt() ?? lockScreenMode;
    showNumberAtTop = (m['showNumberAtTop'] as bool?) ?? showNumberAtTop;
    textColorIndex =
        (m['textColorIndex'] as num?)?.toInt() ?? textColorIndex;
    sendWithEnter = (m['sendWithEnter'] as bool?) ?? sendWithEnter;
    sendSound = (m['sendSound'] as bool?) ?? sendSound;
    showCharCounter = (m['showCharCounter'] as bool?) ?? showCharCounter;
    stripDiacritics = (m['stripDiacritics'] as bool?) ?? stripDiacritics;
    longAsMms = (m['longAsMms'] as bool?) ?? longAsMms;
    groupAsMms = (m['groupAsMms'] as bool?) ?? groupAsMms;
    defaultSimId = (m['defaultSimId'] as num?)?.toInt() ?? defaultSimId;
    appLock = (m['appLock'] as bool?) ?? appLock;
    blockedAddresses = _decodeSet(m['blockedAddresses']);
    lockedThreadIds = _decodeSet(m['lockedThreadIds']);
    GlassIcon.theme = iconTheme;
    GlassIcon.scale = iconScale;
    if (customFontPath.isNotEmpty) {
      await registerCustomFont(customFontPath);
    }
    store.loadFrom(m);
    notifyListeners();
  }

  static Set<String> _decodeSet(Object? raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        return (jsonDecode(raw) as List).map((e) => '$e').toSet();
      } catch (_) {
        return {};
      }
    }
    return {};
  }

  /// Registers a user-picked font file under the family name
  /// 'NeonCustomFont' so ThemeData can use it.
  Future<bool> registerCustomFont(String path) async {
    try {
      final bytes = await io.File(path).readAsBytes();
      final loader = FontLoader('NeonCustomFont')
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      return true;
    } catch (_) {
      return false;
    }
  }

  String get effectiveFont =>
      fontFamily == 'custom' ? 'NeonCustomFont' : fontFamily;

  void _set(String key, Object value, void Function() apply) {
    apply();
    SettingsBridge.save(key, value);
    notifyListeners();
  }

  void setTheme(ThemeMode mode) => _set(
      'themeMode',
      switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      },
      () => themeMode = mode);
  void setLanguage(String code) =>
      _set('language', code, () => language = code);
  void setAccent(int i) => _set('accentIndex', i, () => accentIndex = i);
  void setGlass(double v) => _set('glass', v, () => glass = v);
  void setNotifMessages(bool v) =>
      _set('notifMessages', v, () => notifMessages = v);
  void setNotifSound(bool v) => _set('notifSound', v, () => notifSound = v);
  void setNotifVibrate(bool v) =>
      _set('notifVibrate', v, () => notifVibrate = v);
  void setDeliveryReports(bool v) =>
      _set('deliveryReports', v, () => deliveryReports = v);
  void setMmsAutoDownload(bool v) =>
      _set('mmsAutoDownload', v, () => mmsAutoDownload = v);
  void setBlockSpam(bool v) => _set('blockSpam', v, () => blockSpam = v);
  void setIconTheme(int v) => _set('iconTheme', v, () {
        iconTheme = v;
        GlassIcon.theme = v;
      });
  void setIconScale(double v) => _set('iconScale', v, () {
        iconScale = v;
        GlassIcon.scale = v;
      });
  void setFontFamily(String v) =>
      _set('fontFamily', v, () => fontFamily = v);
  void setCustomFont(String name, String path) {
    _set('customFontName', name, () => customFontName = name);
    _set('customFontPath', path, () => customFontPath = path);
    setFontFamily('custom');
  }

  void setFontScale(double v) => _set('fontScale', v, () => fontScale = v);
  void setDateFormat(String v) =>
      _set('dateFormat', v, () => dateFormat = v);
  void setBubbleStyle(int v) =>
      _set('bubbleStyle', v, () => bubbleStyle = v);
  void setBubbleTail(bool v) => _set('bubbleTail', v, () => bubbleTail = v);
  void setPlainWhite(bool v) => _set('plainWhite', v, () {
        plainWhite = v;
        kPlainWhite = v;
      });
  void setBubbleRadius(double v) =>
      _set('bubbleRadius', v, () => bubbleRadius = v);
  void setLockScreenMode(int v) =>
      _set('lockScreenMode', v, () => lockScreenMode = v);
  void setShowNumberAtTop(bool v) =>
      _set('showNumberAtTop', v, () => showNumberAtTop = v);
  void setTextColorIndex(int v) =>
      _set('textColorIndex', v, () => textColorIndex = v);
  void setSendWithEnter(bool v) =>
      _set('sendWithEnter', v, () => sendWithEnter = v);
  void setSendSound(bool v) => _set('sendSound', v, () => sendSound = v);
  void setShowCharCounter(bool v) =>
      _set('showCharCounter', v, () => showCharCounter = v);
  void setStripDiacritics(bool v) =>
      _set('stripDiacritics', v, () => stripDiacritics = v);
  void setLongAsMms(bool v) => _set('longAsMms', v, () => longAsMms = v);
  void setGroupAsMms(bool v) => _set('groupAsMms', v, () => groupAsMms = v);
  void setDefaultSimId(int v) =>
      _set('defaultSimId', v, () => defaultSimId = v);
  void setAppLock(bool v) => _set('appLock', v, () => appLock = v);

  void toggleBlocked(String address) {
    final next = {...blockedAddresses};
    next.contains(address) ? next.remove(address) : next.add(address);
    _set('blockedAddresses', jsonEncode(next.toList()),
        () => blockedAddresses = next);
  }

  void toggleThreadLocked(String threadId) {
    final next = {...lockedThreadIds};
    next.contains(threadId) ? next.remove(threadId) : next.add(threadId);
    _set('lockedThreadIds', jsonEncode(next.toList()),
        () => lockedThreadIds = next);
  }
}

// ---------------------------------------------------------------------------
// Trash store: deleted messages wait here for restore / permanent delete.
// Persisted as JSON in SharedPreferences through the settings channel.
// ---------------------------------------------------------------------------

class TrashItem {
  final String threadId;
  final String name;
  final String address;
  final String text;
  final bool mine;
  final String time;
  final int deletedAt;
  const TrashItem(
      {required this.threadId,
      required this.name,
      required this.address,
      required this.text,
      required this.mine,
      required this.time,
      required this.deletedAt});
  Map<String, Object?> toJson() => {
        'threadId': threadId,
        'name': name,
        'address': address,
        'text': text,
        'mine': mine,
        'time': time,
        'deletedAt': deletedAt,
      };
  factory TrashItem.fromJson(Map<String, Object?> m) => TrashItem(
        threadId: '${m['threadId'] ?? ''}',
        name: '${m['name'] ?? ''}',
        address: '${m['address'] ?? ''}',
        text: '${m['text'] ?? ''}',
        mine: m['mine'] == true,
        time: '${m['time'] ?? ''}',
        deletedAt: (m['deletedAt'] as num?)?.toInt() ?? 0,
      );
}

class NeonStore extends ChangeNotifier {
  List<TrashItem> trash = [];

  void loadFrom(Map<String, Object?> m) {
    final raw = m['trashItems'];
    if (raw is String && raw.isNotEmpty) {
      try {
        trash = [
          for (final e in jsonDecode(raw) as List)
            if (e is Map)
              TrashItem.fromJson(
                  e.map((k, v) => MapEntry(k.toString(), v))),
        ];
      } catch (_) {
        trash = [];
      }
    }
  }

  void _persist() {
    SettingsBridge.save(
        'trashItems', jsonEncode([for (final i in trash) i.toJson()]));
    notifyListeners();
  }

  void moveToTrash(SmsThread thread, SmsMessage message) {
    trash.insert(
        0,
        TrashItem(
          threadId: thread.id,
          name: thread.name,
          address: thread.address,
          text: message.text,
          mine: message.mine,
          time: message.time,
          deletedAt: DateTime.now().millisecondsSinceEpoch,
        ));
    _persist();
  }

  void remove(TrashItem item) {
    trash.remove(item);
    _persist();
  }

  void clear() {
    for (final item in trash) {
      SmsBridge.deleteSms(item.address, item.text);
    }
    trash = [];
    _persist();
  }
}

/// App-wide trash store (single instance).
final store = NeonStore();

/// Strips Latin diacritics/accents (é→e, ü→u, ñ→n, ç→c …) for the
/// "remove Latin marks when sending" option. Persian/Arabic text is
/// left untouched.
String stripLatinDiacritics(String input) {
  const map = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
    'ă': 'a', 'ą': 'a', 'æ': 'ae', 'ç': 'c', 'ć': 'c', 'ĉ': 'c', 'ċ': 'c',
    'č': 'c', 'ď': 'd', 'đ': 'd', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ē': 'e', 'ĕ': 'e', 'ė': 'e', 'ę': 'e', 'ě': 'e', 'ĝ': 'g', 'ğ': 'g',
    'ġ': 'g', 'ģ': 'g', 'ĥ': 'h', 'ħ': 'h', 'ì': 'i', 'í': 'i', 'î': 'i',
    'ï': 'i', 'ĩ': 'i', 'ī': 'i', 'ĭ': 'i', 'į': 'i', 'ı': 'i', 'ĵ': 'j',
    'ķ': 'k', 'ĺ': 'l', 'ļ': 'l', 'ľ': 'l', 'ŀ': 'l', 'ł': 'l', 'ñ': 'n',
    'ń': 'n', 'ņ': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
    'ö': 'o', 'ø': 'o', 'ō': 'o', 'ŏ': 'o', 'ő': 'o', 'œ': 'oe', 'ŕ': 'r',
    'ŗ': 'r', 'ř': 'r', 'ś': 's', 'ŝ': 's', 'ş': 's', 'š': 's', 'ß': 'ss',
    'ţ': 't', 'ť': 't', 'ŧ': 't', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
    'ũ': 'u', 'ū': 'u', 'ŭ': 'u', 'ů': 'u', 'ű': 'u', 'ų': 'u', 'ý': 'y',
    'ÿ': 'y', 'ŷ': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z', 'þ': 'th', 'ð': 'd',
  };
  final out = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    final lower = ch.toLowerCase();
    final mapped = map[lower];
    if (mapped == null) {
      out.write(ch);
    } else {
      out.write(ch == lower ? mapped : mapped.toUpperCase());
    }
  }
  return out.toString();
}

// ---------------------------------------------------------------------------
// SMS data model + demo data (Iranian-flavoured, local only)
// ---------------------------------------------------------------------------

/// What kind of sender a thread belongs to — drives the filter chips.
enum SmsCategory { personal, service, otp, spam }

/// Delivery state of an outgoing SMS (text label, no tick marks).
enum DeliveryStatus { sending, sent, delivered, failed }

class SmsMessage {
  final String text;
  final bool mine;
  final String time;
  final bool isMms;
  final int date; // epoch millis, 0 when unknown
  DeliveryStatus? status; // outgoing messages only
  SmsMessage(this.text,
      {this.mine = false,
      this.time = '',
      this.isMms = false,
      this.date = 0,
      this.status});
}

class SmsThread {
  final String id;
  final String name; // contact / sender name, '' when number-only
  final String address; // phone number or short code
  final String initials;
  final List<Color> avatarColors;
  final SmsCategory category;
  bool pinned;
  bool archived;
  bool muted;
  int unread;
  int threadId; // Android provider thread_id, -1 for a new conversation
  int lastDate;
  final List<SmsMessage> messages;

  SmsThread({
    this.threadId = -1,
    this.lastDate = 0,
    required this.id,
    required this.name,
    required this.address,
    required this.initials,
    required this.avatarColors,
    this.category = SmsCategory.personal,
    this.pinned = false,
    this.archived = false,
    this.muted = false,
    this.unread = 0,
    required this.messages,
  });

  String get displayName => name.isNotEmpty ? name : address;
  SmsMessage get last => messages.last;
}

class SmsContact {
  final String name;
  final String number;
  final String initials;
  final List<Color> avatarColors;
  const SmsContact(this.name, this.number, this.initials, this.avatarColors);
}


/// Best-effort category guess for real threads coming from the provider.
/// Nothing is ever guessed as spam: only the user marks spam.
SmsCategory guessCategory(String name, String body, [String address = '']) {
  final lower = body.toLowerCase();
  if (body.contains('رمز') ||
      body.contains('کد تایید') ||
      body.contains('کد ورود') ||
      lower.contains('otp') ||
      lower.contains('code')) {
    return SmsCategory.otp;
  }
  final digits = address.replaceAll(RegExp(r'[^0-9+]'), '');
  final isMobile = RegExp(r'^(\+?98|0)?9\d{9}$').hasMatch(digits) ||
      (digits.startsWith('+') && digits.length >= 11);
  if (address.isNotEmpty && !isMobile && name.isEmpty) {
    return SmsCategory.service;
  }
  return SmsCategory.personal;
}

String formatSmsDate(Object? raw, Strings t,
    {String dateFormat = 'solar'}) {
  final millis = raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}');
  if (millis == null || millis <= 0) return raw is String ? raw : '';
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(dt.year, dt.month, dt.day);
  if (day == today) {
    return '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }
  if (day == today.subtract(const Duration(days: 1))) return t.yesterday;
  return formatDateShort(dt, dateFormat, t.code);
}

/// Turns one provider map (see [SmsBridge.getThreads]) into a thread.
SmsThread threadFromMap(Map<String, Object?> m, int index, Strings t,
    {String dateFormat = 'solar'}) {
  final address = '${m['address'] ?? ''}';
  final name = '${m['name'] ?? ''}';
  final body = '${m['body'] ?? ''}';
  const palettes = <List<Color>>[
    [Color(0xFF0A84FF), Color(0xFF64D2FF)],
    [Color(0xFFBF5AF2), Color(0xFFFF375F)],
    [Color(0xFF30D158), Color(0xFF64D2FF)],
    [Color(0xFFFF9F0A), Color(0xFFFF375F)],
  ];
  final display = name.isNotEmpty ? name : address;
  final threadId = (m['threadId'] as num?)?.toInt() ?? -1;
  final date = (m['date'] as num?)?.toInt() ?? 0;
  return SmsThread(
    id: threadId > 0 ? 't$threadId' : 'thread-$address',
    threadId: threadId,
    lastDate: date,
    name: name,
    address: address,
    initials: display.isEmpty ? '؟' : display[0],
    avatarColors: palettes[index % palettes.length],
    category: guessCategory(name, body, address),
    unread: (m['unread'] as num?)?.toInt() ?? 0,
    messages: [
        SmsMessage(body,
            mine: m['mine'] == true,
            date: date,
            time: formatSmsDate(m['date'], t, dateFormat: dateFormat))
      ],
  );
}

/// Time label inside a conversation: HH:mm today, otherwise date + time.
String messageTime(int millis, Strings t, String dateFormat) {
  if (millis <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(millis);
  final hm = '${dt.hour.toString().padLeft(2, '0')}:'
      '${dt.minute.toString().padLeft(2, '0')}';
  final now = DateTime.now();
  if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
    return hm;
  }
  return '${formatDateShort(dt, dateFormat, t.code)} $hm';
}

SmsMessage messageFromMap(Map<String, Object?> m, Strings t, String dateFormat) {
  final date = (m['date'] as num?)?.toInt() ?? 0;
  final mine = m['mine'] == true;
  return SmsMessage('${m['body'] ?? ''}',
      mine: mine,
      date: date,
      time: messageTime(date, t, dateFormat),
      status: !mine
          ? null
          : switch ('${m['status']}') {
              'failed' => DeliveryStatus.failed,
              'sending' => DeliveryStatus.sending,
              'delivered' => DeliveryStatus.delivered,
              _ => DeliveryStatus.sent,
            });
}

/// True when the user moved this message to Neon Message's trash.
bool isTrashed(String address, SmsMessage m) {
  for (final item in store.trash) {
    if (item.address == address &&
        item.text == m.text &&
        item.mine == m.mine &&
        (m.date == 0 || m.date <= item.deletedAt)) {
      return true;
    }
  }
  return false;
}

/// Contacts read from the phone (READ_CONTACTS). Filled by the shell.
List<SmsContact> deviceContacts = [];

SmsContact contactFromMap(Map<String, Object?> m, int index) {
  const palettes = <List<Color>>[
    [Color(0xFF0A84FF), Color(0xFF64D2FF)],
    [Color(0xFFBF5AF2), Color(0xFFFF375F)],
    [Color(0xFF30D158), Color(0xFF64D2FF)],
    [Color(0xFFFF9F0A), Color(0xFFFF375F)],
    [Color(0xFF5E5CE6), Color(0xFFBF5AF2)],
  ];
  final name = '${m['name'] ?? ''}'.trim();
  final number = '${m['number'] ?? ''}'.trim();
  final display = name.isNotEmpty ? name : number;
  return SmsContact(display, number, display.isEmpty ? '?' : display.characters.first,
      palettes[index % palettes.length]);
}

// ---------------------------------------------------------------------------
// Liquid Glass primitives (iOS 26)
// ---------------------------------------------------------------------------

/// Vibrant gradient wallpaper that shows through every glass surface.
/// Mirrors [AppSettings.plainWhite] for widgets that only get `dark`.
bool kPlainWhite = false;

class Wallpaper extends StatelessWidget {
  final bool dark;
  final Color accent;
  const Wallpaper({super.key, required this.dark, required this.accent});

  @override
  Widget build(BuildContext context) {
    if (kPlainWhite) return const ColoredBox(color: Colors.white);
    final colors = dark
        ? const [Color(0xFF0B1026), Color(0xFF1B1040), Color(0xFF062A3A)]
        : const [Color(0xFFDCEBFF), Color(0xFFF3E8FF), Color(0xFFFFE9F2)];
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors,
            ),
          ),
        ),
        // Soft colour blobs the glass can refract.
        _blob(const Alignment(-1.1, -0.85), 340,
            accent.withValues(alpha: dark ? 0.55 : 0.45)),
        _blob(const Alignment(1.15, -0.35), 300,
            const Color(0xFFBF5AF2).withValues(alpha: dark ? 0.5 : 0.4)),
        _blob(const Alignment(0.9, 0.95), 360,
            const Color(0xFFFF375F).withValues(alpha: dark ? 0.45 : 0.35)),
        _blob(const Alignment(-1.0, 0.75), 280,
            const Color(0xFF30D158).withValues(alpha: dark ? 0.4 : 0.3)),
      ],
    );
  }

  Widget _blob(Alignment align, double size, Color color) {
    return Align(
      alignment: align,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}

/// A floating liquid-glass surface: backdrop blur + translucent fill +
/// specular top edge highlight + soft shadow. Used for both docks,
/// cards, bubbles and sheets.
class Glass extends StatelessWidget {
  final Widget child;
  final double radius;
  final double intensity; // 0..1
  final EdgeInsetsGeometry padding;
  final bool dark;

  const Glass({
    super.key,
    required this.child,
    required this.dark,
    this.radius = 28,
    this.intensity = 0.75,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final blur = 8 + intensity * 22;
    final fillAlpha = dark ? 0.16 + intensity * 0.14 : 0.34 + intensity * 0.26;
    final border = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: border,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.45 : 0.16),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: border,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: border,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.white.withValues(alpha: fillAlpha + 0.10),
                  Colors.white.withValues(alpha: fillAlpha),
                ],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: dark ? 0.28 : 0.65),
                width: 1.1,
              ),
            ),
            child: Stack(
              children: [
                // Specular highlight sweeping the top edge.
                Positioned(
                  top: 0,
                  left: 18,
                  right: 18,
                  child: Container(
                    height: 1.6,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: [
                        Colors.white.withValues(alpha: 0),
                        Colors.white.withValues(alpha: 0.55 + intensity * 0.4),
                        Colors.white.withValues(alpha: 0),
                      ]),
                    ),
                  ),
                ),
                child,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Harmonious gradient hues for the glass icon system. Every dock,
/// menu and sheet icon gets its own iOS-Settings-like colour pair.
class GlassPalette {
  static const blue = [Color(0xFF32ADE6), Color(0xFF0A84FF)];
  static const indigo = [Color(0xFF7D7AFF), Color(0xFF5E5CE6)];
  static const violet = [Color(0xFFDA8FFF), Color(0xFFBF5AF2)];
  static const pink = [Color(0xFFFF6482), Color(0xFFFF375F)];
  static const red = [Color(0xFFFF6961), Color(0xFFFF3B30)];
  static const orange = [Color(0xFFFFB340), Color(0xFFFF9500)];
  static const amber = [Color(0xFFFFD60A), Color(0xFFFF9F0A)];
  static const green = [Color(0xFF30DB5B), Color(0xFF28CD41)];
  static const teal = [Color(0xFF64D2FF), Color(0xFF30B0C7)];
  static const cyan = [Color(0xFF70D7FF), Color(0xFF32ADE6)];
  static const slate = [Color(0xFFAEAEB2), Color(0xFF636366)];
}

/// Modern glass icon tile with FIVE selectable themes (Saeed picked
/// model 5, pastel soft, as the default; all five live in
/// Personalization):
///  0 = model 1 liquid-glass 3D glossy gradient + coloured glow
///  1 = model 2 frosted minimal: white frosted circle, thin glyph
///  2 = model 3 neon glow: dark tile, neon outline + glowing glyph
///  3 = model 4 iOS 26 clear glass: transparent, white rim-light glyph
///  4 = model 5 pastel soft: pastel squircle, chunky coloured glyph
class GlassIcon extends StatelessWidget {
  /// Current theme/scale, driven by AppSettings (static so every dock
  /// and menu icon follows without threading params everywhere).
  static int theme = 4;
  static double scale = 1.0;

  final IconData icon;
  final List<Color> colors;
  final double size;
  final bool circle;
  final bool muted; // unselected dock tab: softer colour, weaker glow
  final double glow; // shadow strength multiplier
  final int? themeOverride; // personalization previews
  final String? semanticLabel;
  const GlassIcon({
    super.key,
    required this.icon,
    required this.colors,
    this.size = 38,
    this.circle = false,
    this.muted = false,
    this.glow = 1,
    this.themeOverride,
    this.semanticLabel,
  });

  Color _pastel(Color c) => Color.lerp(c, Colors.white, 0.62)!;
  Color _deep(Color c) => Color.lerp(c, const Color(0xFF1C1C1E), 0.18)!;

  @override
  Widget build(BuildContext context) {
    final t = themeOverride ?? theme;
    final sz = size * (themeOverride == null ? scale : 1.0);
    final radius = circle || t == 1 || t == 3 ? sz / 2 : sz * 0.32;
    final a = muted ? 0.55 : 0.92;

    late final BoxDecoration decoration;
    late final Color glyphColor;
    var glyphShadow = <Shadow>[
      Shadow(
        color: Colors.black.withValues(alpha: 0.22),
        blurRadius: 4,
        offset: const Offset(0, 1.5),
      ),
    ];
    var specular = 0.55;

    switch (t) {
      case 1: // Frosted minimal
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: muted ? 0.35 : 0.62),
              Colors.white.withValues(alpha: muted ? 0.22 : 0.4),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.85), width: 1.1),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16 * glow),
              blurRadius: sz * 0.42,
              offset: Offset(0, sz * 0.16),
            ),
          ],
        );
        glyphColor = _deep(colors.last).withValues(alpha: muted ? 0.7 : 1);
        glyphShadow = const [];
        specular = 0.7;
      case 2: // Neon glow
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          color: const Color(0xFF0B1026).withValues(alpha: muted ? 0.55 : 0.82),
          border: Border.all(
              color: colors.last.withValues(alpha: muted ? 0.55 : 0.95),
              width: 1.6),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.35 : 0.75) * glow),
              blurRadius: sz * 0.55 * glow,
              spreadRadius: 1,
            ),
          ],
        );
        glyphColor = colors.first;
        glyphShadow = [
          Shadow(color: colors.last, blurRadius: 9),
          Shadow(color: colors.last.withValues(alpha: 0.8), blurRadius: 18),
        ];
        specular = 0.12;
      case 3: // iOS 26 clear glass
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: muted ? 0.14 : 0.30),
              Colors.white.withValues(alpha: muted ? 0.05 : 0.12),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: muted ? 0.55 : 0.9),
              width: 1.3),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18 * glow),
              blurRadius: sz * 0.4,
              offset: Offset(0, sz * 0.14),
            ),
          ],
        );
        glyphColor = Colors.white.withValues(alpha: muted ? 0.8 : 1);
        glyphShadow = [
          Shadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 5,
              offset: const Offset(0, 1)),
        ];
        specular = 0.85;
      case 4: // Pastel soft (default)
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              _pastel(colors.first).withValues(alpha: muted ? 0.65 : 0.95),
              _pastel(colors.last).withValues(alpha: muted ? 0.65 : 0.95),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: 0.9), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.22 : 0.38) * glow),
              blurRadius: sz * 0.48 * glow,
              offset: Offset(0, sz * 0.18),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08 * glow),
              blurRadius: sz * 0.3,
              offset: Offset(0, sz * 0.1),
            ),
          ],
        );
        glyphColor = _deep(colors.last).withValues(alpha: muted ? 0.75 : 1);
        glyphShadow = const [];
        specular = 0.65;
      default: // 0 liquid-glass 3D
        decoration = BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colors.first.withValues(alpha: a),
              colors.last.withValues(alpha: a),
            ],
          ),
          border: Border.all(
              color: Colors.white.withValues(alpha: muted ? 0.45 : 0.7),
              width: 1.1),
          boxShadow: [
            BoxShadow(
              color: colors.last.withValues(alpha: (muted ? 0.28 : 0.5) * glow),
              blurRadius: sz * 0.5 * glow,
              offset: Offset(0, sz * 0.2),
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14 * glow),
              blurRadius: sz * 0.35,
              offset: Offset(0, sz * 0.12),
            ),
          ],
        );
        glyphColor = Colors.white.withValues(alpha: muted ? 0.92 : 1);
    }

    final tile = Container(
      width: sz,
      height: sz,
      decoration: decoration,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              top: 1.5,
              left: sz * 0.14,
              right: sz * 0.14,
              height: sz * 0.42,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(sz * 0.3),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.white
                          .withValues(alpha: muted ? specular * 0.6 : specular),
                      Colors.white.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
            Icon(
              icon,
              size: sz * (t == 4 ? 0.58 : 0.56),
              color: glyphColor,
              shadows: glyphShadow,
            ),
          ],
        ),
      ),
    );
    return semanticLabel == null
        ? tile
        : Semantics(label: semanticLabel, child: tile);
  }
}

/// Dock action button: a circular glass icon tile with a coloured glow.
class GlassIconButton extends StatelessWidget {
  final IconData icon;
  final bool dark;
  final double intensity;
  final List<Color> colors;
  final bool badge;
  final VoidCallback? onTap;
  final double size;

  const GlassIconButton({
    super.key,
    required this.icon,
    required this.dark,
    required this.intensity,
    this.colors = GlassPalette.blue,
    this.badge = false,
    this.onTap,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GlassIcon(icon: icon, colors: colors, size: size, circle: true),
          if (badge)
            PositionedDirectional(
              end: -1,
              top: -1,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                  color: const Color(0xFFFF375F),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: dark ? Colors.black : Colors.white, width: 1.6),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Gradient initial avatar. Plain circle — an SMS sender has no
/// presence state to show.
class Avatar extends StatelessWidget {
  final String initials;
  final List<Color> colors;
  final double size;
  const Avatar({
    super.key,
    required this.initials,
    required this.colors,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: colors),
        border:
            Border.all(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
        boxShadow: [
          BoxShadow(
              color: colors.last.withValues(alpha: 0.45),
              blurRadius: 14,
              offset: const Offset(0, 6)),
        ],
      ),
      child: Text(initials,
          style: TextStyle(
              color: Colors.white,
              fontSize: size * 0.42,
              fontWeight: FontWeight.w800)),
    );
  }
}

// ---------------------------------------------------------------------------
// App root
// ---------------------------------------------------------------------------

class NeonMessageApp extends StatefulWidget {
  const NeonMessageApp({super.key});
  @override
  State<NeonMessageApp> createState() => _NeonMessageAppState();
}

class _NeonMessageAppState extends State<NeonMessageApp> {
  final settings = AppSettings();

  @override
  void initState() {
    super.initState();
    settings.load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final accent = settings.accent;
        GlassIcon.theme = settings.iconTheme;
        GlassIcon.scale = settings.iconScale;
        ThemeData theme(Brightness b) => ThemeData(
              useMaterial3: true,
              brightness: b,
              fontFamily: settings.effectiveFont,
              colorScheme: ColorScheme.fromSeed(
                  seedColor: accent, brightness: b),
              scaffoldBackgroundColor: Colors.transparent,
            );
        return MaterialApp(
          title: 'Neon Message',
          debugShowCheckedModeBanner: false,
          theme: theme(Brightness.light),
          darkTheme: theme(Brightness.dark),
          themeMode: settings.plainWhite ? ThemeMode.light : settings.themeMode,
          // ps/ku have no Material localizations; fall back to fa for
          // framework strings while UI strings stay Pashto/Sorani.
          locale: Locale(
              const {'ps', 'ku'}.contains(settings.language)
                  ? 'fa'
                  : settings.language),
          supportedLocales: const [
            Locale('fa'), Locale('en'), Locale('ar'), Locale('tr'),
            Locale('ur'), Locale('ru'), Locale('de'), Locale('fr'),
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(settings.fontScale)),
            child: Directionality(
              textDirection: settings.t.isRtl
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Shell(settings: settings),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Shell: wallpaper + floating TOP DOCK + pages + floating BOTTOM DOCK
// Tabs: Messages / Contacts / Settings — a plain SMS app.
// ---------------------------------------------------------------------------

class Shell extends StatefulWidget {
  final AppSettings settings;
  const Shell({super.key, required this.settings});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int tab = 0;
  bool _appUnlocked = false;
  bool _lockChecked = false;
  List<SmsThread> threads = [];
  List<SmsContact> get contacts => deviceContacts;
  StreamSubscription<void>? _changesSub;
  Timer? _debounce;

  AppSettings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changesSub = SmsBridge.changes.stream.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _loadRealThreads);
    });
    _checkAppLock();
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changesSub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reloadAll();
  }

  /// First run: ask to become the default SMS app (Android then grants the
  /// SMS permissions), then contacts and notifications, then load data.
  Future<void> _bootstrap() async {
    await _reloadAll();
    if (!await SmsBridge.isDefaultSmsApp()) {
      await SmsBridge.requestDefaultSmsApp();
    }
    if (!await PermissionBridge.check('sms_read')) {
      await PermissionBridge.request('sms_read');
    }
    if (!await PermissionBridge.check('contacts')) {
      await PermissionBridge.request('contacts');
    }
    if (!await PermissionBridge.check('notifications')) {
      await PermissionBridge.request('notifications');
    }
    await _reloadAll();
  }

  Future<void> _reloadAll() async {
    await Future.wait([_loadRealThreads(), _loadContacts()]);
  }

  Future<void> _loadContacts() async {
    final raw = await SmsBridge.getContacts();
    if (!mounted) return;
    setState(() {
      deviceContacts = [
        for (var i = 0; i < raw.length; i++) contactFromMap(raw[i], i),
      ];
    });
  }

  Future<void> _checkAppLock() async {
    // Give settings a moment to load from SharedPreferences.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;
    final has = s.appLock && await SettingsBridge.hasPin('app');
    if (!mounted) return;
    setState(() {
      _lockChecked = true;
      _appUnlocked = !has;
    });
  }

  /// On start, ask the native side for real SMS threads. When the role
  /// is held and data comes back it replaces the demo list; when the
  /// list is empty (preview host / role not granted) demo data stays.
  Future<void> _loadRealThreads() async {
    final raw = await SmsBridge.getThreads();
    if (!mounted) return;
    final old = {for (final th in threads) th.address: th};
    final next = <SmsThread>[];
    for (var i = 0; i < raw.length; i++) {
      final th = threadFromMap(raw[i], i, s.t, dateFormat: s.dateFormat);
      if (th.messages.isNotEmpty && isTrashed(th.address, th.last)) continue;
      final prev = old[th.address];
      if (prev != null) {
        th.pinned = prev.pinned;
        th.archived = prev.archived;
        th.muted = prev.muted;
      }
      next.add(th);
    }
    // Keep brand-new conversations the user opened but has not texted yet.
    for (final th in threads) {
      if (th.threadId < 0 &&
          th.messages.isEmpty &&
          !next.any((n) => n.address == th.address)) {
        next.add(th);
      }
    }
    setState(() => threads = next);
  }

  Future<void> _openNewMessage() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => NewMessagePage(
            settings: s, threads: threads, contacts: contacts),
      ),
    );
    if (mounted) setState(() {}); // a thread may have been created
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final titles = [t.messages, t.contacts, t.settings];
    if (_lockChecked && !_appUnlocked) {
      return PinGatePage(
          settings: s,
          scope: 'app',
          title: t.appName,
          onUnlocked: () => setState(() => _appUnlocked = true));
    }
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
              child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                // ---- TOP DOCK (floating, detached from the edges) ----
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Glass(
                    dark: dark,
                    intensity: s.glass,
                    radius: 999,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      children: [
                        Avatar(
                          initials: 'ن',
                          colors: [s.accent, const Color(0xFFBF5AF2)],
                          size: 42,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(titles[tab],
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w800,
                                    color: dark
                                        ? Colors.white
                                        : const Color(0xFF1C1C1E),
                                  )),
                              Text(t.appName,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: (dark
                                            ? Colors.white
                                            : const Color(0xFF1C1C1E))
                                        .withValues(alpha: 0.65),
                                  )),
                            ],
                          ),
                        ),
                        GlassIconButton(
                          icon: Icons.search_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.cyan,
                          onTap: () => setState(() => tab = 0),
                        ),
                        const SizedBox(width: 8),
                        GlassIconButton(
                          icon: Icons.edit_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: [s.accent, const Color(0xFFBF5AF2)],
                          badge: true,
                          onTap: _openNewMessage,
                        ),
                      ],
                    ),
                  ),
                ),
                // ---- Pages ----
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    transitionBuilder: (child, anim) => FadeTransition(
                      opacity: anim,
                      child: SlideTransition(
                        position: Tween(
                                begin: const Offset(0, 0.03),
                                end: Offset.zero)
                            .animate(anim),
                        child: child,
                      ),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey(tab),
                      child: switch (tab) {
                        0 => MessagesPage(
                            settings: s,
                            threads: threads,
                            dark: dark,
                            showDemoNote: false),
                        1 => ContactsPage(
                            settings: s,
                            threads: threads,
                            contacts: contacts,
                            dark: dark),
                        _ => SettingsPage(
                            settings: s,
                            dark: dark,
                            threads: threads,
                            contacts: contacts),
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          // ---- BOTTOM DOCK (floating pill navigation) ----
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(28, 6, 28, 14),
                child: Glass(
                  dark: dark,
                  intensity: s.glass,
                  radius: 999,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _dockItem(context, 0, Icons.sms_rounded,
                          t.messages, dark, GlassPalette.blue,
                          badge: threads.fold(0, (a, c) => a + c.unread)),
                      _dockItem(context, 1, Icons.contacts_rounded,
                          t.contacts, dark, GlassPalette.orange),
                      _dockItem(context, 2, Icons.settings_rounded,
                          t.settings, dark, GlassPalette.slate),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dockItem(BuildContext context, int index, IconData icon,
      String label, bool dark, List<Color> colors,
      {int badge = 0}) {
    final selected = tab == index;
    final fg = selected
        ? s.accent
        : (dark ? Colors.white : const Color(0xFF1C1C1E))
            .withValues(alpha: 0.75);
    return GestureDetector(
      onTap: () => setState(() => tab = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected
              ? LinearGradient(colors: [
                  Colors.white.withValues(alpha: dark ? 0.30 : 0.75),
                  Colors.white.withValues(alpha: dark ? 0.14 : 0.45),
                ])
              : null,
          border: selected
              ? Border.all(
                  color: Colors.white.withValues(alpha: dark ? 0.4 : 0.8),
                  width: 1)
              : null,
          boxShadow: selected
              ? [
                  BoxShadow(
                      color: s.accent.withValues(alpha: 0.35),
                      blurRadius: 16,
                      offset: const Offset(0, 6))
                ]
              : null,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: selected ? 1.08 : 1,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: GlassIcon(
                    icon: icon,
                    colors: colors,
                    size: 36,
                    muted: !selected,
                    glow: selected ? 1.35 : 0.7,
                  ),
                ),
                const SizedBox(height: 3),
                Text(label,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w800 : FontWeight.w600,
                        color: fg)),
              ],
            ),
            if (badge > 0)
              PositionedDirectional(
                end: -10,
                top: -4,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF375F),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: dark ? Colors.black : Colors.white, width: 1.4),
                  ),
                  child: Text('$badge',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

void _toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 104),
    ),
  );
}

/// Finds the thread for [address] in [threads], creating an empty one at
/// the top when this is a brand-new conversation.
SmsThread threadFor(List<SmsThread> threads,
    {required String name,
    required String address,
    required String initials,
    required List<Color> colors}) {
  for (final thread in threads) {
    if (thread.address == address) return thread;
  }
  final created = SmsThread(
    id: 'thread-$address',
    name: name,
    address: address,
    initials: initials,
    avatarColors: colors,
    messages: [],
  );
  threads.insert(0, created);
  return created;
}

Future<void> openConversation(
    BuildContext context, AppSettings s, SmsThread thread) async {
  if (s.lockedThreadIds.contains(thread.id)) {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PinGatePage(
            settings: s, scope: thread.id, title: thread.displayName),
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ConversationPage(settings: s, thread: thread),
    ),
  );
}

// ---------------------------------------------------------------------------
// Smart detection: OTP codes, phone numbers and links inside a message
// are highlighted and tappable (tap OTP/number = copy, tap link = open).
// ---------------------------------------------------------------------------

String _latinDigits(String v) {
  const fa = '۰۱۲۳۴۵۶۷۸۹';
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final out = StringBuffer();
  for (final ch in v.split('')) {
    final i = fa.indexOf(ch);
    final j = ar.indexOf(ch);
    out.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : ch));
  }
  return out.toString();
}

class SmartText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Color highlight;
  final Strings t;
  const SmartText(
      {super.key,
      required this.text,
      required this.style,
      required this.highlight,
      required this.t});
  @override
  State<SmartText> createState() => _SmartTextState();
}

class _SmartTextState extends State<SmartText> {
  final _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  // URL | Iranian phone | OTP code (4-8 digits, latin/fa/ar digits).
  static final _pattern = RegExp(
      r'(https?://[^\s]+|www\.[^\s]+)'
      r'|((?:\+98|0098|0)9[0-9۰-۹٠-٩]{9}|0[0-9۰-۹٠-٩]{2,3}[- ]?[0-9۰-۹٠-٩]{7,8})'
      r'|(?<![0-9۰-۹٠-٩])([0-9۰-۹٠-٩]{4,8})(?![0-9۰-۹٠-٩])');

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _pattern.allMatches(widget.text)) {
      if (m.start > last) {
        spans.add(TextSpan(text: widget.text.substring(last, m.start)));
      }
      final value = m.group(0)!;
      final isUrl = m.group(1) != null;
      final isPhone = m.group(2) != null;
      final recognizer = TapGestureRecognizer()
        ..onTap = () async {
          if (isUrl) {
            final url = value.startsWith('http') ? value : 'https://$value';
            final opened = await SmsBridge.openUrl(url);
            if (!opened) {
              await Clipboard.setData(ClipboardData(text: url));
              if (context.mounted) _toast(context, widget.t.linkCopied);
            }
          } else {
            await Clipboard.setData(
                ClipboardData(text: _latinDigits(value)));
            if (context.mounted) {
              _toast(context,
                  isPhone ? widget.t.numberCopied : widget.t.otpCopied);
            }
          }
        };
      _recognizers.add(recognizer);
      spans.add(TextSpan(
        text: value,
        recognizer: recognizer,
        style: TextStyle(
          color: widget.highlight,
          fontWeight: FontWeight.w800,
          decoration: TextDecoration.underline,
          decorationColor: widget.highlight.withValues(alpha: 0.55),
        ),
      ));
      last = m.end;
    }
    if (last < widget.text.length) {
      spans.add(TextSpan(text: widget.text.substring(last)));
    }
    return Text.rich(TextSpan(style: widget.style, children: spans));
  }
}

// ---------------------------------------------------------------------------
// Glass popup menu (long-press on a message / contact / thread)
// ---------------------------------------------------------------------------

typedef GlassMenuItem = ({
  IconData icon,
  List<Color> colors,
  String label,
  bool destructive,
  VoidCallback onTap
});

Future<void> showGlassMenu(BuildContext context, AppSettings s,
    {required String title, required List<GlassMenuItem> items}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final dark = Theme.of(sheetContext).brightness == Brightness.dark;
      final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
        child: Glass(
          dark: dark,
          intensity: s.glass,
          radius: 32,
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8),
                child: Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: fg,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 8),
              for (final item in items)
                InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    item.onTap();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 10),
                    child: Row(
                      children: [
                        GlassIcon(
                            icon: item.icon, colors: item.colors, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(item.label,
                              style: TextStyle(
                                  color: item.destructive
                                      ? const Color(0xFFFF375F)
                                      : fg,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<bool> showGlassConfirm(BuildContext context, AppSettings s,
    {required String title, required String body}) async {
  final t = s.t;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final dark = Theme.of(dialogContext).brightness == Brightness.dark;
      final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
      return AlertDialog(
        backgroundColor: dark
            ? const Color(0xFF1B1040).withValues(alpha: 0.96)
            : Colors.white.withValues(alpha: 0.96),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(title,
            style: TextStyle(color: fg, fontWeight: FontWeight.w800)),
        content: Text(body,
            style: TextStyle(color: fg.withValues(alpha: 0.8), height: 1.6)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(t.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF375F)),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(t.confirm),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

// ---------------------------------------------------------------------------
// PIN lock gate (app lock + per-conversation lock). The PIN itself is
// only ever checked against a salted hash in Kotlin — never stored.
// ---------------------------------------------------------------------------

class PinGatePage extends StatefulWidget {
  final AppSettings settings;
  final String scope; // 'app' or thread id
  final String title;
  final VoidCallback? onUnlocked; // root app-lock gate (no route to pop)
  const PinGatePage(
      {super.key,
      required this.settings,
      required this.scope,
      required this.title,
      this.onUnlocked});
  @override
  State<PinGatePage> createState() => _PinGatePageState();
}

class _PinGatePageState extends State<PinGatePage> {
  String pin = '';
  bool wrong = false;

  AppSettings get s => widget.settings;

  Future<void> _press(String digit) async {
    if (pin.length >= 8) return;
    setState(() {
      pin += digit;
      wrong = false;
    });
    if (pin.length >= 4) {
      final ok = await SettingsBridge.verifyPin(widget.scope, pin);
      if (!mounted) return;
      if (ok) {
        if (widget.onUnlocked != null) {
          widget.onUnlocked!();
        } else {
          Navigator.of(context).pop(true);
        }
      } else if (pin.length >= 6) {
        setState(() {
          pin = '';
          wrong = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                GlassIcon(
                    icon: Icons.lock_rounded,
                    colors: [s.accent, const Color(0xFFBF5AF2)],
                    size: 78,
                    glow: 1.4),
                const SizedBox(height: 18),
                Text(widget.title,
                    style: TextStyle(
                        color: fg,
                        fontSize: 20,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(wrong ? t.wrongPin : t.enterPin,
                    style: TextStyle(
                        color: wrong
                            ? const Color(0xFFFF375F)
                            : fg.withValues(alpha: 0.7),
                        fontSize: 14,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < 6; i++)
                      Container(
                        width: 14,
                        height: 14,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < pin.length
                              ? s.accent
                              : Colors.white.withValues(alpha: 0.35),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.7)),
                        ),
                      ),
                  ],
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(52, 0, 52, 36),
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: GridView.count(
                    crossAxisCount: 3,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 14,
                    crossAxisSpacing: 14,
                    childAspectRatio: 1.25,
                    children: [
                      for (final d in [
                        '1', '2', '3', '4', '5', '6', '7', '8', '9',
                        '', '0', '⌫'
                      ])
                        d.isEmpty
                            ? const SizedBox.shrink()
                            : GestureDetector(
                                onTap: () {
                                  if (d == '⌫') {
                                    setState(() {
                                      if (pin.isNotEmpty) {
                                        pin = pin.substring(
                                            0, pin.length - 1);
                                      }
                                    });
                                  } else {
                                    _press(d);
                                  }
                                },
                                child: Glass(
                                  dark: dark,
                                  intensity: s.glass,
                                  radius: 999,
                                  child: Center(
                                    child: Text(d,
                                        style: TextStyle(
                                            color: fg,
                                            fontSize: 24,
                                            fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ),
                    ],
                  ),
                ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ask for a new PIN (4-8 digits, entered twice) in a glass dialog.
/// Returns the PIN or null. Storage happens in Kotlin as a salted hash.
Future<String?> showSetPinDialog(BuildContext context, AppSettings s) async {
  final t = s.t;
  final first = TextEditingController();
  final second = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    builder: (dialogContext) {
      final dark = Theme.of(dialogContext).brightness == Brightness.dark;
      final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
      InputDecoration deco(String hint) => InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: fg.withValues(alpha: 0.5)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: dark ? 0.12 : 0.5),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          );
      return AlertDialog(
        backgroundColor: dark
            ? const Color(0xFF1B1040).withValues(alpha: 0.97)
            : Colors.white.withValues(alpha: 0.97),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: Text(t.setPin,
            style: TextStyle(color: fg, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: first,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              style: TextStyle(color: fg),
              decoration: deco(t.enterPin),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: second,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              style: TextStyle(color: fg),
              decoration: deco(t.enterPin),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(t.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: s.accent),
            onPressed: () {
              final a = first.text.trim();
              if (a.length >= 4 && a == second.text.trim()) {
                Navigator.of(dialogContext).pop(a);
              } else {
                _toast(dialogContext, t.wrongPin);
              }
            },
            child: Text(t.save),
          ),
        ],
      );
    },
  );
  first.dispose();
  second.dispose();
  return result;
}

// ---------------------------------------------------------------------------
// Messages: SMS thread list with working filters + search
// ---------------------------------------------------------------------------

class MessagesPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final bool dark;
  final bool showDemoNote;
  const MessagesPage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.dark,
      this.showDemoNote = true});
  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage> {
  int filter = 0; // 0 all, 1 unread, 2 OTP codes, 3 spam
  String query = '';

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final t = s.t;
    final dark = widget.dark;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    final filters = [t.filterAll, t.unread, t.otpCodes, t.spam];
    const filterIcons = [
      (Icons.inbox_rounded, GlassPalette.blue),
      (Icons.mark_email_unread_rounded, GlassPalette.pink),
      (Icons.key_rounded, GlassPalette.amber),
      (Icons.shield_rounded, GlassPalette.red),
    ];
    final q = query.trim();
    final visible = widget.threads.where((thread) {
      if (s.blockedAddresses.contains(thread.address)) return false;
      final byFilter = switch (filter) {
        1 => thread.unread > 0,
        2 => thread.category == SmsCategory.otp,
        3 => thread.category == SmsCategory.spam,
        _ => true,
      };
      if (!byFilter) return false;
      if (q.isEmpty) return true;
      final lastText =
          thread.messages.isEmpty ? '' : thread.last.text;
      return thread.displayName.contains(q) ||
          thread.address.contains(q) ||
          lastText.contains(q);
    }).toList();
    // Pinned threads float to the top, list order kept otherwise
    // (partition, not sort — Dart sort is not stable).
    final ordered = [
      ...visible.where((thread) => thread.pinned),
      ...visible.where((thread) => !thread.pinned),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 118),
      children: [
        // Search glass pill (filters the list as you type)
        Glass(
          dark: dark,
          intensity: s.glass,
          radius: 999,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              const GlassIcon(
                  icon: Icons.search_rounded,
                  colors: GlassPalette.cyan,
                  size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  style: TextStyle(color: fg, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: t.search,
                    hintStyle:
                        TextStyle(color: fg.withValues(alpha: 0.55)),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => query = v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Filter chips (glass capsules): All / Unread / OTP / Spam
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final selected = filter == i;
              return GestureDetector(
                onTap: () => setState(() => filter = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: selected
                        ? LinearGradient(colors: [
                            s.accent,
                            s.accent.withValues(alpha: 0.75)
                          ])
                        : null,
                    color: selected
                        ? null
                        : Colors.white.withValues(alpha: dark ? 0.14 : 0.45),
                    border: Border.all(
                        color: Colors.white
                            .withValues(alpha: dark ? 0.25 : 0.65)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GlassIcon(
                        icon: filterIcons[i].$1,
                        colors: filterIcons[i].$2,
                        size: 26,
                        muted: !selected,
                        glow: selected ? 1.2 : 0.6,
                      ),
                      const SizedBox(width: 7),
                      Text(filters[i],
                          style: TextStyle(
                              color: selected ? Colors.white : fg,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        if (ordered.any((thread) => thread.pinned)) ...[
          _sectionLabel(t.pinned, fg),
          const SizedBox(height: 8),
        ],
        if (ordered.isEmpty)
          Glass(
            dark: dark,
            intensity: s.glass,
            radius: 26,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlassIcon(
                    icon: Icons.sms_rounded,
                    colors: GlassPalette.blue,
                    size: 54),
                const SizedBox(height: 12),
                Text(q.isEmpty ? t.noMessages : t.noResults,
                    style: TextStyle(
                        color: fg.withValues(alpha: 0.7), fontSize: 14.5)),
              ],
            ),
          ),
        for (final thread in ordered) ...[
          _threadTile(context, thread, s, dark, fg),
          const SizedBox(height: 10),
        ],
        if (widget.showDemoNote) ...[
          const SizedBox(height: 6),
          Center(
            child: Text(t.demoNote,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: fg.withValues(alpha: 0.55), fontSize: 12)),
          ),
        ],
      ],
    );
  }

  Widget _sectionLabel(String text, Color fg) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 6),
        child: Row(
          children: [
            const GlassIcon(
                icon: Icons.push_pin_rounded,
                colors: GlassPalette.pink,
                size: 20,
                glow: 0.6),
            const SizedBox(width: 6),
            Text(text,
                style: TextStyle(
                    color: fg.withValues(alpha: 0.6),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700)),
          ],
        ),
      );

  Widget _threadTile(BuildContext context, SmsThread thread, AppSettings s,
      bool dark, Color fg) {
    final t = s.t;
    final preview =
        thread.messages.isEmpty ? '' : thread.last.text.replaceAll('\n', ' ');
    final time = thread.messages.isEmpty ? '' : thread.last.time;
    return GestureDetector(
      onTap: () async {
        await openConversation(context, s, thread);
        if (mounted) setState(() {}); // refresh unread / last message
      },
      onLongPress: () => _threadMenu(context, thread, s),
      child: Glass(
        dark: dark,
        intensity: s.glass,
        radius: 26,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Avatar(initials: thread.initials, colors: thread.avatarColors),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(thread.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: fg,
                                fontSize: 16,
                                fontWeight: FontWeight.w800)),
                      ),
                      if (thread.pinned)
                        Padding(
                          padding:
                              const EdgeInsetsDirectional.only(end: 5),
                          child: GlassIcon(
                              icon: Icons.push_pin_rounded,
                              colors: GlassPalette.pink,
                              size: 20,
                              glow: 0.55,
                              semanticLabel: t.pinned),
                        ),
                      if (thread.archived)
                        Padding(
                          padding:
                              const EdgeInsetsDirectional.only(end: 5),
                          child: GlassIcon(
                              icon: Icons.archive_rounded,
                              colors: GlassPalette.slate,
                              size: 20,
                              glow: 0.55,
                              semanticLabel: t.archived),
                        ),
                      if (thread.muted)
                        Padding(
                          padding:
                              const EdgeInsetsDirectional.only(end: 5),
                          child: GlassIcon(
                              icon: Icons.volume_off_rounded,
                              colors: GlassPalette.violet,
                              size: 20,
                              glow: 0.55,
                              semanticLabel: t.muted),
                        ),
                      Text(time,
                          style: TextStyle(
                              color: thread.unread > 0
                                  ? s.accent
                                  : fg.withValues(alpha: 0.5),
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: fg.withValues(
                                  alpha: thread.unread > 0 ? 0.9 : 0.6),
                              fontSize: 13.5,
                              fontWeight: thread.unread > 0
                                  ? FontWeight.w700
                                  : FontWeight.w500),
                        ),
                      ),
                      if (thread.unread > 0)
                        Container(
                          margin:
                              const EdgeInsetsDirectional.only(start: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [
                              s.accent,
                              const Color(0xFFBF5AF2),
                            ]),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text('${thread.unread}',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _threadMenu(BuildContext context, SmsThread thread, AppSettings s) {
    final t = s.t;
    final locked = s.lockedThreadIds.contains(thread.id);
    showGlassMenu(context, s, title: thread.displayName, items: [
      (
        icon: Icons.push_pin_rounded,
        colors: GlassPalette.pink,
        label: thread.pinned ? t.unpin : t.pin,
        destructive: false,
        onTap: () => setState(() => thread.pinned = !thread.pinned),
      ),
      (
        icon: Icons.volume_off_rounded,
        colors: GlassPalette.violet,
        label: thread.muted ? t.unmute : t.mute,
        destructive: false,
        onTap: () => setState(() => thread.muted = !thread.muted),
      ),
      (
        icon: Icons.lock_rounded,
        colors: GlassPalette.indigo,
        label: locked ? t.unlockConversation : t.lockConversation,
        destructive: false,
        onTap: () async {
          if (!locked && !await SettingsBridge.hasPin(thread.id)) {
            if (!context.mounted) return;
            final pin = await showSetPinDialog(context, s);
            if (pin == null) return;
            await SettingsBridge.setPin(thread.id, pin);
          }
          s.toggleThreadLocked(thread.id);
          if (mounted) setState(() {});
        },
      ),
      (
        icon: Icons.block_rounded,
        colors: GlassPalette.red,
        label: t.block,
        destructive: false,
        onTap: () {
          s.toggleBlocked(thread.address);
          setState(() {});
          _toast(context, t.blockedContacts);
        },
      ),
      (
        icon: Icons.delete_rounded,
        colors: GlassPalette.orange,
        label: t.delete,
        destructive: false,
        onTap: () {
          for (final m in thread.messages) {
            store.moveToTrash(thread, m);
          }
          setState(() => widget.threads.remove(thread));
          _toast(context, t.deletedToTrash);
        },
      ),
      (
        icon: Icons.delete_forever_rounded,
        colors: GlassPalette.red,
        label: t.deleteForever,
        destructive: true,
        onTap: () async {
          final ok = await showGlassConfirm(context, s,
              title: t.deleteForever, body: t.permanentDeleteConfirm);
          if (ok && mounted) {
            setState(() => widget.threads.remove(thread));
          }
        },
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// Conversation: SMS/MMS bubbles, delivery status text, glass composer
// with character counter + segment indicator.
// ---------------------------------------------------------------------------

class ConversationPage extends StatefulWidget {
  final AppSettings settings;
  final SmsThread thread;
  const ConversationPage(
      {super.key, required this.settings, required this.thread});
  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<ConversationPage> {
  final controller = TextEditingController();
  final scroll = ScrollController();
  bool attachPending = false; // next message goes out as MMS
  List<SimCard> sims = const [];
  int selectedSimId = -1;

  StreamSubscription<void>? _changesSub;
  Timer? _debounce;

  AppSettings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    widget.thread.unread = 0;
    controller.addListener(() => setState(() {})); // live counter
    selectedSimId = s.defaultSimId;
    _loadSims();
    _loadMessages(scrollToEnd: true);
    _changesSub = SmsBridge.changes.stream.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _loadMessages);
    });
  }

  /// Reads the whole conversation from the Android SMS provider.
  Future<void> _loadMessages({bool scrollToEnd = false}) async {
    final th = widget.thread;
    if (th.threadId < 0 && th.address.isEmpty) return;
    final raw = await SmsBridge.getMessages(th.threadId, th.address);
    if (!mounted || raw.isEmpty) return;
    final loaded = [
      for (final m in raw) messageFromMap(m, s.t, s.dateFormat),
    ].where((m) => !isTrashed(th.address, m)).toList();
    // Keep local bubbles that never reached the provider (failed sends).
    final pending = th.messages.where((m) =>
        m.mine &&
        (m.status == DeliveryStatus.failed ||
            m.status == DeliveryStatus.sending) &&
        !loaded.any((l) => l.mine && l.text == m.text));
    final atEnd = !scroll.hasClients ||
        scroll.position.pixels >= scroll.position.maxScrollExtent - 80;
    setState(() {
      th.messages
        ..clear()
        ..addAll(loaded)
        ..addAll(pending);
    });
    if (th.threadId > 0) SmsBridge.markRead(th.threadId);
    if (scrollToEnd || atEnd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) {
          scroll.jumpTo(scroll.position.maxScrollExtent);
        }
      });
    }
  }

  Future<void> _loadSims() async {
    final real = await SmsBridge.getSims();
    if (!mounted) return;
    setState(() {
      sims = real;
      if (selectedSimId < 0 && sims.isNotEmpty) {
        selectedSimId = sims.first.subscriptionId;
      }
    });
  }

  SimCard? get _selectedSim {
    for (final sim in sims) {
      if (sim.subscriptionId == selectedSimId) return sim;
    }
    return sims.isEmpty ? null : sims.first;
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _debounce?.cancel();
    controller.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// GSM-7 text fits 160 chars in one SMS segment (153 when concatenated);
  /// Persian/Arabic text is UCS-2: 70 chars (67 concatenated).
  ({int count, int limit, int segments}) get _counter {
    final text = controller.text;
    final count = text.length;
    final unicode = text.runes.any((r) => r > 0x7F);
    final single = unicode ? 70 : 160;
    final concat = unicode ? 67 : 153;
    if (count <= single) {
      return (count: count, limit: single, segments: count == 0 ? 0 : 1);
    }
    final segments = (count + concat - 1) ~/ concat;
    return (count: count, limit: segments * concat, segments: segments);
  }

  Future<void> _send() async {
    var text = controller.text.trim();
    if (text.isEmpty) return;
    if (s.stripDiacritics) text = stripLatinDiacritics(text);
    final segments = _counter.segments;
    final asMms = attachPending || (s.longAsMms && segments > 1);
    final now = TimeOfDay.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final message = SmsMessage(text,
        mine: true,
        time: '$hh:$mm',
        date: DateTime.now().millisecondsSinceEpoch,
        isMms: asMms,
        status: DeliveryStatus.sending);
    setState(() {
      widget.thread.messages.add(message);
      controller.clear();
      attachPending = false;
    });
    if (s.sendSound) {
      SystemSound.play(SystemSoundType.click);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (scroll.hasClients) {
        scroll.animateTo(scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic);
      }
    });

    final ok = await SmsBridge.sendSms(widget.thread.address, text,
        subscriptionId: selectedSimId,
        deliveryReport: s.deliveryReports,
        asMms: asMms);
    if (!mounted) return;
    setState(() {
      // Honest status: Sent once Android accepted it, Failed otherwise.
      message.status = ok ? DeliveryStatus.sent : DeliveryStatus.failed;
    });
    if (ok) _loadMessages();
  }

  String _statusText(SmsMessage m, Strings t) => switch (m.status) {
        DeliveryStatus.sending => t.sending,
        DeliveryStatus.delivered => t.delivered,
        DeliveryStatus.failed => t.failed,
        _ => t.sent,
      };

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    final thread = widget.thread;
    final counter = _counter;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                // Top dock: back glass circle + name/number + actions.
                // The subtitle is the phone number / short code itself.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Glass(
                    dark: dark,
                    intensity: s.glass,
                    radius: 999,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      children: [
                        GlassIconButton(
                          icon: Directionality.of(context) ==
                                  TextDirection.rtl
                              ? Icons.arrow_forward_ios_rounded
                              : Icons.arrow_back_ios_new_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.indigo,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 10),
                        Avatar(
                            initials: thread.initials,
                            colors: thread.avatarColors,
                            size: 42),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(thread.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: fg,
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w800)),
                              if (thread.name.isNotEmpty &&
                                  s.showNumberAtTop)
                                Text(thread.address,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: fg.withValues(alpha: 0.6),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        GlassIconButton(
                          icon: Icons.call_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.green,
                          onTap: () => _toast(context, t.call),
                        ),
                        const SizedBox(width: 8),
                        GlassIconButton(
                          icon: Icons.more_horiz_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.violet,
                          onTap: () =>
                              _toast(context, t.conversationDetails),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: thread.messages.isEmpty
                      ? Center(
                          child: Glass(
                            dark: dark,
                            intensity: s.glass,
                            radius: 999,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const GlassIcon(
                                    icon: Icons.sms_rounded,
                                    colors: GlassPalette.blue,
                                    size: 30),
                                const SizedBox(width: 10),
                                Text(t.noMessages,
                                    style: TextStyle(
                                        color: fg.withValues(alpha: 0.75),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: scroll,
                          padding:
                              const EdgeInsets.fromLTRB(16, 14, 16, 16),
                          itemCount: thread.messages.length + 1,
                          itemBuilder: (context, i) {
                            if (i == 0) {
                              return Center(
                                child: Glass(
                                  dark: dark,
                                  intensity: s.glass,
                                  radius: 999,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 5),
                                  child: Text(
                                      '${thread.messages.first.date > 0 ? formatDate(DateTime.fromMillisecondsSinceEpoch(thread.messages.first.date), s.dateFormat, t.code) : '${t.today} · ${formatDate(DateTime.now(), s.dateFormat, t.code)}'}',
                                      style: TextStyle(
                                          color: fg.withValues(alpha: 0.75),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                ),
                              );
                            }
                            final bubble = _bubble(
                                thread.messages[i - 1], dark, fg, t);
                            if (i == 1 && !s.showNumberAtTop) {
                              return Column(
                                children: [
                                  const SizedBox(height: 8),
                                  Text(thread.address,
                                      style: TextStyle(
                                          color: fg.withValues(alpha: 0.6),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700)),
                                  bubble,
                                ],
                              );
                            }
                            return bubble;
                          },
                        ),
                ),
                // Composer dock (floating glass) + SMS counter row.
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                              start: 14, end: 14, bottom: 6),
                          child: Row(
                            children: [
                              Text(
                                  attachPending
                                      ? t.mmsLabel
                                      : t.smsLabel,
                                  style: TextStyle(
                                      color: fg.withValues(alpha: 0.6),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(width: 10),
                              // Dual-SIM picker chip
                              GestureDetector(
                                onTap: _pickSim,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    color: Colors.white
                                        .withValues(alpha: dark ? 0.14 : 0.5),
                                    border: Border.all(
                                        color: Colors.white.withValues(
                                            alpha: dark ? 0.25 : 0.65)),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.sim_card_rounded,
                                          size: 14, color: s.accent),
                                      const SizedBox(width: 4),
                                      Text(_selectedSim?.label ?? t.simCard,
                                          style: TextStyle(
                                              color: fg.withValues(alpha: 0.8),
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800)),
                                    ],
                                  ),
                                ),
                              ),
                              const Spacer(),
                              if (s.showCharCounter)
                                Text(
                                    '${counter.count}/${counter.limit}'
                                    '  ·  ${t.segments(counter.segments)}',
                                    style: TextStyle(
                                        color: fg.withValues(alpha: 0.6),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                        Glass(
                          dark: dark,
                          intensity: s.glass,
                          radius: 999,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 7),
                          child: Row(
                            children: [
                              GlassIconButton(
                                icon: Icons.add_rounded,
                                dark: dark,
                                intensity: s.glass,
                                size: 40,
                                colors: attachPending
                                    ? [s.accent, const Color(0xFFBF5AF2)]
                                    : GlassPalette.orange,
                                onTap: () {
                                  setState(
                                      () => attachPending = !attachPending);
                                  if (attachPending) {
                                    _toast(context, t.attachHint);
                                  }
                                },
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  controller: controller,
                                  maxLines: s.sendWithEnter ? 1 : 4,
                                  minLines: 1,
                                  textInputAction: s.sendWithEnter
                                      ? TextInputAction.send
                                      : TextInputAction.newline,
                                  style:
                                      TextStyle(color: fg, fontSize: 15.5),
                                  decoration: InputDecoration(
                                    hintText: t.messageHint,
                                    hintStyle: TextStyle(
                                        color: fg.withValues(alpha: 0.5)),
                                    border: InputBorder.none,
                                    isDense: true,
                                  ),
                                  onSubmitted: (_) {
                                    if (s.sendWithEnter) _send();
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: _send,
                                child: GlassIcon(
                                  icon: Directionality.of(context) ==
                                          TextDirection.rtl
                                      ? Icons.arrow_back_rounded
                                      : Icons.arrow_upward_rounded,
                                  colors: [
                                    s.accent,
                                    const Color(0xFFBF5AF2)
                                  ],
                                  size: 44,
                                  circle: true,
                                  glow: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _pickSim() {
    final t = s.t;
    showGlassMenu(context, s, title: t.chooseSim, items: [
      for (final sim in sims)
        (
          icon: Icons.sim_card_rounded,
          colors: sim.subscriptionId == selectedSimId
              ? GlassPalette.green
              : GlassPalette.blue,
          label:
              '${sim.label}${sim.number.isNotEmpty ? ' · ${sim.number}' : ''}',
          destructive: false,
          onTap: () => setState(() => selectedSimId = sim.subscriptionId),
        ),
    ]);
  }

  void _messageMenu(SmsMessage m) {
    final t = s.t;
    final thread = widget.thread;
    showGlassMenu(context, s, title: thread.displayName, items: [
      (
        icon: Icons.copy_rounded,
        colors: GlassPalette.blue,
        label: t.copy,
        destructive: false,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: m.text));
          if (mounted) _toast(context, t.copied);
        },
      ),
      (
        icon: Icons.text_fields_rounded,
        colors: GlassPalette.teal,
        label: t.selectText,
        destructive: false,
        onTap: () => _selectPart(m),
      ),
      (
        icon: Icons.forward_rounded,
        colors: GlassPalette.violet,
        label: t.forward,
        destructive: false,
        onTap: () => _forward(m),
      ),
      (
        icon: Icons.delete_rounded,
        colors: GlassPalette.orange,
        label: t.delete,
        destructive: false,
        onTap: () {
          store.moveToTrash(thread, m);
          setState(() => thread.messages.remove(m));
          _toast(context, t.deletedToTrash);
        },
      ),
      (
        icon: Icons.delete_forever_rounded,
        colors: GlassPalette.red,
        label: t.deleteForever,
        destructive: true,
        onTap: () async {
          final ok = await showGlassConfirm(context, s,
              title: t.deleteForever, body: t.permanentDeleteConfirm);
          if (ok && mounted) {
            setState(() => thread.messages.remove(m));
          }
        },
      ),
    ]);
  }

  /// Selectable-text sheet: long-press / drag to pick part of the text.
  void _selectPart(SmsMessage m) {
    final t = s.t;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetContext) {
        final dark = Theme.of(sheetContext).brightness == Brightness.dark;
        final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
          child: Glass(
            dark: dark,
            intensity: s.glass,
            radius: 32,
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t.selectText,
                    style: TextStyle(
                        color: fg,
                        fontSize: 16,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(t.selectPartHint,
                    style: TextStyle(
                        color: fg.withValues(alpha: 0.65), fontSize: 12.5)),
                const SizedBox(height: 14),
                SelectableText(m.text,
                    style: TextStyle(color: fg, fontSize: 16, height: 1.6)),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: s.accent,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999)),
                    ),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: Text(t.done,
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _forward(SmsMessage m) {
    final t = s.t;
    final contacts = deviceContacts;
    showGlassMenu(context, s, title: t.forward, items: [
      for (final c in contacts)
        (
          icon: Icons.person_rounded,
          colors: c.avatarColors,
          label: '${c.name} · ${c.number}',
          destructive: false,
          onTap: () async {
            // Forward = really send the text to that contact via SMS.
            await SmsBridge.sendSms(c.number, m.text,
                subscriptionId: selectedSimId,
                deliveryReport: s.deliveryReports);
            if (mounted) _toast(context, '${t.forward}: ${c.name}');
          },
        ),
    ]);
  }

  Widget _bubble(SmsMessage m, bool dark, Color fg, Strings t) {
    final r = s.bubbleRadius;
    final tail = s.bubbleTail ? 6.0 : r;
    final radius = BorderRadius.only(
      topLeft: Radius.circular(r),
      topRight: Radius.circular(r),
      bottomLeft: Radius.circular(m.mine ? r : tail),
      bottomRight: Radius.circular(m.mine ? tail : r),
    );
    final textColor = s.customTextColor;
    Widget inner;
    switch (s.bubbleStyle) {
      case 1: // solid
        inner = Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: m.mine
                ? s.accent
                : (dark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.85)),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 12,
                  offset: const Offset(0, 5)),
            ],
          ),
          child: _bubbleContent(
              m, textColor ?? (m.mine ? Colors.white : fg), t),
        );
      case 2: // outline
        inner = Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: Colors.white.withValues(alpha: dark ? 0.05 : 0.25),
            border: Border.all(
                color: m.mine ? s.accent : fg.withValues(alpha: 0.45),
                width: 1.6),
          ),
          child: _bubbleContent(m, textColor ?? fg, t),
        );
      case 3: // gradient both sides
        inner = Container(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: m.mine
                  ? [s.accent, const Color(0xFFBF5AF2)]
                  : [const Color(0xFF64D2FF), const Color(0xFF30D158)],
            ),
            border: Border.all(
                color: Colors.white.withValues(alpha: 0.5), width: 1),
            boxShadow: [
              BoxShadow(
                  color: (m.mine ? s.accent : const Color(0xFF30D158))
                      .withValues(alpha: 0.4),
                  blurRadius: 16,
                  offset: const Offset(0, 7)),
            ],
          ),
          child: _bubbleContent(m, textColor ?? Colors.white, t),
        );
      default: // 0 glass
        inner = m.mine
            ? Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                decoration: BoxDecoration(
                  borderRadius: radius,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [s.accent, const Color(0xFFBF5AF2)],
                  ),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.5), width: 1),
                  boxShadow: [
                    BoxShadow(
                        color: s.accent.withValues(alpha: 0.4),
                        blurRadius: 16,
                        offset: const Offset(0, 7)),
                  ],
                ),
                child: _bubbleContent(m, textColor ?? Colors.white, t),
              )
            : Glass(
                dark: dark,
                intensity: s.glass,
                radius: r,
                padding:
                    const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                child: _bubbleContent(m, textColor ?? fg, t),
              );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: m.mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.74),
          child: GestureDetector(
            onLongPress: () => _messageMenu(m),
            child: inner,
          ),
        ),
      ),
    );
  }

  Widget _bubbleContent(SmsMessage m, Color color, Strings t) {
    final meta = m.mine
        ? '${m.isMms ? t.mmsLabel : t.smsLabel} · ${m.time} · '
            '${_statusText(m, t)}'
        : '${m.isMms ? t.mmsLabel : t.smsLabel} · ${m.time}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        SmartText(
          text: m.text,
          style: TextStyle(color: color, fontSize: 15.5, height: 1.45),
          highlight: m.mine && s.bubbleStyle != 2
              ? const Color(0xFFFFE29A)
              : s.accent,
          t: t,
        ),
        const SizedBox(height: 3),
        Text(meta,
            style: TextStyle(
                color: m.status == DeliveryStatus.failed
                    ? const Color(0xFFFF9F0A)
                    : color.withValues(alpha: 0.7),
                fontSize: 11,
                fontWeight: FontWeight.w600)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Contacts tab + New message (recipient field + contact picker)
// ---------------------------------------------------------------------------

class ContactsPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  final bool dark;
  const ContactsPage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts,
      required this.dark});
  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String query = '';

  Future<void> _openContact(SmsContact contact) async {
    final thread = threadFor(widget.threads,
        name: contact.name,
        address: contact.number,
        initials: contact.initials,
        colors: contact.avatarColors);
    await openConversation(context, widget.settings, thread);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final t = s.t;
    final dark = widget.dark;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    final q = query.trim();
    final visible = widget.contacts
        .where((c) => q.isEmpty || c.name.contains(q) || c.number.contains(q))
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 118),
      children: [
        Glass(
          dark: dark,
          intensity: s.glass,
          radius: 999,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              const GlassIcon(
                  icon: Icons.search_rounded,
                  colors: GlassPalette.orange,
                  size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  style: TextStyle(color: fg, fontSize: 15),
                  decoration: InputDecoration(
                    hintText: t.searchContacts,
                    hintStyle:
                        TextStyle(color: fg.withValues(alpha: 0.55)),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => query = v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (visible.isEmpty)
          Glass(
            dark: dark,
            intensity: s.glass,
            radius: 26,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const GlassIcon(
                    icon: Icons.contacts_rounded,
                    colors: GlassPalette.orange,
                    size: 54),
                const SizedBox(height: 12),
                Text(t.noContacts,
                    style: TextStyle(
                        color: fg.withValues(alpha: 0.7), fontSize: 14.5)),
              ],
            ),
          ),
        for (final contact in visible) ...[
          _contactTile(contact, s, dark, fg),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _contactTile(
      SmsContact contact, AppSettings s, bool dark, Color fg) {
    final t = s.t;
    final blocked = s.blockedAddresses.contains(contact.number);
    return GestureDetector(
      onTap: () => _openContact(contact),
      onLongPress: () {
        final thread = threadFor(widget.threads,
            name: contact.name,
            address: contact.number,
            initials: contact.initials,
            colors: contact.avatarColors);
        final locked = s.lockedThreadIds.contains(thread.id);
        showGlassMenu(context, s, title: contact.name, items: [
          (
            icon: Icons.push_pin_rounded,
            colors: GlassPalette.pink,
            label: thread.pinned ? t.unpin : t.pin,
            destructive: false,
            onTap: () => setState(() => thread.pinned = !thread.pinned),
          ),
          (
            icon: Icons.volume_off_rounded,
            colors: GlassPalette.violet,
            label: thread.muted ? t.unmute : t.mute,
            destructive: false,
            onTap: () => setState(() => thread.muted = !thread.muted),
          ),
          (
            icon: Icons.lock_rounded,
            colors: GlassPalette.indigo,
            label: locked ? t.unlockConversation : t.lockConversation,
            destructive: false,
            onTap: () async {
              if (!locked && !await SettingsBridge.hasPin(thread.id)) {
                if (!context.mounted) return;
                final pin = await showSetPinDialog(context, s);
                if (pin == null) return;
                await SettingsBridge.setPin(thread.id, pin);
              }
              s.toggleThreadLocked(thread.id);
              if (mounted) setState(() {});
            },
          ),
          (
            icon: Icons.block_rounded,
            colors: GlassPalette.red,
            label: blocked ? t.unblock : t.block,
            destructive: false,
            onTap: () {
              s.toggleBlocked(contact.number);
              setState(() {});
            },
          ),
          (
            icon: Icons.delete_rounded,
            colors: GlassPalette.orange,
            label: t.delete,
            destructive: false,
            onTap: () {
              for (final m in thread.messages) {
                store.moveToTrash(thread, m);
              }
              setState(() => widget.threads.remove(thread));
              _toast(context, t.deletedToTrash);
            },
          ),
        ]);
      },
      child: Glass(
        dark: dark,
        intensity: s.glass,
        radius: 26,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Avatar(
                initials: contact.initials, colors: contact.avatarColors),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(contact.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: fg,
                          fontSize: 16,
                          fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                      blocked
                          ? '${contact.number} · ${t.block}'
                          : contact.number,
                      style: TextStyle(
                          color: blocked
                              ? const Color(0xFFFF375F)
                              : fg.withValues(alpha: 0.6),
                          fontSize: 13)),
                ],
              ),
            ),
            GlassIcon(
                icon: Icons.sms_rounded,
                colors: [s.accent, const Color(0xFFBF5AF2)],
                size: 36),
          ],
        ),
      ),
    );
  }
}

class NewMessagePage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  const NewMessagePage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts});
  @override
  State<NewMessagePage> createState() => _NewMessagePageState();
}

class _NewMessagePageState extends State<NewMessagePage> {
  final recipient = TextEditingController();

  AppSettings get s => widget.settings;

  @override
  void dispose() {
    recipient.dispose();
    super.dispose();
  }

  bool get _looksLikeNumber {
    final v = recipient.text.trim();
    return v.length >= 3 && RegExp(r'^[+0-9][0-9\s-]*$').hasMatch(v);
  }

  Future<void> _open(String name, String address, String initials,
      List<Color> colors) async {
    final thread = threadFor(widget.threads,
        name: name, address: address, initials: initials, colors: colors);
    await openConversation(context, s, thread);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    final q = recipient.text.trim();
    final visible = widget.contacts
        .where((c) => q.isEmpty || c.name.contains(q) || c.number.contains(q))
        .toList();

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Glass(
                    dark: dark,
                    intensity: s.glass,
                    radius: 999,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      children: [
                        GlassIconButton(
                          icon: Directionality.of(context) ==
                                  TextDirection.rtl
                              ? Icons.arrow_forward_ios_rounded
                              : Icons.arrow_back_ios_new_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.indigo,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(t.newMessage,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800)),
                        ),
                        GlassIconButton(
                          icon: Icons.person_add_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.orange,
                          onTap: () => _toast(context, t.contacts),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                    children: [
                      // Recipient field: name or raw number.
                      Glass(
                        dark: dark,
                        intensity: s.glass,
                        radius: 999,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 4),
                        child: Row(
                          children: [
                            Text(t.to,
                                style: TextStyle(
                                    color: fg.withValues(alpha: 0.6),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: recipient,
                                autofocus: true,
                                keyboardType: TextInputType.phone,
                                style: TextStyle(color: fg, fontSize: 15.5),
                                decoration: InputDecoration(
                                  hintText: t.recipientHint,
                                  hintStyle: TextStyle(
                                      color: fg.withValues(alpha: 0.5)),
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) {
                                  if (_looksLikeNumber) {
                                    _open('', q, q[0],
                                        [s.accent, const Color(0xFFBF5AF2)]);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (_looksLikeNumber) ...[
                        GestureDetector(
                          onTap: () => _open('', q, q[0],
                              [s.accent, const Color(0xFFBF5AF2)]),
                          child: Glass(
                            dark: dark,
                            intensity: s.glass,
                            radius: 26,
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                GlassIcon(
                                    icon: Icons.sms_rounded,
                                    colors: [
                                      s.accent,
                                      const Color(0xFFBF5AF2)
                                    ],
                                    size: 38),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(t.sendTo(q),
                                      style: TextStyle(
                                          color: fg,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800)),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Padding(
                        padding:
                            const EdgeInsetsDirectional.only(start: 6),
                        child: Text(t.allContacts,
                            style: TextStyle(
                                color: fg.withValues(alpha: 0.65),
                                fontSize: 13,
                                fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 10),
                      if (visible.isEmpty)
                        Glass(
                          dark: dark,
                          intensity: s.glass,
                          radius: 26,
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const GlassIcon(
                                  icon: Icons.contacts_rounded,
                                  colors: GlassPalette.orange,
                                  size: 54),
                              const SizedBox(height: 12),
                              Text(t.noContacts,
                                  style: TextStyle(
                                      color: fg.withValues(alpha: 0.7),
                                      fontSize: 14.5)),
                            ],
                          ),
                        ),
                      for (final contact in visible) ...[
                        GestureDetector(
                          onTap: () => _open(contact.name, contact.number,
                              contact.initials, contact.avatarColors),
                          child: Glass(
                            dark: dark,
                            intensity: s.glass,
                            radius: 26,
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              children: [
                                Avatar(
                                    initials: contact.initials,
                                    colors: contact.avatarColors),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(contact.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              color: fg,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 2),
                                      Text(contact.number,
                                          style: TextStyle(
                                              color:
                                                  fg.withValues(alpha: 0.6),
                                              fontSize: 13)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Glass permission sheet -> Kotlin permission / SMS-role bridges.
// Names: default_sms (role request) | sms_read | sms_send | sms_receive |
// contacts | notifications
// ---------------------------------------------------------------------------

Future<void> showPermissionSheet(
    BuildContext context, AppSettings s, String name) async {
  final t = s.t;
  final (icon, label, colors) = switch (name) {
    'default_sms' => (Icons.sms_rounded, t.permDefaultSms, GlassPalette.blue),
    'sms_read' => (
        Icons.mark_email_read_rounded,
        t.permSmsRead,
        GlassPalette.teal
      ),
    'sms_send' => (Icons.send_rounded, t.permSmsSend, GlassPalette.violet),
    'sms_receive' => (
        Icons.move_to_inbox_rounded,
        t.permSmsReceive,
        GlassPalette.cyan
      ),
    'contacts' => (Icons.contacts_rounded, t.permContacts, GlassPalette.orange),
    _ => (Icons.notifications_rounded, t.permNotifications, GlassPalette.red),
  };
  final granted = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetContext) {
      final dark = Theme.of(sheetContext).brightness == Brightness.dark;
      final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
        child: Glass(
          dark: dark,
          intensity: s.glass,
          radius: 36,
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: fg.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              const SizedBox(height: 20),
              GlassIcon(
                icon: icon,
                colors: colors,
                size: 76,
                glow: 1.4,
              ),
              const SizedBox(height: 16),
              Text(t.permTitle,
                  style: TextStyle(
                      color: fg,
                      fontSize: 20,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Text(
                  name == 'default_sms'
                      ? t.defaultSmsHint
                      : t.permBody(label),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: fg.withValues(alpha: 0.72),
                      fontSize: 14.5,
                      height: 1.6)),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: s.accent,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999)),
                  ),
                  onPressed: () async {
                    final ok = name == 'default_sms'
                        ? await SmsBridge.requestDefaultSmsApp()
                        : await PermissionBridge.request(name);
                    if (sheetContext.mounted) {
                      Navigator.of(sheetContext).pop(ok);
                    }
                  },
                  child: Text(name == 'default_sms' ? t.setAsDefault : t.allow,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(sheetContext).pop(false),
                child: Text(t.notNow,
                    style: TextStyle(
                        color: fg.withValues(alpha: 0.75),
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (context.mounted && granted != null) {
    _toast(context, granted ? t.permGrantedToast : t.permDeniedToast);
  }
}

// ---------------------------------------------------------------------------
// Settings (extra settings, all persisted via Kotlin SharedPreferences)
// ---------------------------------------------------------------------------

class SettingsPage extends StatefulWidget {
  final AppSettings settings;
  final bool dark;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  const SettingsPage(
      {super.key,
      required this.settings,
      required this.dark,
      required this.threads,
      required this.contacts});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final permState = <String, bool>{};
  bool isDefaultSms = false;

  AppSettings get s => widget.settings;

  static const _permNames = [
    'sms_read',
    'sms_send',
    'sms_receive',
    'contacts',
    'notifications',
  ];

  @override
  void initState() {
    super.initState();
    _refreshPerms();
  }

  Future<void> _refreshPerms() async {
    isDefaultSms = await SmsBridge.isDefaultSmsApp();
    for (final name in _permNames) {
      permState[name] = await PermissionBridge.check(name);
    }
    if (mounted) setState(() {});
  }

  Future<void> _requestDefault() async {
    await SmsBridge.requestDefaultSmsApp();
    await _refreshPerms(); // status card reflects the new role state
  }

  @override
  Widget build(BuildContext context) {
    final t = s.t;
    final dark = widget.dark;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 118),
      children: [
        // Default SMS app status card
        Glass(
          dark: dark,
          intensity: s.glass,
          radius: 30,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  GlassIcon(
                    icon: Icons.sms_rounded,
                    colors: [s.accent, const Color(0xFFBF5AF2)],
                    size: 64,
                    glow: 1.3,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.appName,
                            style: TextStyle(
                                color: fg,
                                fontSize: 18,
                                fontWeight: FontWeight.w800)),
                        Text(
                            isDefaultSms
                                ? t.defaultSmsOn
                                : t.defaultSmsOff,
                            style: TextStyle(
                                color: isDefaultSms
                                    ? const Color(0xFF30D158)
                                    : fg.withValues(alpha: 0.65),
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                height: 1.5)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(t.defaultSmsHint,
                  style: TextStyle(
                      color: fg.withValues(alpha: 0.7),
                      fontSize: 13,
                      height: 1.6)),
              if (!isDefaultSms) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: s.accent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999)),
                    ),
                    onPressed: _requestDefault,
                    child: Text(t.setAsDefault,
                        style: const TextStyle(
                            fontSize: 15.5, fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),

        _group(t.appearance, dark, fg, [
          _row(Icons.brightness_6_rounded, t.theme, fg, dark,
              colors: GlassPalette.indigo,
              trailing: _segmented(
                labels: [t.themeLight, t.themeDark, t.themeSystem],
                selected: switch (s.themeMode) {
                  ThemeMode.light => 0,
                  ThemeMode.dark => 1,
                  ThemeMode.system => 2,
                },
                dark: dark,
                onChanged: (i) => s.setTheme(switch (i) {
                  0 => ThemeMode.light,
                  1 => ThemeMode.dark,
                  _ => ThemeMode.system,
                }),
              )),
          _divider(fg),
          _row(Icons.language_rounded, t.language, fg, dark,
              colors: GlassPalette.cyan,
              trailing: _valueChip(_languageName(s.language), fg, dark),
              onTap: _pickLanguage),
          _divider(fg),
          _row(Icons.palette_rounded, t.accentColor, fg, dark,
              colors: GlassPalette.pink,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < AppSettings.accents.length; i++)
                    GestureDetector(
                      onTap: () => s.setAccent(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        width: s.accentIndex == i ? 30 : 24,
                        height: s.accentIndex == i ? 30 : 24,
                        margin: const EdgeInsetsDirectional.only(start: 7),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppSettings.accents[i],
                          border: Border.all(
                              color: Colors.white
                                  .withValues(alpha: s.accentIndex == i ? 0.95 : 0.5),
                              width: s.accentIndex == i ? 2.4 : 1.2),
                          boxShadow: [
                            BoxShadow(
                                color: AppSettings.accents[i]
                                    .withValues(alpha: 0.55),
                                blurRadius: 10,
                                offset: const Offset(0, 4)),
                          ],
                        ),
                        child: s.accentIndex == i
                            ? const Icon(Icons.check_rounded,
                                color: Colors.white, size: 16)
                            : null,
                      ),
                    ),
                ],
              )),
          _divider(fg),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _iconChip(Icons.blur_on_rounded, dark, GlassPalette.violet),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(t.glassIntensity,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700)),
                          Text(t.glassHint,
                              style: TextStyle(
                                  color: fg.withValues(alpha: 0.6),
                                  fontSize: 12)),
                        ],
                      ),
                    ),
                    Text('${(s.glass * 100).round()}٪',
                        style: TextStyle(
                            color: s.accent,
                            fontWeight: FontWeight.w800,
                            fontSize: 14)),
                  ],
                ),
                Slider(
                  value: s.glass,
                  activeColor: s.accent,
                  onChanged: s.setGlass,
                ),
              ],
            ),
          ),
        ]),
        const SizedBox(height: 16),

        _group(t.notifications, dark, fg, [
          _switchRow(Icons.notifications_rounded, t.notifMessages, fg, dark,
              s.notifMessages, s.setNotifMessages, GlassPalette.red),
          _divider(fg),
          _switchRow(Icons.volume_up_rounded, t.notifSound, fg, dark,
              s.notifSound, s.setNotifSound, GlassPalette.orange),
          _divider(fg),
          _switchRow(Icons.vibration_rounded, t.notifVibrate, fg, dark,
              s.notifVibrate, s.setNotifVibrate, GlassPalette.violet),
        ]),
        const SizedBox(height: 16),

        _personalizationGroup(dark, fg),
        const SizedBox(height: 16),

        _group(t.sendingSettings, dark, fg, [
          _switchRow(Icons.keyboard_return_rounded, t.sendWithEnter, fg,
              dark, s.sendWithEnter, s.setSendWithEnter, GlassPalette.teal),
          _divider(fg),
          _switchRow(Icons.volume_up_rounded, t.sendSound, fg, dark,
              s.sendSound, s.setSendSound, GlassPalette.orange),
          _divider(fg),
          _switchRow(Icons.fact_check_rounded, t.deliveryReports, fg, dark,
              s.deliveryReports, s.setDeliveryReports, GlassPalette.green),
          _divider(fg),
          _switchRow(Icons.pin_rounded, t.charCounter, fg, dark,
              s.showCharCounter, s.setShowCharCounter, GlassPalette.blue),
          _divider(fg),
          _switchRow(Icons.text_fields_rounded, t.stripDiacritics, fg, dark,
              s.stripDiacritics, s.setStripDiacritics, GlassPalette.violet),
          _divider(fg),
          _switchRow(Icons.photo_size_select_large_rounded, t.longAsMms, fg,
              dark, s.longAsMms, s.setLongAsMms, GlassPalette.pink),
          _divider(fg),
          _switchRow(Icons.group_rounded, t.groupAsMms, fg, dark,
              s.groupAsMms, s.setGroupAsMms, GlassPalette.indigo),
          _divider(fg),
          _row(Icons.sim_card_rounded, t.simCard, fg, dark,
              colors: GlassPalette.green,
              trailing: _valueChip(
                  s.defaultSimId < 0 ? t.defaultSim : 'SIM ${s.defaultSimId}',
                  fg, dark),
              onTap: _pickDefaultSim),
        ]),
        const SizedBox(height: 16),

        _group(t.messaging, dark, fg, [
          _switchRow(Icons.download_rounded, t.mmsAutoDownload, fg, dark,
              s.mmsAutoDownload, s.setMmsAutoDownload, GlassPalette.blue),
          _divider(fg),
          _switchRow(Icons.block_rounded, t.blockSpam, fg, dark,
              s.blockSpam, s.setBlockSpam, GlassPalette.red),
          _divider(fg),
          _row(Icons.block_rounded, t.blockedContacts, fg, dark,
              colors: GlassPalette.red,
              trailing: _valueChip('${s.blockedAddresses.length}', fg, dark),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => BlockedPage(
                      settings: s,
                      threads: widget.threads,
                      contacts: widget.contacts)))),
          _divider(fg),
          _row(Icons.delete_rounded, t.trash, fg, dark,
              colors: GlassPalette.orange,
              trailing: _valueChip('${store.trash.length}', fg, dark),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        TrashPage(settings: s, threads: widget.threads)));
                if (mounted) setState(() {});
              }),
        ]),
        const SizedBox(height: 16),

        _group(t.security, dark, fg, [
          _switchRow(Icons.lock_rounded, t.appLock, fg, dark, s.appLock,
              (v) async {
            if (v) {
              final pin = await showSetPinDialog(context, s);
              if (pin == null) return;
              final ok = await SettingsBridge.setPin('app', pin);
              if (ok) s.setAppLock(true);
            } else {
              await SettingsBridge.clearPin('app');
              s.setAppLock(false);
            }
            if (mounted) setState(() {});
          }, GlassPalette.indigo),
        ]),
        const SizedBox(height: 16),

        _group(t.permissions, dark, fg, [
          _permRow('default_sms', Icons.sms_rounded, t.permDefaultSms, fg,
              dark,
              grantedOverride: isDefaultSms,
              colors: GlassPalette.blue),
          _divider(fg),
          _permRow('sms_read', Icons.mark_email_read_rounded, t.permSmsRead,
              fg, dark,
              colors: GlassPalette.teal),
          _divider(fg),
          _permRow('sms_send', Icons.send_rounded, t.permSmsSend, fg, dark,
              colors: GlassPalette.violet),
          _divider(fg),
          _permRow('sms_receive', Icons.move_to_inbox_rounded,
              t.permSmsReceive, fg, dark,
              colors: GlassPalette.cyan),
          _divider(fg),
          _permRow('contacts', Icons.contacts_rounded, t.permContacts, fg,
              dark,
              colors: GlassPalette.orange),
          _divider(fg),
          _permRow('notifications', Icons.notifications_rounded,
              t.permNotifications, fg, dark,
              colors: GlassPalette.red),
        ]),
        const SizedBox(height: 16),

        _group(t.storage, dark, fg, [
          _row(Icons.storage_rounded, t.storageUsed, fg, dark,
              colors: GlassPalette.slate,
              trailing: Text('248 MB',
                  style: TextStyle(
                      color: fg.withValues(alpha: 0.65),
                      fontWeight: FontWeight.w700))),
          _divider(fg),
          _row(Icons.cleaning_services_rounded, t.clearCache, fg, dark,
              colors: GlassPalette.teal,
              trailing: const GlassIcon(
                  icon: Icons.chevron_right_rounded,
                  colors: GlassPalette.slate,
                  size: 28,
                  glow: 0.6),
              onTap: () => _toast(context, t.cacheCleared)),
        ]),
        const SizedBox(height: 16),

        _group(t.about, dark, fg, [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const GlassIcon(
                        icon: Icons.info_rounded,
                        colors: GlassPalette.indigo,
                        size: 36),
                    const SizedBox(width: 12),
                    Text('${t.appName} — ${t.version}',
                        style: TextStyle(
                            color: fg,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(t.aboutText,
                    style: TextStyle(
                        color: fg.withValues(alpha: 0.7),
                        fontSize: 13.5,
                        height: 1.6)),
              ],
            ),
          ),
        ]),
      ],
    );
  }

  String _languageName(String code) {
    for (final lang in Strings.languages) {
      if (lang['code'] == code) return lang['native'] ?? code;
    }
    return code;
  }

  Widget _valueChip(String value, Color fg, bool dark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white.withValues(alpha: dark ? 0.12 : 0.45),
        border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.25 : 0.65)),
      ),
      child: Text(value,
          style: TextStyle(
              color: fg.withValues(alpha: 0.85),
              fontSize: 12.5,
              fontWeight: FontWeight.w800)),
    );
  }

  void _pickLanguage() {
    final t = s.t;
    showGlassMenu(context, s, title: t.language, items: [
      for (final lang in Strings.languages)
        (
          icon: Icons.language_rounded,
          colors: lang['code'] == s.language
              ? GlassPalette.green
              : GlassPalette.cyan,
          label: '${lang['native']} · ${lang['english']}',
          destructive: false,
          onTap: () => s.setLanguage(lang['code']!),
        ),
    ]);
  }

  Future<void> _pickDefaultSim() async {
    final t = s.t;
    final real = await SmsBridge.getSims();
    if (!mounted) return;
    final sims = real.isEmpty
        ? const [
            SimCard(subscriptionId: 1, slot: 0, displayName: 'SIM 1 · همراه اول'),
            SimCard(subscriptionId: 2, slot: 1, displayName: 'SIM 2 · ایرانسل'),
          ]
        : real;
    showGlassMenu(context, s, title: t.chooseSim, items: [
      (
        icon: Icons.sim_card_rounded,
        colors: GlassPalette.slate,
        label: t.defaultSim,
        destructive: false,
        onTap: () => s.setDefaultSimId(-1),
      ),
      for (final sim in sims)
        (
          icon: Icons.sim_card_rounded,
          colors: GlassPalette.green,
          label: sim.label,
          destructive: false,
          onTap: () => s.setDefaultSimId(sim.subscriptionId),
        ),
    ]);
  }

  Widget _personalizationGroup(bool dark, Color fg) {
    final t = s.t;
    final iconNames = [
      t.iconTheme1, t.iconTheme2, t.iconTheme3, t.iconTheme4, t.iconTheme5
    ];
    return _group(t.personalization, dark, fg, [
      // Icon themes: all five models, model 5 is the default.
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _iconChip(Icons.apps_rounded, dark, GlassPalette.violet),
                const SizedBox(width: 12),
                Text(t.iconTheme,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 5; i++)
                  GestureDetector(
                    onTap: () => s.setIconTheme(i),
                    child: Column(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                                color: s.iconTheme == i
                                    ? s.accent
                                    : Colors.transparent,
                                width: 2.2),
                          ),
                          child: GlassIcon(
                            icon: Icons.sms_rounded,
                            colors: GlassPalette.blue,
                            size: 44,
                            themeOverride: i,
                          ),
                        ),
                        const SizedBox(height: 4),
                        SizedBox(
                          width: 56,
                          child: Text(iconNames[i],
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: fg.withValues(
                                      alpha: s.iconTheme == i ? 0.95 : 0.6),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      _divider(fg),
      _sliderRow(Icons.photo_size_select_small_rounded, t.iconSize, fg, dark,
          GlassPalette.teal, s.iconScale, 0.8, 1.3, s.setIconScale,
          '${(s.iconScale * 100).round()}٪'),
      _divider(fg),
      _row(Icons.font_download_rounded, t.font, fg, dark,
          colors: GlassPalette.indigo,
          trailing: _valueChip(
              s.fontFamily == 'custom'
                  ? (s.customFontName.isEmpty
                      ? t.customFont
                      : s.customFontName)
                  : s.fontFamily,
              fg, dark),
          onTap: _pickFont),
      _divider(fg),
      _sliderRow(Icons.format_size_rounded, t.fontSize, fg, dark,
          GlassPalette.blue, s.fontScale, 0.85, 1.35, s.setFontScale,
          '${(s.fontScale * 100).round()}٪'),
      _divider(fg),
      _row(Icons.calendar_month_rounded, t.dateFormat, fg, dark,
          colors: GlassPalette.orange,
          trailing: _segmented(
            labels: [t.dateSolar, t.dateLunar, t.dateGregorian],
            selected: switch (s.dateFormat) {
              'solar' => 0,
              'lunar' => 1,
              _ => 2,
            },
            dark: dark,
            onChanged: (i) => s.setDateFormat(
                switch (i) { 0 => 'solar', 1 => 'lunar', _ => 'gregorian' }),
          )),
      _divider(fg),
      Padding(
        padding: const EdgeInsetsDirectional.only(start: 64, bottom: 10),
        child: Text(
            formatDate(DateTime.now(), s.dateFormat, t.code),
            style: TextStyle(
                color: fg.withValues(alpha: 0.65),
                fontSize: 12.5,
                fontWeight: FontWeight.w700)),
      ),
      _divider(fg),
      _row(Icons.chat_bubble_rounded, t.bubbleStyle, fg, dark,
          colors: GlassPalette.pink,
          trailing: _segmented(
            labels: [t.bubbleGlass, t.bubbleSolid, t.bubbleOutline, 'Gradient'],
            selected: s.bubbleStyle,
            dark: dark,
            onChanged: s.setBubbleStyle,
          )),
      _divider(fg),
      _switchRow(Icons.turned_in_rounded, t.bubbleTail, fg, dark,
          s.bubbleTail, s.setBubbleTail, GlassPalette.pink),
      _divider(fg),
      _switchRow(Icons.format_paint_rounded, t.plainWhite, fg, dark,
          s.plainWhite, s.setPlainWhite, GlassPalette.blue),
      _divider(fg),
      _sliderRow(Icons.rounded_corner_rounded, t.bubbleRadius, fg, dark,
          GlassPalette.pink, s.bubbleRadius, 8, 32, s.setBubbleRadius,
          '${s.bubbleRadius.round()}'),
      _divider(fg),
      _row(Icons.lock_rounded, t.lockScreen, fg, dark,
          colors: GlassPalette.slate,
          trailing: _segmented(
            labels: [t.lockShowAll, t.lockSenderOnly, t.lockHidden],
            selected: s.lockScreenMode,
            dark: dark,
            onChanged: s.setLockScreenMode,
          )),
      _divider(fg),
      _row(Icons.phone_rounded, t.showNumber, fg, dark,
          colors: GlassPalette.green,
          trailing: _segmented(
            labels: [t.showNumberTop, t.showNumberInText],
            selected: s.showNumberAtTop ? 0 : 1,
            dark: dark,
            onChanged: (i) => s.setShowNumberAtTop(i == 0),
          )),
      _divider(fg),
      _row(Icons.format_color_text_rounded, t.textColor, fg, dark,
          colors: GlassPalette.red,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => s.setTextColorIndex(-1),
                child: Container(
                  width: 26,
                  height: 26,
                  margin: const EdgeInsetsDirectional.only(start: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white.withValues(alpha: 0.4),
                    border: Border.all(
                        color: s.textColorIndex < 0
                            ? s.accent
                            : Colors.white.withValues(alpha: 0.6),
                        width: 2),
                  ),
                  child: Icon(Icons.auto_awesome_rounded,
                      size: 14, color: fg),
                ),
              ),
              for (var i = 0; i < AppSettings.textColors.length; i++)
                GestureDetector(
                  onTap: () => s.setTextColorIndex(i),
                  child: Container(
                    width: 26,
                    height: 26,
                    margin: const EdgeInsetsDirectional.only(start: 6),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppSettings.textColors[i],
                      border: Border.all(
                          color: s.textColorIndex == i
                              ? s.accent
                              : Colors.white.withValues(alpha: 0.6),
                          width: 2),
                    ),
                  ),
                ),
            ],
          )),
    ]);
  }

  Widget _sliderRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors, double value, double min, double max,
      ValueChanged<double> onChanged, String valueLabel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        children: [
          Row(
            children: [
              _iconChip(icon, dark, colors),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w700)),
              ),
              Text(valueLabel,
                  style: TextStyle(
                      color: s.accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 13.5)),
            ],
          ),
          Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            activeColor: s.accent,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  void _pickFont() {
    final t = s.t;
    showGlassMenu(context, s, title: t.font, items: [
      for (final f in AppSettings.readyFonts)
        (
          icon: Icons.font_download_rounded,
          colors: f.$1 == s.fontFamily
              ? GlassPalette.green
              : GlassPalette.indigo,
          label: f.$2,
          destructive: false,
          onTap: () => s.setFontFamily(f.$1),
        ),
      (
        icon: Icons.upload_file_rounded,
        colors: GlassPalette.orange,
        label: t.chooseCustomFont,
        destructive: false,
        onTap: () async {
          final picked = await SettingsBridge.pickFont();
          if (picked == null || picked['path']!.isEmpty) return;
          final ok = await s.registerCustomFont(picked['path']!);
          if (ok) {
            s.setCustomFont(picked['name']!, picked['path']!);
          } else if (mounted) {
            _toast(context, t.customFont);
          }
        },
      ),
    ]);
  }

  Widget _group(String title, bool dark, Color fg, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, bottom: 8),
          child: Text(title,
              style: TextStyle(
                  color: fg.withValues(alpha: 0.65),
                  fontSize: 13,
                  fontWeight: FontWeight.w800)),
        ),
        Glass(
          dark: dark,
          intensity: s.glass,
          radius: 28,
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _divider(Color fg) => Divider(
        height: 1,
        indent: 62,
        color: fg.withValues(alpha: 0.10),
      );

  Widget _iconChip(IconData icon, bool dark,
      [List<Color> colors = GlassPalette.blue]) {
    return GlassIcon(icon: icon, colors: colors, size: 36);
  }

  Widget _row(IconData icon, String label, Color fg, bool dark,
      {required Widget trailing,
      VoidCallback? onTap,
      List<Color> colors = GlassPalette.blue}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            _iconChip(icon, dark, colors),
            const SizedBox(width: 12),
            Expanded(
              child: Text(label,
                  style: TextStyle(
                      color: fg, fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _switchRow(IconData icon, String label, Color fg, bool dark,
      bool value, ValueChanged<bool> onChanged,
      [List<Color> colors = GlassPalette.blue]) {
    return _row(icon, label, fg, dark,
        colors: colors,
        trailing: Switch(
          value: value,
          activeThumbColor: Colors.white,
          activeTrackColor: s.accent,
          onChanged: onChanged,
        ));
  }

  Widget _permRow(
      String name, IconData icon, String label, Color fg, bool dark,
      {bool? grantedOverride, List<Color> colors = GlassPalette.blue}) {
    final granted = grantedOverride ?? permState[name] ?? false;
    final t = s.t;
    return _row(icon, label, fg, dark,
        colors: colors,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: (granted ? const Color(0xFF30D158) : const Color(0xFFFF375F))
                .withValues(alpha: 0.18),
            border: Border.all(
                color:
                    (granted ? const Color(0xFF30D158) : const Color(0xFFFF375F))
                        .withValues(alpha: 0.55)),
          ),
          child: Text(granted ? t.granted : t.notGranted,
              style: TextStyle(
                  color: granted
                      ? const Color(0xFF30D158)
                      : const Color(0xFFFF375F),
                  fontSize: 12,
                  fontWeight: FontWeight.w800)),
        ),
        onTap: () async {
          await showPermissionSheet(context, s, name);
          _refreshPerms();
        });
  }

  Widget _segmented({
    required List<String> labels,
    required int selected,
    required bool dark,
    required ValueChanged<int> onChanged,
  }) {
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        color: Colors.white.withValues(alpha: dark ? 0.12 : 0.4),
        border: Border.all(
            color: Colors.white.withValues(alpha: dark ? 0.22 : 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: selected == i
                      ? LinearGradient(
                          colors: [s.accent, const Color(0xFFBF5AF2)])
                      : null,
                  boxShadow: selected == i
                      ? [
                          BoxShadow(
                              color: s.accent.withValues(alpha: 0.45),
                              blurRadius: 10,
                              offset: const Offset(0, 4))
                        ]
                      : null,
                ),
                child: Text(labels[i],
                    style: TextStyle(
                        color: selected == i
                            ? Colors.white
                            : fg.withValues(alpha: 0.75),
                        fontSize: 12,
                        fontWeight: FontWeight.w800)),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Trash (زباله‌دان): restore or permanently delete deleted messages.
// ---------------------------------------------------------------------------

class TrashPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  const TrashPage({super.key, required this.settings, required this.threads});
  @override
  State<TrashPage> createState() => _TrashPageState();
}

class _TrashPageState extends State<TrashPage> {
  AppSettings get s => widget.settings;

  void _restore(TrashItem item) {
    SmsThread? thread;
    for (final th in widget.threads) {
      if (th.id == item.threadId || th.address == item.address) {
        thread = th;
        break;
      }
    }
    thread ??= threadFor(widget.threads,
        name: item.name,
        address: item.address,
        initials: item.name.isNotEmpty ? item.name[0] : '?',
        colors: GlassPalette.blue);
    thread.messages.add(SmsMessage(item.text,
        mine: item.mine,
        time: item.time,
        status: item.mine ? DeliveryStatus.sent : null));
    store.remove(item);
    setState(() {});
    _toast(context, s.t.restored);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Glass(
                    dark: dark,
                    intensity: s.glass,
                    radius: 999,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      children: [
                        GlassIconButton(
                          icon: Directionality.of(context) ==
                                  TextDirection.rtl
                              ? Icons.arrow_forward_ios_rounded
                              : Icons.arrow_back_ios_new_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.indigo,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(t.trash,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800)),
                        ),
                        if (store.trash.isNotEmpty)
                          GlassIconButton(
                            icon: Icons.delete_sweep_rounded,
                            dark: dark,
                            intensity: s.glass,
                            size: 42,
                            colors: GlassPalette.red,
                            onTap: () async {
                              final ok = await showGlassConfirm(context, s,
                                  title: t.emptyTrash,
                                  body: t.permanentDeleteConfirm);
                              if (ok && mounted) {
                                store.clear();
                                setState(() {});
                              }
                            },
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: store.trash.isEmpty
                      ? Center(
                          child: Glass(
                            dark: dark,
                            intensity: s.glass,
                            radius: 26,
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const GlassIcon(
                                    icon: Icons.delete_rounded,
                                    colors: GlassPalette.orange,
                                    size: 54),
                                const SizedBox(height: 12),
                                Text(t.trashEmpty,
                                    style: TextStyle(
                                        color: fg.withValues(alpha: 0.7),
                                        fontSize: 14.5)),
                              ],
                            ),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                          children: [
                            for (final item in store.trash) ...[
                              Glass(
                                dark: dark,
                                intensity: s.glass,
                                radius: 26,
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                        item.name.isNotEmpty
                                            ? item.name
                                            : item.address,
                                        style: TextStyle(
                                            color: fg,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 4),
                                    Text(item.text,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            color:
                                                fg.withValues(alpha: 0.75),
                                            fontSize: 13.5,
                                            height: 1.5)),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        FilledButton.icon(
                                          style: FilledButton.styleFrom(
                                            backgroundColor: s.accent,
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        999)),
                                          ),
                                          onPressed: () => _restore(item),
                                          icon: const Icon(
                                              Icons.restore_rounded,
                                              size: 17),
                                          label: Text(t.restore),
                                        ),
                                        const SizedBox(width: 10),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor:
                                                const Color(0xFFFF375F),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(
                                                        999)),
                                          ),
                                          onPressed: () async {
                                            final ok =
                                                await showGlassConfirm(
                                                    context, s,
                                                    title: t.deleteForever,
                                                    body: t
                                                        .permanentDeleteConfirm);
                                            if (ok && mounted) {
                                              SmsBridge.deleteSms(
                                                  item.address, item.text);
                                              store.remove(item);
                                              setState(() {});
                                            }
                                          },
                                          icon: const Icon(
                                              Icons.delete_forever_rounded,
                                              size: 17),
                                          label: Text(t.deleteForever),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Blocked contacts settings screen (list + unblock).
// ---------------------------------------------------------------------------

class BlockedPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  const BlockedPage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts});
  @override
  State<BlockedPage> createState() => _BlockedPageState();
}

class _BlockedPageState extends State<BlockedPage> {
  AppSettings get s => widget.settings;

  String _nameFor(String address) {
    for (final c in widget.contacts) {
      if (c.number == address) return c.name;
    }
    for (final th in widget.threads) {
      if (th.address == address && th.name.isNotEmpty) return th.name;
    }
    return address;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = dark ? Colors.white : const Color(0xFF1C1C1E);
    final blocked = s.blockedAddresses.toList()..sort();
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(dark: dark, accent: s.accent)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Glass(
                    dark: dark,
                    intensity: s.glass,
                    radius: 999,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    child: Row(
                      children: [
                        GlassIconButton(
                          icon: Directionality.of(context) ==
                                  TextDirection.rtl
                              ? Icons.arrow_forward_ios_rounded
                              : Icons.arrow_back_ios_new_rounded,
                          dark: dark,
                          intensity: s.glass,
                          size: 42,
                          colors: GlassPalette.indigo,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 12),
                        Text(t.blockedContacts,
                            style: TextStyle(
                                color: fg,
                                fontSize: 18,
                                fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: blocked.isEmpty
                      ? Center(
                          child: Glass(
                            dark: dark,
                            intensity: s.glass,
                            radius: 26,
                            padding: const EdgeInsets.all(22),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const GlassIcon(
                                    icon: Icons.block_rounded,
                                    colors: GlassPalette.red,
                                    size: 54),
                                const SizedBox(height: 12),
                                Text(t.blockedContacts,
                                    style: TextStyle(
                                        color: fg.withValues(alpha: 0.7),
                                        fontSize: 14.5)),
                              ],
                            ),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
                          children: [
                            for (final address in blocked) ...[
                              Glass(
                                dark: dark,
                                intensity: s.glass,
                                radius: 26,
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    const GlassIcon(
                                        icon: Icons.block_rounded,
                                        colors: GlassPalette.red,
                                        size: 40),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(_nameFor(address),
                                              style: TextStyle(
                                                  color: fg,
                                                  fontSize: 15,
                                                  fontWeight:
                                                      FontWeight.w800)),
                                          Text(address,
                                              style: TextStyle(
                                                  color: fg.withValues(
                                                      alpha: 0.6),
                                                  fontSize: 12.5)),
                                        ],
                                      ),
                                    ),
                                    FilledButton(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: s.accent,
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(999)),
                                      ),
                                      onPressed: () {
                                        s.toggleBlocked(address);
                                        setState(() {});
                                      },
                                      child: Text(t.unblock),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
