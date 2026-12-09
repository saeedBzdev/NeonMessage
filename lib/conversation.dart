part of 'main.dart';

// ---------------------------------------------------------------------------
// Conversation: iMessage-like bubbles, honest delivery status, iOS 26 send
// bar (round glass "+", glass pill field, accent up-arrow inside it).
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
    selectedSimId = s.defaultSimId;
    _loadSims();
    _loadMessages();
    _changesSub = SmsBridge.changes.stream.listen((_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 400), _loadMessages);
    });
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    _debounce?.cancel();
    controller.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// Reads the whole conversation from the Android SMS provider.
  /// The list is reversed (newest at the bottom = offset 0), so new data
  /// never needs a post-frame jump.
  Future<void> _loadMessages() async {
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
    setState(() {
      th.messages
        ..clear()
        ..addAll(loaded)
        ..addAll(pending);
      if (th.messages.isNotEmpty && th.last.date > th.lastDate) {
        th.lastDate = th.last.date;
      }
    });
    if (th.threadId > 0) SmsBridge.markRead(th.threadId);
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
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic);
    } else {
      scroll.jumpTo(0);
    }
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
      widget.thread.lastDate = message.date;
      controller.clear();
      attachPending = false;
    });
    if (s.sendSound) {
      SystemSound.play(SystemSoundType.click);
    }
    _scrollToEnd();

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

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final t = s.t;
    final fg = Skin.fg(dark);
    final thread = widget.thread;
    final msgs = thread.messages;
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: Wallpaper(s: s)),
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                NeonHeader(
                  s: s,
                  title: thread.displayName,
                  titleWidget: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Avatar(
                          initials: thread.initials,
                          colors: thread.avatarColors,
                          size: 34,
                          person: thread.name.isEmpty),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(thread.displayName,
                                textDirection: nameDirOf(thread.displayName),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: fg,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800)),
                            if (thread.name.isNotEmpty && s.showNumberAtTop)
                              Text(thread.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textDirection: TextDirection.ltr,
                                  style: TextStyle(
                                      color: Skin.secondary(dark),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    Builder(
                      builder: (btnContext) => GlassCircleButton(
                        icon: Icons.more_horiz_rounded,
                        dark: dark,
                        intensity: s.glass,
                        tooltip: t.conversationDetails,
                        onTap: () => _detailsMenu(btnContext),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: msgs.isEmpty
                      ? emptyState(
                          Icons.chat_bubble_outline_rounded, t.noMessages, dark)
                      : ListView.builder(
                          controller: scroll,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          itemCount: msgs.length + 1,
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
                            return KeyedSubtree(
                              key: ObjectKey(m),
                              child: _bubble(m, dark, fg, t,
                                  tail: lastOfGroup, tight: prevSame),
                            );
                          },
                        ),
                ),
                _sendBar(dark, fg),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topLabel(SmsThread thread, bool dark) {
    final t = s.t;
    final first = thread.messages.first.date;
    final label = first > 0
        ? formatDate(DateTime.fromMillisecondsSinceEpoch(first), s.dateFormat,
            t.code)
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

  Widget _sendBar(bool dark, Color fg) {
    final t = s.t;
    final grey = Skin.secondary(dark);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final has = value.text.trim().isNotEmpty;
            final counter = _counter;
            final showInfo = attachPending ||
                sims.length > 1 ||
                (s.showCharCounter && has);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showInfo)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                        start: 56, end: 12, bottom: 5),
                    child: Row(
                      children: [
                        Text(attachPending ? t.mmsLabel : t.smsLabel,
                            style: TextStyle(
                                color: grey,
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
                        if (s.showCharCounter && has)
                          Text(
                              '${counter.count}/${counter.limit}'
                              '  ·  ${t.segments(counter.segments)}',
                              style: TextStyle(
                                  color: grey,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    GlassCircleButton(
                      icon: Icons.add_rounded,
                      size: 42,
                      iconSize: 24,
                      dark: dark,
                      intensity: s.glass,
                      tooltip: t.attach,
                      fill: attachPending ? s.accent : null,
                      iconColor: attachPending ? Colors.white : null,
                      onTap: () {
                        setState(() => attachPending = !attachPending);
                        if (attachPending) _toast(context, t.attachHint);
                      },
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GlassChrome(
                        dark: dark,
                        intensity: s.glass,
                        radius: 22,
                        padding:
                            const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 7),
                                child: TextField(
                                  controller: controller,
                                  maxLines: s.sendWithEnter ? 1 : 5,
                                  minLines: 1,
                                  cursorColor: s.accent,
                                  textInputAction: s.sendWithEnter
                                      ? TextInputAction.send
                                      : TextInputAction.newline,
                                  style: TextStyle(color: fg, fontSize: 16),
                                  decoration: InputDecoration(
                                    hintText: t.messageHint,
                                    hintStyle:
                                        TextStyle(color: grey, fontSize: 16),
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
                            Semantics(
                              button: true,
                              enabled: has,
                              label: t.send,
                              child: GestureDetector(
                                onTap: has ? _send : null,
                                child: AnimatedScale(
                                  scale: has ? 1 : 0.86,
                                  duration: const Duration(milliseconds: 180),
                                  curve: Curves.easeOutBack,
                                  child: AnimatedContainer(
                                    duration:
                                        const Duration(milliseconds: 180),
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: has
                                          ? (Skin.neon ? null : s.accent)
                                          : grey.withValues(alpha: 0.35),
                                      gradient: has ? Skin.mineGradient() : null,
                                    ),
                                    child: const Icon(
                                        Icons.arrow_upward_rounded,
                                        color: Colors.white,
                                        size: 20),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ---- Menus ----

  void _detailsMenu(BuildContext btnContext) {
    final t = s.t;
    final thread = widget.thread;
    final locked = s.lockedThreadIds.contains(thread.id);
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
        icon: thread.archived
            ? Icons.unarchive_outlined
            : Icons.archive_outlined,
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
          if (!locked && !await SettingsBridge.hasPin(thread.id)) {
            if (!mounted) return;
            final pin = await showSetPinDialog(context, s);
            if (pin == null) return;
            await SettingsBridge.setPin(thread.id, pin);
          }
          s.toggleThreadLocked(thread.id);
          if (mounted) setState(() {});
        },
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
    showGlassMenu(context, s, items: [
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
          await SmsBridge.deleteSms(thread.address, m.text);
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
      {required bool tail, required bool tight}) {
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
    final meta = m.mine
        ? '${m.isMms ? t.mmsLabel : t.smsLabel} · ${m.time} · '
            '${_statusText(m, t)}'
        : '${m.isMms ? t.mmsLabel : t.smsLabel} · ${m.time}';
    return Padding(
      padding: EdgeInsets.only(top: tight ? 2 : 10),
      child: Align(
        alignment: m.mine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.76),
          child: GestureDetector(
            onLongPress: () => _messageMenu(m),
            child: Container(
              padding: pad,
              decoration: deco,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SmartText(
                    text: m.text,
                    style: TextStyle(color: color, fontSize: 16, height: 1.4),
                    highlight: filledMine || s.bubbleStyle == 3
                        ? Colors.white
                        : (Skin.neon ? Skin.neonCyan : s.accent),
                    t: t,
                  ),
                  const SizedBox(height: 2),
                  Text(meta,
                      style: TextStyle(
                          color: m.status == DeliveryStatus.failed
                              ? const Color(0xFFFF9F0A)
                              : color.withValues(alpha: 0.65),
                          fontSize: 10.5,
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
