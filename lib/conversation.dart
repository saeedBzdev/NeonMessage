part of 'main.dart';

// ---------------------------------------------------------------------------
// Conversation: iMessage-like bubbles, honest delivery status, liquid-glass
// header (back circle · name pill · avatar circle) and send bar. The "+"
// opens an attachment panel in place of the keyboard (Emoticon, Contact,
// Pictures, Take photo, Favorites, Timed, Subject, Audio, SMS/MMS).
// Pictures / audio / subject go out as real MMS (Kotlin MmsSender).
// ---------------------------------------------------------------------------

class ConversationPage extends StatefulWidget {
  final AppSettings settings;
  final SmsThread thread;
  final String initialText;

  /// The route this page is shown in (handed in by [openConversation]),
  /// so the page never has to look it up with `ModalRoute.of`, which would
  /// make the whole chat rebuild whenever the route's status changes.
  final ModalRoute<Object?>? route;
  const ConversationPage(
      {super.key,
      required this.settings,
      required this.thread,
      this.initialText = '',
      this.route});
  @override
  State<ConversationPage> createState() => _ConversationPageState();
}

/// A picked / captured file waiting to be sent as MMS.
class _Attachment {
  final String path;
  final String name;
  final String mime;
  final int size;
  const _Attachment(this.path, this.name, this.mime, this.size);
  String get kind => mime.startsWith('image/')
      ? 'image'
      : mime.startsWith('audio/')
          ? 'audio'
          : mime.startsWith('video/')
              ? 'video'
              : 'file';
}

const _kEmojis = [
  '😀', '😃', '😄', '😁', '😆', '😅', '😂', '🤣', '😊', '😇', '🙂', '🙃', //
  '😉', '😌', '😍', '🥰', '😘', '😗', '😙', '😚', '😋', '😛', '😝', '😜', //
  '🤪', '🤨', '🧐', '🤓', '😎', '🥳', '😏', '😒', '😞', '😔', '😟', '😕', //
  '🙁', '😣', '😖', '😫', '😩', '🥺', '😢', '😭', '😤', '😠', '😡', '🤯', //
  '😳', '🥵', '🥶', '😱', '😨', '😰', '😥', '😓', '🤗', '🤔', '🤭', '🤫', //
  '😶', '😐', '😑', '😬', '🙄', '😯', '😦', '😧', '😮', '😲', '🥱', '😴', //
  '🤤', '😪', '😵', '🤐', '🥴', '🤢', '🤮', '🤧', '😷', '🤒', '🤕', '🤑', //
  '🤠', '😈', '👻', '💀', '🤖', '👽', '💩', '😺', '😸', '😹', '😻', '😼', //
  '👍', '👎', '👌', '✌️', '🤞', '🤟', '🤘', '👏', '🙌', '👐', '🤲', '🙏', //
  '🤝', '💪', '👋', '🤙', '👆', '👇', '👈', '👉', '☝️', '✋', '🖐️', '✍️', //
  '❤️', '🧡', '💛', '💚', '💙', '💜', '🖤', '🤍', '💔', '❣️', '💕', '💞', //
  '💓', '💗', '💖', '💘', '💝', '💯', '✨', '⭐', '🌟', '🔥', '🎉', '🎊', //
  '🎁', '🎂', '🌹', '🌸', '🌺', '🌻', '🌷', '🍀', '☀️', '🌙', '⛅', '🌧️', //
  '☕', '🍵', '🍰', '🍕', '🍔', '🍟', '🍎', '🍉', '🍓', '🍫', '🍿', '🥤', //
  '⚽', '🏀', '🎮', '🎵', '🎶', '📱', '💻', '📷', '📞', '✉️', '📍', '⏰', //
  '✅', '❌', '⚠️', '❓', '❗', '➕', '➖', '💤', '🚗', '✈️', '🏠', '🕌', //
];

class _ConversationPageState extends State<ConversationPage> {
  final controller = TextEditingController();
  final subjectCtrl = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  final _panelPage = PageController();

  /// User-forced MMS (SMS/MMS tile). Attachments and a subject force MMS
  /// on their own.
  bool forceMms = false;
  bool showSubject = false;
  _Attachment? attachment;
  DateTime? scheduleAt;
  List<Map<String, Object?>> scheduled = const [];
  bool exactAlarm = true;

  bool panelOpen = false;
  String panelMode = 'tiles'; // tiles | emoji | favorites
  int panelPageIndex = 0;
  double _keyboardHeight = 290;
  double _barHeight = 72;

  List<SimCard> sims = const [];
  int selectedSimId = -1;

  StreamSubscription<void>? _changesSub;
  StreamSubscription<({String token, bool ok})>? _mmsSub;
  final _mmsTokens = <String, SmsMessage>{};
  Timer? _debounce;
  Timer? _draftTimer;
  StreamSubscription<int>? _audioSub;
  int _playingPart = -1;
  final _downloading = <int>{};

  /// Stable identity of each bubble across reloads (provider id, or the
  /// local key of the optimistic bubble it replaced), so reloads update
  /// bubbles in place instead of recreating every visible one.
  final _keyOf = Expando<String>();

  /// Bubbles that play the entrance once (sent / received while open).
  final _animateKeys = <String>{};

  /// First provider load applied (nothing animates before it).
  bool _loadedOnce = false;

  /// key -> index in the reversed list, rebuilt lazily after a change.
  Map<String, int>? _indexOfKey;

  AppSettings get s => widget.settings;

  String _key(SmsMessage m) => _keyOf[m] ??= _plainKey(m);

  /// The message's own key (provider id, MMS id or local fingerprint),
  /// ignoring any key it inherited from an optimistic bubble.
  static String _plainKey(SmsMessage m) => m.id != 0
      ? 's${m.id}'
      : m.mmsId != 0
          ? 'm${m.mmsId}'
          : 'l${m.date}|${m.mine ? 1 : 0}|${m.text.hashCode}';

  bool get _mmsNeeded =>
      forceMms ||
      attachment != null ||
      (showSubject && subjectCtrl.text.trim().isNotEmpty);

