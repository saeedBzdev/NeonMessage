import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'dates.dart';
import 'drafts.dart';
import 'i18n.dart';
import 'otp.dart';
import 'swipe_actions.dart';

part 'motion.dart';
part 'ui_kit.dart';
part 'home.dart';
part 'conversation.dart';
part 'pages.dart';
part 'settings_page.dart';

/// Neon Message — a replacement for Android Messages (the SMS app),
/// dressed like iOS 26 Messages: glass header buttons, one floating
/// search + compose dock, compact glass popup menus, three skins,
/// selectable wallpapers, dark/light/system, 10 languages with RTL.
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
/// degrades to an empty / false result when the native side is absent
/// (preview host, role not granted yet), so the UI never crashes.
class SmsBridge {
  static const _bridge = MethodChannel('neon_message/sms');

  /// Fires whenever the Android SMS provider changes (new incoming text,
  /// a sent text written to the Sent box, read flags...).
  static final changes = StreamController<void>.broadcast();
  /// Real MMS send results from the system: {token, ok}.
  static final mmsResults =
      StreamController<({String token, bool ok})>.broadcast();

  /// Fires when an sms:/share intent arrived while the app was running.
  static final composeIntents = StreamController<void>.broadcast();

  /// Fires when a message notification was tapped while the app was running.
  static final openThreadIntents = StreamController<void>.broadcast();

  /// Backup / restore progress from Kotlin: (phase, done, total).
  static final backupProgress =
      StreamController<({String phase, int done, int total})>.broadcast();

  /// An MMS audio part finished playing (partId).
  static final audioDone = StreamController<int>.broadcast();

  static void init() {
    _bridge.setMethodCallHandler((call) async {
      if (call.method == 'smsChanged') changes.add(null);
      if (call.method == 'backupProgress' && call.arguments is Map) {
        final m = call.arguments as Map;
        backupProgress.add((
          phase: '${m['phase']}',
          done: (m['done'] as num?)?.toInt() ?? 0,
          total: (m['total'] as num?)?.toInt() ?? 0,
        ));
      }
      if (call.method == 'audioDone' && call.arguments is Map) {
        audioDone.add(((call.arguments as Map)['partId'] as num?)?.toInt() ?? -1);
      }
      if (call.method == 'composeIntent') composeIntents.add(null);
      if (call.method == 'openThread') openThreadIntents.add(null);
      if (call.method == 'mmsResult' && call.arguments is Map) {
        final m = call.arguments as Map;
        mmsResults.add((token: '${m['token']}', ok: m['ok'] == true));
      }
      return null;
    });
  }

