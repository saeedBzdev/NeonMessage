part of 'main.dart';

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
      body: GlassScope(
          child: Stack(
        children: [
          Positioned.fill(child: Wallpaper(s: s)),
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
                        color: fg, fontSize: 20, fontWeight: FontWeight.w800)),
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
                              : fg.withValues(alpha: 0.12),
                          border: Border.all(color: fg.withValues(alpha: 0.25)),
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
                          '1',
                          '2',
                          '3',
                          '4',
                          '5',
                          '6',
                          '7',
                          '8',
                          '9',
                          '',
                          '0',
                          '⌫'
                        ])
                          d.isEmpty
                              ? const SizedBox.shrink()
                              : GestureDetector(
                                  onTap: () {
                                    if (d == '⌫') {
                                      setState(() {
                                        if (pin.isNotEmpty) {
                                          pin =
                                              pin.substring(0, pin.length - 1);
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
      )),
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
            fillColor: dark ? const Color(0xFF2C2C2E) : const Color(0xFFF2F2F7),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none),
          );
      return AlertDialog(
        backgroundColor: dark ? const Color(0xFF1C1C1E) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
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
// Shared row card for contact-like lists (contacts, new message, blocked).
// Solid card, no blur — it scrolls.
// ---------------------------------------------------------------------------

Widget contactCard({
  required bool dark,
  required Widget leading,
  required String title,
  String? subtitle,
  Color? subtitleColor,
  Widget? trailing,
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  Key? key,
}) {
  final radius = BorderRadius.circular(20);
  return Builder(
    key: key,
    builder: (context) => RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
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
              onTap: onTap,
              onLongPress: onLongPress,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title,
                              textDirection: nameDirOf(title),
                              textAlign: layoutStart(context),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: Skin.fg(dark),
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700)),
                          if (subtitle != null && subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(subtitle,
                                textDirection: nameDirOf(subtitle),
                                textAlign: layoutStart(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color:
                                        subtitleColor ?? Skin.secondary(dark),
                                    fontSize: 13.5)),
                          ],
                        ],
                      ),
                    ),
                    if (trailing != null) trailing,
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