  @override
  void initState() {
    super.initState();
    widget.thread.unread = 0;
    // Re-opened chat: draw the history we had last time right away, so
    // the page slides in complete (the fresh load only applies changes).
    final cached = _ChatCache.get(widget.thread);
    if (cached != null && widget.thread.messages.length <= 1) {
      widget.thread.messages
        ..clear()
        ..addAll(cached);
    }
    selectedSimId = s.defaultSimId;
    if (widget.initialText.isNotEmpty) {
      controller.text = widget.initialText;
    } else {
      // Unsent text from last time (iOS-style draft).
      final draft = drafts.textOf(widget.thread.address);
      if (draft.isNotEmpty) {
        controller.value = TextEditingValue(
            text: draft,
            selection: TextSelection.collapsed(offset: draft.length));
      }
    }
    controller.addListener(_onComposerChanged);
    _audioSub = SmsBridge.audioDone.stream.listen((id) {
      if (mounted && id == _playingPart) setState(() => _playingPart = -1);
    });
    focus.addListener(() {
      if (focus.hasFocus && panelOpen) setState(() => panelOpen = false);
    });
    _loadSims();
    _loadMessages();
    _loadScheduled();
    SmsBridge.canExactAlarm().then((v) {
      if (mounted) exactAlarm = v;
    });
    _changesSub = SmsBridge.changes.stream.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), () {
        _loadMessages();
        _loadScheduled();
      });
    });
    _mmsSub = SmsBridge.mmsResults.stream.listen((r) {
      final m = _mmsTokens.remove(r.token);
      if (m == null || !mounted) return;
      setState(
          () => m.status = r.ok ? DeliveryStatus.sent : DeliveryStatus.failed);
      if (!r.ok) _toast(context, s.t.mmsFailed);
      _loadMessages();
    });
  }

  /// Saves the composer text as this conversation's draft (debounced).
  void _onComposerChanged() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _saveDraft);
  }

  void _saveDraft({bool mirror = false}) {
    final address = widget.thread.address;
    if (address.isEmpty) return;
    final text = controller.text;
    final changed = drafts.save(address, text);
    // The provider copy is written once, when leaving the chat (it moves
    // the conversation in other apps' lists, so not on every keystroke).
    if (mirror && (changed || text.trim().isEmpty || drafts.of(address) != null)) {
      SmsBridge.saveDraft(widget.thread.threadId, address,
          text.trim().isEmpty ? '' : text);
    }
  }

  // ignore: invalid_use_of_protected_member
  void _rebuild(VoidCallback f) => setState(f);

  void _clearDraft() {
    _draftTimer?.cancel();
    final address = widget.thread.address;
    if (address.isEmpty) return;
    if (drafts.clear(address)) {
      SmsBridge.saveDraft(widget.thread.threadId, address, '');
    }
  }

  @override
  void dispose() {
    _ChatCache.put(widget.thread);
    _draftTimer?.cancel();
    _saveDraft(mirror: true);
    controller.removeListener(_onComposerChanged);
    _audioSub?.cancel();
    if (_playingPart > 0) SmsBridge.stopAudio();
    _changesSub?.cancel();
    _mmsSub?.cancel();
    _debounce?.cancel();
    controller.dispose();
    subjectCtrl.dispose();
    focus.dispose();
    scroll.dispose();
    _panelPage.dispose();
    super.dispose();
  }

  /// Reads the whole conversation (SMS + MMS) from the Android provider.
  /// The list is reversed (newest at the bottom = offset 0), so new data
  /// never needs a post-frame jump.
  ///
  /// 1.3.6: unchanged messages keep their object (and so their bubble),
  /// nothing is rebuilt when nothing changed, the first result waits for
  /// the push animation to finish, and only messages that really arrived
  /// while the chat is open play the entrance.
  Future<void> _loadMessages() async {
    final th = widget.thread;
    if (th.threadId < 0 && th.address.isEmpty) return;
    final raw = await SmsBridge.getMessages(th.threadId, th.address);
    if (!mounted || raw.isEmpty) return;
    final loaded = parseMessages(raw, th.address, s.t, s.dateFormat);
    if (!_loadedOnce) {
      // Never relayout the list in the middle of the page slide.
      await afterRouteTransition(widget.route);
      if (!mounted) return;
    }
    final previous = th.messages;
    // Previous messages by their plain provider key: a confirmed message
    // that inherited an optimistic bubble's key is still found by its own
    // id on later reloads (and the new object then takes the inherited
    // key over, so it is not treated as new).
    final prevByKey = <String, SmsMessage>{
      for (final m in previous) _plainKey(m): m,
    };
    // Optimistic local bubbles (id 0) that the provider now has: the
    // provider row inherits the local key, so the bubble stays in place.
    final locals = [
      for (final m in previous)
        if (m.mine && m.id == 0 && m.mmsId == 0) m,
    ];
    final merged = <SmsMessage>[];
    final fresh = <String>[];
    for (final l in loaded) {
      var old = prevByKey[_plainKey(l)];
      var k = old != null ? _key(old) : _key(l);
      if (old != null) _keyOf[l] = k;
      if (old == null && l.mine && locals.isNotEmpty) {
        for (final local in locals) {
          if (local.text == l.text &&
              local.isMms == l.isMms &&
              (l.date - local.date).abs() < 10 * 60 * 1000) {
            k = _key(local);
            _keyOf[l] = k;
            old = local;
            locals.remove(local);
            break;
          }
        }
      }
      if (old != null && sameMessage(old, l)) {
        merged.add(old);
      } else {
        merged.add(l);
        if (old == null) fresh.add(k);
      }
    }
    // Keep local bubbles that never reached the provider (failed sends,
    // MMS still waiting for the system's result when not default app).
    final pending = previous.where((m) =>
        m.mine &&
        (m.status == DeliveryStatus.failed ||
            m.status == DeliveryStatus.sending) &&
        !loaded.any((l) =>
            l.mine &&
            l.text == m.text &&
            l.isMms == m.isMms &&
            (l.date - m.date).abs() < 10 * 60 * 1000));
    merged.addAll(pending);
    final unchanged = _loadedOnce &&
        merged.length == previous.length &&
        Iterable<int>.generate(merged.length)
            .every((i) => identical(merged[i], previous[i]));
    final firstLoad = !_loadedOnce;
    _loadedOnce = true;
    if (!unchanged) {
      // Entrance only for a few really new messages at the bottom (not on
      // first load, not for a restore that adds hundreds at once).
      if (!firstLoad && fresh.isNotEmpty && fresh.length <= 3) {
        final tail = {
          for (final m in merged.skip(merged.length > 3 ? merged.length - 3 : 0))
            _key(m)
        };
        _animateKeys.addAll(fresh.where(tail.contains));
      }
      setState(() {
        th.messages
          ..clear()
          ..addAll(merged);
        _indexOfKey = null;
        if (th.messages.isNotEmpty && th.last.date > th.lastDate) {
          th.lastDate = th.last.date;
        }
      });
    }
    SmsBridge.markRead(th.threadId, address: th.address);
  }

  Future<void> _loadScheduled() async {
    final address = widget.thread.address;
    if (address.isEmpty) return;
    final list = await SmsBridge.getScheduled(address);
    if (!mounted) return;
    // Called on every provider change: rebuild only when it changed.
    if (jsonEncode(list) == jsonEncode(scheduled)) return;
    setState(() => scheduled = list);
  }

  Future<void> _loadSims() async {
    final real = await SmsBridge.getSims();
    if (!mounted) return;
    final same = real.length == sims.length &&
        Iterable<int>.generate(real.length).every((i) =>
            real[i].subscriptionId == sims[i].subscriptionId &&
            real[i].label == sims[i].label &&
            real[i].number == sims[i].number);
    if (same && (selectedSimId >= 0 || sims.isEmpty)) return;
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

  void _scrollToEnd({bool animate = true}) {
    if (!scroll.hasClients) return;
    if (animate) {
      scroll.animateTo(0,
          duration: NeonMotion.bubbleIn, curve: NeonMotion.easeOut);
    } else {
      scroll.jumpTo(0);
    }
  }

  String _hhmm(DateTime d) =>
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _when(DateTime d) =>
      '${formatDate(d, s.dateFormat, s.t.code)} ${_hhmm(d)}';

  Future<void> _send() async {
    final t = s.t;
    var text = controller.text.trim();
    final subject = showSubject ? subjectCtrl.text.trim() : '';
    if (text.isEmpty && attachment == null && subject.isEmpty) return;
    if (s.stripDiacritics) text = stripLatinDiacritics(text);

    // ---- Timed send (text SMS only, AlarmManager in Kotlin) ----
    if (scheduleAt != null) {
      if (attachment != null || subject.isNotEmpty || forceMms) {
        _toast(context, t.scheduleTextOnly);
        return;
      }
      if (text.isEmpty) return;
      if (!scheduleAt!.isAfter(DateTime.now())) {
        _toast(context, t.scheduleInPast);
        return;
      }
      final r = await SmsBridge.scheduleSms(
          widget.thread.address, text, scheduleAt!, selectedSimId);
      if (!mounted) return;
      if (r == null) {
        _toast(context, t.scheduleFailed);
        return;
      }
      setState(() {
        controller.clear();
        scheduleAt = null;
      });
      _clearDraft();
      _toast(
          context,
          exactAlarm
              ? t.scheduleSet
              : '${t.scheduleSet} · ${t.scheduleMayDelay}');
      _loadScheduled();
      return;
    }

    final segments = _counter.segments;
    final asMms = _mmsNeeded || (s.longAsMms && segments > 1);
    final att = attachment;
    final message = SmsMessage(text,
        mine: true,
        time: _hhmm(DateTime.now()),
        date: DateTime.now().millisecondsSinceEpoch,
        isMms: asMms,
        subject: subject,
        attachKind: att?.kind ?? '',
        attachName: att?.name ?? '',
        localPath: att?.path ?? '',
        status: DeliveryStatus.sending);
    _clearDraft();
    _animateKeys.add(_key(message));
    setState(() {
      widget.thread.messages.add(message);
      widget.thread.lastDate = message.date;
      controller.clear();
      subjectCtrl.clear();
      showSubject = false;
      attachment = null;
      forceMms = false;
    });
    _scrollToEnd();

    if (asMms) {
      final token = '${DateTime.now().microsecondsSinceEpoch}';
      _mmsTokens[token] = message;
      final r = await SmsBridge.sendMms(widget.thread.address,
          text: text,
          subject: subject,
          path: att?.path,
          mime: att?.mime,
          name: att?.name,
          subscriptionId: selectedSimId,
          token: token);
      if (!mounted) return;
      if (!r.ok) {
        _mmsTokens.remove(token);
        setState(() => message.status = DeliveryStatus.failed);
        _toast(context,
            r.error == 'too_large' ? t.attachmentTooLarge : t.mmsFailed);
      } else {
        _playSendSound();
        // Stays "Sending…" until the system reports the real result.
        _loadMessages();
      }
      return;
    }

    final ok = await SmsBridge.sendSms(widget.thread.address, text,
        subscriptionId: selectedSimId,
        deliveryReport: s.deliveryReports,
        asMms: false);
    if (!mounted) return;
    setState(() {
      // Honest status: "Sending…" (Outbox) until the radio's sent result
      // moves the provider row to Sent / Failed; Failed right away when
      // Android refused it.
      message.status = ok ? DeliveryStatus.sending : DeliveryStatus.failed;
    });
    if (ok) {
      _playSendSound();
      _loadMessages();
    }
  }

  void _playSendSound() {
    if (s.sendSound) SettingsBridge.playSendSound(s.sendSoundName);
  }

  String _statusText(SmsMessage m, Strings t) => switch (m.status) {
        DeliveryStatus.sending => t.statusSending,
        DeliveryStatus.delivered => t.delivered,
        DeliveryStatus.failed => t.statusFailed,
        _ => t.sent,
      };

  /// Tap on a failed SMS: send it again (the failed row is removed).
  void _retryMenu(SmsMessage m) {
    final t = s.t;
    showGlassMenu(context, s, title: t.failed, items: [
      GlassMenuItem(
        icon: Icons.refresh_rounded,
        label: t.retrySend,
        onTap: () => _resend(m),
      ),
      GlassMenuItem(
        icon: Icons.delete_outline_rounded,
        label: t.delete,
        destructive: true,
        onTap: () async {
          if (m.id != 0) await SmsBridge.deleteSmsId(m.id);
          if (mounted) setState(() => widget.thread.messages.remove(m));
        },
      ),
    ]);
  }

  Future<void> _resend(SmsMessage old) async {
    final text = old.text;
    if (text.isEmpty) return;
    if (old.id != 0) await SmsBridge.deleteSmsId(old.id);
    if (!mounted) return;
    final message = SmsMessage(text,
        mine: true,
        time: _hhmm(DateTime.now()),
        date: DateTime.now().millisecondsSinceEpoch,
        status: DeliveryStatus.sending);
    _animateKeys.add(_key(message));
    setState(() {
      widget.thread.messages.remove(old);
      widget.thread.messages.add(message);
      widget.thread.lastDate = message.date;
    });
    _scrollToEnd();
    final ok = await SmsBridge.sendSms(widget.thread.address, text,
        subscriptionId: selectedSimId, deliveryReport: s.deliveryReports);
    if (!mounted) return;
    setState(() =>
        message.status = ok ? DeliveryStatus.sending : DeliveryStatus.failed);
    if (ok) {
      _playSendSound();
      _loadMessages();
    }
  }

  /// Clock / ✓ / ✓✓ / ! (+ text label on the newest outgoing message).
  Widget _statusMark(SmsMessage m, Strings t, Color base, bool filled,
      {required bool label}) {
    final status = m.status ?? DeliveryStatus.sent;
    const red = Color(0xFFFF453A);
    final delivered = filled ? const Color(0xFFB9F6FF) : s.accent;
    final Color c = switch (status) {
      DeliveryStatus.failed => red,
      DeliveryStatus.delivered => delivered,
      _ => base,
    };
    final Widget icon = switch (status) {
      DeliveryStatus.sending =>
        Icon(Icons.schedule_rounded, size: 13, color: c),
      DeliveryStatus.sent => Icon(Icons.done_rounded, size: 15, color: c),
      DeliveryStatus.delivered =>
        Icon(Icons.done_all_rounded, size: 15, color: c),
      DeliveryStatus.failed => Container(
          width: 14,
          height: 14,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: red, shape: BoxShape.circle),
          child: const Text('!',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  height: 1.1,
                  fontWeight: FontWeight.w900)),
        ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        if (label) ...[
          const SizedBox(width: 3),
          Text(_statusText(m, t),
              style: TextStyle(
                  color: c,
                  fontSize: 10.5,
                  fontWeight: status == DeliveryStatus.delivered ||
                          status == DeliveryStatus.failed
                      ? FontWeight.w800
                      : FontWeight.w600)),
        ],
      ],
    );
  }

  // ---- Panel actions ----

  void _openPanel() {
    focus.unfocus();
    SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
    setState(() {
      panelOpen = true;
      panelMode = 'tiles';
    });
  }

  void _closePanel({bool keyboard = true}) {
    setState(() => panelOpen = false);
    if (keyboard) focus.requestFocus();
  }

  void _insert(String value) {
    final v = controller.value;
    final sel = v.selection;
    final start = sel.isValid ? sel.start : v.text.length;
    final end = sel.isValid ? sel.end : v.text.length;
    final text = v.text.replaceRange(start, end, value);
    controller.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: start + value.length));
  }

  Future<void> _pick(String kind) async {
    final t = s.t;
    final r = kind == 'camera'
        ? await SmsBridge.takePhoto()
        : await SmsBridge.pickAttachment(kind);
    if (!mounted || r == null) return;
    if (r['error'] != null) {
      _toast(
          context,
          r['error'] == 'no_camera'
              ? t.cameraUnavailable
              : t.attachmentTooLarge);
      return;
    }
    final path = '${r['path'] ?? ''}';
    if (path.isEmpty) return;
    setState(() {
      attachment = _Attachment(
          path,
          '${r['name'] ?? ''}',
          '${r['mime'] ?? 'application/octet-stream'}',
          (r['size'] as num?)?.toInt() ?? 0);
      panelOpen = false;
    });
  }

  Future<void> _pickSchedule() async {
    final t = s.t;
    if (attachment != null || showSubject || forceMms) {
      _toast(context, t.scheduleTextOnly);
      return;
    }
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: scheduleAt ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final base = scheduleAt ?? now.add(const Duration(minutes: 10));
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: base.minute),
    );
    if (time == null || !mounted) return;
    final at =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (!at.isAfter(DateTime.now())) {
      _toast(context, t.scheduleInPast);
      return;
    }
    setState(() {
      scheduleAt = at;
      panelOpen = false;
    });
    if (!exactAlarm) _toast(context, t.scheduleMayDelay);
    focus.requestFocus();
  }

  void _toggleSubject() {
    setState(() {
      showSubject = !showSubject;
      if (!showSubject) subjectCtrl.clear();
      if (showSubject) scheduleAt = null;
    });
  }

  void _toggleMms() {
    final t = s.t;
    if (attachment != null ||
        (showSubject && subjectCtrl.text.trim().isNotEmpty)) {
      _toast(context, t.attachHint);
      return;
    }
    setState(() {
      forceMms = !forceMms;
      if (forceMms) scheduleAt = null;
    });
    _toast(context, forceMms ? t.attachHint : t.smsOnlyNow);
  }

  void _pickContact() {
    final t = s.t;
    final contacts = deviceContacts;
    if (contacts.isEmpty) {
      _toast(context, t.noContacts);
      return;
    }
    showGlassSheet<void>(context, builder: (sheetContext, dark) {
      var q = '';
      return StatefulBuilder(builder: (context, setSheet) {
        final ql = q.toLowerCase();
        final visible = contacts
            .where((c) =>
                ql.isEmpty ||
                c.name.toLowerCase().contains(ql) ||
                c.number.contains(q))
            .toList();
        final fg = Skin.fg(dark);
        return Padding(
          padding: EdgeInsets.only(
              top: 14, bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.6,
            child: Column(
              children: [
                glassField(
                    s: s,
                    dark: dark,
                    hint: t.searchContacts,
                    onChanged: (v) => setSheet(() => q = v.trim())),
                Expanded(
                  child: ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (_, i) {
                      final c = visible[i];
                      return ListTile(
                        leading: Avatar(
                            initials: c.initials,
                            colors: c.avatarColors,
                            size: 38),
                        title: Text(c.name,
                            textDirection: nameDirOf(c.name),
                            style: TextStyle(
                                color: fg, fontWeight: FontWeight.w700)),
                        subtitle: Text(c.number,
                            textDirection: TextDirection.ltr,
                            textAlign: layoutStart(context),
                            style: TextStyle(color: Skin.secondary(dark))),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          final sep = controller.text.isEmpty ||
                                  controller.text.endsWith('\n')
                              ? ''
                              : '\n';
                          _insert('$sep${c.name}: ${c.number}');
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      });
    });
  }

  Future<void> _addFavorite() async {
    final t = s.t;
    final ctrl = TextEditingController(text: controller.text.trim());
    final value =
        await showGlassSheet<String>(context, builder: (sheetContext, dark) {
      final fg = Skin.fg(dark);
      return Padding(
        padding: EdgeInsets.fromLTRB(
            18, 18, 18, 18 + MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.addFavorite,
                style: TextStyle(
                    color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              minLines: 1,
              maxLines: 4,
              cursorColor: s.accent,
              style: TextStyle(color: fg, fontSize: 16),
              decoration: InputDecoration(
                hintText: t.favoriteHint,
                hintStyle: TextStyle(color: Skin.secondary(dark)),
                filled: true,
                fillColor: Skin.cardFill(dark),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: s.accent,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999)),
                ),
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ctrl.text.trim()),
                child: Text(t.save,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      );
    });
    ctrl.dispose();
    if (value != null && value.isNotEmpty) {
      s.addFavorite(value);
      if (mounted) setState(() {});
    }
  }

  Future<void> _cancelScheduled(Map<String, Object?> item) async {
    final t = s.t;
    final ok = await showGlassConfirm(context, s,
        title: t.cancelSchedule, body: '${item['text'] ?? ''}');
    if (!ok) return;
    await SmsBridge.cancelScheduled((item['id'] as num?)?.toInt() ?? -1);
    _loadScheduled();
  }

  // ---- Build ----

  /// Cached theme for a conversation whose own wallpaper needs the other
  /// brightness (e.g. a Dark wallpaper while the app runs light).
  ThemeData? _chatTheme;
  String _chatThemeKey = '';

  @override
  Widget build(BuildContext context) {
    final appTheme = Theme.of(context);
    final want = switch (s.themeModeFor(widget.thread.address)) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
    };
    if (want == appTheme.brightness) return _build(context);
    final key = '${s.accent.toARGB32()}|${s.effectiveFont}|$want';
    if (_chatTheme == null || _chatThemeKey != key) {
      _chatThemeKey = key;
      _chatTheme = appTheme.copyWith(
        brightness: want,
        colorScheme:
            ColorScheme.fromSeed(seedColor: s.accent, brightness: want),
      );
    }
    return Theme(data: _chatTheme!, child: Builder(builder: _build));
  }

  Widget _build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = Skin.fg(dark);
    final thread = widget.thread;
    final msgs = thread.messages;
    var latestMineIdx = -1;
    for (var k = msgs.length - 1; k >= 0; k--) {
      if (msgs[k].mine) {
        latestMineIdx = k;
        break;
      }
    }
    // Only the padding aspect: the keyboard's per-frame insets must not
    // rebuild the whole chat (1.3.6 perf; see _KeyboardHeightProbe).
    final topPad = MediaQuery.paddingOf(context).top + 62;
    final listBottom = _barHeight + 6;
    _indexOfKey = null;
    return PopScope(
      canPop: !panelOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && panelOpen) setState(() => panelOpen = false);
      },
      child: Scaffold(
        body: GlassScope(
            child: Stack(
          children: [
            Positioned.fill(
                child: Wallpaper(s: s, chat: thread.address)),
            Positioned(
              left: 0,
              top: 0,
              child: _KeyboardHeightProbe(onHeight: (kb) {
                if (kb > 160) _keyboardHeight = kb;
              }),
            ),
            Positioned.fill(
              child: EdgeFade(
                top: topPad,
                bottom: listBottom,
                child: msgs.isEmpty
                    ? Padding(
                        padding:
                            EdgeInsets.only(top: topPad, bottom: listBottom),
                        child: emptyState(Icons.chat_bubble_outline_rounded,
                            t.noMessages, dark),
                      )
                    : ListView.builder(
                        controller: scroll,
                        reverse: true,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: EdgeInsets.fromLTRB(
                            12, topPad + 8, 12, listBottom + 6),
                        itemCount: msgs.length + 1,
                        // Keyed bubbles are found again after an insert at
                        // the bottom, so they are updated, not recreated.
                        findChildIndexCallback: (key) {
                          if (key is! ValueKey<String>) return null;
                          final map = _indexOfKey ??= {
                            for (var j = 0; j < msgs.length; j++)
                              _key(msgs[j]): msgs.length - 1 - j,
                          };
                          return map[key.value];
                        },
                        itemBuilder: (context, i) {
                          if (i == msgs.length) {
                            return _topLabel(thread, dark);
                          }
                          final idx = msgs.length - 1 - i;
                          final m = msgs[idx];
                          final prevSame =
                              idx > 0 && msgs[idx - 1].mine == m.mine;
                          final lastOfGroup = idx == msgs.length - 1 ||
                              msgs[idx + 1].mine != m.mine;
                          final key = _key(m);
                          return BubbleEntrance(
                            key: ValueKey(key),
                            // Plays once; scrolling away and back does not
                            // replay it.
                            animate: _animateKeys.remove(key),
                            mine: m.mine,
                            child: _bubble(m, dark, fg, t,
                                tail: lastOfGroup,
                                tight: prevSame,
                                latestMine: m.mine && idx == latestMineIdx),
                          );
                        },
                      ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: SafeArea(bottom: false, child: _chatHeader(dark, fg)),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: MeasureSize(
                onChange: (size) {
                  if ((size.height - _barHeight).abs() > 0.5) {
                    setState(() => _barHeight = size.height);
                  }
                },
                child: _sendBar(dark, fg),
              ),
            ),
          ],
        )),
      ),
    );
  }

  /// Telegram-iOS-26 style: back circle · glass pill (name + number /
  /// mode) · avatar circle (opens conversation details).
  Widget _chatHeader(bool dark, Color fg) {
    final t = s.t;
    final thread = widget.thread;
    final sub = thread.name.isNotEmpty && s.showNumberAtTop
        ? thread.address
        : (_mmsNeeded ? t.mmsLabel : t.smsLabel);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            GlassCircleButton(
              icon: Icons.arrow_back_ios_new_rounded, // mirrors in RTL
              iconSize: 19,
              size: 48,
              dark: dark,
              intensity: s.glass,
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              onTap: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Builder(
                builder: (pillContext) => Pressable(
                  semanticLabel: t.conversationDetails,
                  onTap: () => _detailsMenu(pillContext),
                  child: GlassChrome(
                    dark: dark,
                    intensity: s.glass,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: SizedBox(
                      height: 48,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(thread.displayName,
                              textDirection: nameDirOf(thread.displayName),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: fg,
                                  fontSize: 16,
                                  height: 1.2,
                                  fontWeight: FontWeight.w800)),
                          Text(sub,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                  color: Skin.neon ? Skin.neonCyan : s.accent,
                                  fontSize: 11.5,
                                  height: 1.2,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Builder(
              builder: (btnContext) => Pressable(
                semanticLabel: t.conversationDetails,
                onTap: () => _detailsMenu(btnContext),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: GlassChrome(
                    dark: dark,
                    intensity: s.glass,
                    radius: 24,
                    padding: const EdgeInsets.all(3),
                    child: Avatar(
                        initials: thread.initials,
                        colors: thread.avatarColors,
                        size: 42,
                        person: thread.name.isEmpty),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topLabel(SmsThread thread, bool dark) {
    final t = s.t;
    final first = thread.messages.first.date;
    final label = first > 0
        ? formatDate(
            DateTime.fromMillisecondsSinceEpoch(first), s.dateFormat, t.code)
        : '${t.today} · ${formatDate(DateTime.now(), s.dateFormat, t.code)}';
    final grey = Skin.secondary(dark);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        children: [
          Text(label,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: grey, fontSize: 12, fontWeight: FontWeight.w600)),
          if (!s.showNumberAtTop)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(thread.address,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      color: grey, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  /// Small removable glass chip above the field (attachment, timed send,
  /// pending scheduled messages).
  Widget _chip(bool dark, Color fg,
      {required Widget leading,
      required String title,
      String? subtitle,
      Color? subtitleColor,
      required VoidCallback onRemove,
      String? removeLabel}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: GlassChrome(
        dark: dark,
        intensity: s.glass,
        radius: 18,
        padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 4, 6),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: textDirOf(title),
                      textAlign: layoutStart(context),
                      style: TextStyle(
                          color: fg,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700)),
                  if (subtitle != null && subtitle.isNotEmpty)
                    Text(subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: subtitleColor ?? Skin.secondary(dark),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            Semantics(
              button: true,
              label: removeLabel ?? s.t.removeAttachment,
              child: GestureDetector(
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(Icons.cancel_rounded,
                      size: 22, color: Skin.secondary(dark)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chipIcon(IconData icon) => Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: s.accent.withValues(alpha: 0.16),
        ),
        child:
            Icon(icon, color: Skin.neon ? Skin.neonCyan : s.accent, size: 22),
      );

  String _size(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).ceil()} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Widget _sendBar(bool dark, Color fg) {
    final t = s.t;
    final grey = Skin.secondary(dark);
    final panelH = _keyboardHeight.clamp(250.0, 360.0);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
        // 1.3.6: only the parts that depend on the typed text (counter row,
        // send button) listen to the composer; a keystroke no longer
        // rebuilds the chips, the field and the attachment panel.
        child: Builder(
          builder: (context) {
            final mms = _mmsNeeded;
            final att = attachment;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in scheduled)
                  _chip(dark, fg,
                      leading: _chipIcon(item['status'] == 'failed'
                          ? Icons.error_outline_rounded
                          : Icons.schedule_send_rounded),
                      title: '${item['text'] ?? ''}'.replaceAll('\n', ' '),
                      subtitle: item['status'] == 'failed'
                          ? t.scheduleNotSent
                          : t.scheduledAt(_when(
                              DateTime.fromMillisecondsSinceEpoch(
                                  (item['at'] as num?)?.toInt() ?? 0))),
                      subtitleColor: item['status'] == 'failed'
                          ? const Color(0xFFFF9F0A)
                          : null,
                      removeLabel: t.cancelSchedule,
                      onRemove: () => _cancelScheduled(item)),
                if (att != null)
                  _chip(dark, fg,
                      leading: att.kind == 'image'
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Image.file(io.File(att.path),
                                  width: 40,
                                  height: 40,
                                  fit: BoxFit.cover,
                                  cacheWidth: 120,
                                  errorBuilder: (_, __, ___) =>
                                      _chipIcon(Icons.image_rounded)),
                            )
                          : _chipIcon(att.kind == 'audio'
                              ? Icons.graphic_eq_rounded
                              : Icons.attach_file_rounded),
                      title: att.name.isNotEmpty
                          ? att.name
                          : (att.kind == 'image' ? t.picture : t.attachment),
                      subtitle: '${t.mmsLabel} · ${_size(att.size)}',
                      onRemove: () => setState(() => attachment = null)),
                if (scheduleAt != null)
                  _chip(dark, fg,
                      leading: _chipIcon(Icons.schedule_rounded),
                      title: t.scheduleSend,
                      subtitle: t.scheduledAt(_when(scheduleAt!)),
                      onRemove: () => setState(() => scheduleAt = null)),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) {
                final counter = _counter;
                final showInfo = mms ||
                    sims.length > 1 ||
                    (s.showCharCounter && value.text.isNotEmpty);
                if (!showInfo) return const SizedBox.shrink();
                return Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: 56, end: 12, bottom: 5),
                    child: Row(
                      children: [
                        Text(mms ? t.mmsLabel : t.smsLabel,
                            style: TextStyle(
                                color: mms ? s.accent : grey,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800)),
                        if (sims.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: _pickSim,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(999),
                                color: Skin.cardFill(dark),
                                border: Border.all(color: Skin.hairline(dark)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.sim_card_rounded,
                                      size: 13, color: s.accent),
                                  const SizedBox(width: 3),
                                  Text(_selectedSim?.label ?? t.simCard,
                                      style: TextStyle(
                                          color: fg.withValues(alpha: 0.8),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const Spacer(),
                        if (s.showCharCounter && value.text.isNotEmpty && !mms)
                          Text(
                              '${counter.count}/${counter.limit}'
                              '  ·  ${t.segments(counter.segments)}',
                              style: TextStyle(
                                  color: grey,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600)),
                      ],
                    ),
                  );
                  },
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    GlassCircleButton(
                      icon: panelOpen
                          ? Icons.keyboard_alt_outlined
                          : Icons.add_rounded,
                      size: 44,
                      iconSize: panelOpen ? 22 : 25,
                      dark: dark,
                      intensity: s.glass,
                      tooltip: panelOpen ? t.keyboard : t.attach,
                      onTap: panelOpen ? _closePanel : _openPanel,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GlassChrome(
                        dark: dark,
                        intensity: s.glass,
                        radius: 22,
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showSubject) ...[
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                    top: 6, end: 10, bottom: 4),
                                child: TextField(
                                  controller: subjectCtrl,
                                  maxLines: 1,
                                  cursorColor: s.accent,
                                  onChanged: (_) => setState(() {}),
                                  style: TextStyle(
                                      color: fg,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700),
                                  decoration: InputDecoration(
                                    hintText: t.subjectHint,
                                    hintStyle: TextStyle(
                                        color: grey,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600),
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                              Container(
                                  height: 0.7,
                                  margin:
                                      const EdgeInsetsDirectional.only(end: 10),
                                  color: Skin.hairline(dark)),
                            ],
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 7),
                                    child: TextField(
                                      controller: controller,
                                      focusNode: focus,
                                      maxLines: s.sendWithEnter ? 1 : 5,
                                      minLines: 1,
                                      cursorColor: s.accent,
                                      textInputAction: s.sendWithEnter
                                          ? TextInputAction.send
                                          : TextInputAction.newline,
                                      style: TextStyle(color: fg, fontSize: 16),
                                      decoration: InputDecoration(
                                        hintText: t.messageHint,
                                        hintStyle: TextStyle(
                                            color: grey, fontSize: 16),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                      onSubmitted: (_) {
                                        if (s.sendWithEnter) _send();
                                      },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ValueListenableBuilder<TextEditingValue>(
                                  valueListenable: controller,
                                  builder: (context, value, _) =>
                                      _sendButton(value, grey),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                if (panelOpen)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SizedBox(
                      height: panelH,
                      child: GlassChrome(
                        dark: dark,
                        intensity: s.glass,
                        radius: 28,
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                        child: switch (panelMode) {
                          'emoji' => _emojiPanel(dark, fg),
                          'favorites' => _favoritesPanel(dark, fg),
                          _ => _tilesPanel(dark, fg),
                        },
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Round send button: enabled state follows the composer; press
  /// feedback like every other glass control (Pressable).
  Widget _sendButton(TextEditingValue value, Color grey) {
    final t = s.t;
    final has = value.text.trim().isNotEmpty ||
        attachment != null ||
        (showSubject && subjectCtrl.text.trim().isNotEmpty);
    return Pressable(
      semanticLabel: scheduleAt != null ? t.scheduleSend : t.send,
      enabled: has,
      onTap: has ? _send : null,
      child: AnimatedScale(
        scale: has ? 1 : 0.86,
        duration: NeonMotion.small,
        curve: NeonMotion.easeOut,
        child: AnimatedContainer(
          duration: NeonMotion.small,
          curve: NeonMotion.easeOut,
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: has
                ? (Skin.neon ? null : s.accent)
                : grey.withValues(alpha: 0.35),
            gradient: has ? Skin.mineGradient() : null,
          ),
          child: Icon(
              scheduleAt != null
                  ? Icons.schedule_send_rounded
                  : Icons.arrow_upward_rounded,
              color: Colors.white,
              size: scheduleAt != null ? 17 : 20),
        ),
      ),
    );
  }

  // ---- Attachment panel ----

  Widget _tilesPanel(bool dark, Color fg) {
    final t = s.t;
    final mms = _mmsNeeded;
    final tiles =
        <({IconData icon, String label, VoidCallback onTap, bool on})>[
      (
        icon: Icons.sentiment_satisfied_alt_outlined,
        label: t.emoticon,
        onTap: () => setState(() => panelMode = 'emoji'),
        on: false
      ),
      (
        icon: Icons.person_outline_rounded,
        label: t.contactTile,
        onTap: _pickContact,
        on: false
      ),
      (
        icon: Icons.image_outlined,
        label: t.pictures,
        onTap: () => _pick('image'),
        on: attachment?.kind == 'image'
      ),
      (
        icon: Icons.photo_camera_outlined,
        label: t.takePhoto,
        onTap: () => _pick('camera'),
        on: false
      ),
      (
        icon: Icons.favorite_border_rounded,
        label: t.favorites,
        onTap: () => setState(() => panelMode = 'favorites'),
        on: false
      ),
      (
        icon: Icons.schedule_rounded,
        label: t.timed,
        onTap: _pickSchedule,
        on: scheduleAt != null
      ),
      (
        icon: Icons.short_text_rounded,
        label: t.subject,
        onTap: _toggleSubject,
        on: showSubject
      ),
      (
        icon: Icons.graphic_eq_rounded,
        label: t.audio,
        onTap: () => _pick('audio'),
        on: attachment?.kind == 'audio'
      ),
      (
        icon: mms ? Icons.mms_outlined : Icons.sms_outlined,
        label: mms ? t.mmsLabel : t.smsLabel,
        onTap: _toggleMms,
        on: mms
      ),
    ];
    const perPage = 8;
    final pages = (tiles.length + perPage - 1) ~/ perPage;
    return Column(
      children: [
        Expanded(
          child: PageView.builder(
            controller: _panelPage,
            itemCount: pages,
            onPageChanged: (i) => setState(() => panelPageIndex = i),
            itemBuilder: (context, p) {
              final slice = tiles.skip(p * perPage).take(perPage).toList();
              return LayoutBuilder(builder: (context, c) {
                const gap = 10.0;
                final w = (c.maxWidth - gap * 3) / 4;
                final h = ((c.maxHeight - gap) / 2).clamp(60.0, 120.0);
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tile in slice)
                      SizedBox(
                        width: w,
                        height: h,
                        child: Pressable(
                          semanticLabel: tile.label,
                          onTap: tile.onTap,
                          child: GlassChrome(
                            dark: dark,
                            intensity: s.glass,
                            radius: 22,
                            backdrop: false,
                            fill: tile.on
                                ? s.accent.withValues(alpha: 0.80)
                                : null,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(tile.icon,
                                    size: 28,
                                    color: tile.on
                                        ? Colors.white
                                        : (Skin.neon
                                            ? Skin.neonCyan
                                            : fg.withValues(alpha: 0.85))),
                                const SizedBox(height: 8),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Text(tile.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          color: tile.on ? Colors.white : fg,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              });
            },
          ),
        ),
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < pages; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == panelPageIndex
                          ? fg.withValues(alpha: 0.85)
                          : fg.withValues(alpha: 0.28),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _subPanelHeader(bool dark, Color fg, String title,
      {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.arrow_back_ios_new_rounded,
                size: 18, color: Skin.chromeIcon(dark)),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => setState(() => panelMode = 'tiles'),
          ),
          Expanded(
            child: Text(title,
                style: TextStyle(
                    color: fg, fontSize: 15, fontWeight: FontWeight.w800)),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _emojiPanel(bool dark, Color fg) {
    return Column(
      children: [
        _subPanelHeader(dark, fg, s.t.emoticon,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.backspace_outlined,
                  size: 20, color: Skin.chromeIcon(dark)),
              onPressed: () {
                final v = controller.value;
                if (v.text.isEmpty) return;
                final sel = v.selection;
                final end = sel.isValid ? sel.end : v.text.length;
                if (sel.isValid && sel.start != sel.end) {
                  _insert('');
                  return;
                }
                if (end == 0) return;
                final before = v.text.substring(0, end).characters;
                final trimmed = before.skipLast(1).toString();
                controller.value = TextEditingValue(
                    text: trimmed + v.text.substring(end),
                    selection: TextSelection.collapsed(offset: trimmed.length));
              },
            )),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 8, mainAxisSpacing: 2, crossAxisSpacing: 2),
            itemCount: _kEmojis.length,
            itemBuilder: (_, i) => InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => _insert(_kEmojis[i]),
              child: Center(
                child: Text(_kEmojis[i], style: const TextStyle(fontSize: 26)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _favoritesPanel(bool dark, Color fg) {
    final t = s.t;
    final favs = s.favorites;
    return Column(
      children: [
        _subPanelHeader(dark, fg, t.favorites,
            trailing: IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.addFavorite,
              icon: Icon(Icons.add_circle_outline_rounded,
                  size: 22, color: Skin.neon ? Skin.neonCyan : s.accent),
              onPressed: _addFavorite,
            )),
        Expanded(
          child: favs.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(t.noFavorites,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Skin.secondary(dark),
                            fontSize: 13.5,
                            height: 1.5)),
                  ),
                )
              : ListView.separated(
                  padding: EdgeInsets.zero,
                  itemCount: favs.length,
                  separatorBuilder: (_, __) => Divider(
                      height: 1, thickness: 0.6, color: Skin.hairline(dark)),
                  itemBuilder: (_, i) {
                    final f = favs[i];
                    return InkWell(
                      onTap: () => _insert(f),
                      child: Padding(
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(12, 10, 2, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(f,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textDirection: textDirOf(f),
                                  textAlign: layoutStart(context),
                                  style: TextStyle(color: fg, fontSize: 15)),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: t.removeFavorite,
                              icon: Icon(Icons.close_rounded,
                                  size: 18, color: Skin.secondary(dark)),
                              onPressed: () {
                                s.removeFavorite(f);
                                setState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---- Menus ----

  void _detailsMenu(BuildContext btnContext) {
    final t = s.t;
    final thread = widget.thread;
    final locked = s.isLocked(thread);
    final blocked = s.blockedAddresses.contains(thread.address);
    final spam = s.isSpam(thread);
    final box = btnContext.findRenderObject();
    final anchor = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    showGlassMenu(context, s, anchor: anchor, title: thread.address, items: [
      GlassMenuItem(
        icon: Icons.copy_rounded,
        label: t.copyNumber,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: thread.address));
          if (mounted) _toast(context, t.numberCopied);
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
        icon: Icons.wallpaper_rounded,
        label: t.chatWallpaper,
        onTap: _chatWallpaperSheet,
      ),
      GlassMenuItem(
        dividerBefore: true,
        icon: Icons.block_rounded,
        label: blocked ? t.unblock : t.block,
        destructive: !blocked,
        onTap: () {
          s.toggleBlocked(thread.address);
          setState(() {});
        },
      ),
    ]);
  }

  /// Picker for this conversation's own wallpaper: App default, the
  /// presets, or an image from the gallery. Applies at once.
  Future<void> _chatWallpaperSheet() async {
    final address = widget.thread.address;
    if (address.isEmpty) return;
    await showGlassSheet<void>(context, builder: (sheetContext, dark) {
      return StatefulBuilder(builder: (context, setSheet) {
        final t = s.t;
        final own = s.chatWallpapers[address];
        void apply(void Function() change) {
          change();
          setSheet(() {});
          if (mounted) setState(() {});
        }

        Future<void> pickImage() async {
          final path = await SettingsBridge.pickWallpaper(slot: address);
          if (path == null) return;
          PaintingBinding.instance.imageCache.clear();
          apply(() => s.setChatWallpaper(address, 'custom', path: path));
        }

        String name(String id) => switch (id) {
              'white' => t.wpWhite,
              'grey' => t.wpGrey,
              'dark' => t.wpDark,
              'aurora' => t.wpAurora,
              _ => t.wpIos26,
            };
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(t.chatWallpaper,
                    style: TextStyle(
                        color: Skin.fg(dark),
                        fontSize: 17,
                        fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(t.chatWallpaperHint,
                    style: TextStyle(
                        color: Skin.secondary(dark), fontSize: 13)),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 126,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  children: [
                    WallpaperTile(
                      s: s,
                      dark: dark,
                      label: t.wpAppDefault,
                      selected: own == null,
                      icon: Icons.phone_android_rounded,
                      preview: Wallpaper.preset(s.wallpaper, dark,
                          accent: s.accent,
                          path: s.wallpaperPath,
                          cacheWidth: 160),
                      onTap: () =>
                          apply(() => s.clearChatWallpaper(address)),
                    ),
                    for (final id in AppSettings.wallpapers)
                      WallpaperTile(
                        s: s,
                        dark: dark,
                        label: name(id),
                        selected: own?.id == id,
                        preview: Wallpaper.preset(
                            id,
                            switch (id) {
                              'dark' => true,
                              'white' || 'grey' => Skin.neon,
                              _ => dark,
                            },
                            accent: s.accent),
                        onTap: () =>
                            apply(() => s.setChatWallpaper(address, id)),
                      ),
                    WallpaperTile(
                      s: s,
                      dark: dark,
                      label: t.wpGallery,
                      selected: own?.id == 'custom',
                      icon: Icons.photo_library_outlined,
                      preview: own?.id == 'custom'
                          ? Image.file(io.File(own!.path),
                              fit: BoxFit.cover,
                              cacheWidth: 160,
                              gaplessPlayback: true,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink())
                          : null,
                      onTap: pickImage,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      });
    });
  }

  void _pickSim() {
    final t = s.t;
    showGlassMenu(context, s, title: t.chooseSim, items: [
      for (final sim in sims)
        GlassMenuItem(
          icon: Icons.sim_card_outlined,
          checked: sim.subscriptionId == selectedSimId,
          label:
              '${sim.label}${sim.number.isNotEmpty ? ' · ${sim.number}' : ''}',
          onTap: () => setState(() => selectedSimId = sim.subscriptionId),
        ),
    ]);
  }

  void _messageMenu(SmsMessage m) {
    final t = s.t;
    final thread = widget.thread;
    final code = m.mine ? null : extractOtp(m.text);
    showGlassMenu(context, s, items: [
      if (code != null)
        GlassMenuItem(
          icon: Icons.password_rounded,
          label: '${t.copyCode} · $code',
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: code));
            HapticFeedback.selectionClick();
            if (mounted) _toast(context, t.otpCopied);
          },
        ),
      GlassMenuItem(
        icon: Icons.copy_rounded,
        label: t.copy,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: m.text));
          if (mounted) _toast(context, t.copied);
        },
      ),
      GlassMenuItem(
        icon: Icons.text_fields_rounded,
        label: t.selectText,
        onTap: () => _selectPart(m),
      ),
      GlassMenuItem(
        icon: Icons.forward_rounded,
        label: t.forward,
        onTap: () => _forward(m),
      ),
      GlassMenuItem(
        dividerBefore: true,
        icon: Icons.delete_outline_rounded,
        label: t.delete,
        destructive: true,
        onTap: () {
          store.moveToTrash(thread, m);
          setState(() => thread.messages.remove(m));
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
          // Delete by provider id, never by body text: matching by text
          // deletes every duplicate of the same message at once.
          var deleted = false;
          if (m.mmsId > 0) {
            deleted = await SmsBridge.deleteMms(m.mmsId);
          } else if (m.id != 0) {
            deleted = await SmsBridge.deleteSmsId(m.id);
            if (!deleted && m.id > 0) {
              deleted = await SmsBridge.deleteSms(thread.address, m.text);
            }
          } else {
            deleted = await SmsBridge.deleteSms(thread.address, m.text);
          }
          if (!deleted) {
            if (mounted) _toast(context, t.deleteFailed);
            return;
          }
          if (mounted) setState(() => thread.messages.remove(m));
        },
      ),
    ]);
  }

  /// Selectable-text sheet: long-press / drag to pick part of the text.
  void _selectPart(SmsMessage m) {
    final t = s.t;
    showGlassSheet<void>(context, builder: (sheetContext, dark) {
      final fg = Skin.fg(dark);
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t.selectText,
                style: TextStyle(
                    color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(t.selectPartHint,
                style: TextStyle(color: Skin.secondary(dark), fontSize: 12.5)),
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.5),
              child: SingleChildScrollView(
                child: SelectableText(m.text,
                    style: TextStyle(color: fg, fontSize: 16, height: 1.6)),
              ),
            ),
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
      );
    });
  }

  void _forward(SmsMessage m) {
    final t = s.t;
    final contacts = deviceContacts;
    if (contacts.isEmpty) {
      _toast(context, t.noContacts);
      return;
    }
    showGlassMenu(context, s, title: t.forward, items: [
      for (final c in contacts)
        GlassMenuItem(
          icon: Icons.person_outline_rounded,
          label: '${c.name} · ${c.number}',
          onTap: () async {
            // Forward = really send the text to that contact via SMS.
            final ok = await SmsBridge.sendSms(c.number, m.text,
                subscriptionId: selectedSimId,
                deliveryReport: s.deliveryReports);
            if (mounted) {
              _toast(context, ok ? '${t.forward}: ${c.name}' : t.failed);
            }
          },
        ),
    ]);
  }

  // ---- Bubbles ----

  Widget _bubble(SmsMessage m, bool dark, Color fg, Strings t,
      {required bool tail, required bool tight, bool latestMine = false}) {
    final r = s.bubbleRadius.clamp(8.0, 32.0);
    final small = s.bubbleTail && tail ? 5.0 : r;
    // Directional: "mine" sits at the end side in LTR and RTL alike.
    final radius = BorderRadiusDirectional.only(
      topStart: Radius.circular(r),
      topEnd: Radius.circular(r),
      bottomStart: Radius.circular(m.mine ? r : small),
      bottomEnd: Radius.circular(m.mine ? small : r),
    );
    final textColor = s.customTextColor;
    const pad = EdgeInsets.symmetric(horizontal: 14, vertical: 9);
    late final BoxDecoration deco;
    late final Color color;
    switch (s.bubbleStyle) {
      case 1: // solid with shadow
        deco = BoxDecoration(
          borderRadius: radius,
          color: m.mine ? s.accent : Skin.cardFill(dark),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.10),
                blurRadius: 8,
                offset: const Offset(0, 3)),
          ],
        );
        color = textColor ?? (m.mine ? Colors.white : fg);
      case 2: // outline
        deco = BoxDecoration(
          borderRadius: radius,
          color: Colors.white.withValues(alpha: dark ? 0.04 : 0.35),
          border: Border.all(
              color: m.mine ? s.accent : fg.withValues(alpha: 0.35),
              width: 1.4),
        );
        color = textColor ?? fg;
      case 3: // gradient both sides
        deco = BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: m.mine
                ? [s.accent, const Color(0xFFBF5AF2)]
                : [const Color(0xFF64D2FF), const Color(0xFF30D158)],
          ),
        );
        color = textColor ?? Colors.white;
      default: // 0 iMessage: accent (or neon gradient) / light grey
        deco = BoxDecoration(
          borderRadius: radius,
          color: m.mine
              ? (Skin.neon ? null : s.accent)
              : Skin.receivedBubble(dark),
          gradient: m.mine ? Skin.mineGradient() : null,
          border: Skin.neon && !m.mine
              ? Border.all(color: Skin.neonCyan.withValues(alpha: 0.25))
              : null,
        );
        color = textColor ?? (m.mine ? Colors.white : fg);
    }
    final filledMine = m.mine && s.bubbleStyle != 2;
    if (m.needsDownload) {
      return _downloadBubble(m, deco, color, t, tight: tight);
    }
    final meta = '${m.isMms ? t.mmsLabel : t.smsLabel} · ${m.time}';
    final failed = m.mine && m.status == DeliveryStatus.failed;
    return Padding(
      padding: EdgeInsets.only(top: tight ? 2 : 10),
      child: Align(
        alignment: m.mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.76),
          child: GestureDetector(
            onTap: failed && !m.isMms ? () => _retryMenu(m) : null,
            onLongPress: () => _messageMenu(m),
            child: Container(
              padding: pad,
              decoration: deco,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.subject.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(m.subject,
                          textDirection: textDirOf(m.subject),
                          style: TextStyle(
                              color: color,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                    ),
                  if (m.attachKind == 'image') ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child:
                          _MmsImage(partId: m.partId, localPath: m.localPath),
                    ),
                    for (final extra in m.moreImages)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _MmsImage(partId: extra, localPath: ''),
                      ),
                  ] else if (m.attachKind == 'audio' && m.partId > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _audioChip(m, color, t),
                    )
                  else if (m.attachKind.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                              m.attachKind == 'audio'
                                  ? Icons.graphic_eq_rounded
                                  : m.attachKind == 'video'
                                      ? Icons.videocam_outlined
                                      : Icons.attach_file_rounded,
                              color: color,
                              size: 20),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                                m.attachName.isNotEmpty
                                    ? m.attachName
                                    : (m.attachKind == 'audio'
                                        ? t.audio
                                        : t.attachment),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: color,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  if (m.text.isNotEmpty)
                    SmartText(
                      text: m.text,
                      style: TextStyle(color: color, fontSize: 16, height: 1.4),
                      highlight: filledMine || s.bubbleStyle == 3
                          ? Colors.white
                          : (Skin.neon ? Skin.neonCyan : s.accent),
                      t: t,
                    ),
                  const SizedBox(height: 2),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: color.withValues(alpha: 0.65),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600)),
                      ),
                      if (m.mine) ...[
                        const SizedBox(width: 5),
                        _statusMark(m, t, color.withValues(alpha: 0.75),
                            filledMine || s.bubbleStyle == 3,
                            label: latestMine),
                      ],
                    ],
                  ),
                  if (failed && latestMine && !m.isMms)
                    Text(t.tapToRetry,
                        style: TextStyle(
                            color: color.withValues(alpha: 0.8),
                            fontSize: 10,
                            fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension _MmsBubbles on _ConversationPageState {
  String _kb(int bytes) =>
      bytes <= 0 ? '' : '${(bytes / 1024).ceil()} KB';

  /// Incoming MMS that is not downloaded yet: tap to download / retry.
  Widget _downloadBubble(SmsMessage m, BoxDecoration deco, Color color,
      Strings t, {required bool tight}) {
    final busy = m.mmsState == 'downloading' || _downloading.contains(m.mmsId);
    final failed = !busy && m.mmsState == 'failed';
    final expired = m.mmsState == 'expired';
    final label = expired
        ? t.mmsExpired
        : busy
            ? t.mmsDownloading
            : failed
                ? t.mmsDownloadFailed
                : t.mmsTapToDownload;
    final size = _kb(m.mmsSize);
    final title = m.subject.isNotEmpty ? m.subject : t.mmsMessage;
    return Padding(
      padding: EdgeInsets.only(top: tight ? 2 : 10),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          button: !busy && !expired,
          label: '$title. $label',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: busy || expired
                ? null
                : () async {
                    HapticFeedback.selectionClick();
                    _rebuild(() => _downloading.add(m.mmsId));
                    final ok = await SmsBridge.downloadMms(m.mmsId);
                    if (!mounted) return;
                    if (!ok) {
                      _rebuild(() => _downloading.remove(m.mmsId));
                      _toast(context, t.mmsDownloadFailed);
                    }
                    // Success arrives through the provider observer.
                    Timer(const Duration(seconds: 90), () {
                      if (mounted) _rebuild(() => _downloading.remove(m.mmsId));
                    });
                  },
            onLongPress: () => _messageMenu(m),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              constraints: const BoxConstraints(minHeight: 56, maxWidth: 280),
              padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
              decoration: deco,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.12),
                      ),
                      child: Center(
                        child: busy
                            ? SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2.2, color: color),
                              )
                            : Icon(
                                expired
                                    ? Icons.timer_off_outlined
                                    : failed
                                        ? Icons.refresh_rounded
                                        : Icons.download_rounded,
                                size: 20,
                                color: failed
                                    ? const Color(0xFFFF453A)
                                    : color),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(size.isEmpty ? title : '$title · $size',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: textDirOf(title),
                            style: TextStyle(
                                color: color,
                                fontSize: 15,
                                fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('$label · ${m.time}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: color.withValues(alpha: 0.68),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Received/sent audio part: tap to play, tap again to stop.
  Widget _audioChip(SmsMessage m, Color color, Strings t) {
    final playing = _playingPart == m.partId;
    return Semantics(
      button: true,
      label: m.attachName.isNotEmpty ? m.attachName : t.audio,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          HapticFeedback.selectionClick();
          final started = await SmsBridge.toggleAudio(m.partId);
          if (!mounted) return;
          _rebuild(() => _playingPart = started ? m.partId : -1);
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
                child: Icon(
                    playing
                        ? Icons.stop_circle_rounded
                        : Icons.play_circle_fill_rounded,
                    key: ValueKey(playing),
                    color: color,
                    size: 34),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                    m.attachName.isNotEmpty ? m.attachName : t.audio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 6),
              Icon(Icons.graphic_eq_rounded,
                  size: 18, color: color.withValues(alpha: playing ? 1 : 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Image of an MMS bubble: a local file while sending, else the provider
/// part bytes (loaded once over the channel and cached).
class _MmsImage extends StatefulWidget {
  final int partId;
  final String localPath;
  const _MmsImage({required this.partId, required this.localPath});
  static final _cache = <int, Uint8List>{};
  @override
  State<_MmsImage> createState() => _MmsImageState();
}

class _MmsImageState extends State<_MmsImage> {
  Uint8List? bytes;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    if (widget.localPath.isEmpty && widget.partId > 0) {
      bytes = _MmsImage._cache[widget.partId];
      if (bytes == null) {
        SmsBridge.getMmsPart(widget.partId).then((b) {
          if (!mounted) return;
          setState(() {
            if (b == null || b.isEmpty) {
              failed = true;
            } else {
              bytes = b;
              if (_MmsImage._cache.length > 60) _MmsImage._cache.clear();
              _MmsImage._cache[widget.partId] = b;
            }
          });
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const w = 220.0;
    Widget placeholder(IconData icon) => Container(
          width: w,
          height: 150,
          color: Colors.black.withValues(alpha: 0.08),
          child: Icon(icon, size: 34, color: Colors.white70),
        );
    final Widget img;
    if (widget.localPath.isNotEmpty) {
      img = Image.file(io.File(widget.localPath),
          width: w,
          fit: BoxFit.cover,
          cacheWidth: 660,
          errorBuilder: (_, __, ___) =>
              placeholder(Icons.broken_image_outlined));
    } else if (bytes != null) {
      img = Image.memory(bytes!,
          width: w,
          fit: BoxFit.cover,
          cacheWidth: 660,
          errorBuilder: (_, __, ___) =>
              placeholder(Icons.broken_image_outlined));
    } else {
      img = placeholder(
          failed ? Icons.broken_image_outlined : Icons.image_outlined);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320), child: img),
    );
  }
}

/// Reports the keyboard height (view insets) without making the chat
/// depend on them: only this leaf rebuilds on each frame of the keyboard
/// animation (1.3.0-1.3.5 rebuilt every visible bubble 12+ times).
class _KeyboardHeightProbe extends StatelessWidget {
  final ValueChanged<double> onHeight;
  const _KeyboardHeightProbe({required this.onHeight});
  @override
  Widget build(BuildContext context) {
    onHeight(MediaQuery.viewInsetsOf(context).bottom);
    return const SizedBox.shrink();
  }
}

/// The last parsed history of a few recently opened chats (memory only),
/// so re-opening one slides in complete instead of filling in mid-slide.
abstract final class _ChatCache {
  static const _max = 8;
  static final _byThread = <String, List<SmsMessage>>{};
  static bool _hooked = false;

  static List<SmsMessage>? get(SmsThread th) {
    final list = _byThread.remove(th.id);
    if (list == null) return null;
    _byThread[th.id] = list; // most recent last
    return List.of(list);
  }

  static void drop(SmsThread th) => _byThread.remove(th.id);

  static void put(SmsThread th) {
    if (!_hooked) {
      // Anything moved to / restored from the trash: forget all copies.
      _hooked = true;
      store.addListener(_byThread.clear);
    }
    if (th.messages.length <= 1) return;
    _byThread.remove(th.id);
    _byThread[th.id] = List.of(th.messages);
    while (_byThread.length > _max) {
      _byThread.remove(_byThread.keys.first);
    }
  }
}