  static Future<Map<String, Object?>?> _map(String method,
      [Map<String, Object?>? args]) async {
    try {
      final raw = await _bridge.invokeMethod<Object?>(method, args);
      if (raw is Map) return raw.map((k, v) => MapEntry(k.toString(), v));
      return null;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<bool> _bool(String method, [Map<String, Object?>? args]) async {
    try {
      return await _bridge.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Starts (or retries) downloading an incoming MMS (notification row id).
  static Future<bool> downloadMms(int id) => _bool('downloadMms', {'id': id});

  /// Marks the newest received message of a thread unread.
  static Future<bool> markUnread(int threadId) =>
      _bool('markUnread', {'threadId': threadId});

  /// Mirrors a composer draft into Android's SMS provider (empty = remove).
  static Future<bool> saveDraft(int threadId, String address, String text) =>
      _bool('saveDraft', {'threadId': threadId, 'address': address, 'text': text});

  /// Plays an MMS audio part, or stops it when it is already playing.
  static Future<bool> toggleAudio(int partId) =>
      _bool('toggleAudio', {'partId': partId});

  static Future<bool> stopAudio() => _bool('stopAudio');

  /// Running APK version {versionName, versionCode}, read at runtime.
  static Future<Map<String, Object?>?> appInfo() => _map('appInfo');

  /// Opens the system "save as" picker and writes a backup zip there.
  /// Result {ok, sms, mms, skipped, error}.
  static Future<Map<String, Object?>?> exportBackup() => _map('exportBackup');

  /// Opens the system file picker and restores a backup zip.
  static Future<Map<String, Object?>?> importBackup() => _map('importBackup');

  /// Pending sms:/share compose request {address, body}, or null.
  static Future<Map<String, Object?>?> takeCompose() => _map('takeCompose');

  /// Pending notification tap {address, threadId}, or null.
  static Future<Map<String, Object?>?> takeOpenThread() =>
      _map('takeOpenThread');

  /// System document picker ("image" | "audio"). The file is copied into
  /// the app cache; returns {path, name, mime, size} or {error} / null.
  static Future<Map<String, Object?>?> pickAttachment(String kind) =>
      _map('pickAttachment', {'kind': kind});

  /// System camera (ACTION_IMAGE_CAPTURE) into an app cache file.
  static Future<Map<String, Object?>?> takePhoto() => _map('takePhoto');

  /// Real MMS via SmsManager.sendMultimediaMessage. ok=true only means
  /// Android accepted it; the real outcome arrives on [mmsResults].
  static Future<({bool ok, String? error})> sendMms(String address,
      {String text = '',
      String subject = '',
      String? path,
      String? mime,
      String? name,
      int subscriptionId = -1,
      required String token}) async {
    final r = await _map('sendMms', {
      'address': address,
      'text': text,
      'subject': subject,
      'path': path,
      'mime': mime,
      'name': name,
      'subscriptionId': subscriptionId,
      'token': token,
    });
    return (ok: r?['ok'] == true, error: r?['error'] as String?);
  }

  /// Raw bytes of an MMS part from the provider (images in bubbles).
  static Future<Uint8List?> getMmsPart(int partId) async {
    try {
      return await _bridge
          .invokeMethod<Uint8List>('getMmsPart', {'partId': partId});
    } catch (_) {
      return null;
    }
  }

  static Future<bool> deleteMms(int id) async {
    try {
      return await _bridge.invokeMethod<bool>('deleteMms', {'id': id}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Timed SMS (AlarmManager in Kotlin). Returns the stored item or null.
  static Future<Map<String, Object?>?> scheduleSms(
          String address, String text, DateTime at, int subscriptionId) =>
      _map('scheduleSms', {
        'address': address,
        'text': text,
        'at': at.millisecondsSinceEpoch,
        'subscriptionId': subscriptionId,
      });

  static Future<bool> cancelScheduled(int id) async {
    try {
      return await _bridge.invokeMethod<bool>('cancelScheduled', {'id': id}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, Object?>>> getScheduled(String address) =>
      _list('getScheduled', {'address': address});

  static Future<bool> canExactAlarm() async {
    try {
      return await _bridge.invokeMethod<bool>('canExactAlarm') ?? false;
    } catch (_) {
      return false;
    }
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

  static Future<void> markRead(int threadId, {String address = ''}) async {
    try {
      await _bridge.invokeMethod(
          'markRead', {'threadId': threadId, 'address': address});
    } catch (_) {}
  }

  /// Permanently deletes matching SMS from the provider (default app only).
  static Future<bool> deleteSms(String address, String body) async {
    try {
      return await _bridge.invokeMethod<bool>(
              'deleteSms', {'address': address, 'body': body}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Deletes one SMS row by provider id (or negative fallback id).
  static Future<bool> deleteSmsId(int id) async {
    try {
      return await _bridge.invokeMethod<bool>('deleteSmsId', {'id': id}) ??
          false;
    } catch (_) {
      return false;
    }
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
  /// Empty list when unavailable — the caller keeps its current list.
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
  /// Empty when unavailable; the UI then simply hides the SIM picker.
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

  /// Plays a bundled send sound natively (SoundPool, sonification
  /// attributes). False when the phone is silent / DND or [name] is off.
  static Future<bool> playSendSound(String name) async {
    if (name == 'off') return false;
    try {
      return await _bridge.invokeMethod<bool>('playSendSound', {'name': name}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> warmSendSound() async {
    try {
      await _bridge.invokeMethod('warmSendSound');
    } on PlatformException {
      // ignore
    } on MissingPluginException {
      // ignore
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

  /// Launcher icon variant (blue | purple | dark | green), read from the
  /// enabled activity-alias.
  static Future<String?> getAppIcon() async {
    try {
      return await _bridge.invokeMethod<String>('getAppIcon');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Enables the chosen launcher alias and disables the others.
  static Future<bool> setAppIcon(String icon) async {
    try {
      return await _bridge.invokeMethod<bool>('setAppIcon', {'icon': icon}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Native image picker for a custom wallpaper. Kotlin copies the picked
  /// image into app storage and returns {path}; null when cancelled.
  /// [slot] is a conversation's address for a per-chat wallpaper; each
  /// slot (and the app wallpaper) keeps its own file.
  static Future<String?> pickWallpaper({String? slot}) async {
    try {
      final raw = await _bridge.invokeMapMethod<String, Object?>(
          'pickWallpaper', {if (slot != null) 'slot': slot});
      final path = '${raw?['path'] ?? ''}';
      return path.isEmpty ? null : path;
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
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
  String language = 'en'; // default for fresh installs; fa | en | ar | tr | ur | ps | ku | ru | de | fr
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
  /// Launcher icon: blue (default) | purple | dark | green.
  String appIcon = 'blue';
  static const appIcons = ['blue', 'purple', 'dark', 'green'];
  double iconScale = 1.0;
  String fontFamily = 'Vazirmatn';
  String customFontName = '';
  String customFontPath = '';
  double fontScale = 1.0;
  String dateFormat = 'solar'; // solar (شمسی) | lunar (قمری) | gregorian
  int bubbleStyle = 0; // 0 glass, 1 solid, 2 outline, 3 gradient
  bool bubbleTail = true;
  /// Background: ios26 | white | grey | dark | aurora | custom.
  /// Replaces the old `plainWhite` toggle (plainWhite=true -> 'white').
  String wallpaper = 'ios26';
  String wallpaperPath = ''; // picked image for wallpaper == 'custom'
  /// Skin (پوسته): 0 Liquid Glass (default), 1 Minimal, 2 Neon.
  int skin = 0;
  double bubbleRadius = 22;
  /// Corner radius of the home thread cards (0..32).
  double cardRadius = 20;
  /// Quick-text snippets for the attachment panel's Favorites.
  List<String> favorites = [];
  int lockScreenMode = 0; // 0 show all, 1 sender only, 2 hidden
  bool showNumberAtTop = true; // false: number inside the message area
  int textColorIndex = -1; // -1 = automatic

  // --- Sending ---
  bool sendWithEnter = false;
  /// Send sound: off | swoosh (default) | pop | bubble | chime | glass.
  String sendSoundName = 'swoosh';
  static const sendSounds = ['swoosh', 'pop', 'bubble', 'chime', 'glass'];
  bool get sendSound => sendSoundName != 'off';
  bool showCharCounter = true;
  bool stripDiacritics = false;
  bool longAsMms = false;
  bool groupAsMms = false;
  int defaultSimId = -1;

  // --- Security / lists ---
  bool appLock = false;
  Set<String> blockedAddresses = {};
  Set<String> lockedThreadIds = {};
  // Per-conversation flags, keyed by phone number / short code so they
  // survive provider thread-id changes and app restarts.
  Set<String> pinnedAddresses = {};
  Set<String> archivedAddresses = {};
  Set<String> mutedAddresses = {};
  Set<String> spamAddresses = {};
  /// Folder tab personalization: hidden default folder ids and user-made
  /// folders (Telegram-style tabs on the home screen).
  Set<String> hiddenFolders = {};
  List<HomeFolder> customFolders = [];
  /// Explicit folder tab order (ids). Ids not listed keep their default
  /// position after the ordered ones.
  List<String> folderOrder = [];
  /// Folder tab content: 'icon' | 'text' | 'both'.
  String folderTabStyle = 'both';
  static const defaultFolderIds = [
    'all',
    'unread',
    'otp',
    'service',
    'spam',
    'archived',
    'contacts',
  ];

  /// Every folder (hidden ones included), in their saved order — used by the
  /// settings page so hidden folders keep their position and switch.
  List<HomeFolder> get allFolders {
    final all = [
      for (final id in defaultFolderIds) HomeFolder(_folderKindOf(id), id: id),
      ...customFolders,
    ];
    final ordered = <HomeFolder>[];
    for (final id in folderOrder) {
      for (final f in all) {
        if (f.id == id && !ordered.contains(f)) {
          ordered.add(f);
          break;
        }
      }
    }
    for (final f in all) {
      if (!ordered.contains(f)) ordered.add(f);
    }
    return ordered;
  }

  /// The folders shown in the home tab bar, in their saved order.
  List<HomeFolder> get folders =>
      [for (final f in allFolders) if (!hiddenFolders.contains(f.id)) f];

  static FolderKind _folderKindOf(String id) => switch (id) {
        'all' => FolderKind.all,
        'unread' => FolderKind.unread,
        'otp' => FolderKind.otp,
        'service' => FolderKind.service,
        'spam' => FolderKind.spam,
        'archived' => FolderKind.archived,
        'contacts' => FolderKind.contacts,
        _ => FolderKind.custom,
      };

  void setHiddenFolders(Set<String> v) => _set(
      'hiddenFolders', jsonEncode(v.toList()), () => hiddenFolders = v);

  void setFolderOrder(List<String> v) =>
      _set('folderOrder', jsonEncode(v), () => folderOrder = v);

  void setFolderTabStyle(String v) =>
      _set('folderTabStyle', v, () => folderTabStyle = v);

  void setCustomFolders(List<HomeFolder> v) => _set('customFolders',
      jsonEncode([for (final f in v) f.toJson()]), () => customFolders = v);
  /// Per-conversation wallpaper (keyed by address like the flags above):
  /// address -> {id, path}. A missing entry means "use the app wallpaper".
  Map<String, ({String id, String path})> chatWallpapers = {};

  static const wallpapers = ['ios26', 'white', 'grey', 'dark', 'aurora'];

  /// Default accent for each skin: Liquid Glass blue, Minimal green
  /// (classic SMS green), Neon cyan.
  static const skinAccents = [0, 3, 5];

  /// The theme mode the app really runs in: the Neon skin is always dark,
  /// light-only wallpapers force light, the Dark wallpaper forces dark.
  ThemeMode get effectiveThemeMode {
    if (skin == 2) return ThemeMode.dark;
    if (wallpaper == 'white' || wallpaper == 'grey') return ThemeMode.light;
    if (wallpaper == 'dark') return ThemeMode.dark;
    return themeMode;
  }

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
    appIcon = (m['appIcon'] as String?) ?? appIcon;
    // The enabled alias is the truth (e.g. after a reinstall).
    SettingsBridge.getAppIcon().then((v) {
      if (v != null && v != appIcon && appIcons.contains(v)) {
        appIcon = v;
        notifyListeners();
      }
    });
    iconScale = (m['iconScale'] as num?)?.toDouble() ?? iconScale;
    fontFamily = (m['fontFamily'] as String?) ?? fontFamily;
    customFontName = (m['customFontName'] as String?) ?? customFontName;
    customFontPath = (m['customFontPath'] as String?) ?? customFontPath;
    fontScale = (m['fontScale'] as num?)?.toDouble() ?? fontScale;
    // No saved choice: Solar Hijri for Persian, Gregorian otherwise
    // (fresh installs now start in English).
    dateFormat = (m['dateFormat'] as String?) ??
        (language == 'fa' ? 'solar' : 'gregorian');
    bubbleStyle = (m['bubbleStyle'] as num?)?.toInt() ?? bubbleStyle;
    bubbleTail = (m['bubbleTail'] as bool?) ?? bubbleTail;
    wallpaper = (m['wallpaper'] as String?) ??
        ((m['plainWhite'] as bool?) == true ? 'white' : wallpaper);
    wallpaperPath = (m['wallpaperPath'] as String?) ?? wallpaperPath;
    if (wallpaper == 'custom' && wallpaperPath.isEmpty) wallpaper = 'ios26';
    skin = ((m['skin'] as num?)?.toInt() ?? skin).clamp(0, 2);
    Skin.id = skin;
    bubbleRadius = (m['bubbleRadius'] as num?)?.toDouble() ?? bubbleRadius;
    cardRadius = ((m['cardRadius'] as num?)?.toDouble() ?? cardRadius)
        .clamp(0.0, 32.0);
    favorites = _decodeList(m['favorites']);
    lockScreenMode =
        (m['lockScreenMode'] as num?)?.toInt() ?? lockScreenMode;
    showNumberAtTop = (m['showNumberAtTop'] as bool?) ?? showNumberAtTop;
    textColorIndex =
        (m['textColorIndex'] as num?)?.toInt() ?? textColorIndex;
    sendWithEnter = (m['sendWithEnter'] as bool?) ?? sendWithEnter;
    // 1.3.3 had an on/off switch (system click); keep an explicit "off".
    final soundName = m['sendSoundName'] as String?;
    if (soundName != null &&
        (soundName == 'off' || sendSounds.contains(soundName))) {
      sendSoundName = soundName;
    } else if (m['sendSound'] == false) {
      sendSoundName = 'off';
    }
    showCharCounter = (m['showCharCounter'] as bool?) ?? showCharCounter;
    stripDiacritics = (m['stripDiacritics'] as bool?) ?? stripDiacritics;
    longAsMms = (m['longAsMms'] as bool?) ?? longAsMms;
    groupAsMms = (m['groupAsMms'] as bool?) ?? groupAsMms;
    defaultSimId = (m['defaultSimId'] as num?)?.toInt() ?? defaultSimId;
    appLock = (m['appLock'] as bool?) ?? appLock;
    blockedAddresses = _decodeSet(m['blockedAddresses']);
    lockedThreadIds = _decodeSet(m['lockedThreadIds']);
    pinnedAddresses = _decodeSet(m['pinnedAddresses']);
    archivedAddresses = _decodeSet(m['archivedAddresses']);
    mutedAddresses = _decodeSet(m['mutedAddresses']);
    spamAddresses = _decodeSet(m['spamAddresses']);
    hiddenFolders = _decodeSet(m['hiddenFolders']);
    folderOrder = [
      for (final e in (m['folderOrder'] is String
              ? (jsonDecode(m['folderOrder'] as String) as List? ?? const [])
              : (m['folderOrder'] as List? ?? const [])))
        if (defaultFolderIds.contains('$e') || '$e'.startsWith('custom:'))
          '$e'
    ];
    folderTabStyle = (m['folderTabStyle'] as String?) ?? folderTabStyle;
    customFolders = decodeCustomFolders(m['customFolders']);
    chatWallpapers = _decodeChatWallpapers(m['chatWallpapers']);
    GlassIcon.theme = iconTheme;
    GlassIcon.scale = iconScale;
    if (customFontPath.isNotEmpty) {
      await registerCustomFont(customFontPath);
    }
    store.loadFrom(m);
    drafts
      ..loadFrom(m['drafts'])
      ..onPersist = (json) => SettingsBridge.save('drafts', json);
    notifyListeners();
  }

  static List<String> _decodeList(Object? raw) {
    if (raw is String && raw.isNotEmpty) {
      try {
        return (jsonDecode(raw) as List).map((e) => '$e').toList();
      } catch (_) {
        return [];
      }
    }
    return [];
  }

  static Map<String, ({String id, String path})> _decodeChatWallpapers(
      Object? raw) {
    final out = <String, ({String id, String path})>{};
    if (raw is! String || raw.isEmpty) return out;
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return out;
      m.forEach((k, v) {
        if (v is! Map) return;
        final id = '${v['id'] ?? ''}';
        final path = '${v['path'] ?? ''}';
        if (id == 'custom' ? path.isNotEmpty : wallpapers.contains(id)) {
          out['$k'] = (id: id, path: path);
        }
      });
    } catch (_) {}
    return out;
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
  /// Native side persists 'appIcon' itself once the alias switch worked.
  Future<bool> setAppIcon(String v) async {
    if (!appIcons.contains(v)) return false;
    final ok = await SettingsBridge.setAppIcon(v);
    if (ok) {
      appIcon = v;
      notifyListeners();
    }
    return ok;
  }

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
  void setWallpaper(String v) => _set('wallpaper', v, () => wallpaper = v);
  void setCustomWallpaper(String path) {
    _set('wallpaperPath', path, () => wallpaperPath = path);
    setWallpaper('custom');
  }

  void setSkin(int v) {
    final prev = skin;
    _set('skin', v, () {
      skin = v;
      Skin.id = v;
    });
    setAccent(skinAccents[v % skinAccents.length]);
    // Neon lives on the aurora wallpaper; leaving Neon brings iOS 26 back.
    if (v == 2 && wallpaper != 'custom') setWallpaper('aurora');
    if (prev == 2 && v != 2 && wallpaper == 'aurora') setWallpaper('ios26');
  }
  void setBubbleRadius(double v) =>
      _set('bubbleRadius', v, () => bubbleRadius = v);
  void setCardRadius(double v) => _set('cardRadius', v, () => cardRadius = v);
  void addFavorite(String text) {
    final v = text.trim();
    if (v.isEmpty || favorites.contains(v)) return;
    final next = [...favorites, v];
    _set('favorites', jsonEncode(next), () => favorites = next);
  }

  void removeFavorite(String text) {
    final next = [...favorites]..remove(text);
    _set('favorites', jsonEncode(next), () => favorites = next);
  }
  void setLockScreenMode(int v) =>
      _set('lockScreenMode', v, () => lockScreenMode = v);
  void setShowNumberAtTop(bool v) =>
      _set('showNumberAtTop', v, () => showNumberAtTop = v);
  void setTextColorIndex(int v) =>
      _set('textColorIndex', v, () => textColorIndex = v);
  void setSendWithEnter(bool v) =>
      _set('sendWithEnter', v, () => sendWithEnter = v);
  void setSendSoundName(String v) =>
      _set('sendSoundName', v, () => sendSoundName = v);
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

  Set<String> _toggleIn(String key, Set<String> current, String value) {
    final next = {...current};
    next.contains(value) ? next.remove(value) : next.add(value);
    SettingsBridge.save(key, jsonEncode(next.toList()));
    return next;
  }

  void togglePinned(String address) {
    pinnedAddresses = _toggleIn('pinnedAddresses', pinnedAddresses, address);
    notifyListeners();
  }

  void toggleArchived(String address) {
    archivedAddresses =
        _toggleIn('archivedAddresses', archivedAddresses, address);
    notifyListeners();
  }

  void toggleMuted(String address) {
    mutedAddresses = _toggleIn('mutedAddresses', mutedAddresses, address);
    notifyListeners();
  }

  void toggleSpam(String address) {
    spamAddresses = _toggleIn('spamAddresses', spamAddresses, address);
    notifyListeners();
  }

  // ---- Per-conversation wallpaper ----

  bool hasChatWallpaper(String address) => chatWallpapers.containsKey(address);

  /// Wallpaper id a conversation paints: its own, else the app's.
  String wallpaperFor(String address) =>
      chatWallpapers[address]?.id ?? wallpaper;

  String wallpaperPathFor(String address) {
    final own = chatWallpapers[address];
    return own == null ? wallpaperPath : own.path;
  }

  /// Theme mode inside a conversation. Mirrors [effectiveThemeMode] but
  /// uses the conversation's own wallpaper, so a Dark wallpaper on one chat
  /// never shows light-theme bubbles on black.
  ThemeMode themeModeFor(String address) {
    final own = chatWallpapers[address];
    if (own == null) return effectiveThemeMode;
    if (skin == 2) return ThemeMode.dark;
    if (own.id == 'white' || own.id == 'grey') return ThemeMode.light;
    if (own.id == 'dark') return ThemeMode.dark;
    return themeMode;
  }

  void _persistChatWallpapers() {
    SettingsBridge.save(
        'chatWallpapers',
        jsonEncode({
          for (final e in chatWallpapers.entries)
            e.key: {'id': e.value.id, 'path': e.value.path},
        }));
    notifyListeners();
  }

  /// Deletes a chat's picked image once nothing uses it any more.
  void _dropChatImage(String path) {
    if (path.isEmpty || path == wallpaperPath) return;
    if (chatWallpapers.values.any((w) => w.path == path)) return;
    try {
      io.File(path).deleteSync();
    } catch (_) {}
  }

  void setChatWallpaper(String address, String id, {String path = ''}) {
    if (address.isEmpty) return;
    if (id == 'custom' ? path.isEmpty : !wallpapers.contains(id)) return;
    final old = chatWallpapers[address];
    chatWallpapers = {
      ...chatWallpapers,
      address: (id: id, path: id == 'custom' ? path : ''),
    };
    _persistChatWallpapers();
    if (old != null && old.path != path) _dropChatImage(old.path);
  }

  void clearChatWallpaper(String address) {
    final old = chatWallpapers[address];
    if (old == null) return;
    chatWallpapers = {...chatWallpapers}..remove(address);
    _persistChatWallpapers();
    _dropChatImage(old.path);
  }

  /// Copies the persisted per-address flags onto a thread.
  void applyFlags(SmsThread th) {
    th.pinned = pinnedAddresses.contains(th.address);
    th.archived = archivedAddresses.contains(th.address);
    th.muted = mutedAddresses.contains(th.address);
  }

  bool isSpam(SmsThread th) =>
      th.category == SmsCategory.spam || spamAddresses.contains(th.address);

  /// PIN scope of a locked conversation, or null when it is not locked.
  /// Older versions keyed locks by provider thread id ('t123'); new locks
  /// use the address ('addr:+98...') so they survive the thread id
  /// changing (a chat started from Contacts, a restore, a provider reset).
  String? lockScopeOf(SmsThread th) {
    if (lockedThreadIds.contains(th.id)) return th.id;
    final k = 'addr:${th.address}';
    return lockedThreadIds.contains(k) ? k : null;
  }

  bool isLocked(SmsThread th) => lockScopeOf(th) != null;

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

/// Home screen folder tabs (Telegram-style). Default folders have fixed ids
/// ('all','unread','otp','service','spam','archived','contacts'); user-made
/// folders are [FolderKind.custom] with a name and sender keywords.
enum FolderKind { all, unread, otp, service, spam, archived, contacts, custom }

class HomeFolder {
  final FolderKind kind;
  final String id;
  final String name; // custom folders only (empty for defaults)
  final List<String> keywords; // custom: match sender name / number

  const HomeFolder(this.kind, {required this.id, this.name = '', this.keywords = const []});

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'keywords': keywords,
      };

  factory HomeFolder.custom(String id, String name, List<String> keywords) =>
      HomeFolder(FolderKind.custom, id: id, name: name, keywords: keywords);

  static HomeFolder? fromJson(Map<String, Object?> m) {
    final id = '${m['id'] ?? ''}';
    if (id.isEmpty) return null;
    return HomeFolder.custom(
        id,
        '${m['name'] ?? ''}',
        [
          for (final k in (m['keywords'] as List? ?? const [])) '$k',
        ]);
  }
}

/// Decodes the persisted custom-folder list (JSON string or list, tolerant).
List<HomeFolder> decodeCustomFolders(Object? raw) {
  final list = raw is String && raw.isNotEmpty
      ? (jsonDecode(raw) as List? ?? const [])
      : (raw is List ? raw : const []);
  return [
    for (final e in list)
      if (e is Map)
        if (HomeFolder.fromJson(e.map((k, v) => MapEntry(k.toString(), v)))
            case final HomeFolder f)
          f,
  ];
}

class TrashItem {
  final String threadId;
  final String name;
  final String address;
  final String text;
  final bool mine;
  final String time;
  final int deletedAt;
  final int smsId; // provider SMS _id (>0), negative store id, 0 unknown
  final int mmsId; // provider MMS _id, 0 for SMS
  const TrashItem(
      {required this.threadId,
      required this.name,
      required this.address,
      required this.text,
      required this.mine,
      required this.time,
      required this.deletedAt,
      this.smsId = 0,
      this.mmsId = 0});
  Map<String, Object?> toJson() => {
        'threadId': threadId,
        'name': name,
        'address': address,
        'text': text,
        'mine': mine,
        'time': time,
        'deletedAt': deletedAt,
        'smsId': smsId,
        'mmsId': mmsId,
      };
  factory TrashItem.fromJson(Map<String, Object?> m) => TrashItem(
        threadId: '${m['threadId'] ?? ''}',
        name: '${m['name'] ?? ''}',
        address: '${m['address'] ?? ''}',
        text: '${m['text'] ?? ''}',
        mine: m['mine'] == true,
        time: '${m['time'] ?? ''}',
        deletedAt: (m['deletedAt'] as num?)?.toInt() ?? 0,
        smsId: (m['smsId'] as num?)?.toInt() ?? 0,
        mmsId: (m['mmsId'] as num?)?.toInt() ?? 0,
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
          smsId: message.id,
          mmsId: message.mmsId,
        ));
    _persist();
  }

  /// Permanently deletes a trash item from the provider, matched by provider
  /// id when available (never by body text, which would delete every
  /// duplicate of the same message), falling back to address+body otherwise.
  static Future<bool> deleteTrashItem(TrashItem item) async {
    if (item.mmsId > 0) return SmsBridge.deleteMms(item.mmsId);
    if (item.smsId != 0) {
      final ok = await SmsBridge.deleteSmsId(item.smsId);
      if (ok || item.smsId > 0) return ok;
    }
    return SmsBridge.deleteSms(item.address, item.text);
  }

  void remove(TrashItem item) {
    trash.remove(item);
    _persist();
  }

  void clear() async {
    for (final item in trash) {
      await NeonStore.deleteTrashItem(item);
    }
    trash = [];
    _persist();
  }
}

/// App-wide trash store (single instance).
final store = NeonStore();

/// Unsent composer text per conversation (see drafts.dart).
final drafts = DraftStore();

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
// SMS data model (real provider data only)
// ---------------------------------------------------------------------------

/// What kind of sender a thread belongs to — drives the filter chips.
enum SmsCategory { personal, service, otp, spam }

/// Delivery state of an outgoing SMS (clock / ✓ / ✓✓ / ! under the bubble).
enum DeliveryStatus { sending, sent, delivered, failed }

class SmsMessage {
  /// Provider SMS _id (>0), negative fallback-store id, 0 when local only.
  final int id;
  final String text;
  final bool mine;
  final String time;
  final bool isMms;
  final int date; // epoch millis, 0 when unknown
  DeliveryStatus? status; // outgoing messages only
  // MMS extras
  final int mmsId; // provider MMS _id, 0 for SMS
  final String subject;
  final String attachKind; // '' | image | audio | video | file
  final int partId; // provider part id of the attachment, -1 when none
  final String attachName;
  final String localPath; // local file of an attachment being sent
  /// Incoming MMS not downloaded yet: '' (normal) | download | downloading
  /// | failed | expired.
  final String mmsState;
  final int mmsSize; // bytes announced by the carrier, 0 when unknown
  final List<int> moreImages; // further picture parts after [partId]
  SmsMessage(this.text,
      {this.id = 0,
      this.mine = false,
      this.time = '',
      this.isMms = false,
      this.date = 0,
      this.status,
      this.mmsId = 0,
      this.subject = '',
      this.attachKind = '',
      this.partId = -1,
      this.attachName = '',
      this.localPath = '',
      this.mmsState = '',
      this.mmsSize = 0,
      this.moreImages = const []});

  bool get needsDownload => mmsState.isNotEmpty;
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
  return '${_shortDay(dt, dateFormat, t.code)} $hm';
}

/// formatDateShort memoized per calendar day (a conversation has many
/// messages per day; the calendar conversion + digit localization ran
/// once per message on every reload).
final _shortDays = <String, Map<int, String>>{};
String _shortDay(DateTime dt, String dateFormat, String code) {
  final byDay = _shortDays.putIfAbsent('$dateFormat|$code', () => {});
  final day = dt.year * 10000 + dt.month * 100 + dt.day;
  final hit = byDay[day];
  if (hit != null) return hit;
  if (byDay.length > 5000) byDay.clear();
  return byDay[day] = formatDateShort(dt, dateFormat, code);
}

SmsMessage messageFromMap(Map<String, Object?> m, Strings t, String dateFormat) {
  final date = (m['date'] as num?)?.toInt() ?? 0;
  final mine = m['mine'] == true;
  return SmsMessage('${m['body'] ?? ''}',
      id: m['isMms'] == true ? 0 : (m['id'] as num?)?.toInt() ?? 0,
      mine: mine,
      date: date,
      isMms: m['isMms'] == true,
      mmsId: (m['mmsId'] as num?)?.toInt() ?? 0,
      subject: '${m['subject'] ?? ''}',
      attachKind: '${m['attachKind'] ?? ''}',
      partId: (m['partId'] as num?)?.toInt() ?? -1,
      attachName: '${m['attachName'] ?? ''}',
      mmsState: '${m['mmsState'] ?? ''}',
      mmsSize: (m['mmsSize'] as num?)?.toInt() ?? 0,
      moreImages: [
        if (m['moreImages'] is List)
          for (final v in m['moreImages'] as List)
            if (v is num) v.toInt(),
      ],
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

/// Parses a conversation from the provider and drops the messages the
/// user moved to the trash, in one pass. Same rule as [isTrashed], but
/// the trash is indexed once (O(messages + trash) instead of
/// O(messages × trash): 2000 rows × 300 trash items was ~15 ms of UI
/// thread work per reload in debug JIT, more on a phone).
List<SmsMessage> parseMessages(
    List<Map<String, Object?>> raw, String address, Strings t,
    String dateFormat) {
  // "mine|text" -> newest deletedAt for this address.
  final trashed = <String, int>{};
  for (final item in store.trash) {
    if (item.address != address) continue;
    final k = '${item.mine ? 1 : 0}|${item.text}';
    final prev = trashed[k];
    if (prev == null || item.deletedAt > prev) trashed[k] = item.deletedAt;
  }
  final out = <SmsMessage>[];
  for (final m in raw) {
    final msg = messageFromMap(m, t, dateFormat);
    if (trashed.isNotEmpty) {
      final at = trashed['${msg.mine ? 1 : 0}|${msg.text}'];
      if (at != null && (msg.date == 0 || msg.date <= at)) continue;
    }
    out.add(msg);
  }
  return out;
}

/// True when two parsed messages would draw the same bubble (used to keep
/// the existing object, and so the existing bubble, across reloads).
bool sameMessage(SmsMessage a, SmsMessage b) =>
    a.id == b.id &&
    a.mmsId == b.mmsId &&
    a.date == b.date &&
    a.mine == b.mine &&
    a.isMms == b.isMms &&
    a.status == b.status &&
    a.text == b.text &&
    a.time == b.time &&
    a.subject == b.subject &&
    a.attachKind == b.attachKind &&
    a.partId == b.partId &&
    a.attachName == b.attachName &&
    a.localPath == b.localPath &&
    a.mmsState == b.mmsState &&
    a.mmsSize == b.mmsSize &&
    _sameInts(a.moreImages, b.moreImages);

bool _sameInts(List<int> a, List<int> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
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
// App root
// ---------------------------------------------------------------------------

/// Last pointer-down position, so long-press menus can open from the
/// finger without every call site passing an anchor.
Offset? lastPointerDown;

class NeonMessageApp extends StatefulWidget {
  const NeonMessageApp({super.key});
  @override
  State<NeonMessageApp> createState() => _NeonMessageAppState();
}

class _NeonMessageAppState extends State<NeonMessageApp> {
  final settings = AppSettings();
  final _themeCache = <String, ThemeData>{};

  @override
  void initState() {
    super.initState();
    settings.load();
  }

  ThemeData _theme(Brightness b) {
    final key = '${settings.accent.toARGB32()}|${settings.effectiveFont}|$b';
    return _themeCache.putIfAbsent(
        key,
        () => ThemeData(
              useMaterial3: true,
              brightness: b,
              fontFamily: settings.effectiveFont,
              colorScheme: ColorScheme.fromSeed(
                  seedColor: settings.accent, brightness: b),
              scaffoldBackgroundColor: Colors.transparent,
              // One page transition everywhere (see motion.dart).
              pageTransitionsTheme: const PageTransitionsTheme(builders: {
                TargetPlatform.android: NeonPageTransitionsBuilder(),
                TargetPlatform.iOS: NeonPageTransitionsBuilder(),
              }),
            ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        GlassIcon.theme = settings.iconTheme;
        GlassIcon.scale = settings.iconScale;
        Skin.id = settings.skin;
        return MaterialApp(
          title: 'Neon Message',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light),
          darkTheme: _theme(Brightness.dark),
          themeMode: settings.effectiveThemeMode,
          scrollBehavior: const NeonScrollBehavior(),
          // ps/ku have no Material localizations; fall back to fa for
          // framework strings while UI strings stay Pashto/Sorani.
          locale: Locale(
              const {'ps', 'ku'}.contains(settings.language)
                  ? 'fa'
                  : settings.language),
          supportedLocales: const [
            Locale('fa'), Locale('en'), Locale('ar'), Locale('tr'),
            Locale('ur'), Locale('ps'), Locale('ku'),
            Locale('ru'), Locale('de'), Locale('fr'),
          ],
          builder: (context, child) => Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) => lastPointerDown = e.position,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(settings.fontScale)),
              child: Directionality(
                textDirection: settings.t.isRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: child ?? const SizedBox.shrink(),
              ),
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

/// Locks a conversation (setting its PIN first when it has none) or, after
/// the PIN is entered, unlocks it. Unlocking used to need no PIN, so anyone
/// holding the phone could remove a lock from the menu.
Future<void> toggleConversationLock(
    BuildContext context, AppSettings s, SmsThread thread) async {
  final scope = s.lockScopeOf(thread);
  if (scope != null) {
    final ok = await Navigator.of(context).push<bool>(NeonPageRoute(
      builder: (_) => PinGatePage(
          settings: s, scope: scope, title: thread.displayName),
    ));
    if (ok != true) return;
    s.toggleThreadLocked(scope);
    return;
  }
  final key = 'addr:${thread.address}';
  if (!await SettingsBridge.hasPin(key)) {
    if (!context.mounted) return;
    final pin = await showSetPinDialog(context, s);
    if (pin == null) return;
    await SettingsBridge.setPin(key, pin);
  }
  s.toggleThreadLocked(key);
}

Future<void> openConversation(
    BuildContext context, AppSettings s, SmsThread thread,
    {String initialText = ''}) async {
  final lockScope = s.lockScopeOf(thread);
  if (lockScope != null) {
    final ok = await Navigator.of(context).push<bool>(
      NeonPageRoute(
        builder: (_) => PinGatePage(
            settings: s, scope: lockScope, title: thread.displayName),
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  // The page gets its route handed in (no ModalRoute.of dependency, so
  // the chat does not rebuild when the route's status changes).
  late final NeonPageRoute<void> route;
  route = NeonPageRoute<void>(
    builder: (_) => ConversationPage(
        settings: s, thread: thread, initialText: initialText, route: route),
  );
  await Navigator.of(context).push(route);
  // Return once the pop animation is over, so the caller's list update
  // and reload never run in the middle of the slide back.
  await afterRouteTransition(route);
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

  /// Parsed spans, rebuilt only when the text, style or highlight change
  /// (not on every rebuild of the conversation: 1.3.6 perf).
  List<TextSpan>? _spans;

  @override
  void didUpdateWidget(SmartText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text ||
        old.style != widget.style ||
        old.highlight != widget.highlight ||
        old.t.code != widget.t.code) {
      _spans = null;
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  // URL | Iranian phone | OTP code (4-8 digits, latin/fa/ar digits).
  static final _pattern = RegExp(
      r'(https?://[^\s]+|www\.[^\s]+)'
      r'|((?:\+98|0098|0)9[0-9۰-۹٠-٩]{9}|0[0-9۰-۹٠-٩]{2,3}[- ]?[0-9۰-۹٠-٩]{7,8})'
      r'|(?<![0-9۰-۹٠-٩])([0-9۰-۹٠-٩]{4,8})(?![0-9۰-۹٠-٩])');

  List<TextSpan> _parse() {
    _disposeRecognizers();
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
              if (mounted) _toast(context, widget.t.linkCopied);
            }
          } else {
            await Clipboard.setData(
                ClipboardData(text: _latinDigits(value)));
            if (mounted) {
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
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final spans = _spans ??= _parse();
    return Text.rich(TextSpan(style: widget.style, children: spans),
        textDirection: textDirOf(widget.text));
  }
}
