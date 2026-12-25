part of 'main.dart';

// ---------------------------------------------------------------------------
// Home (iOS 26 Messages): glass Settings button · centered title · glass
// Filter button, optional pinned avatars row, rounded thread cards, and ONE
// floating glass dock at the bottom: live search pill + compose button.
// Folder dock (floating glass tab bar) under the header; Contacts and Trash
// live in the filter popup, Settings in the
// header button.
// ---------------------------------------------------------------------------

enum HomeFilter { all, unread, otp, service, spam, archived } // legacy (unused)

class Shell extends StatefulWidget {
  final AppSettings settings;
  const Shell({super.key, required this.settings});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  bool _appUnlocked = false;
  bool _lockChecked = false;
  List<SmsThread> threads = [];
  List<SmsContact> get contacts => deviceContacts;
  StreamSubscription<void>? _changesSub;
  StreamSubscription<void>? _composeSub;
  StreamSubscription<void>? _openSub;

  /// Notification tap waiting for the app lock / first load.
  Map<String, Object?>? _pendingOpen;
  Timer? _debounce;

  /// Search keystrokes are debounced (150 ms) so typing does not rebuild
  /// and re-filter the whole thread list on every character.
  Timer? _searchTimer;

  void _onSearchChanged(String v) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted && v != query) setState(() => query = v);
    });
  }

  /// Active folder tab id (default folders or a user-made folder id).
  String folderId = 'all';
  String query = '';
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _filterKey = GlobalKey();

  bool _loadedOnce = false;
  bool _loading = false;
  bool _reloadQueued = false;
  String _signature = '';

  DateTime? _contactsLoadedAt;
  bool? _contactsGranted;

  /// Threads the user just read here: address -> epoch ms. Keeps the
  /// unread dot off while the provider catches up with markRead.
  final _locallyRead = <String, int>{};

  AppSettings get s => widget.settings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changesSub = SmsBridge.changes.stream.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _loadRealThreads);
    });
    _composeSub =
        SmsBridge.composeIntents.stream.listen((_) => _handleCompose());
    _openSub =
        SmsBridge.openThreadIntents.stream.listen((_) => _handleOpenThread());
    _checkAppLock();
    _bootstrap();
  }

  /// Message notification tapped (cold start: from _bootstrap; warm
  /// start: "openThread" from MainActivity.onNewIntent). Opens that chat,
  /// after the app lock when one is set.
  Future<void> _handleOpenThread() async {
    final o = await SmsBridge.takeOpenThread();
    if (o == null || !mounted) return;
    _pendingOpen = o;
    await _flushPendingOpen();
  }

  Future<void> _flushPendingOpen() async {
    final o = _pendingOpen;
    if (o == null || !mounted || !_lockChecked || !_appUnlocked) return;
    _pendingOpen = null;
    final address = '${o['address'] ?? ''}'.trim();
    final threadId = (o['threadId'] as num?)?.toInt() ?? -1;
    if (address.isEmpty && threadId <= 0) return;
    await _loadRealThreads();
    if (!mounted) return;
    String key(String a) {
      final d = a.split(',').first.replaceAll(RegExp(r'[^0-9]'), '');
      return d.length > 9 ? d.substring(d.length - 9) : (d.isEmpty ? a : d);
    }

    SmsThread? thread;
    if (threadId > 0) {
      for (final th in threads) {
        if (th.threadId == threadId) {
          thread = th;
          break;
        }
      }
    }
    if (thread == null && address.isNotEmpty) {
      final k = key(address);
      for (final th in threads) {
        if (th.address == address || key(th.address) == k) {
          thread = th;
          break;
        }
      }
    }
    if (thread == null) {
      if (address.isEmpty) return;
      var name = '';
      final k = key(address);
      for (final ct in contacts) {
        if (k.isNotEmpty && key(ct.number) == k) {
          name = ct.name;
          break;
        }
      }
      thread = threadFor(threads,
          name: name,
          address: address,
          initials: (name.isNotEmpty ? name : address).characters.first,
          colors: [s.accent, const Color(0xFFBF5AF2)]);
      s.applyFlags(thread);
    }
    // Whatever was open (another chat, settings) gives way to this chat.
    Navigator.of(context).popUntil((r) => r.isFirst);
    await _open(thread);
  }

  /// sms:/smsto: links and text shares (ComposeSmsActivity -> Kotlin).
  Future<void> _handleCompose() async {
    final c = await SmsBridge.takeCompose();
    if (c == null || !mounted) return;
    final address = '${c['address'] ?? ''}'.trim();
    final body = '${c['body'] ?? ''}';
    if (address.isEmpty) {
      await pushPage<void>(
          context,
          (_) => NewMessagePage(
              settings: s,
              threads: threads,
              contacts: contacts,
              initialBody: body));
      if (mounted) unawaited(_loadRealThreads());
      return;
    }
    final digits = address.replaceAll(RegExp(r'[^0-9]'), '');
    final key =
        digits.length > 9 ? digits.substring(digits.length - 9) : digits;
    var name = '';
    for (final ct in contacts) {
      final d = ct.number.replaceAll(RegExp(r'[^0-9]'), '');
      if (key.isNotEmpty && d.endsWith(key)) {
        name = ct.name;
        break;
      }
    }
    final thread = threadFor(threads,
        name: name,
        address: address,
        initials: (name.isNotEmpty ? name : address).characters.first,
        colors: [s.accent, const Color(0xFFBF5AF2)]);
    s.applyFlags(thread);
    await openConversation(context, s, thread, initialText: body);
    if (mounted) unawaited(_loadRealThreads());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _changesSub?.cancel();
    _composeSub?.cancel();
    _openSub?.cancel();
    _debounce?.cancel();
    _searchTimer?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadRealThreads();
      _maybeReloadContacts();
    }
  }

  /// First run: ask to become the default SMS app (Android then grants the
  /// SMS permissions), then contacts and notifications, then load data.
  Future<void> _bootstrap() async {
    await Future.wait([_loadRealThreads(), _maybeReloadContacts(force: true)]);
    // Cold start from a notification tap: open that chat first.
    unawaited(_handleOpenThread());
    if (!await SmsBridge.isDefaultSmsApp()) {
      final ok = await SmsBridge.requestDefaultSmsApp();
      if (ok && mounted) _toast(context, s.t.defaultSmsNowSet);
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
    await Future.wait([_loadRealThreads(), _maybeReloadContacts()]);
    await _handleCompose();
  }

  /// Contacts reload only on start, when the contacts permission changed,
  /// or when the last load is older than 5 minutes — not on every resume.
  Future<void> _maybeReloadContacts({bool force = false}) async {
    final granted = await PermissionBridge.check('contacts');
    final stale = _contactsLoadedAt == null ||
        DateTime.now().difference(_contactsLoadedAt!) >
            const Duration(minutes: 5);
    if (!force && granted == _contactsGranted && !stale) return;
    _contactsGranted = granted;
    final raw = await SmsBridge.getContacts();
    _contactsLoadedAt = DateTime.now();
    // Home does not draw contacts, so no setState here.
    deviceContacts = [
      for (var i = 0; i < raw.length; i++) contactFromMap(raw[i], i),
    ];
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
    unawaited(_flushPendingOpen());
  }

  /// Reads real SMS threads from the provider. The current list stays on
  /// screen until the new one has arrived (no clearing / empty flash), and
  /// nothing is rebuilt when the data did not change.
  Future<void> _loadRealThreads() async {
    if (_loading) {
      _reloadQueued = true;
      return;
    }
    _loading = true;
    try {
      var raw = await SmsBridge.getThreads();
      if (raw.isEmpty && threads.isNotEmpty) {
        // A transient empty answer (provider busy) must not wipe the list.
        await Future<void>.delayed(const Duration(milliseconds: 600));
        raw = await SmsBridge.getThreads();
      }
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      _locallyRead.removeWhere((_, at) => now - at > 15000);
      final next = <SmsThread>[];
      for (var i = 0; i < raw.length; i++) {
        final th = threadFromMap(raw[i], i, s.t, dateFormat: s.dateFormat);
        if (th.messages.isNotEmpty && isTrashed(th.address, th.last)) continue;
        s.applyFlags(th);
        if (_locallyRead.containsKey(th.address)) th.unread = 0;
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
      final sig = _sig(next);
      if (sig == _signature && _loadedOnce) return;
      setState(() {
        threads = next;
        _signature = sig;
        _loadedOnce = true;
      });
    } finally {
      _loading = false;
      if (_reloadQueued) {
        _reloadQueued = false;
        unawaited(_loadRealThreads());
      }
    }
  }

  static String _sig(List<SmsThread> list) {
    final b = StringBuffer();
    for (final th in list) {
      b
        ..write(th.id)
        ..write('|')
        ..write(th.lastDate)
        ..write('|')
        ..write(th.unread)
        ..write('|')
        ..write(th.messages.isEmpty ? '' : th.last.text.hashCode)
        ..write(th.pinned ? 'p' : '')
        ..write(th.archived ? 'a' : '')
        ..write(th.muted ? 'm' : '')
        ..write(';');
    }
    return b.toString();
  }

  /// Drops the search field's focus without making Home depend on the
  /// focus scope (FocusScope.of registered a dependency, so every route
  /// push / pop rebuilt the whole list twice mid-animation: 1.3.6 perf).
  void _unfocus() => FocusManager.instance.primaryFocus?.unfocus();

  /// Opens a conversation; on return the row updates instantly from the
  /// thread object the conversation mutated, then data reloads quietly.
  Future<void> _open(SmsThread thread) async {
    _unfocus();
    await openConversation(context, s, thread);
    if (!mounted) return;
    if (thread.unread == 0) {
      _locallyRead[thread.address] = DateTime.now().millisecondsSinceEpoch;
    }
    if (thread.messages.isNotEmpty && thread.last.date > thread.lastDate) {
      thread.lastDate = thread.last.date;
    }
    if (threads.isNotEmpty &&
        threads.first != thread &&
        threads.contains(thread) &&
        thread.lastDate >= threads.first.lastDate) {
      threads.remove(thread);
      threads.insert(0, thread);
    }
    _signature = ''; // let the background reload apply provider state
    setState(() {});
    unawaited(_loadRealThreads());
  }

  Future<void> _openNewMessage() async {
    _unfocus();
    await pushPage<void>(
        context,
        (_) =>
            NewMessagePage(settings: s, threads: threads, contacts: contacts));
    if (!mounted) return;
    _signature = '';
    setState(() {}); // a thread may have been created
    unawaited(_loadRealThreads());
  }

  Future<void> _openSettings() async {
    _unfocus();
    await pushPage<void>(
        context,
        (_) =>
            SettingsPage(settings: s, threads: threads, contacts: contacts));
    if (mounted) setState(() {});
  }

  Future<void> _openContacts() async {
    _unfocus();
    await pushPage<void>(
        context,
        (_) =>
            ContactsPage(settings: s, threads: threads, contacts: contacts));
    if (!mounted) return;
    setState(() {});
    unawaited(_loadRealThreads());
  }

  Future<void> _openTrash() async {
    _unfocus();
    await pushPage<void>(
        context, (_) => TrashPage(settings: s, threads: threads));
    if (!mounted) return;
    _signature = '';
    setState(() {});
    unawaited(_loadRealThreads());
  }

  Future<void> _openFolderSettings() async {
    _unfocus();
    await pushPage<void>(
        context,
        (_) => SettingsPage(
            settings: s, threads: threads, contacts: contacts, section: 'folders'));
    if (!mounted) return;
    // A folder rename/hide may invalidate the active tab.
    if (s.folders.every((f) => f.id != folderId)) folderId = 'all';
    setState(() {});
  }

  // ---- Filtering ----

  bool _isBlocked(SmsThread th) => s.blockedAddresses.contains(th.address);

  List<SmsThread> _visible() {
    final q = query.trim().toLowerCase();
    return threads.where((th) {
      if (_isBlocked(th)) return false;
      final spam = s.isSpam(th);
      // Searching with the "All" folder on searches everything.
      final searchingAll = q.isNotEmpty && folderId == 'all';
      final byFilter = searchingAll || _folderMatches(folderId, th);
      if (!byFilter) return false;
      if (q.isEmpty) return true;
      // A locked chat is found by name or number only, never by its text.
      final lastText = th.messages.isEmpty || s.isLocked(th)
          ? ''
          : th.last.text.toLowerCase();
      return th.displayName.toLowerCase().contains(q) ||
          th.address.contains(q) ||
          lastText.contains(q);
    }).toList();
  }

  /// True when the thread belongs to the folder tab [id].
  bool _folderMatches(String id, SmsThread th) {
    final spam = s.isSpam(th);
    return switch (id) {
      'all' => !th.archived && !spam,
      'unread' => th.unread > 0 && !spam,
      'otp' => th.category == SmsCategory.otp && !spam,
      'service' => th.category == SmsCategory.service && !spam,
      'spam' => spam,
      'archived' => th.archived,
      'contacts' => !spam && _isKnownContact(th.address),
      _ => !spam && _customFolderMatches(id, th),
    };
  }

  /// A thread is a "contact" thread when its number matches a device
  /// contact (digit-suffix compare, tolerant of +98 / 0 prefixes).
  bool _isKnownContact(String address) {
    final digits = address.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 4) return false;
    return deviceContacts.any((c) {
      final cd = c.number.replaceAll(RegExp(r'\D'), '');
      return cd.length >= 4 &&
          (cd.endsWith(digits) || digits.endsWith(cd));
    });
  }

  /// Custom folders match by sender keywords (name or number contains).
  bool _customFolderMatches(String id, SmsThread th) {
    final f = s.customFolders.where((f) => f.id == id).toList();
    if (f.isEmpty) return false;
    final name = th.displayName.toLowerCase();
    final addr = th.address;
    return f.first.keywords.any((k) {
      final key = k.trim().toLowerCase();
      return key.isNotEmpty &&
          (name.contains(key) || addr.contains(key));
    });
  }

  /// Live unread badge count for a folder tab.
  int _folderBadge(String id) => _count((th) => th.unread > 0 && _folderMatches(id, th));

  String _folderLabel(String id) {
    final t = s.t;
    if (id.startsWith('custom:')) {
      for (final f in s.customFolders) {
        if (f.id == id) return f.name;
      }
    }
    return switch (id) {
      'all' => t.allMessages,
      'unread' => t.unread,
      'otp' => t.otpCodes,
      'service' => t.serviceMessages,
      'spam' => t.spam,
      'archived' => t.archived,
      'contacts' => t.contacts,
      _ => t.allMessages,
    };
  }

  IconData _folderIcon(String id) => switch (id) {
        'all' => Icons.chat_bubble_outline_rounded,
        'unread' => Icons.mark_chat_unread_outlined,
        'otp' => Icons.key_rounded,
        'service' => Icons.storefront_outlined,
        'spam' => Icons.report_gmailerrorred_rounded,
        'archived' => Icons.archive_outlined,
        'contacts' => Icons.people_outline_rounded,
        _ => Icons.folder_outlined,
      };

  int _count(bool Function(SmsThread) test) =>
      threads.where((th) => !_isBlocked(th) && test(th)).length;

  void _openFilterMenu() {
    final t = s.t;
    showGlassMenu(context, s, anchor: rectOf(_filterKey), items: [
      GlassMenuItem(
        icon: Icons.folder_special_rounded,
        label: t.folders,
        onTap: _openFolderSettings,
      ),
      GlassMenuItem(
        dividerBefore: true,
        icon: Icons.people_outline_rounded,
        label: t.contacts,
        onTap: _openContacts,
      ),
      GlassMenuItem(
        icon: Icons.delete_outline_rounded,
        label: t.trash,
        trailing: store.trash.isEmpty ? null : '${store.trash.length}',
        onTap: _openTrash,
      ),
    ]);
  }

  // ---- Thread actions (long-press menu) ----

  Future<List<SmsMessage>> _allMessages(SmsThread th) async {
    if (th.threadId < 0 && th.address.isEmpty) return [...th.messages];
    final raw = await SmsBridge.getMessages(th.threadId, th.address);
    if (raw.isEmpty) return [...th.messages];
    return [
      for (final m in raw) messageFromMap(m, s.t, s.dateFormat),
    ].where((m) => !isTrashed(th.address, m)).toList();
  }

  void _threadMenu(SmsThread thread) {
    final t = s.t;
    final locked = s.isLocked(thread);
    final blocked = s.blockedAddresses.contains(thread.address);
    final spam = s.isSpam(thread);
    showGlassMenu(context, s, title: thread.displayName, items: [
      if (thread.unread > 0)
        GlassMenuItem(
          icon: Icons.mark_chat_read_outlined,
          label: t.markRead,
          onTap: () {
            SmsBridge.markRead(thread.threadId, address: thread.address);
            _locallyRead[thread.address] =
                DateTime.now().millisecondsSinceEpoch;
            setState(() => thread.unread = 0);
          },
        ),
      GlassMenuItem(
        icon: Icons.push_pin_outlined,
        label: thread.pinned ? t.unpin : t.pin,
        onTap: () {
          s.togglePinned(thread.address);
          setState(() => thread.pinned = !thread.pinned);
        },
      ),
      GlassMenuItem(
        icon: thread.muted
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
        label: thread.muted ? t.unmute : t.mute,
        onTap: () {
          s.toggleMuted(thread.address);
          setState(() => thread.muted = !thread.muted);
        },
      ),
      GlassMenuItem(
        icon:
            thread.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
        label: thread.archived ? t.unarchive : t.archive,
        onTap: () {
          s.toggleArchived(thread.address);
          setState(() => thread.archived = !thread.archived);
        },
      ),
      GlassMenuItem(
        icon: Icons.report_gmailerrorred_rounded,
        label: spam ? t.notSpam : t.markSpam,
        onTap: () {
          s.toggleSpam(thread.address);
          setState(() {});
        },
      ),
      GlassMenuItem(
        icon: locked ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
        label: locked ? t.unlockConversation : t.lockConversation,
        onTap: () async {
          await toggleConversationLock(context, s, thread);
          if (mounted) setState(() {});
        },
      ),
      GlassMenuItem(
        icon: Icons.block_rounded,
        label: blocked ? t.unblock : t.block,
        onTap: () {
          s.toggleBlocked(thread.address);
          setState(() {});
          if (!blocked) _toast(context, t.blockedContacts);
        },
      ),
      GlassMenuItem(
        dividerBefore: true,
        icon: Icons.delete_outline_rounded,
        label: t.delete,
        destructive: true,
        onTap: () async {
          final all = await _allMessages(thread);
          for (final m in all) {
            store.moveToTrash(thread, m);
          }
          _ChatCache.drop(thread);
          if (!mounted) return;
          setState(() => threads.remove(thread));
          _toast(context, t.deletedToTrash);
        },
      ),
      GlassMenuItem(
        icon: Icons.delete_forever_outlined,
        label: t.deleteForever,
        destructive: true,
        onTap: () async {
          final ok = await showGlassConfirm(context, s,
              title: t.deleteForever, body: t.permanentDeleteConfirm);
          if (!ok) return;
          final all = await _allMessages(thread);
          // Delete each message by provider id; matching by body text would
          // wipe every duplicate of the same message across threads.
          for (final m in all) {
            if (m.mmsId > 0) {
              await SmsBridge.deleteMms(m.mmsId);
            } else if (m.id != 0) {
              final ok = await SmsBridge.deleteSmsId(m.id);
              if (!ok && m.id > 0) {
                await SmsBridge.deleteSms(thread.address, m.text);
              }
            } else {
              await SmsBridge.deleteSms(thread.address, m.text);
            }
          }
          _ChatCache.drop(thread);
          if (!mounted) return;
          setState(() => threads.remove(thread));
        },
      ),
    ]);
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final t = s.t;
    if (_lockChecked && !_appUnlocked) {
      return PinGatePage(
          settings: s,
          scope: 'app',
          title: t.appName,
          onUnlocked: () {
            setState(() => _appUnlocked = true);
            WidgetsBinding.instance
                .addPostFrameCallback((_) => _flushPendingOpen());
          });
    }
    final dark = Theme.of(context).brightness == Brightness.dark;
    final visible = _visible();
    final showPinnedRow = folderId == 'all' && query.trim().isEmpty;
    final pinned = showPinnedRow
        ? visible.where((th) => th.pinned).toList()
        : const <SmsThread>[];
    // Pinned float to the top (partition, not sort — keeps provider order).
    final rows = showPinnedRow && pinned.isNotEmpty
        ? visible.where((th) => !th.pinned).toList()
        : [
            ...visible.where((th) => th.pinned),
            ...visible.where((th) => !th.pinned),
          ];
    final safeTop = MediaQuery.paddingOf(context).top;
    // Header band: status bar + 6 + 48 + 4, plus the floating folder dock
    // (6 + 44 + 4) when more than one folder tab is enabled.
    final folderDock = s.folders.length > 1;
    final topPad = safeTop +
        _headerHeight +
        (folderDock ? _folderDockHeight : 0.0);
    final bottomPad = 74 + MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      body: GlassScope(
          child: Stack(
        children: [
          Positioned.fill(child: Wallpaper(s: s)),
          Positioned.fill(
            child: EdgeFade(
              top: topPad,
              bottom: bottomPad,
              child: NotificationListener<ScrollStartNotification>(
                onNotification: (n) {
                  if (n.dragDetails != null) SwipeActionRow.closeAll();
                  return false;
                },
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(child: SizedBox(height: topPad + 6)),
                    if (pinned.isNotEmpty)
                      SliverToBoxAdapter(
                        child: RepaintBoundary(child: _pinnedRow(pinned, dark)),
                      ),
                    if (_loadedOnce && rows.isEmpty && pinned.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: EdgeInsets.only(bottom: bottomPad),
                          child: emptyState(
                              Icons.chat_bubble_outline_rounded,
                              query.trim().isEmpty ? t.noMessages : t.noResults,
                              dark),
                        ),
                      ),
                    SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          final th = rows[i];
                          return KeyedSubtree(
                            key: ValueKey(th.id),
                            child: _tile(th, dark,
                                showPin: pinned.isEmpty && th.pinned),
                          );
                        },
                        childCount: rows.length,
                        findChildIndexCallback: (key) {
                          if (key is! ValueKey<String>) return null;
                          final i = rows.indexWhere((th) => th.id == key.value);
                          return i < 0 ? null : i;
                        },
                      ),
                    ),
                    SliverToBoxAdapter(child: SizedBox(height: bottomPad + 18)),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(bottom: false, child: _header(dark))),
          Positioned(left: 0, right: 0, bottom: 0, child: _dock(dark)),
        ],
      )),
    );
  }

  static const double _headerHeight = 58; // 6 + 48 + 4
  static const double _folderDockHeight = 54; // 6 + 44 + 4

  Widget _header(bool dark) {
    final t = s.t;
    final fg = Skin.fg(dark);
    final active = folderId != 'all';
    final dock = s.folders.length > 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 48,
            child: _headerRow(dark, fg, active, t),
          ),
          if (dock) const SizedBox(height: 6),
          if (dock) _folderDock(dark),
        ],
      ),
    );
  }

  Widget _headerRow(bool dark, Color fg, bool active, Strings t) {
    return Row(
          children: [
            GlassCircleButton(
              icon: Icons.settings_outlined,
              size: 48,
              dark: dark,
              intensity: s.glass,
              tooltip: t.settings,
              onTap: _openSettings,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Center(
                child: Pressable(
                  onTap: active
                      ? () => setState(() => folderId = 'all')
                      : null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 150),
                    child: GlassChrome(
                      dark: dark,
                      intensity: s.glass,
                      padding: const EdgeInsets.symmetric(horizontal: 26),
                      child: SizedBox(
                        height: 48,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(t.messages,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: fg,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w800)),
                            if (active)
                              Text(_folderLabel(folderId),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color: s.accent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            GlassCircleButton(
              key: _filterKey,
              size: 48,
              icon: Icons.filter_list_rounded,
              dark: dark,
              intensity: s.glass,
              tooltip: t.filterBy,
              iconColor: active ? s.accent : null,
              onTap: _openFilterMenu,
            ),
          ],
        );
  }

  /// Floating glass dock of folder tabs (Telegram-style), scrolled
  /// horizontally. Content follows [AppSettings.folderTabStyle]:
  /// icon only, text only, or icon+text; active tab is accent-tinted.
  Widget _folderDock(bool dark) {
    final folders = s.folders;
    final grey = Skin.secondary(dark);
    final style = s.folderTabStyle;
    Widget tab(HomeFolder f) {
      final selected = folderId == f.id;
      final badge = _folderBadge(f.id);
      final label = _folderLabel(f.id);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => folderId = f.id),
        onLongPress: _openFolderSettings,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: 44,
          padding: EdgeInsets.symmetric(
              horizontal: style == 'icon' ? 14 : 12),
          decoration: BoxDecoration(
            color: selected
                ? s.accent.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: dark ? 0.06 : 0.35),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
                color: selected
                    ? s.accent.withValues(alpha: 0.55)
                    : Colors.white.withValues(alpha: dark ? 0.10 : 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (style != 'text') ...[
                Icon(_folderIcon(f.id),
                    size: 20,
                    color: selected ? s.accent : grey),
                if (style == 'both') const SizedBox(width: 6),
              ],
              if (style != 'icon')
                ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 84),
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: selected ? s.accent : grey))),
              if (badge > 0) ...[
                SizedBox(width: style == 'icon' ? 5 : 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: selected ? s.accent : grey,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text('$badge',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: GlassChrome(
        dark: dark,
        intensity: s.glass,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in folders) ...[
                tab(f),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _dock(bool dark) {
    final t = s.t;
    final grey = Skin.secondary(dark);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: GlassChrome(
                  dark: dark,
                  intensity: s.glass,
                  padding: const EdgeInsetsDirectional.only(start: 14, end: 8),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, size: 21, color: grey),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _search,
                          focusNode: _searchFocus,
                          textInputAction: TextInputAction.search,
                          style: TextStyle(color: Skin.fg(dark), fontSize: 16),
                          cursorColor: s.accent,
                          decoration: InputDecoration(
                            hintText: t.searchShort,
                            hintStyle: TextStyle(color: grey, fontSize: 16),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: _onSearchChanged,
                        ),
                      ),
                      // Follows the field directly (not the debounced
                      // query) so the clear button appears at once.
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _search,
                        builder: (context, v, _) => v.text.isEmpty
                            ? const SizedBox.shrink()
                            : GestureDetector(
                                onTap: () {
                                  _searchTimer?.cancel();
                                  _search.clear();
                                  setState(() => query = '');
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Icon(Icons.cancel_rounded,
                                      size: 18, color: grey),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            GlassCircleButton(
              icon: Icons.edit_square,
              size: 48,
              iconSize: 21,
              dark: dark,
              intensity: s.glass,
              tooltip: t.newMessage,
              onTap: _openNewMessage,
            ),
          ],
        ),
      ),
    );
  }

  Widget _pinnedRow(List<SmsThread> pinned, bool dark) {
    Widget item(SmsThread th) => SizedBox(
          width: 88,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _open(th),
            onLongPress: () => _threadMenu(th),
            child: Column(
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Avatar(
                        initials: th.initials,
                        colors: th.avatarColors,
                        size: 72,
                        person: th.name.isEmpty),
                    if (th.unread > 0)
                      PositionedDirectional(
                        start: 2,
                        top: 2,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: s.accent,
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: dark ? Colors.black : Colors.white,
                                width: 2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(th.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: nameDirOf(th.displayName),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Skin.secondary(dark),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: LayoutBuilder(builder: (context, c) {
        if (pinned.length * 92.0 + 24 <= c.maxWidth) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [for (final th in pinned) item(th)],
          );
        }
        return SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: pinned.length,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (_, i) => item(pinned[i]),
          ),
        );
      }),
    );
  }

  Widget _tile(SmsThread th, bool dark, {bool showPin = false}) {
    final fg = Skin.fg(dark);
    final grey = Skin.secondary(dark);
    final unread = th.unread > 0;
    // A locked chat never shows its text on the list (1.3.7 fix).
    final locked = s.isLocked(th);
    final preview = th.messages.isEmpty
        ? ''
        : locked
            ? s.t.conversationLocked
            : th.last.text.replaceAll('\n', ' ');
    final time = th.messages.isEmpty
        ? ''
        : (th.last.date > 0
            ? formatSmsDate(th.last.date, s.t, dateFormat: s.dateFormat)
            : th.last.time);
    final radius = BorderRadius.circular(s.cardRadius.clamp(0.0, 32.0));
    final draft = locked ? null : drafts.of(th.address);
    final draftColor = dark ? const Color(0xFFFF453A) : const Color(0xFFFF3B30);
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: SwipeActionRow(
          key: ValueKey('swipe-${th.id}'),
          borderRadius: radius,
          leading: _leadingActions(th),
          trailing: _trailingActions(th),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Skin.cardFill(dark),
              borderRadius: radius,
              border: Skin.cardBorder(dark),
              boxShadow: Skin.cardShadow(dark),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: radius,
                onTap: () => _open(th),
                onLongPress: () => _threadMenu(th),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(2, 11, 12, 11),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 18,
                        child: unread
                            ? Center(
                                child: Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                      color:
                                          Skin.neon ? Skin.neonCyan : s.accent,
                                      shape: BoxShape.circle),
                                ),
                              )
                            : null,
                      ),
                      Avatar(
                          initials: th.initials,
                          colors: th.avatarColors,
                          size: 48,
                          person: th.name.isEmpty),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(th.displayName,
                                      textDirection: nameDirOf(th.displayName),
                                      textAlign: layoutStart(context),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: fg,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w800)),
                                ),
                                if (showPin)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 4),
                                    child: Icon(Icons.push_pin_rounded,
                                        size: 14, color: grey),
                                  ),
                                if (th.muted)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                        start: 4),
                                    child: Icon(Icons.notifications_off_rounded,
                                        size: 14, color: grey),
                                  ),
                                const SizedBox(width: 6),
                                Text(time,
                                    style: TextStyle(
                                        color: grey,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500)),
                                Icon(Icons.chevron_right_rounded,
                                    size: 20,
                                    color: grey.withValues(alpha: 0.7)),
                              ],
                            ),
                            const SizedBox(height: 2),
                            if (draft != null)
                              Text.rich(
                                TextSpan(children: [
                                  TextSpan(
                                      text: '${s.t.draft}: ',
                                      style: TextStyle(
                                          color: draftColor,
                                          fontWeight: FontWeight.w700)),
                                  TextSpan(
                                      text: DraftStore.preview(draft.text)),
                                ]),
                                // Starts with the localized "Draft:" label,
                              // so it follows the UI direction.
                              textDirection: Directionality.of(context),
                                textAlign: layoutStart(context),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: grey,
                                    fontSize: 14.5,
                                    height: 1.35,
                                    fontWeight: FontWeight.w400),
                              )
                            else
                              Text(
                                preview,
                                textDirection: textDirOf(preview),
                                textAlign: layoutStart(context),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: unread
                                        ? fg.withValues(alpha: 0.82)
                                        : grey,
                                    fontSize: 14.5,
                                    height: 1.35,
                                    fontWeight: unread
                                        ? FontWeight.w600
                                        : FontWeight.w400),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---- Swipe actions (iOS-style) ----

  List<SwipeAction> _leadingActions(SmsThread th) {
    final t = s.t;
    return [
      SwipeAction(
        icon: th.pinned ? Icons.push_pin_outlined : Icons.push_pin_rounded,
        label: th.pinned ? t.unpin : t.pin,
        color: const Color(0xFFFF9F0A),
        onTap: () {
          s.togglePinned(th.address);
          setState(() => th.pinned = !th.pinned);
        },
      ),
      SwipeAction(
        icon: th.unread > 0
            ? Icons.mark_chat_read_rounded
            : Icons.mark_chat_unread_rounded,
        label: th.unread > 0 ? t.markRead : t.markUnread,
        color: s.accent,
        onTap: () => _toggleRead(th),
      ),
    ];
  }

  List<SwipeAction> _trailingActions(SmsThread th) {
    final t = s.t;
    return [
      SwipeAction(
        icon: th.archived ? Icons.unarchive_rounded : Icons.archive_rounded,
        label: th.archived ? t.unarchive : t.archive,
        color: const Color(0xFF8E5CF7),
        onTap: () {
          s.toggleArchived(th.address);
          setState(() => th.archived = !th.archived);
        },
      ),
      SwipeAction(
        icon: Icons.delete_rounded,
        label: t.delete,
        color: const Color(0xFFFF3B30),
        closeFirst: false,
        onTap: () => _confirmDelete(th),
      ),
    ];
  }

  Future<void> _toggleRead(SmsThread th) async {
    if (th.unread > 0) {
      SmsBridge.markRead(th.threadId, address: th.address);
      _locallyRead[th.address] = DateTime.now().millisecondsSinceEpoch;
      setState(() => th.unread = 0);
    } else {
      _locallyRead.remove(th.address);
      setState(() => th.unread = 1);
      await SmsBridge.markUnread(th.threadId);
    }
  }

  Future<void> _confirmDelete(SmsThread th) async {
    final t = s.t;
    final ok = await showGlassConfirm(context, s,
        title: t.deleteConversationTitle, body: t.deleteConversationBody);
    SwipeActionRow.closeAll();
    if (!ok || !mounted) return;
    final all = await _allMessages(th);
    for (final m in all) {
      store.moveToTrash(th, m);
    }
    drafts.clear(th.address);
    _ChatCache.drop(th);
    if (!mounted) return;
    setState(() => threads.remove(th));
    _toast(context, t.deletedToTrash);
  }
}