/// Fixed glass search / input pill under a page header.
Widget glassField({
  required AppSettings s,
  required bool dark,
  required String hint,
  required ValueChanged<String> onChanged,
  TextEditingController? controller,
  Widget? prefix,
  bool autofocus = false,
  TextInputType? keyboardType,
  ValueChanged<String>? onSubmitted,
}) {
  final grey = Skin.secondary(dark);
  return Padding(
    padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
    child: SizedBox(
      height: 44,
      child: GlassChrome(
        dark: dark,
        intensity: s.glass,
        padding: const EdgeInsetsDirectional.only(start: 14, end: 14),
        child: Row(
          children: [
            prefix ?? Icon(Icons.search_rounded, size: 20, color: grey),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: autofocus,
                keyboardType: keyboardType,
                cursorColor: s.accent,
                style: TextStyle(color: Skin.fg(dark), fontSize: 15.5),
                decoration: InputDecoration(
                  hintText: hint,
                  hintStyle: TextStyle(color: grey, fontSize: 15.5),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
                onChanged: onChanged,
                onSubmitted: onSubmitted,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Contacts (reached from the home filter popup)
// ---------------------------------------------------------------------------

class ContactsPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  const ContactsPage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts});
  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String query = '';

  AppSettings get s => widget.settings;

  SmsThread _threadOf(SmsContact contact) {
    final thread = threadFor(widget.threads,
        name: contact.name,
        address: contact.number,
        initials: contact.initials,
        colors: contact.avatarColors);
    s.applyFlags(thread);
    return thread;
  }

  Future<void> _openContact(SmsContact contact) async {
    await openConversation(context, s, _threadOf(contact));
    if (mounted) setState(() {});
  }

  void _menu(SmsContact contact) {
    final t = s.t;
    final thread = _threadOf(contact);
    final locked = s.lockedThreadIds.contains(thread.id);
    final blocked = s.blockedAddresses.contains(contact.number);
    showGlassMenu(context, s, title: contact.name, items: [
      GlassMenuItem(
        icon: Icons.copy_rounded,
        label: t.copyNumber,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: contact.number));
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
          s.toggleBlocked(contact.number);
          setState(() {});
        },
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final t = s.t;
    return NeonPage(
      s: s,
      title: t.contacts,
      builder: (context, dark) {
        final q = query.trim().toLowerCase();
        final visible = widget.contacts
            .where((c) =>
                q.isEmpty ||
                c.name.toLowerCase().contains(q) ||
                c.number.contains(q))
            .toList();
        return Column(
          children: [
            glassField(
                s: s,
                dark: dark,
                hint: t.searchContacts,
                onChanged: (v) => setState(() => query = v)),
            Expanded(
              child: visible.isEmpty
                  ? emptyState(Icons.people_outline_rounded, t.noContacts, dark)
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.only(
                          top: 2,
                          bottom: 24 + MediaQuery.paddingOf(context).bottom),
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final contact = visible[i];
                        final blocked =
                            s.blockedAddresses.contains(contact.number);
                        return contactCard(
                          key: ValueKey('c${contact.number}|$i'),
                          dark: dark,
                          leading: Avatar(
                              initials: contact.initials,
                              colors: contact.avatarColors,
                              size: 44),
                          title: contact.name,
                          subtitle: blocked
                              ? '${contact.number} · ${t.block}'
                              : contact.number,
                          subtitleColor: blocked ? Skin.destructive : null,
                          trailing: Icon(Icons.chat_bubble_outline_rounded,
                              size: 20, color: s.accent),
                          onTap: () => _openContact(contact),
                          onLongPress: () => _menu(contact),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// New message: recipient field + contact picker
// ---------------------------------------------------------------------------

class NewMessagePage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;
  const NewMessagePage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts,
      this.initialBody = ''});
  final String initialBody;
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

  Future<void> _open(
      String name, String address, String initials, List<Color> colors) async {
    final thread = threadFor(widget.threads,
        name: name, address: address, initials: initials, colors: colors);
    s.applyFlags(thread);
    await openConversation(context, s, thread, initialText: widget.initialBody);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = s.t;
    return NeonPage(
      s: s,
      title: t.newMessage,
      builder: (context, dark) {
        final q = recipient.text.trim();
        final ql = q.toLowerCase();
        final visible = widget.contacts
            .where((c) =>
                ql.isEmpty ||
                c.name.toLowerCase().contains(ql) ||
                c.number.contains(q))
            .toList();
        final numberColors = [s.accent, const Color(0xFFBF5AF2)];
        return Column(
          children: [
            glassField(
              s: s,
              dark: dark,
              controller: recipient,
              autofocus: true,
              keyboardType: TextInputType.phone,
              hint: t.recipientHint,
              prefix: Text(t.to,
                  style: TextStyle(
                      color: Skin.secondary(dark),
                      fontSize: 15,
                      fontWeight: FontWeight.w700)),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (_looksLikeNumber) _open('', q, q[0], numberColors);
              },
            ),
            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.only(
                    top: 2, bottom: 24 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (_looksLikeNumber)
                    contactCard(
                      dark: dark,
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                            color: s.accent, shape: BoxShape.circle),
                        child: const Icon(Icons.arrow_upward_rounded,
                            color: Colors.white, size: 22),
                      ),
                      title: t.sendTo(q),
                      onTap: () => _open('', q, q[0], numberColors),
                    ),
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(24, 6, 24, 8),
                    child: Text(t.allContacts,
                        style: TextStyle(
                            color: Skin.secondary(dark),
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: emptyState(
                          Icons.people_outline_rounded, t.noContacts, dark),
                    ),
                  for (var i = 0; i < visible.length; i++)
                    contactCard(
                      key: ValueKey('n${visible[i].number}|$i'),
                      dark: dark,
                      leading: Avatar(
                          initials: visible[i].initials,
                          colors: visible[i].avatarColors,
                          size: 44),
                      title: visible[i].name,
                      subtitle: visible[i].number,
                      onTap: () => _open(visible[i].name, visible[i].number,
                          visible[i].initials, visible[i].avatarColors),
                    ),
                ],
              ),
            ),
          ],
        );
      },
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
  final granted =
      await showGlassSheet<bool>(context, builder: (sheetContext, dark) {
    final fg = Skin.fg(dark);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GlassIcon(icon: icon, colors: colors, size: 64, glow: 1.2),
          const SizedBox(height: 14),
          Text(t.permTitle,
              style: TextStyle(
                  color: fg, fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text(name == 'default_sms' ? t.defaultSmsHint : t.permBody(label),
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: fg.withValues(alpha: 0.72),
                  fontSize: 14.5,
                  height: 1.6)),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: s.accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999)),
              ),
              onPressed: () async {
                final ok = name == 'default_sms'
                    ? await SmsBridge.requestDefaultSmsApp()
                    : await PermissionBridge.request(name);
                if (sheetContext.mounted) Navigator.of(sheetContext).pop(ok);
              },
              child: Text(name == 'default_sms' ? t.setAsDefault : t.allow,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(height: 6),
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
    );
  });
  if (context.mounted && granted != null) {
    _toast(context, granted ? t.permGrantedToast : t.permDeniedToast);
  }
}

// ---------------------------------------------------------------------------
// Trash: restore or permanently delete deleted messages.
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
    final t = s.t;
    return NeonPage(
      s: s,
      title: t.trash,
      actions: (context, dark) => [
        if (store.trash.isNotEmpty)
          GlassCircleButton(
            icon: Icons.delete_sweep_outlined,
            dark: dark,
            intensity: s.glass,
            iconColor: Skin.destructive,
            tooltip: t.emptyTrash,
            onTap: () async {
              final ok = await showGlassConfirm(context, s,
                  title: t.emptyTrash, body: t.permanentDeleteConfirm);
              if (ok && mounted) {
                store.clear();
                setState(() {});
              }
            },
          ),
      ],
      builder: (context, dark) {
        if (store.trash.isEmpty) {
          return emptyState(Icons.delete_outline_rounded, t.trashEmpty, dark);
        }
        final fg = Skin.fg(dark);
        return ListView.builder(
          padding: EdgeInsets.only(
              top: 6, bottom: 24 + MediaQuery.paddingOf(context).bottom),
          itemCount: store.trash.length,
          itemBuilder: (context, i) {
            final item = store.trash[i];
            return RepaintBoundary(
              key: ObjectKey(item),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Glass(
                  dark: dark,
                  radius: 20,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.name.isNotEmpty ? item.name : item.address,
                          style: TextStyle(
                              color: fg,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      Text(item.text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: Skin.secondary(dark),
                              fontSize: 14,
                              height: 1.45)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: s.accent,
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999)),
                            ),
                            onPressed: () => _restore(item),
                            icon: const Icon(Icons.restore_rounded, size: 17),
                            label: Text(t.restore),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Skin.destructive,
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999)),
                            ),
                            onPressed: () async {
                              final ok = await showGlassConfirm(context, s,
                                  title: t.deleteForever,
                                  body: t.permanentDeleteConfirm);
                              if (ok && mounted) {
                                SmsBridge.deleteSms(item.address, item.text);
                                store.remove(item);
                                setState(() {});
                              }
                            },
                            icon: const Icon(Icons.delete_forever_outlined,
                                size: 17),
                            label: Text(t.deleteForever),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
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
    final t = s.t;
    return NeonPage(
      s: s,
      title: t.blockedContacts,
      builder: (context, dark) {
        final blocked = s.blockedAddresses.toList()..sort();
        if (blocked.isEmpty) {
          return emptyState(Icons.block_rounded, t.noBlocked, dark);
        }
        return ListView.builder(
          padding: EdgeInsets.only(
              top: 6, bottom: 24 + MediaQuery.paddingOf(context).bottom),
          itemCount: blocked.length,
          itemBuilder: (context, i) {
            final address = blocked[i];
            return contactCard(
              key: ValueKey('b$address'),
              dark: dark,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Skin.destructive.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.block_rounded,
                    color: Skin.destructive, size: 20),
              ),
              title: _nameFor(address),
              subtitle: address,
              trailing: TextButton(
                onPressed: () {
                  s.toggleBlocked(address);
                  setState(() {});
                },
                child: Text(t.unblock,
                    style: TextStyle(
                        color: s.accent, fontWeight: FontWeight.w700)),
              ),
            );
          },
        );
      },
    );
  }
}
