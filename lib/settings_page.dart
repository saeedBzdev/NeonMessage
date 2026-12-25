part of 'main.dart';

// ---------------------------------------------------------------------------
// Settings: a pushed page (glass back button) with iOS-style groups; each
// category opens its own pushed sub-page. Everything persists through
// AppSettings._set -> SettingsBridge (Kotlin SharedPreferences).
// ---------------------------------------------------------------------------

class SettingsPage extends StatefulWidget {
  final AppSettings settings;
  final List<SmsThread> threads;
  final List<SmsContact> contacts;

  /// root | display | notifications | sending | messaging | security |
  /// permissions | backup | about
  final String section;
  const SettingsPage(
      {super.key,
      required this.settings,
      required this.threads,
      required this.contacts,
      this.section = 'root'});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage>
    with WidgetsBindingObserver {
  final permState = <String, bool>{};
  bool isDefaultSms = false;
  bool _permsLoaded = false; // avoids a "not default" flash on open

  /// Running version, read from the APK at runtime ("1.3.5").
  String _version = '';
  int _versionCode = 0;

  // Backup / restore progress (null = idle).
  String? _backupPhase;
  int _backupDone = 0;
  int _backupTotal = 0;
  StreamSubscription<({String phase, int done, int total})>? _backupSub;

  AppSettings get s => widget.settings;

  static const _permNames = [
    'sms_read',
    'sms_send',
    'sms_receive',
    'contacts',
    'notifications',
  ];

  bool get _tracksPerms =>
      widget.section == 'root' || widget.section == 'permissions';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_tracksPerms) _refreshPerms();
    if (widget.section == 'root' || widget.section == 'about') {
      SmsBridge.appInfo().then((info) {
        if (!mounted || info == null) return;
        setState(() {
          _version = '${info['versionName'] ?? ''}';
          _versionCode = (info['versionCode'] as num?)?.toInt() ?? 0;
        });
      });
    }
    _backupSub = SmsBridge.backupProgress.stream.listen((p) {
      if (!mounted || _backupPhase == null) return;
      setState(() {
        _backupPhase = p.phase;
        _backupDone = p.done;
        _backupTotal = p.total;
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _backupSub?.cancel();
    super.dispose();
  }

  /// Re-query on resume: the role dialog / system settings may have made
  /// Neon Message the default SMS app while we were in the background.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _tracksPerms) {
      _refreshPerms();
      // Some MIUI builds publish the new default a moment later.
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted) _refreshPerms();
      });
    }
  }

  Future<void> _refreshPerms() async {
    final was = _permsLoaded ? isDefaultSms : null;
    final now = await SmsBridge.isDefaultSmsApp();
    for (final name in _permNames) {
      permState[name] = await PermissionBridge.check(name);
    }
    if (!mounted) return;
    setState(() {
      isDefaultSms = now;
      _permsLoaded = true;
    });
    if (was == false && now) _toast(context, s.t.defaultSmsNowSet);
  }

  Future<void> _requestDefault() async {
    final wasDefault = isDefaultSms;
    final ok = await SmsBridge.requestDefaultSmsApp();
    if (!mounted) return;
    if (ok && !wasDefault) {
      setState(() => isDefaultSms = true);
      _toast(context, s.t.defaultSmsNowSet);
    }
    await _refreshPerms(); // status card reflects the real role state
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (mounted) await _refreshPerms();
  }

  String _title(String section) {
    final t = s.t;
    return switch (section) {
      'display' => t.display,
      'notifications' => t.notifications,
      'sending' => t.sendingSettings,
      'messaging' => t.messaging,
      'security' => t.security,
      'permissions' => t.permissions,
      'about' => t.about,
      'backup' => t.backup,
      'folders' => t.folders,
      _ => t.settings,
    };
  }

  void _push(String section) {
    Navigator.of(context)
        .push(NeonPageRoute(
            builder: (_) => SettingsPage(
                settings: s,
                threads: widget.threads,
                contacts: widget.contacts,
                section: section)))
        .then((_) {
      // Visible again: the role may have changed on the sub-page.
      if (mounted && _tracksPerms) _refreshPerms();
    });
  }

  @override
  Widget build(BuildContext context) {
    return NeonPage(
      s: s,
      title: _title(widget.section),
      builder: (context, dark) {
        final fg = Skin.fg(dark);
        final children = switch (widget.section) {
          'display' => _display(dark, fg),
          'notifications' => _notifications(dark, fg),
          'sending' => _sending(dark, fg),
          'messaging' => _messaging(dark, fg),
          'security' => _security(dark, fg),
          'permissions' => _permissions(dark, fg),
          'about' => _about(dark, fg),
          'backup' => _backup(dark, fg),
          'folders' => _foldersSection(dark, fg),
          _ => _root(dark, fg),
        };
        return ListView(
          padding: EdgeInsets.fromLTRB(
              14, 6, 14, 28 + MediaQuery.paddingOf(context).bottom),
          children: children,
        );
      },
    );
  }

  // ---- Root ----

  List<Widget> _root(bool dark, Color fg) {
    final t = s.t;
    return [
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GlassIcon(
                    icon: Icons.sms_rounded,
                    colors: [s.accent, const Color(0xFFBF5AF2)],
                    size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.appName,
                          style: TextStyle(
                              color: fg,
                              fontSize: 17,
                              fontWeight: FontWeight.w800)),
                      if (_permsLoaded)
                      Text(isDefaultSms ? t.defaultSmsOn : t.defaultSmsOff,
                          style: TextStyle(
                              color: isDefaultSms
                                  ? const Color(0xFF30D158)
                                  : Skin.secondary(dark),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.4)),
                    ],
                  ),
                ),
              ],
            ),
            if (_permsLoaded && !isDefaultSms) ...[
              const SizedBox(height: 10),
              Text(t.defaultSmsHint,
                  style: TextStyle(
                      color: Skin.secondary(dark), fontSize: 13, height: 1.5)),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: s.accent,
                    padding: const EdgeInsets.symmetric(vertical: 13),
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
      _group(null, dark, [
        _navRow(Icons.palette_rounded, t.display, fg, dark, GlassPalette.pink,
            'display',
            value: _skinName(s.skin)),
        _divider(dark),
        _row(Icons.language_rounded, t.language, fg, dark,
            colors: GlassPalette.cyan,
            trailing: _value(_languageName(s.language), dark, chevron: true),
            onTap: _pickLanguage),
      ]),
      const SizedBox(height: 16),
      _group(null, dark, [
        _navRow(Icons.notifications_rounded, t.notifications, fg, dark,
            GlassPalette.red, 'notifications'),
        _divider(dark),
        _navRow(Icons.send_rounded, t.sendingSettings, fg, dark,
            GlassPalette.violet, 'sending'),
        _divider(dark),
        _navRow(Icons.sms_rounded, t.messaging, fg, dark, GlassPalette.green,
            'messaging'),
        _divider(dark),
        _navRow(Icons.folder_special_rounded, t.folders, fg, dark,
            GlassPalette.amber, 'folders'),
      ]),
      const SizedBox(height: 16),
      _group(null, dark, [
        _navRow(Icons.lock_rounded, t.security, fg, dark, GlassPalette.indigo,
            'security',
            value: s.appLock ? t.on : null),
        _divider(dark),
        _navRow(Icons.verified_user_rounded, t.permissions, fg, dark,
            GlassPalette.teal, 'permissions'),
        _divider(dark),
        _navRow(Icons.settings_backup_restore_rounded, t.backup, fg, dark,
            GlassPalette.amber, 'backup'),
      ]),
      const SizedBox(height: 16),
      _group(null, dark, [
        _navRow(Icons.info_rounded, t.about, fg, dark, GlassPalette.slate,
            'about',
            value: _version.isEmpty ? null : _version),
      ]),
    ];
  }

  // ---- Display: skin, wallpaper, theme, accent, personalization ----

  String _skinName(int i) {
    final t = s.t;
    return switch (i) {
      1 => t.skinMinimal,
      2 => t.skinNeon,
      _ => t.skinLiquid,
    };
  }

  String _wallpaperName(String id) {
    final t = s.t;
    return switch (id) {
      'white' => t.wpWhite,
      'grey' => t.wpGrey,
      'dark' => t.wpDark,
      'aurora' => t.wpAurora,
      'custom' => t.wpGallery,
      _ => t.wpIos26,
    };
  }

  Future<void> _pickWallpaperImage() async {
    final path = await SettingsBridge.pickWallpaper();
    if (!mounted) return;
    if (path == null) return;
    // Evict a cached image at the same path so a re-pick shows up at once.
    PaintingBinding.instance.imageCache.clear();
    s.setCustomWallpaper(path);
  }

  Widget _appIconTile(String id, bool dark, Color fg) {
    final t = s.t;
    final selected = s.appIcon == id;
    final name = switch (id) {
      'purple' => t.appIconPurple,
      'dark' => t.appIconDark,
      'green' => t.appIconGreen,
      _ => t.appIconBlue,
    };
    return GestureDetector(
      onTap: () async {
        if (selected) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        final ok = await s.setAppIcon(id);
        messenger
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(ok ? t.appIconHint : t.appIconFailed),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(milliseconds: 2600),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18)),
            margin: const EdgeInsets.fromLTRB(24, 0, 24, 96),
          ));
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(19),
                  border: Border.all(
                      color: selected ? s.accent : Colors.transparent,
                      width: 2.2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(15),
                  child: Image.asset('assets/icons/icon_$id.png',
                      width: 56, height: 56, cacheWidth: 144,
                      filterQuality: FilterQuality.medium),
                ),
              ),
              if (selected)
                PositionedDirectional(
                  end: -4,
                  bottom: -4,
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      color: s.accent,
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: dark ? Colors.black : Colors.white,
                          width: 2),
                    ),
                    child: const Icon(Icons.check_rounded,
                        size: 14, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(name,
              style: TextStyle(
                  color: fg.withValues(alpha: selected ? 0.95 : 0.6),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  List<Widget> _display(bool dark, Color fg) {
    final t = s.t;
    final iconNames = [
      t.iconTheme1, t.iconTheme2, t.iconTheme3, t.iconTheme4, t.iconTheme5
    ];
    final forced = s.effectiveThemeMode != s.themeMode;
    return [
      // Skins
      _header(t.skin, dark),
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: _skinTile(i, dark)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 18),

      // Wallpaper
      _header(t.wallpaper, dark),
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: SizedBox(
          height: 126,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final id in AppSettings.wallpapers)
                _wallpaperTile(
                    id, _wallpaperName(id), dark, s.wallpaper == id,
                    () => s.setWallpaper(id)),
              _wallpaperTile('custom', t.wpGallery, dark,
                  s.wallpaper == 'custom', _pickWallpaperImage),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),

      _group(t.appearance, dark, [
        _segRow(
          Icons.brightness_6_rounded,
          t.theme,
          fg,
          dark,
          GlassPalette.indigo,
          labels: [t.themeLight, t.themeDark, t.themeSystem],
          selected: switch (s.themeMode) {
            ThemeMode.light => 0,
            ThemeMode.dark => 1,
            ThemeMode.system => 2,
          },
          onChanged: (i) => s.setTheme(switch (i) {
            0 => ThemeMode.light,
            1 => ThemeMode.dark,
            _ => ThemeMode.system,
          }),
          hint: forced ? t.themeForcedHint : null,
        ),
        _divider(dark),
        _wrapRow(Icons.color_lens_rounded, t.accentColor, fg, dark,
            GlassPalette.pink, [
          for (var i = 0; i < AppSettings.accents.length; i++)
            _swatch(AppSettings.accents[i], s.accentIndex == i,
                () => s.setAccent(i)),
        ]),
        if (!Skin.minimal) ...[
          _divider(dark),
          _sliderRow(Icons.blur_on_rounded, t.glassIntensity, fg, dark,
              GlassPalette.violet, s.glass, 0, 1, s.setGlass,
              '${(s.glass * 100).round()}%'),
        ],
        _divider(dark),
        _sliderRow(Icons.crop_square_rounded, t.cardRadius, fg, dark,
            GlassPalette.indigo, s.cardRadius, 0, 32,
            (v) => s.setCardRadius(v.roundToDouble()),
            '${s.cardRadius.round()}'),
      ]),
      const SizedBox(height: 16),

      _group(t.bubbles, dark, [
        _segRow(Icons.chat_bubble_rounded, t.bubbleStyle, fg, dark,
            GlassPalette.blue,
            labels: [t.bubbleIos, t.bubbleSolid, t.bubbleOutline, t.bubbleGradient],
            selected: s.bubbleStyle.clamp(0, 3),
            onChanged: s.setBubbleStyle),
        _divider(dark),
        _switchRow(Icons.turned_in_rounded, t.bubbleTail, fg, dark,
            s.bubbleTail, s.setBubbleTail, GlassPalette.pink),
        _divider(dark),
        _sliderRow(Icons.rounded_corner_rounded, t.bubbleRadius, fg, dark,
            GlassPalette.pink, s.bubbleRadius, 8, 32, s.setBubbleRadius,
            '${s.bubbleRadius.round()}'),
        _divider(dark),
        _wrapRow(Icons.format_color_text_rounded, t.textColor, fg, dark,
            GlassPalette.red, [
          GestureDetector(
            onTap: () => s.setTextColorIndex(-1),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Skin.cardFill(dark),
                border: Border.all(
                    color: s.textColorIndex < 0
                        ? s.accent
                        : Skin.hairline(dark),
                    width: 2),
              ),
              child: Icon(Icons.auto_awesome_rounded, size: 14, color: fg),
            ),
          ),
          for (var i = 0; i < AppSettings.textColors.length; i++)
            _swatch(AppSettings.textColors[i], s.textColorIndex == i,
                () => s.setTextColorIndex(i)),
        ]),
        _divider(dark),
        _segRow(Icons.phone_rounded, t.showNumber, fg, dark, GlassPalette.green,
            labels: [t.showNumberTop, t.showNumberInText],
            selected: s.showNumberAtTop ? 0 : 1,
            onChanged: (i) => s.setShowNumberAtTop(i == 0)),
      ]),
      const SizedBox(height: 16),

      _header(t.appIcon, dark),
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                for (final id in AppSettings.appIcons)
                  _appIconTile(id, dark, fg),
              ],
            ),
            const SizedBox(height: 10),
            Text(t.appIconHint,
                style: TextStyle(
                    color: fg.withValues(alpha: 0.55), fontSize: 11.5)),
          ],
        ),
      ),
      const SizedBox(height: 18),

      _group(t.personalization, dark, [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _iconChip(Icons.apps_rounded, GlassPalette.violet),
                  const SizedBox(width: 12),
                  Text(t.iconTheme,
                      style: TextStyle(
                          color: fg,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 5; i++)
                    GestureDetector(
                      onTap: () => s.setIconTheme(i),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: s.iconTheme == i
                                      ? s.accent
                                      : Colors.transparent,
                                  width: 2),
                            ),
                            child: GlassIcon(
                              icon: Icons.sms_rounded,
                              colors: GlassPalette.blue,
                              size: 40,
                              themeOverride: i,
                            ),
                          ),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: 54,
                            child: Text(iconNames[i],
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: fg.withValues(
                                        alpha: s.iconTheme == i ? 0.95 : 0.55),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        _divider(dark),
        _sliderRow(Icons.photo_size_select_small_rounded, t.iconSize, fg, dark,
            GlassPalette.teal, s.iconScale, 0.8, 1.3, s.setIconScale,
            '${(s.iconScale * 100).round()}%'),
        _divider(dark),
        _row(Icons.font_download_rounded, t.font, fg, dark,
            colors: GlassPalette.indigo,
            trailing: _value(
                s.fontFamily == 'custom'
                    ? (s.customFontName.isEmpty
                        ? t.customFont
                        : s.customFontName)
                    : _fontName(s.fontFamily),
                dark,
                chevron: true),
            onTap: _pickFont),
        _divider(dark),
        _sliderRow(Icons.format_size_rounded, t.fontSize, fg, dark,
            GlassPalette.blue, s.fontScale, 0.85, 1.35, s.setFontScale,
            '${(s.fontScale * 100).round()}%'),
        _divider(dark),
        _segRow(Icons.calendar_month_rounded, t.dateFormat, fg, dark,
            GlassPalette.orange,
            labels: [t.dateSolar, t.dateLunar, t.dateGregorian],
            selected: switch (s.dateFormat) {
              'solar' => 0,
              'lunar' => 1,
              _ => 2,
            },
            onChanged: (i) => s.setDateFormat(
                switch (i) { 0 => 'solar', 1 => 'lunar', _ => 'gregorian' }),
            hint: formatDate(DateTime.now(), s.dateFormat, t.code)),
      ]),
    ];
  }

  Widget _skinTile(int i, bool dark) {
    final selected = s.skin == i;
    // Hard-coded mini previews (Skin.* reflects only the current skin).
    final bg = switch (i) {
      1 => const Color(0xFFF2F2F7),
      2 => const Color(0xFF0B0E24),
      _ => const Color(0xFFDCEBFA),
    };
    final card = switch (i) {
      1 => Colors.white,
      2 => const Color(0xFF1D2142),
      _ => Colors.white.withValues(alpha: 0.8),
    };
    final mine = switch (i) {
      1 => AppSettings.accents[AppSettings.skinAccents[1]],
      2 => Skin.neonMagenta,
      _ => AppSettings.accents[AppSettings.skinAccents[0]],
    };
    final line = i == 2 ? Skin.neonCyan.withValues(alpha: 0.5) : const Color(0x22000000);
    Widget bar(double w, Color c) => Container(
        width: w,
        height: 6,
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)));
    return GestureDetector(
      onTap: () => s.setSkin(i),
      child: Column(
        children: [
          AnimatedContainer(
            duration: NeonMotion.small,
            curve: Curves.ease,
            height: 96,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: bg,
              gradient: i == 0
                  ? const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFFDCEBFA), Color(0xFFE2F3EA)])
                  : null,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: selected ? s.accent : Skin.hairline(dark),
                  width: selected ? 2.4 : 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: card,
                    borderRadius: BorderRadius.circular(8),
                    border: i == 2
                        ? Border.all(color: Skin.neonCyan.withValues(alpha: 0.35))
                        : null,
                  ),
                  child: Row(
                    children: [
                      Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                              color: line, shape: BoxShape.circle)),
                      const SizedBox(width: 5),
                      Expanded(child: bar(30, line)),
                    ],
                  ),
                ),
                const Spacer(),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
                    width: 40,
                    height: 16,
                    decoration: BoxDecoration(
                      color: i == 2 ? null : mine,
                      gradient: i == 2
                          ? const LinearGradient(
                              colors: [Skin.neonCyan, Skin.neonMagenta])
                          : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    width: 34,
                    height: 16,
                    decoration: BoxDecoration(
                      color: i == 2
                          ? const Color(0xFF1D2142)
                          : const Color(0xFFE9E9EB),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(_skinName(i),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: selected ? s.accent : Skin.fg(dark),
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _wallpaperTile(String id, String label, bool dark, bool selected,
      VoidCallback onTap) {
    final preview = id == 'custom'
        ? (s.wallpaperPath.isNotEmpty
            ? Image.file(io.File(s.wallpaperPath),
                fit: BoxFit.cover,
                cacheWidth: 160,
                gaplessPlayback: true,
                errorBuilder: (_, __, ___) => const SizedBox.shrink())
            : const SizedBox.shrink())
        : Wallpaper.preset(
            id,
            switch (id) {
              'dark' => true,
              'white' || 'grey' => Skin.neon,
              _ => dark,
            },
            accent: s.accent);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 10),
      child: GestureDetector(
        onTap: onTap,
        child: Column(
          children: [
            Container(
              width: 62,
              height: 100,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: selected ? s.accent : Skin.hairline(dark),
                    width: selected ? 2.4 : 1),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (id == 'custom') ColoredBox(color: Skin.cardFill(dark)),
                    preview,
                    if (id == 'custom')
                      Center(
                        child: Icon(Icons.photo_library_outlined,
                            color: s.wallpaperPath.isNotEmpty
                                ? Colors.white
                                : Skin.secondary(dark),
                            shadows: s.wallpaperPath.isNotEmpty
                                ? const [
                                    Shadow(color: Colors.black54, blurRadius: 6)
                                  ]
                                : null),
                      ),
                    if (selected)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                                color: s.accent, shape: BoxShape.circle),
                            child: const Icon(Icons.check_rounded,
                                size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: 66,
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: selected ? s.accent : Skin.secondary(dark),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _swatch(Color color, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: NeonMotion.small,
            curve: Curves.ease,
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
              color: selected ? s.accent : const Color(0x22000000),
              width: selected ? 2.6 : 1),
        ),
        child: selected
            ? Icon(Icons.check_rounded,
                color: color.computeLuminance() > 0.6
                    ? Colors.black
                    : Colors.white,
                size: 16)
            : null,
      ),
    );
  }

  String _fontName(String family) {
    for (final f in AppSettings.readyFonts) {
      if (f.$1 == family) return f.$2;
    }
    return family;
  }

  // ---- Other sections ----

  List<Widget> _notifications(bool dark, Color fg) {
    final t = s.t;
    return [
      _group(null, dark, [
        _switchRow(Icons.notifications_rounded, t.notifMessages, fg, dark,
            s.notifMessages, s.setNotifMessages, GlassPalette.red),
        _divider(dark),
        _switchRow(Icons.volume_up_rounded, t.notifSound, fg, dark,
            s.notifSound, s.setNotifSound, GlassPalette.orange),
        _divider(dark),
        _row(Icons.send_rounded, t.sendSound, fg, dark,
            colors: GlassPalette.teal,
            trailing: _value(t.soundName(s.sendSoundName), dark, chevron: true),
            onTap: _pickSendSound),
        _divider(dark),
        _switchRow(Icons.vibration_rounded, t.notifVibrate, fg, dark,
            s.notifVibrate, s.setNotifVibrate, GlassPalette.violet),
        _divider(dark),
        _segRow(Icons.lock_rounded, t.lockScreen, fg, dark, GlassPalette.slate,
            labels: [t.lockShowAll, t.lockSenderOnly, t.lockHidden],
            selected: s.lockScreenMode.clamp(0, 2),
            onChanged: s.setLockScreenMode),
      ]),
    ];
  }

  List<Widget> _sending(bool dark, Color fg) {
    final t = s.t;
    return [
      _group(null, dark, [
        _switchRow(Icons.keyboard_return_rounded, t.sendWithEnter, fg, dark,
            s.sendWithEnter, s.setSendWithEnter, GlassPalette.teal),
        _divider(dark),
        _switchRow(Icons.fact_check_rounded, t.deliveryReports, fg, dark,
            s.deliveryReports, s.setDeliveryReports, GlassPalette.green),
        _divider(dark),
        _switchRow(Icons.pin_rounded, t.charCounter, fg, dark,
            s.showCharCounter, s.setShowCharCounter, GlassPalette.blue),
        _divider(dark),
        _switchRow(Icons.text_fields_rounded, t.stripDiacritics, fg, dark,
            s.stripDiacritics, s.setStripDiacritics, GlassPalette.violet),
        _divider(dark),
        _switchRow(Icons.photo_size_select_large_rounded, t.longAsMms, fg,
            dark, s.longAsMms, s.setLongAsMms, GlassPalette.pink),
        _divider(dark),
        _switchRow(Icons.group_rounded, t.groupAsMms, fg, dark, s.groupAsMms,
            s.setGroupAsMms, GlassPalette.indigo),
        _divider(dark),
        _row(Icons.sim_card_rounded, t.simCard, fg, dark,
            colors: GlassPalette.green,
            trailing: _value(
                s.defaultSimId < 0 ? t.defaultSim : 'SIM ${s.defaultSimId}',
                dark,
                chevron: true),
            onTap: _pickDefaultSim),
      ]),
    ];
  }

  List<Widget> _messaging(bool dark, Color fg) {
    final t = s.t;
    return [
      _group(null, dark, [
        _switchRow(Icons.download_rounded, t.mmsAutoDownload, fg, dark,
            s.mmsAutoDownload, s.setMmsAutoDownload, GlassPalette.blue),
        _divider(dark),
        _switchRow(Icons.shield_rounded, t.blockSpam, fg, dark, s.blockSpam,
            s.setBlockSpam, GlassPalette.red),
      ]),
      const SizedBox(height: 16),
      _group(null, dark, [
        _row(Icons.block_rounded, t.blockedContacts, fg, dark,
            colors: GlassPalette.red,
            trailing:
                _value('${s.blockedAddresses.length}', dark, chevron: true),
            onTap: () => Navigator.of(context).push(NeonPageRoute(
                builder: (_) => BlockedPage(
                    settings: s,
                    threads: widget.threads,
                    contacts: widget.contacts)))),
        _divider(dark),
        _row(Icons.delete_rounded, t.trash, fg, dark,
            colors: GlassPalette.orange,
            trailing: _value('${store.trash.length}', dark, chevron: true),
            onTap: () async {
          await Navigator.of(context).push(NeonPageRoute(
              builder: (_) => TrashPage(settings: s, threads: widget.threads)));
          if (mounted) setState(() {});
        }),
      ]),
    ];
  }

  List<Widget> _security(bool dark, Color fg) {
    final t = s.t;
    return [
      _group(null, dark, [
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
    ];
  }

  List<Widget> _permissions(bool dark, Color fg) {
    final t = s.t;
    return [
      _group(null, dark, [
        _permRow('default_sms', Icons.sms_rounded, t.permDefaultSms, fg, dark,
            grantedOverride: isDefaultSms, colors: GlassPalette.blue),
        _divider(dark),
        _permRow('sms_read', Icons.mark_email_read_rounded, t.permSmsRead, fg,
            dark,
            colors: GlassPalette.teal),
        _divider(dark),
        _permRow('sms_send', Icons.send_rounded, t.permSmsSend, fg, dark,
            colors: GlassPalette.violet),
        _divider(dark),
        _permRow('sms_receive', Icons.move_to_inbox_rounded, t.permSmsReceive,
            fg, dark,
            colors: GlassPalette.cyan),
        _divider(dark),
        _permRow('contacts', Icons.contacts_rounded, t.permContacts, fg, dark,
            colors: GlassPalette.orange),
        _divider(dark),
        _permRow('notifications', Icons.notifications_rounded,
            t.permNotifications, fg, dark,
            colors: GlassPalette.red),
      ]),
    ];
  }

  // ---- About ----

  static const _githubUrl = 'https://github.com/saeedBzdev';
  static const _repoUrl = 'https://github.com/saeedBzdev/NeonMessage';
  static const _telegramUrl = 'https://t.me/neonappsupdate';

  Future<void> _openLink(String url) async {
    HapticFeedback.selectionClick();
    final ok = await SmsBridge.openUrl(url);
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) _toast(context, s.t.linkCopied);
    }
  }

  Widget _linkRow(IconData icon, String label, String value, String url,
      Color fg, bool dark, List<Color> colors) {
    return Semantics(
      link: true,
      child: _row(icon, label, fg, dark,
          colors: colors,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            _value(value, dark),
            const SizedBox(width: 4),
            Icon(Icons.open_in_new_rounded,
                size: 17, color: Skin.secondary(dark).withValues(alpha: 0.8)),
          ]),
          onTap: () => _openLink(url)),
    );
  }

  List<Widget> _about(bool dark, Color fg) {
    final t = s.t;
    final grey = Skin.secondary(dark);
    final version = _version.isEmpty
        ? ''
        : '${t.versionLabel} ${localizeDigits(_version, t.code)}'
            '${_versionCode > 0 ? ' (${localizeDigits('$_versionCode', t.code)})' : ''}';
    return [
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset('assets/icons/icon_${s.appIcon}.png',
                  width: 64,
                  height: 64,
                  errorBuilder: (_, __, ___) => GlassIcon(
                      icon: Icons.sms_rounded,
                      colors: [s.accent, const Color(0xFFBF5AF2)],
                      size: 64)),
            ),
            const SizedBox(height: 10),
            Text(t.appName,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: fg, fontSize: 20, fontWeight: FontWeight.w800)),
            if (version.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(version,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      color: grey,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
            const SizedBox(height: 10),
            Text(t.aboutText,
                textAlign: TextAlign.center,
                style: TextStyle(color: grey, fontSize: 13.5, height: 1.5)),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _group(null, dark, [
        _linkRow(Icons.code_rounded, 'GitHub', '@saeedBzdev', _githubUrl, fg,
            dark, GlassPalette.slate),
        _divider(dark),
        _linkRow(Icons.source_rounded, t.sourceCode, 'NeonMessage', _repoUrl,
            fg, dark, GlassPalette.blue),
        _divider(dark),
        _linkRow(Icons.send_rounded, 'Telegram', '@neonappsupdate', _telegramUrl,
            fg, dark, GlassPalette.cyan),
      ]),
    ];
  }

  // ---- Backup & restore (offline, Storage Access Framework) ----

  bool get _backupBusy => _backupPhase != null;

  Future<void> _runBackup(bool export) async {
    if (_backupBusy) return;
    final t = s.t;
    if (!export) {
      final ok = await showGlassConfirm(context, s,
          title: t.restoreConfirmTitle, body: t.restoreConfirmBody);
      if (!ok || !mounted) return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _backupPhase = 'pick';
      _backupDone = 0;
      _backupTotal = 0;
    });
    final r = export
        ? await SmsBridge.exportBackup()
        : await SmsBridge.importBackup();
    if (!mounted) return;
    setState(() => _backupPhase = null);
    final ok = r?['ok'] == true;
    final error = '${r?['error'] ?? ''}';
    int n(String k) => (r?[k] as num?)?.toInt() ?? 0;
    if (error == 'cancelled') return;
    if (ok) {
      HapticFeedback.lightImpact();
      if (export) {
        _toast(context, t.backupDone(n('sms'), n('mms')));
      } else {
        await s.load(); // restored settings
        SmsBridge.changes.add(null);
        if (mounted) {
          _toast(context, t.restoreDone(n('sms'), n('mms'), n('skipped')));
        }
      }
    } else {
      _toast(
          context,
          switch (error) {
            'not_default' => t.restoreNeedsDefault,
            'format' => t.backupInvalid,
            _ => export ? t.backupFailed : t.restoreFailed,
          });
    }
  }

  List<Widget> _backup(bool dark, Color fg) {
    final t = s.t;
    final grey = Skin.secondary(dark);
    final phase = _backupPhase;
    final label = switch (phase) {
      'write' => t.backupWriting,
      'restore' => t.backupRestoring,
      _ => t.backupReading,
    };
    final fraction = _backupTotal > 0
        ? (_backupDone / _backupTotal).clamp(0.0, 1.0)
        : null;
    return [
      Glass(
        dark: dark,
        radius: 22,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassIcon(
                icon: Icons.settings_backup_restore_rounded,
                colors: GlassPalette.amber,
                size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Text(t.backupHint,
                  style: TextStyle(color: grey, fontSize: 13.5, height: 1.55)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _group(null, dark, [
        _row(Icons.upload_file_rounded, t.backupExport, fg, dark,
            colors: GlassPalette.blue,
            trailing: _value('', dark, chevron: true),
            onTap: _backupBusy ? null : () => _runBackup(true)),
        _divider(dark),
        _row(Icons.restore_rounded, t.backupImport, fg, dark,
            colors: GlassPalette.green,
            trailing: _value('', dark, chevron: true),
            onTap: _backupBusy ? null : () => _runBackup(false)),
      ]),
      AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: phase == null || phase == 'pick'
            ? const SizedBox(width: double.infinity)
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Glass(
                  dark: dark,
                  radius: 22,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                  child: Semantics(
                    liveRegion: true,
                    label: label,
                    value: fraction == null ? null : '${(fraction * 100).round()}%',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(label,
                                style: TextStyle(
                                    color: fg,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700)),
                          ),
                          if (fraction != null)
                            Text(
                                localizeDigits(
                                    '$_backupDone / $_backupTotal', t.code),
                                style: TextStyle(
                                    color: grey,
                                    fontSize: 13,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ])),
                        ]),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: fraction,
                            minHeight: 6,
                            color: s.accent,
                            backgroundColor: s.accent.withValues(alpha: 0.15),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    ];
  }

  // ---- Pickers (compact glass popups) ----

  String _languageName(String code) {
    for (final lang in Strings.languages) {
      if (lang['code'] == code) return lang['native'] ?? code;
    }
    return code;
  }

  void _pickLanguage() {
    final t = s.t;
    showGlassMenu(context, s, title: t.language, items: [
      for (final lang in Strings.languages)
        GlassMenuItem(
          checked: lang['code'] == s.language,
          label: '${lang['native']}',
          trailing: lang['native'] == lang['english'] ? null : lang['english'],
          onTap: () => s.setLanguage(lang['code']!),
        ),
    ]);
  }

  Future<void> _pickDefaultSim() async {
    final t = s.t;
    final sims = await SmsBridge.getSims();
    if (!mounted) return;
    showGlassMenu(context, s, title: t.chooseSim, items: [
      GlassMenuItem(
        icon: Icons.sim_card_outlined,
        checked: s.defaultSimId < 0,
        label: t.defaultSim,
        onTap: () => s.setDefaultSimId(-1),
      ),
      for (final sim in sims)
        GlassMenuItem(
          icon: Icons.sim_card_outlined,
          checked: s.defaultSimId == sim.subscriptionId,
          label: sim.label,
          onTap: () => s.setDefaultSimId(sim.subscriptionId),
        ),
    ]);
  }

  /// Send-sound picker: tap a sound to select it and hear it.
  void _pickSendSound() {
    SettingsBridge.warmSendSound();
    showGlassSheet<void>(context, builder: (sheetContext, dark) {
      final fg = Skin.fg(dark);
      final t = s.t;
      return StatefulBuilder(builder: (context, setSheet) {
        Widget item(String id, IconData icon) {
          final selected = s.sendSoundName == id;
          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              s.setSendSoundName(id);
              setSheet(() {});
              if (id == 'off') return;
              final played = await SettingsBridge.playSendSound(id);
              if (!played && mounted) _toast(this.context, t.phoneSilent);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(children: [
                Icon(icon, size: 22, color: selected ? s.accent : fg),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(t.soundName(id),
                      style: TextStyle(
                          color: fg,
                          fontSize: 15.5,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600)),
                ),
                if (selected)
                  Icon(Icons.check_rounded, size: 22, color: s.accent),
              ]),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12),
                child: Text(t.sendSound,
                    style: TextStyle(
                        color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, top: 4),
                child: Text(t.sendSoundHint,
                    style:
                        TextStyle(color: Skin.secondary(dark), fontSize: 12.5)),
              ),
              const SizedBox(height: 8),
              item('off', Icons.volume_off_rounded),
              for (final id in AppSettings.sendSounds)
                item(id, Icons.music_note_rounded),
            ],
          ),
        );
      });
    });
  }

  void _pickFont() {
    final t = s.t;
    showGlassMenu(context, s, title: t.font, items: [
      for (final f in AppSettings.readyFonts)
        GlassMenuItem(
          checked: f.$1 == s.fontFamily,
          label: f.$2,
          onTap: () => s.setFontFamily(f.$1),
        ),
      GlassMenuItem(
        dividerBefore: true,
        icon: Icons.upload_file_rounded,
        checked: s.fontFamily == 'custom',
        label: s.customFontName.isNotEmpty
            ? '${t.chooseCustomFont} · ${s.customFontName}'
            : t.chooseCustomFont,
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

  // ---- Row builders ----

  Widget _header(String title, bool dark) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 14, bottom: 7),
        child: Text(title,
            style: TextStyle(
                color: Skin.secondary(dark),
                fontSize: 13,
                fontWeight: FontWeight.w700)),
      );

  Widget _group(String? title, bool dark, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) _header(title, dark),
        Glass(
          dark: dark,
          radius: 22,
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: children),
          ),
        ),
      ],
    );
  }

  Widget _divider(bool dark) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 58),
        child: Container(height: 0.6, color: Skin.hairline(dark)),
      );

  Widget _iconChip(IconData icon, [List<Color> colors = GlassPalette.blue]) {
    return GlassIcon(icon: icon, colors: colors, size: 30);
  }

  Widget _value(String value, bool dark, {bool chevron = false}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  color: Skin.secondary(dark),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500)),
        ),
        if (chevron)
          Icon(Icons.chevron_right_rounded,
              size: 22, color: Skin.secondary(dark).withValues(alpha: 0.7)),
      ],
    );
  }

  Widget _navRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors, String section,
      {String? value}) {
    return _row(icon, label, fg, dark,
        colors: colors,
        trailing: _value(value ?? '', dark, chevron: true),
        onTap: () => _push(section));
  }

  Widget _row(IconData icon, String label, Color fg, bool dark,
      {required Widget trailing,
      VoidCallback? onTap,
      List<Color> colors = GlassPalette.blue}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              _iconChip(icon, colors),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600)),
              ),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  /// Label on its own line with the control underneath (fits narrow
  /// screens and long translations).
  Widget _stackRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors, Widget below,
      {String? hint}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _iconChip(icon, colors),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 44),
            child: below,
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 44),
              child: Text(hint,
                  style: TextStyle(
                      color: Skin.secondary(dark),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _segRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors,
      {required List<String> labels,
      required int selected,
      required ValueChanged<int> onChanged,
      String? hint}) {
    return _stackRow(icon, label, fg, dark, colors,
        _segmented(labels: labels, selected: selected, dark: dark, onChanged: onChanged),
        hint: hint);
  }

  Widget _wrapRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors, List<Widget> items) {
    return _stackRow(icon, label, fg, dark, colors,
        Wrap(spacing: 10, runSpacing: 10, children: items));
  }

  Widget _sliderRow(IconData icon, String label, Color fg, bool dark,
      List<Color> colors, double value, double min, double max,
      ValueChanged<double> onChanged, String valueLabel) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Column(
        children: [
          Row(
            children: [
              _iconChip(icon, colors),
              const SizedBox(width: 14),
              Expanded(
                child: Text(label,
                    style: TextStyle(
                        color: fg,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600)),
              ),
              Text(valueLabel,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                      color: s.accent,
                      fontWeight: FontWeight.w700,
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

  // ---- Folders: tab-bar personalization ----

  String _defaultFolderLabel(String id) {
    final t = s.t;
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

  IconData _defaultFolderIcon(String id) => switch (id) {
        'all' => Icons.chat_bubble_outline_rounded,
        'unread' => Icons.mark_chat_unread_outlined,
        'otp' => Icons.key_rounded,
        'service' => Icons.storefront_outlined,
        'spam' => Icons.report_gmailerrorred_rounded,
        'archived' => Icons.archive_outlined,
        'contacts' => Icons.people_outline_rounded,
        _ => Icons.folder_outlined,
      };

  List<Widget> _foldersSection(bool dark, Color fg) {
    final t = s.t;
    String styleLabel(String v) => switch (v) {
          'icon' => t.tabIconOnly,
          'text' => t.tabTextOnly,
          _ => t.tabIconAndText,
        };
    // Combined ordered list (defaults + custom) for reordering.
    final ordered = s.folders;
    Widget orderButtons(int index) => Row(mainAxisSize: MainAxisSize.min, children: [
          if (index > 0)
            _orderIcon(Icons.arrow_upward_rounded, () => _moveFolder(index, -1)),
          if (index < ordered.length - 1)
            _orderIcon(Icons.arrow_downward_rounded, () => _moveFolder(index, 1)),
        ]);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
        child: Text(t.foldersHint,
            style:
                TextStyle(color: Skin.secondary(dark), fontSize: 13, height: 1.5)),
      ),
      _group(null, dark, [
        for (var i = 0; i < ordered.length; i++) ...[
          if (i > 0) _divider(dark),
          _folderOrderRow(ordered[i], fg, dark, orderButtons(i)),
        ],
      ]),
      const SizedBox(height: 16),
      _group(t.tabStyle, dark, [
        for (final v in const ['icon', 'text', 'both']) ...[
          if (v != 'icon') _divider(dark),
          _row(
              v == 'icon'
                  ? Icons.app_registration_rounded
                  : v == 'text'
                      ? Icons.notes_rounded
                      : Icons.style_rounded,
              styleLabel(v),
              fg,
              dark,
              colors: GlassPalette.cyan,
              trailing: s.folderTabStyle == v
                  ? Icon(Icons.check_rounded,
                      color: s.accent, size: 20)
                  : const SizedBox.shrink(),
              onTap: () => setState(() => s.setFolderTabStyle(v))),
        ],
      ]),
      const SizedBox(height: 18),
      _group(null, dark, [
        for (var i = 0; i < s.customFolders.length; i++) ...[
          if (i > 0) _divider(dark),
          _row(Icons.folder_outlined, s.customFolders[i].name, fg, dark,
              colors: GlassPalette.violet,
              trailing: _value(
                  s.customFolders[i].keywords.length > 0
                      ? '${s.customFolders[i].keywords.length}'
                      : '',
                  dark,
                  chevron: true),
              onTap: () => _editCustomFolder(s.customFolders[i])),
        ],
        _row(Icons.add_rounded, t.addFolder, fg, dark,
            colors: GlassPalette.green,
            trailing: _value('', dark, chevron: true),
            onTap: () => _editCustomFolder(null)),
      ]),
    ];
    return children;
  }

  Widget _orderIcon(IconData icon, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 19, color: Skin.secondary(Theme.of(context).brightness == Brightness.dark)),
        ),
      );

  /// Moves the folder at [index] by [delta] (-1 up / +1 down) and persists.
  void _moveFolder(int index, int delta) {
    final ids = [for (final f in s.folders) f.id];
    final j = index + delta;
    if (j < 0 || j >= ids.length) return;
    final moved = ids.removeAt(index);
    ids.insert(j, moved);
    setState(() => s.setFolderOrder(ids));
  }

  /// One row of the folder tab bar order list: icon + label + visibility
  /// switch (default folders) or edit tap (custom) + order buttons.
  Widget _folderOrderRow(HomeFolder f, Color fg, bool dark, Widget order) {
    final isDefault = f.kind != FolderKind.custom;
    return _row(
        _defaultFolderIcon(f.id),
        isDefault ? _defaultFolderLabel(f.id) : f.name,
        fg,
        dark,
        colors: isDefault ? GlassPalette.amber : GlassPalette.violet,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (isDefault)
            Switch(
              value: !s.hiddenFolders.contains(f.id),
              activeThumbColor: Colors.white,
              activeTrackColor: s.accent,
              onChanged: (v) {
                if (f.id == 'all') return; // the base tab can't hide
                setState(() {
                  final next = {...s.hiddenFolders};
                  v ? next.remove(f.id) : next.add(f.id);
                  s.setHiddenFolders(next);
                });
              },
            ),
          const SizedBox(width: 2),
          order,
        ]),
        onTap: isDefault ? null : () => _editCustomFolder(f));
  }

  /// Add / edit sheet for a user-made folder: name + sender keywords.
  Future<void> _editCustomFolder(HomeFolder? existing) async {
    final t = s.t;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final keysCtrl = TextEditingController(text: existing?.keywords.join(', ') ?? '');
    final saved = await showGlassSheet<bool>(context, builder: (sheetContext, dark) {
      final fg = Skin.fg(dark);
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(existing == null ? t.addFolder : t.editFolder,
                style: TextStyle(
                    color: fg, fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 14),
            glassField(
                s: s,
                dark: dark,
                controller: nameCtrl,
                hint: t.folderName,
                onChanged: (_) {}),
            const SizedBox(height: 10),
            glassField(
                s: s,
                dark: dark,
                controller: keysCtrl,
                hint: t.folderKeywords,
                onChanged: (_) {}),
            const SizedBox(height: 8),
            Text(t.folderKeywordsHint,
                style: TextStyle(
                    color: Skin.secondary(dark), fontSize: 12, height: 1.4)),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: s.accent,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999))),
                onPressed: () => Navigator.of(sheetContext).pop(true),
                child: Text(t.save,
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      );
    });
    if (saved != true || !mounted) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) return;
    final keywords = keysCtrl.text
        .split(',')
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toList();
    final next = [...s.customFolders];
    if (existing == null) {
      next.add(HomeFolder.custom('custom:${DateTime.now().millisecondsSinceEpoch}', name, keywords));
    } else {
      final i = next.indexWhere((f) => f.id == existing.id);
      if (i >= 0) next[i] = HomeFolder.custom(existing.id, name, keywords);
    }
    setState(() => s.setCustomFolders(next));
  }

  Widget _switchRow(IconData icon, String label, Color fg, bool dark,
      bool value, ValueChanged<bool> onChanged,
      [List<Color> colors = GlassPalette.blue]) {
    return _row(icon, label, fg, dark,
        colors: colors,
        onTap: () => onChanged(!value),
        trailing: Switch(
          value: value,
          activeThumbColor: Colors.white,
          activeTrackColor: s.accent,
          onChanged: onChanged,
        ));
  }

  Widget _permRow(String name, IconData icon, String label, Color fg, bool dark,
      {bool? grantedOverride, List<Color> colors = GlassPalette.blue}) {
    final granted = grantedOverride ?? permState[name] ?? false;
    final t = s.t;
    final c = granted ? const Color(0xFF30D158) : const Color(0xFFFF375F);
    return _row(icon, label, fg, dark,
        colors: colors,
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: c.withValues(alpha: 0.14),
          ),
          child: Text(granted ? t.granted : t.notGranted,
              style: TextStyle(
                  color: c, fontSize: 12, fontWeight: FontWeight.w700)),
        ),
        onTap: () async {
          await showPermissionSheet(context, s, name);
          await _refreshPerms();
          if (name == 'default_sms') {
            await Future<void>.delayed(const Duration(milliseconds: 900));
            if (mounted) await _refreshPerms();
          }
        });
  }

  /// iOS segmented control: grey track, white (or card) thumb.
  Widget _segmented({
    required List<String> labels,
    required int selected,
    required bool dark,
    required ValueChanged<int> onChanged,
  }) {
    final fg = Skin.fg(dark);
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: Skin.neon
            ? const Color(0xFF0B0E24)
            : (dark ? const Color(0xFF2C2C2E) : const Color(0xFFE6E6EB)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: NeonMotion.small,
            curve: Curves.ease,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    color: selected == i
                        ? (Skin.neon
                            ? const Color(0xFF1D2142)
                            : (dark ? const Color(0xFF636366) : Colors.white))
                        : null,
                    border: selected == i && Skin.neon
                        ? Border.all(
                            color: Skin.neonCyan.withValues(alpha: 0.5))
                        : null,
                    boxShadow: selected == i && !dark
                        ? const [
                            BoxShadow(
                                color: Color(0x1F000000),
                                blurRadius: 4,
                                offset: Offset(0, 1))
                          ]
                        : null,
                  ),
                  child: Text(labels[i],
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: selected == i
                              ? (Skin.neon ? Skin.neonCyan : fg)
                              : fg.withValues(alpha: 0.7),
                          fontSize: labels.length > 3 ? 11.5 : 12.5,
                          fontWeight: selected == i
                              ? FontWeight.w700
                              : FontWeight.w500)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
