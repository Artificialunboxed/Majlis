part of 'main.dart';

final media = Media();
bool hapticsEnabled = true;
bool effectsEnabled = true;

class Nearby extends StatefulWidget {
  const Nearby({super.key, required this.ar});
  final bool ar;
  @override
  State<Nearby> createState() => _Nearby();
}

class _Nearby extends State<Nearby> {
  final radar = Radar();
  final rooms = <String, Uri>{};
  bool scan = false;
  String address = '', pin = '';
  Uri get manual => Uri(
      scheme: 'majlis',
      host: 'local',
      queryParameters: {'ip': address.trim(), 'pin': pin.trim()});
  @override
  void initState() {
    super.initState();
    radar.start((uri) {
      if (mounted && validInvite(uri)) {
        setState(() => rooms[uri.toString()] = uri);
      }
    }).catchError((_) {});
  }

  @override
  void dispose() {
    radar.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(Msg.labelNearbyTables.forArabic(widget.ar))),
      body: scan
          ? MobileScanner(onDetect: (c) {
              final uri = Uri.tryParse(c.barcodes.firstOrNull?.rawValue ?? '');
              if (uri != null && validInvite(uri) && scan) {
                scan = false;
                Navigator.pop(context, uri);
              }
            })
          : ListView(padding: const EdgeInsets.all(24), children: [
              const Icon(Icons.radar, size: 140, color: mint),
              const SizedBox(height: 30),
              FilledButton.icon(
                  onPressed: () => setState(() => scan = true),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(Msg.labelScanHostQr.forArabic(widget.ar))),
              OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(context, Uri.parse('majlis://host')),
                  child: Text(Msg.labelHostWithPass.forArabic(widget.ar))),
              ExpansionTile(
                  title: Text(widget.ar ? 'الانضمام يدويًا' : 'Join manually'),
                  children: [
                    TextField(
                        textDirection: TextDirection.ltr,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                            labelText: widget.ar ? 'عنوان المضيف' : 'Host IP',
                            hintText: '192.168.1.10'),
                        onChanged: (v) => setState(() => address = v)),
                    TextField(
                        textDirection: TextDirection.ltr,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: InputDecoration(
                            labelText: widget.ar ? 'رمز الطاولة' : 'Table PIN'),
                        onChanged: (v) => setState(() => pin = v)),
                    FilledButton(
                        onPressed: validInvite(manual)
                            ? () => Navigator.pop(context, manual)
                            : null,
                        child: Text(widget.ar ? 'انضم' : 'Join'))
                  ]),
              for (final u in rooms.values)
                ListTile(
                    leading: const Icon(Icons.wifi),
                    title: Text(u.queryParameters['pin']!),
                    onTap: () => Navigator.pop(context, u))
            ]));
}

class Arena extends StatefulWidget {
  const Arena(
      {super.key,
      required this.game,
      required this.kind,
      required this.level,
      required this.avatar,
      required this.http,
      this.id,
      this.token,
      this.code,
      this.invite,
      this.seed,
      this.saves,
      this.feltArt,
      this.host});
  final SharedPreferences? saves;
  final int? seed;
  final File? feltArt;
  final String game, kind, level;
  final int avatar;
  final Dio http;
  final String? id, token, code;
  final Uri? invite;
  final LocalHost? host;
  @override
  State<Arena> createState() => _Arena();
}

class _Arena extends State<Arena> with WidgetsBindingObserver {
  MapJson? state;
  WebSocket? socket;
  final turns = TurnGuard();
  Timer? retry, deadline, acknowledgement;
  int generation = 0, attempts = 0;
  void disconnect(int id) {
    if (!mounted || id != generation) return;
    acknowledgement?.cancel();
    generation++;
    deadline?.cancel();
    socket?.close();
    socket = null;
    timer?.cancel();
    if (private) silence();
    if (state?['winner'] != null) return;
    setState(() => failed = true);
    if (attempts >= 4) return;
    final delay = 1 << attempts++;
    retry = Timer(Duration(seconds: delay), () => start());
  }

  Timer? bot, timer;
  String? ticket;
  bool compact = false,
      right = false,
      blur = true,
      holding = false,
      unavailable = false,
      failed = false,
      muted = false;
  final watch = Stopwatch();
  final selected = <int>{};
  int rank = 0;
  bool get private => widget.kind == 'private';
  bool get solo => widget.kind == 'solo';
  String tr(Msg message) =>
      message.forArabic(Localizations.localeOf(context).languageCode == 'ar');
  String t(String en, String ar) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;
  @override
  void initState() {
    super.initState();
    sound = effectsEnabled;
    WidgetsBinding.instance.addObserver(this);
    start();
  }

  bool foreground = true;
  void silence() {
    holding = false;
    media.stopCapture(widget.avatar).whenComplete(changed);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    foreground = s == AppLifecycleState.resumed;
    if (!foreground && private) silence();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    bot?.cancel();
    timer?.cancel();
    acknowledgement?.cancel();
    generation++;
    retry?.cancel();
    deadline?.cancel();
    socket?.close();
    widget.host?.close();
    media.room?.removeListener(changed);
    media.leave();
    super.dispose();
  }

  void changed() {
    if (mounted) {
      setState(() {});
    }
  }

  SoloSession? session;
  bool cupRound = false;
  MapJson step(MapJson move) {
    final store = widget.saves;
    final entered = store != null && SoloRecord(store).next == widget.game;
    final view = session?.step(move) ?? engine(move);
    cupRound = entered && view['winner'] != null;
    return view;
  }

  Future<void> restart() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(
                    t('Replace this saved game?', 'استبدال اللعبة المحفوظة؟')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(t('Cancel', 'إلغاء'))),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(t('New game', 'لعبة جديدة')))
                ]));
    if (mounted && yes == true) {
      bot?.cancel();
      timer?.cancel();
      session = null;
      state = null;
      await start(fresh: true);
    }
  }

  Future<void> start({bool fresh = false}) async {
    retry?.cancel();
    final id = ++generation;
    if (!solo) {
      deadline?.cancel();
      deadline = Timer(const Duration(seconds: 12), () => disconnect(id));
    }
    try {
      if (solo) {
        if (widget.saves != null) {
          final store = widget.saves!;
          session = SoloSession(widget.game, store);
          if (!fresh && store.containsKey(session!.key)) {
            try {
              final restored = await session!.restore(() => mounted);
              sync(restored);
              return;
            } catch (_) {
              if (mounted) setState(() => failed = true);
              return;
            }
          }
        }
        sync(step({
          'game': widget.game,
          'players': 4,
          'seed': widget.seed ?? Random.secure().nextInt(1 << 32),
          'player': 0
        }));
        return;
      }
      final ws = widget.invite != null
          ? await connectLocal(widget.invite!, ticket: ticket)
          : await WebSocket.connect(
              '${api.replaceFirst("http", "ws")}/v1/ws/rooms/${widget.id}',
              headers: {'Authorization': 'Bearer ${widget.token}'});
      if (!mounted || generation != id) {
        await ws.close();
        return;
      }
      socket = ws;
      ws.pingInterval = const Duration(seconds: 10);
      bool initial = true;
      ws.listen((msg) {
        if (!mounted || id != generation) return;
        try {
          final e = jsonDecode(msg);
          if (e['type'] == 'ERROR' && turns.pending != null) {
            turns.reject();
            acknowledgement?.cancel();
            changed();
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(t('Move declined. Choose again.',
                    'لم تُقبل الحركة. اختر مرة أخرى.'))));
          }
          if (e['type'] == 'STATE_SYNC') {
            final MapJson view = e['payload'];
            if (view['seq'] is! int || view['game'] == null) {
              throw const FormatException();
            }
            if (!turns.accept(view['seq'], reconnect: initial)) return;
            initial = false;
            acknowledgement?.cancel();
            deadline?.cancel();
            attempts = 0;
            ticket = e['ticket'] ?? ticket;
            sync(view);
          }
        } catch (_) {
          disconnect(id);
        }
      }, onError: (_) => disconnect(id), onDone: () => disconnect(id));
      if (private && media.room == null) await joinMedia(id);
    } catch (_) {
      if (!solo) {
        disconnect(id);
        return;
      }
      failed = true;
      changed();
    }
  }

  bool joining = false;
  Future<void> joinMedia(int id) async {
    if (!private || joining || !mounted) return;
    joining = true;
    try {
      final r = await widget.http.post('rooms/${widget.id}/media-token');
      if (!mounted || id != generation) return;
      await media.join(widget.kind, r.data['token']);
      if (!mounted || id != generation) {
        await media.leave();
        return;
      }
      unavailable = false;
      muted = false;
      media.room?.addListener(changed);
    } catch (_) {
      unavailable = true;
      await media.leave();
    } finally {
      joining = false;
      changed();
    }
  }

  void sync(MapJson v) {
    if (!mounted || v['error'] != null) {
      return;
    }
    final last = state;
    if (last != null && last['seq'] != v['seq']) {
      if (v['winner'] != null) {
        cue('win');
      } else if (last['turn'] != v['player'] && v['turn'] == v['player']) {
        cue('turn');
      }
    }
    setState(() {
      previous = last;
      focusCard = null;
      focusPiece = null;
      state = v;
      failed = false;
      selected.clear();
    });
    bot?.cancel();
    timer?.cancel();
    watch
      ..reset()
      ..start();
    if (v['winner'] != null) {
      return;
    }
    if (solo && v['turn'] != 0) {
      final delay = {'Easy': 1200, 'Medium': 900, 'Hard': 600}[widget.level]! +
          Random().nextInt(601);
      bot = Timer(Duration(milliseconds: delay),
          () => sync(step({'player': 0, 'bot': widget.level, 'strategy': 13})));
    }
    if (v['game'] == 'trivia_g5') {
      timer = Timer.periodic(const Duration(milliseconds: 250), (tick) {
        if (watch.elapsedMilliseconds >= 15000) {
          tick.cancel();
          if (v['turn'] == v['player']) {
            send({'Answer': 0});
          }
        }
        changed();
      });
    }
  }

  void send(dynamic a) {
    if (failed) return;
    if (!solo) {
      if (socket?.readyState != WebSocket.open || !turns.begin(state!['seq'])) {
        return;
      }
      final id = generation;
      acknowledgement = Timer(const Duration(seconds: 8), () => disconnect(id));
      changed();
    }
    if (hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    cue(a == 'Roll'
        ? 'dice'
        : a is Map && ['Move', 'Swap', 'Split'].contains(a.keys.first)
            ? 'marble'
            : 'play');
    if (solo) {
      sync(step(
          {'player': 0, 'action': a, 'elapsed': watch.elapsedMilliseconds}));
    } else {
      socket?.add(jsonEncode(
          {'type': 'PLAYER_ACTION', 'seq': state!['seq'], 'payload': a}));
    }
  }

  String card(int c) {
    if (state!['game'] == 'uno') {
      return c >= 100
          ? c >= 104
              ? '+4'
              : '✦'
          : ['◆', '●', '▲', '■'][c ~/ 25] +
              [
                '0',
                '1',
                '2',
                '3',
                '4',
                '5',
                '6',
                '7',
                '8',
                '9',
                '⊘',
                '↺',
                '+2'
              ][((c % 25) + 1) ~/ 2];
    }
    return '${[
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '10',
      'J',
      'Q',
      'K',
      'A'
    ][c % 13]}${['♣', '♦', '♥', '♠'][c ~/ 13]}';
  }

  Color ink(int c) => state!['game'] == 'uno'
      ? [rose, Colors.blue, Colors.green, Colors.orange, bg][c ~/ 25]
      : [1, 2].contains(c ~/ 13)
          ? rose
          : bg;
  String action(dynamic a) {
    if (a is String) {
      return {
            'Roll': tr(Msg.labelRollDice),
            'Draw': tr(Msg.labelDraw),
            'Take': tr(Msg.labelTake),
            'Challenge': tr(Msg.labelChallenge),
            'Pass': tr(Msg.labelPass),
            'Call': tr(Msg.labelLastCard)
          }[a] ??
          a;
    }
    final key = a.keys.first;
    final x = a[key];
    switch (key) {
      case 'Play':
        return card(x);
      case 'Wild':
        return '${card(x[0])} → ${['◆', '●', '▲', '■'][x[1]]}';
      case 'Answer':
        final text = state!['question']['answers'][x].toString().split('/');
        return t(text.first, text.last);
      case 'Burn':
        return '${tr(Msg.labelBurn)} ${card(x)}';
      case 'Bid':
        return '${state!['game'] == 'baloot' ? [
            tr(Msg.labelSun),
            tr(Msg.labelHokom),
            tr(Msg.labelAshkal)
          ][x[0] - 1] : x[0]} ${['♣', '♦', '♥', '♠', ''][x[1]]}';
      case 'Raise':
        return x == 5 ? tr(Msg.labelGahwa) : '×$x';
      case 'Meld':
        return (x as List).map((c) => card(c)).join(' ');
      case 'Lay':
        return '${card(x[0])} → ${x[1] + 1}';
      case 'Move':
        if (state!['game'] == 'jackaroo' && x[1] != 16) {
          final steps = x[2] == 0
              ? t('Deploy', 'إنزال')
              : x[2] == 99
                  ? '−4'
                  : '+${x[2]}';
          return '${card(x[0])}  ·  ${x[1] + 1}  $steps';
        }
        if (state!['game'] == 'sequence') {
          return '${card(x[0])}  ·  ${String.fromCharCode(65 + x[1] % 10 as int)}${x[1] ~/ 10 + 1}';
        }
        return state!['game'] == 'ludo'
            ? '● ${x[1] % 4 + 1}'
            : '${card(x[0])} → ${x[1] == 16 && state!["game"] == "jackaroo" ? tr(Msg.labelDiscard) : x[1] + 1}';
      case 'Swap':
        return 'J ${x[1] + 1} ↔ ${x[2] + 1}';
      case 'Split':
        return '⑦ ${x[1] + 1} +${x[2]} · ${x[3] + 1} +${7 - x[2]}';
    }
    return '';
  }

  Future<void> copyInvite() async {
    await Clipboard.setData(
        ClipboardData(text: 'majlis://join?code=${widget.code}'));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('Private invite copied', 'تم نسخ الدعوة الخاصة'))));
    }
  }

  Widget dock(MapJson v) {
    final members = <lk.Participant>[
      if (media.room?.localParticipant != null) media.room!.localParticipant!,
      ...?media.room?.remoteParticipants.values
    ];
    return SizedBox(
        height: MediaQuery.sizeOf(context).height * (compact ? 0.11 : .22),
        child: Row(
            textDirection: right ? TextDirection.rtl : TextDirection.ltr,
            children: [
              for (final p in members.take(4))
                Expanded(
                    flex: p == members.first ? 2 : 1,
                    child: AnimatedContainer(
                        duration: const Duration(milliseconds: 170),
                        margin: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: surface,
                            border: Border.all(
                                color: p.isSpeaking ? mint : gold,
                                width: p.isSpeaking ? 3 : 1)),
                        clipBehavior: Clip.antiAlias,
                        child: !compact &&
                                p.videoTrackPublications.firstOrNull?.track !=
                                    null &&
                                !p.videoTrackPublications.first.muted
                            ? lk.VideoTrackRenderer(p.videoTrackPublications
                                .first.track! as lk.VideoTrack)
                            : Center(
                                child: Avatar(p == media.room?.localParticipant
                                    ? widget.avatar
                                    : 1)))),
              if (unavailable || members.isEmpty)
                Expanded(
                    child: Center(
                        child: joining
                            ? const CircularProgressIndicator()
                            : TextButton.icon(
                                onPressed: () => joinMedia(generation),
                                icon: const Icon(Icons.refresh),
                                label: Text(t('Join voice & video',
                                    'الانضمام للصوت والفيديو'))))),
              Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => compact = !compact),
                    icon:
                        Icon(compact ? Icons.expand_more : Icons.expand_less)),
                if (!compact)
                  IconButton(
                      onPressed: () => setState(() => right = !right),
                      icon: const Icon(Icons.swap_horiz))
              ])
            ]));
  }

  bool changing = false;
  Future<void> camera(bool enable) async {
    if (enable && (!foreground || failed)) return;
    if (changing) {
      return;
    }
    changing = true;
    try {
      await media.camera(enable: enable, blur: blur, avatar: widget.avatar);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(Msg.labelCameraStoppedForPrivacy))));
      }
    } finally {
      changing = false;
      changed();
    }
  }

  void push(bool down) {
    if (down && (!foreground || failed)) return;
    if (hapticsEnabled) {
      HapticFeedback.heavyImpact();
    }
    setState(() => holding = down);
    media.talk(down).catchError((_) {
      holding = false;
      changed();
    });
  }

  Widget controls() => SizedBox(
      height: 68,
      child: Row(children: [
        IconButton(
            onPressed: () async {
              muted = !muted;
              for (final p in media.room!.remoteParticipants.values) {
                for (final pub in p.audioTrackPublications) {
                  if (muted) {
                    await pub.unsubscribe();
                  } else {
                    await pub.subscribe();
                  }
                }
              }
              changed();
            },
            tooltip: muted
                ? t('Hear table', 'سماع الطاولة')
                : t('Mute table', 'كتم الطاولة'),
            icon: Icon(muted ? Icons.volume_off : Icons.volume_up)),
        IconButton(
            tooltip: media.video == null
                ? t('Start camera', 'تشغيل الكاميرا')
                : t('Stop camera', 'إيقاف الكاميرا'),
            onPressed: () => camera(media.video == null),
            icon: Icon(
                media.video == null ? Icons.videocam_off : Icons.videocam)),
        Expanded(
            child: Listener(
                onPointerDown: (_) => push(true),
                onPointerCancel: (_) => push(false),
                onPointerUp: (_) => push(false),
                child: AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: holding ? mint : felt,
                        borderRadius: BorderRadius.circular(30)),
                    child: Text(
                        holding
                            ? t("Talking · release to mute",
                                "تتحدث · ارفع يدك للكتم")
                            : tr(Msg.labelHoldToTalk),
                        textAlign: TextAlign.center)))),
        IconButton(
            onPressed: () {
              if (changing) {
                return;
              }
              setState(() => blur = !blur);
              if (media.video != null) {
                camera(true);
              }
            },
            icon: Icon(Icons.blur_on, color: blur ? mint : null)),
        IconButton(onPressed: () => camera(false), icon: const Icon(Icons.face))
      ]));
  Widget arena(MapJson v) {
    final g = v['game'];
    final p = v['player'];
    final turn = v['turn'];
    final List all = v['actions'];
    final actions = all.where((a) {
      if (focusCard != null &&
          usedCard(a) != focusCard &&
          !(a is Map && a['Meld'] is List && a['Meld'].contains(focusCard))) {
        return false;
      }
      if (focusPiece != null && a is Map) {
        final x = a.values.first;
        return x is List &&
            (x[1] == focusPiece || a.containsKey('Swap') && x[2] == focusPiece);
      }
      return true;
    }).toList();
    final team = ['baloot', 'tarneeb', 'jackaroo'].contains(g) ||
        g == 'sequence' && v['counts'].length == 4;
    final List hand = v['hand'];
    return Column(children: [
      if (private)
        dock(v)
      else if (!solo)
        Container(
            color: surface,
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Icon(Icons.lock,
                  size: 18, color: widget.kind == 'offline' ? mint : rose),
              const SizedBox(width: 5),
              Expanded(
                  child: Text(widget.kind == 'random'
                      ? tr(Msg.labelRandomVoiceVideoPttDisabled)
                      : tr(Msg.labelLocalWiFiMediaOff)))
            ])),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (int i = 0; i < v['counts'].length; i++)
          Column(children: [
            AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                        color: i == turn ? gold : Colors.transparent,
                        width: 2)),
                child: Avatar(
                    i == p
                        ? widget.avatar
                        : (widget.avatar +
                                3 * (i + v['counts'].length - p).toInt()) %
                            12,
                    size: 36)),
            Text(
                '${i == p ? tr(Msg.labelYou) : i + 1} · ${v["scores"][team ? i % 2 : i]}',
                style: TextStyle(color: i == turn ? gold : cream, fontSize: 12))
          ])
      ]),
      if (g == 'baloot' || g == 'tarneeb') scoreboard(v),
      if (g == 'jackaroo')
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(jackHint(v),
                style: const TextStyle(color: gold, fontSize: 13),
                textAlign: TextAlign.center)),
      Expanded(
          child: Container(
              foregroundDecoration: g == 'baloot' || g == 'tarneeb'
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                          color: gold.withValues(alpha: .24), width: 3))
                  : null,
              margin: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  gradient: const RadialGradient(radius: .78, colors: [
                    Color(0xff21594a),
                    Color(0xff10382c),
                    Color(0xff081f19)
                  ]),
                  image: widget.feltArt == null
                      ? null
                      : DecorationImage(
                          image: FileImage(widget.feltArt!),
                          fit: BoxFit.cover,
                          opacity: 0.36),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: gold.withValues(alpha: .35))),
              child: CustomPaint(
                  painter:
                      g == 'baloot' || g == 'tarneeb' ? const Inlay() : null,
                  child: Center(
                      child: v['winner'] != null
                          ? ending(v)
                          : g == 'trivia_g5'
                              ? ListView(
                                  shrinkWrap: true,
                                  padding: const EdgeInsets.all(16),
                                  children: [
                                      Text(
                                          '${t("Question", "السؤال")} ${v["round"] + 1} / 10   ·   ${max(0, 15 - watch.elapsed.inSeconds)} s',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(color: gold)),
                                      const SizedBox(height: 8),
                                      LinearProgressIndicator(
                                          value: max(
                                              0,
                                              1 -
                                                  watch.elapsedMilliseconds /
                                                      15000)),
                                      const SizedBox(height: 12),
                                      Text(
                                          v['question']['prompt']
                                              [t('en', 'ar') == 'ar' ? 1 : 0],
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(fontSize: 21)),
                                      if (v['explanation'] != null)
                                        Text(
                                            v['explanation']
                                                [t('en', 'ar') == 'ar' ? 1 : 0],
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(color: gold))
                                    ])
                              : (v['board'] as List).isNotEmpty
                                  ? boardView(v, actions)
                                  : cards(v))))),
      if (v['pending'] > 0 && v['winner'] == null)
        if (g == 'ludo')
          TweenAnimationBuilder<double>(
              key: ValueKey('die-${v["seq"]}'),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 440),
              curve: Curves.easeOutCubic,
              builder: (_, f, child) => Transform.rotate(
                  angle: (1 - f) * pi * 2,
                  child: Transform.translate(
                      offset: Offset(0, -12 * sin(f * pi)), child: child)),
              child: Semantics(
                  label: '${v["pending"]}',
                  child: CustomPaint(
                      size: const Size.square(34),
                      painter: Pips(v['pending']))))
        else
          Text(g == 'uno' ? '+${v["pending"]}' : '${v["pending"]}',
              style: const TextStyle(color: gold, fontSize: 20)),
      if (hand.isNotEmpty && v['winner'] == null) rack(v),
      if (g == 'bluff' && turn == p && v['winner'] == null)
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          DropdownButton(
              value: rank,
              items: [
                for (int i = 0; i < 13; i++)
                  DropdownMenuItem(
                      value: i, child: Text(card(i).replaceAll('♣', '')))
              ],
              onChanged: (v) => setState(() => rank = v!)),
          FilledButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => send({
                        'Claim': [selected.toList(), rank]
                      }),
              child: Text(tr(Msg.labelDeclare)))
        ]),
      if (g == 'trivia_g5' && actions.isNotEmpty)
        Padding(
            padding: const EdgeInsets.all(10),
            child: GridView.count(
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 2,
                mainAxisSpacing: 7,
                crossAxisSpacing: 7,
                shrinkWrap: true,
                childAspectRatio: 2.6,
                children: [
                  for (final a in actions)
                    FilledButton.tonal(
                        onPressed: () => send(a),
                        child: Text(action(a),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14)))
                ]))
      else if (actions.isNotEmpty)
        SizedBox(
            height: 62,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (focusPiece != null || focusCard != null)
                IconButton(
                    tooltip: t('Clear selection', 'إلغاء التحديد'),
                    onPressed: () => setState(() {
                          focusCard = null;
                          focusPiece = null;
                        }),
                    icon: const Icon(Icons.close)),
              Flexible(
                  child: ListView.builder(
                      key: ValueKey('${v["seq"]}-$focusCard-$focusPiece'),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      shrinkWrap: true,
                      scrollDirection: Axis.horizontal,
                      itemCount: actions.length,
                      itemBuilder: (_, i) {
                        final a = actions[i];
                        return Padding(
                            padding: const EdgeInsets.all(4),
                            child: FilledButton(
                                onPressed: () => send(a),
                                child: Text(action(a))));
                      }))
            ]))
      else if (v['winner'] == null && turn != p)
        Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr(Msg.labelWaitingForTheNextMove))),
      if (private && media.room?.localParticipant != null) controls()
    ]);
  }

  bool sound = true;
  MapJson? previous;
  int? focusCard;
  int? focusPiece;
  bool get arabic => Directionality.of(context) == TextDirection.rtl;
  Future<void> cue(String clip) async {
    if (!sound || !(Platform.isAndroid || Platform.isIOS)) {
      return;
    }
    try {
      await const MethodChannel('majlis/effects')
          .invokeMethod<void>(clip, holding);
    } on PlatformException {
      await SystemSound.play(SystemSoundType.click);
    } on MissingPluginException {
      return;
    }
  }

  int? usedCard(dynamic a) {
    if (a is! Map) {
      return null;
    }
    if (a.containsKey('Play') || a.containsKey('Burn')) {
      return a.values.first;
    }
    if (['Move', 'Swap', 'Split', 'Wild', 'Lay'].contains(a.keys.first)) {
      return a.values.first[0];
    }
    return null;
  }

  String rankOf(int c) => card(c).replaceAll(RegExp('[♣♦♥♠]'), '');
  String contract(MapJson v) {
    if (v['bid'] == 0) {
      return t('Bidding', 'المزايدة');
    }
    final suit = ['♣', '♦', '♥', '♠', ''][v['color']];
    if (v['game'] == 'tarneeb') {
      return '${v['bid']} $suit';
    }
    return "${[
      '',
      tr(Msg.labelSun),
      tr(Msg.labelHokom),
      tr(Msg.labelAshkal)
    ][v['bid']]} $suit ×${v['multiplier']}";
  }

  Widget scoreboard(MapJson v) {
    final p = v['player'] % 2;
    final s = v['scores'];
    final bidding = v['phase'] == 0;
    final baloot = v['game'] == 'baloot';
    return Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
            color: surface, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Row(children: [
            for (final i in [p, 1 - p]) ...[
              if (i != p)
                Expanded(
                    child: Text(contract(v),
                        style: const TextStyle(
                            color: gold, fontWeight: FontWeight.w800),
                        textAlign: TextAlign.center)),
              Text('${i == p ? t("Us", "لنا") : t("Them", "لهم")}  ${s[i]}',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: i == p ? mint : cream))
            ]
          ]),
          Text(
              bidding
                  ? '${t("Round", "الجولة")} ${v["round"] + 1}   ·   ${t("Target", "الهدف")} ${v["target"]}'
                  : '${baloot ? t("Points", "النقاط") : t("Tricks", "الأكلات")}   ${v["tricks"][p]} / ${v["tricks"][1 - p]}     ${baloot ? "${t("Projects", "المشاريع")}   ${v['projects'][p]} / ${v['projects'][1 - p]}" : ""}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.white70))
        ]));
  }

  Widget face(int c,
      {bool active = false, bool playable = true, double width = 55}) {
    final special = state!['game'] == 'uno';
    final color = ink(c);
    final rank = special ? card(c) : rankOf(c);
    final mark = special
        ? (c >= 100 ? '✦' : ['◆', '●', '▲', '■'][c ~/ 25])
        : ['♣', '♦', '♥', '♠'][c ~/ 13];
    final tone = special ? Colors.white : color;
    return AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutBack,
        transform: Matrix4.translationValues(0, active ? -9 : 0, 0),
        width: width,
        height: width * 1.4,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: special
                    ? [color, Color.lerp(color, bg, .4)!]
                    : [Colors.white, active ? const Color(0xffffe4a6) : cream]),
            boxShadow: [
              BoxShadow(
                  blurRadius: active ? 10 : 5,
                  color: active ? gold.withValues(alpha: .6) : Colors.black38,
                  offset: const Offset(0, 3))
            ],
            border: Border.all(
                color: active
                    ? gold
                    : playable
                        ? Colors.white
                        : Colors.white30,
                width: active ? 2 : 1)),
        child: Stack(children: [
          PositionedDirectional(
              start: 4,
              top: 1,
              child: Text(rank,
                  style: TextStyle(
                      color: tone,
                      fontSize: width * .285,
                      fontWeight: FontWeight.w900,
                      height: 1.25))),
          Center(
              child: Text(mark,
                  style: TextStyle(
                      color: tone,
                      fontFamily: 'Symbols',
                      fontSize: width * .56))),
          PositionedDirectional(
              end: 4,
              bottom: 1,
              child: RotatedBox(
                  quarterTurns: 2,
                  child: Text(rank,
                      style: TextStyle(
                          color: tone,
                          fontSize: width * .24,
                          fontWeight: FontWeight.w800))))
        ]));
  }

  Widget cards(MapJson v) {
    final g = v['game'];
    final List pile = v['pile'];
    final List prior = v['previousTrick'] ?? [];
    final trick = g == 'baloot' || g == 'tarneeb';
    final from = ((previous?['turn'] ?? v['player']) - v['player']) % 4;
    final source = const [
      Offset(0, 110),
      Offset(-110, 0),
      Offset(0, -110),
      Offset(110, 0)
    ][from];
    final isUp = g == 'baloot' && v['phase'] == 0;
    return LayoutBuilder(builder: (_, box) {
      final w = min(64.0, min(box.maxWidth / 5, box.maxHeight * .42))
          .clamp(32.0, 64.0);
      return SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (g == 'bluff') ...[
          if (v['count'] > 0)
            Text('${v["count"]} × ${rankOf(v["color"])}',
                style: const TextStyle(fontSize: 26, color: gold)),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (int i = 0; i < v['count']; i++)
              Transform.rotate(
                  angle: (i - .5) * .09,
                  child: Container(
                      width: w,
                      height: w * 1.35,
                      decoration: BoxDecoration(
                          color: surface,
                          border: Border.all(color: gold, width: 2),
                          borderRadius: BorderRadius.circular(8)),
                      child: const Center(
                          child: Text('✦',
                              style: TextStyle(color: gold, fontSize: 26)))))
          ])
        ],
        if (isUp)
          Text(
              v['count'] < 4
                  ? t('First bid', 'الدورة الأولى')
                  : t('Second bid', 'الدورة الثانية'),
              style: const TextStyle(color: gold, fontWeight: FontWeight.bold)),
        if (g == 'uno')
          Text(
              '${t("Active colour", "اللون الحالي")}  ${[
                "◆",
                "●",
                "▲",
                "■"
              ][v["color"]]}',
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: [
                    const Color(0xffff8192),
                    Colors.lightBlueAccent,
                    Colors.greenAccent,
                    Colors.orangeAccent
                  ][v['color']])),
        if (pile.isEmpty && g != 'bluff')
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                  trick && v['phase'] != 2
                      ? contract(v)
                      : t('Lead a card', 'ابدأ بورقة'),
                  style: const TextStyle(
                      color: gold, fontWeight: FontWeight.bold))),
        Wrap(alignment: WrapAlignment.center, children: [
          for (int i = 0; i < pile.length; i++)
            TweenAnimationBuilder<double>(
                key: ValueKey('play-${pile[i]}-$i'),
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutBack,
                tween: Tween(begin: 0, end: 1),
                builder: (_, f, child) => Transform.translate(
                    offset: source * (1 - f),
                    child: Transform.rotate(
                        angle:
                            (i - (pile.length - 1) / 2) * .095 + (1 - f) * .25,
                        child: child)),
                child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 3, vertical: 12),
                    child: face(pile[i], width: w)))
        ]),
        if (trick && prior.isNotEmpty)
          Text(
              '${t("Last trick", "الأكلة السابقة")}   ${prior.map((x) => card(x)).join("   ")}',
              style: const TextStyle(color: cream, fontSize: 13)),
        if (g == 'rummy')
          for (final m in v['melds'])
            Text((m as List).map((x) => card(x)).join('  '),
                style: const TextStyle(color: cream, fontSize: 15)),
        if (g == 'bluff' && v['count'] == 0)
          Text(
              t('Select 1–4 cards and declare a rank',
                  'اختر من ورقة إلى أربع ثم أعلن الرتبة'),
              textAlign: TextAlign.center),
        if (g == 'donkey')
          Text(t('Follow the lead suit', 'اتبع نوع الورقة الأولى'),
              style: const TextStyle(color: cream))
      ]));
    });
  }

  Widget rack(MapJson v) {
    final g = v['game'];
    final hand = List<int>.from(v['hand']);
    final actions = v['actions'] as List;
    final byCard = <int, List<dynamic>>{};
    for (final a in actions) {
      final c = usedCard(a);
      if (c != null) {
        (byCard[c] ??= []).add(a);
      }
    }
    if (g != 'uno') {
      hand.sort();
    }
    return SizedBox(
        height: 96,
        child: LayoutBuilder(builder: (_, box) {
          final spacing =
              ((box.maxWidth - 68) / max(1, hand.length - 1)).clamp(35.0, 61.0);
          final width = 56 + (hand.length - 1) * spacing;
          return Center(
              child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                      width: width + 10,
                      height: 96,
                      child: Stack(clipBehavior: Clip.none, children: [
                        for (int i = 0; i < hand.length; i++)
                          PositionedDirectional(
                              start: 5 + i * spacing,
                              top: 13,
                              child: Builder(builder: (_) {
                                final c = hand[i];
                                final legal = byCard[c] ?? const [];
                                final hot =
                                    selected.contains(c) || focusCard == c;
                                final enabled = v['turn'] == v['player'] &&
                                    (g == 'bluff' || legal.isNotEmpty);
                                return Semantics(
                                    button: true,
                                    label: card(c),
                                    selected: hot,
                                    enabled: enabled,
                                    child: GestureDetector(
                                        onVerticalDragEnd: enabled &&
                                                legal.length == 1 &&
                                                legal.first is Map &&
                                                legal.first
                                                    .containsKey('Play') &&
                                                g != 'rummy'
                                            ? (d) {
                                                if ((d.primaryVelocity ?? 0) <
                                                        -220 &&
                                                    state == v) {
                                                  send(legal.first);
                                                }
                                              }
                                            : null,
                                        onTap: !enabled
                                            ? null
                                            : () {
                                                if (hapticsEnabled) {
                                                  HapticFeedback.lightImpact();
                                                }
                                                if (g == 'bluff') {
                                                  cue('select');
                                                  setState(() {
                                                    if (!selected.remove(c) &&
                                                        selected.length < 4) {
                                                      selected.add(c);
                                                    }
                                                  });
                                                  return;
                                                }
                                                if (legal.length == 1 &&
                                                    legal.first
                                                        .containsKey('Play') &&
                                                    g != 'rummy') {
                                                  send(legal.first);
                                                  return;
                                                }
                                                cue('select');
                                                setState(() {
                                                  focusCard =
                                                      focusCard == c ? null : c;
                                                  focusPiece = null;
                                                });
                                              },
                                        child: TweenAnimationBuilder<double>(
                                            key: ValueKey(
                                                'deal-${v["round"]}-$c-$i'),
                                            duration: Duration(
                                                milliseconds:
                                                    165 + min(i, 10) * 14),
                                            tween: Tween(begin: 0, end: 1),
                                            curve: Curves.easeOutBack,
                                            builder: (_, f, child) =>
                                                Transform.translate(
                                                    offset: Offset(
                                                        (arabic ? -1 : 1) *
                                                            (f - 1) *
                                                            40,
                                                        (1 - f) * 80),
                                                    child: child),
                                            child: AnimatedOpacity(
                                                opacity: enabled ||
                                                        actions.isEmpty ||
                                                        v['phase'] == 0 &&
                                                            [
                                                              'baloot',
                                                              'tarneeb'
                                                            ].contains(g)
                                                    ? 1
                                                    : .54,
                                                duration: const Duration(
                                                    milliseconds: 120),
                                                child: face(c, active: hot, playable: enabled)))));
                              }))
                      ]))));
        }));
  }

  Widget ending(MapJson v) {
    final record = widget.saves == null ? null : SoloRecord(widget.saves!);
    final next = record?.next;
    final team = ['baloot', 'tarneeb', 'jackaroo'].contains(v['game']) ||
        v['game'] == 'sequence' && v['counts'].length == 4;
    final won = v['winner'] == (team ? v['player'] % 2 : v['player']);
    return SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(won ? Icons.emoji_events : Icons.flag_rounded,
          size: 60, color: gold),
      Text(
          won
              ? t('You won!', 'فزت!')
              : '${team ? t("Team", "الفريق") : tr(Msg.labelWinner)} ${v["winner"] + 1}',
          style: const TextStyle(
              color: cream, fontSize: 25, fontWeight: FontWeight.w800)),
      if (v['game'] == 'trivia_g5' && v['explanation'] != null)
        Text(v['explanation'][arabic ? 1 : 0]),
      if (solo && record != null) ...[
        Text(
            t('+${won ? 25 : 10} XP   ·   Level ${record.xp ~/ 100 + 1}',
                '+${won ? 25 : 10} نقطة   ·   المستوى ${record.xp ~/ 100 + 1}'),
            style: const TextStyle(color: gold)),
        if (cupRound) ...[
          Text(t(
              'Majlis Cup · ${record.cupWins} wins in ${record.stage} rounds',
              'كأس المجلس · ${record.cupWins} فوز في ${record.stage} جولات')),
          if (next != null)
            FilledButton(
                onPressed: () => Navigator.pop(context, next),
                child: Text(t('Next · ${games[next]!.first}',
                    'التالي · ${games[next]!.last}')))
          else
            Text(record.cupWins >= 2
                ? t('Cup won!', 'فزت بالكأس!')
                : t('Cup complete', 'انتهت البطولة'))
        ],
        const SizedBox(height: 8)
      ],
      if (solo)
        FilledButton.icon(
            onPressed: start,
            icon: const Icon(Icons.replay),
            label: Text(t('Play again', 'العب مجدداً')))
    ]));
  }

  String jackHint(MapJson v) {
    if (v['turn'] != v['player']) {
      return t('Partners sit opposite', 'الشريك في المقعد المقابل');
    }
    if (focusCard == null) {
      return t('Choose a card to see its moves', 'اختر ورقة لعرض الحركات');
    }
    return switch (focusCard! % 13 + 2) {
      4 => t('Move back four', 'ارجع أربع خطوات'),
      5 => t('Move any exposed marble five', 'حرّك أي كرة مكشوفة خمس خطوات'),
      7 => t('Move seven or split between two marbles',
          'تحرك سبع خطوات أو قسّمها بين كرتين'),
      10 =>
        t('Move ten or force a discard', 'تحرك عشر خطوات أو احرق ورقة التالي'),
      11 => t('Swap two unprotected marbles', 'بدّل كرتين غير محميتين'),
      13 || 14 => t('Deploy or move', 'أنزل كرة أو تحرّك'),
      _ => t('Choose a highlighted marble', 'اختر كرة مضيئة'),
    };
  }

  Widget boardView(MapJson v, List actions) {
    final g = v['game'];
    final positions = <int>{};
    for (final a in actions.whereType<Map>()) {
      if (a['Move'] != null) {
        positions.add(a['Move'][1]);
      }
      if (a['Split'] != null) {
        positions.add(a['Split'][1]);
      }
      if (a['Swap'] != null) {
        positions.addAll([a['Swap'][1], a['Swap'][2]]);
      }
    }
    final old = previous;
    return AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(builder: (_, box) {
          final w = box.maxWidth;
          return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (tap) {
                if (positions.isEmpty) {
                  return;
                }
                final pt = tap.localPosition;
                if (g == 'sequence') {
                  final i =
                      (pt.dy * 10 / w).floor() * 10 + (pt.dx * 10 / w).floor();
                  final options = actions
                      .where((a) => a is Map && a['Move']?[1] == i)
                      .toList();
                  if (options.length == 1) {
                    send(options.first);
                  } else if (options.isNotEmpty) {
                    setState(() => focusCard = options.first['Move'][0]);
                  }
                } else if (g == 'jackaroo' || g == 'ludo') {
                  final hits =
                      positions.where((i) => i < v['board'].length).toList();
                  double delta(int i) => (Board.token(v, w, i) - pt).distance;
                  hits.sort((a, b) => delta(a).compareTo(delta(b)));
                  if (hits.isEmpty || delta(hits.first) > max(20, w * .055)) {
                    return;
                  }
                  final i = hits.first;
                  if (g == 'ludo') {
                    send(actions
                        .firstWhere((a) => a is Map && a['Move']?[1] == i));
                    return;
                  }
                  cue('select');
                  setState(() => focusPiece = focusPiece == i ? null : i);
                }
              },
              child: TweenAnimationBuilder<double>(
                  key: ValueKey(v['seq']),
                  tween: Tween(begin: old == null ? 1.0 : 0.0, end: 1.0),
                  duration: Duration(
                      milliseconds: g == 'snakes_ladders'
                          ? 520
                          : g == 'jackaroo' || g == 'ludo'
                              ? 480
                              : 300),
                  curve: Curves.easeOutCubic,
                  builder: (_, f, child) => CustomPaint(
                      painter: Board(v, old, positions, f, focusPiece),
                      size: Size.square(w))));
        }));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(games[state?['game'] ?? widget.game]![
              t('en', 'ar') == 'ar' ? 1 : 0]),
          actions: [
            if (!solo && turns.pending != null && !failed)
              Padding(
                  padding: const EdgeInsets.all(14),
                  child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel:
                              t('Waiting for table', 'بانتظار الطاولة')))),
            if (solo && widget.saves != null && (state != null || failed))
              IconButton(
                  tooltip: t('New game', 'لعبة جديدة'),
                  icon: const Icon(Icons.restart_alt),
                  onPressed: restart),
            IconButton(
                tooltip: t('Sound effects', 'المؤثرات الصوتية'),
                icon: Icon(sound ? Icons.music_note : Icons.music_off),
                onPressed: () {
                  setState(() => effectsEnabled = sound = !sound);
                  SharedPreferences.getInstance()
                      .then((p) => p.setBool('effects', sound));
                  cue('select');
                }),
            if (widget.code != null)
              TextButton(
                  onPressed: () => copyInvite(), child: Text(widget.code!)),
            if (widget.host != null)
              IconButton(
                  onPressed: () => showDialog(
                      context: context,
                      builder: (_) => AlertDialog(
                          content: QrImageView(
                              data: widget.invite.toString(),
                              backgroundColor: Colors.white,
                              size: 220),
                          title:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            Text(widget.host!.pin),
                            SelectableText(
                                widget.invite!.queryParameters['ip']!,
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(fontSize: 16))
                          ]))),
                  icon: const Icon(Icons.qr_code))
          ]),
      body: SafeArea(
          child: failed
              ? Stack(fit: StackFit.expand, children: [
                  if (!solo && state != null)
                    ExcludeSemantics(
                        child: IgnorePointer(
                            child:
                                Opacity(opacity: .26, child: arena(state!)))),
                  Center(
                      child: Card(
                          child: Padding(
                              padding: const EdgeInsets.all(22),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.wifi_off_rounded,
                                        color: gold),
                                    const SizedBox(height: 10),
                                    Text(solo
                                        ? t('Could not restore table',
                                            'تعذر استعادة اللعبة')
                                        : attempts >= 4 &&
                                                retry?.isActive != true
                                            ? t('Connection lost',
                                                'انقطع الاتصال')
                                            : t('Reconnecting…',
                                                'جارٍ إعادة الاتصال…')),
                                    const SizedBox(height: 12),
                                    FilledButton(
                                        onPressed: () {
                                          if (!solo) {
                                            attempts = 0;
                                            socket?.close();
                                          }
                                          start();
                                        },
                                        child: Text(tr(Msg.labelReconnect)))
                                  ]))))
                ])
              : state == null
                  ? const Center(child: CircularProgressIndicator())
                  : arena(state!)));
}

class Board extends CustomPainter {
  Board(this.v, this.previous, this.highlights, this.fraction, this.focus);
  final MapJson? previous;
  final Set<int> highlights;
  final double fraction;
  final int? focus;

  static Offset radial(double w, int seat, int step) {
    final angle = 2 * pi * ((step - 1) / 64 + seat / 4) - pi / 2;
    return Offset(w / 2 + w * .445 * cos(angle), w / 2 + w * .445 * sin(angle));
  }

  static Offset square(double w, double x, double y, int player) {
    for (int j = 0; j < player; j++) {
      final a = x;
      x = 14 - y;
      y = a;
    }
    return Offset((x + 1.5) * w / 17, (y + 1.5) * w / 17);
  }

  static Offset cross(double w, int i) {
    final p = i ~/ 13, k = i % 13;
    if (k < 5) {
      return square(w, 1.0 + k, 6, p);
    }
    if (k < 11) {
      return square(w, 6, 10.0 - k, p);
    }
    return square(w, k - 4.0, 0, p);
  }

  static Offset token(MapJson state, double w, int i) {
    return at(state, w, i, state['board'][i]);
  }

  static Offset at(MapJson state, double w, int i, int x) {
    final p = i ~/ 4;
    if (state['game'] == 'ludo') {
      return x == 0
          ? square(w, 1.4 + 2.2 * (i % 2), 1.4 + 2.2 * (i % 4 ~/ 2), p)
          : x <= 52
              ? cross(w, (p * 13 + x - 1) % 52)
              : square(w, (x - 51).toDouble(), 7, p);
    }
    if (x == 0) {
      return Offset(w * ((p == 0 || p == 3 ? 0.079 : .852) + i % 2 * .069),
          w * ((p < 2 ? 0.079 : .852) + i % 4 ~/ 2 * .069));
    }
    if (x <= 64) {
      return radial(w, p, x);
    }
    return Offset.lerp(radial(w, p, 1), Offset(w / 2, w / 2), (x - 64) * .134)!;
  }

  Offset animated(double w, int i) {
    final end = token(v, w, i);
    if (previous == null || previous!['game'] != v['game'] || fraction == 1) {
      return end;
    }
    final start = token(previous!, w, i);
    if (start == end) return end;
    final int a = previous!['board'][i], b = v['board'][i];
    final int delta = b - a;
    final backward = v['game'] == 'jackaroo' &&
        a <= 64 &&
        b <= 64 &&
        (delta == -4 || delta == 60);
    if (a > 0 && b > 0 && (backward || delta > 0 && delta <= 13)) {
      final steps = backward ? 4 : delta;
      final phase = fraction * steps;
      final k = phase.floor();
      Offset point(int j) {
        final x = backward ? (a - 1 - j) % 64 + 1 : a + j;
        return at(v, w, i, x);
      }

      return Offset.lerp(point(k), point(k + 1), phase - k)! -
          Offset(0, w * .017 * sin(pi * (phase - k)));
    }
    return Offset.lerp(start, end, fraction)! -
        Offset(0, sin(pi * fraction) * w * .043);
  }

  void marble(Canvas c, Offset pt, double r, Color color, String text,
      {bool hot = false, bool selected = false}) {
    if (hot) {
      c.drawCircle(
          pt,
          r * 1.24,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = selected ? 3 : 1.7
            ..color = selected ? gold : Colors.white);
    }
    c.drawCircle(pt.translate(0, 2), r, Paint()..color = Colors.black54);
    c.drawCircle(
        pt,
        r,
        Paint()
          ..shader = RadialGradient(
              center: const Alignment(-.33, -.44),
              radius: .76,
              colors: [
                Color.lerp(color, Colors.white, .76)!,
                color,
                Color.lerp(color, Colors.black, .56)!
              ],
              stops: const [
                0,
                .5,
                1
              ]).createShader(Rect.fromCircle(center: pt, radius: r)));
    c.drawCircle(pt.translate(-r * .32, -r * .5), r * .13,
        Paint()..color = Colors.white70);
    label(c, text, pt, r * 1.15, bg);
  }

  final MapJson v;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width;
    final d = w / 10;
    final List b = v['board'];
    final g = v['game'];
    final colors = [rose, mint, gold, Colors.lightBlue];
    final paint = Paint();
    Offset cell(int i) => Offset((i % 10 + .5) * d, (i ~/ 10 + .5) * d);
    Offset snake(int n) {
      final r = (n - 1) ~/ 10;
      return cell((9 - r) * 10 + (r.isEven ? (n - 1) % 10 : 9 - (n - 1) % 10));
    }

    if (g == 'sequence' || g == 'snakes_ladders') {
      for (int i = 0; i < 100; i++) {
        final pt = g == 'sequence' ? cell(i) : snake(i + 1);
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: pt, width: d - 2, height: d - 2),
                const Radius.circular(4)),
            paint
              ..color = (i + i ~/ 10).isEven ? felt : const Color(0xff295743));
        if (g == 'sequence' && highlights.contains(i)) {
          c.drawCircle(
              pt,
              d * .44,
              Paint()
                ..style = PaintingStyle.stroke
                ..color = gold
                ..strokeWidth = 2);
        }
        final j = (i - 1 - (i > 9 ? 1 : 0) - (i > 90 ? 1 : 0)) % 48;
        label(
            c,
            g != 'sequence'
                ? '${i + 1}'
                : [0, 9, 90, 99].contains(i)
                    ? '✦'
                    : '${[
                        "2",
                        "3",
                        "4",
                        "5",
                        "6",
                        "7",
                        "8",
                        "9",
                        "10",
                        "Q",
                        "K",
                        "A"
                      ][j % 12]}${["♣", "♦", "♥", "♠"][j ~/ 12]}',
            pt,
            d * .37,
            cream);
        if (g == 'sequence' && b[i] != 0) {
          marble(c, pt, d * .38, colors[b[i] - 1], v['locked'][i] ? '★' : '');
        }
      }
      if (g != 'sequence') {
        for (final e in {
          3: 22,
          8: 30,
          20: 41,
          28: 76,
          42: 63,
          51: 67,
          71: 92,
          80: 99,
          17: 4,
          54: 34,
          62: 19,
          64: 60,
          87: 24,
          93: 73,
          95: 75,
          98: 79
        }.entries) {
          final a = snake(e.key), z = snake(e.value), delta = z - a;
          final normal = Offset(-delta.dy, delta.dx) / delta.distance;
          if (e.key < e.value) {
            final side = normal * d * .095;
            final stroke = Paint()
              ..color = gold.withValues(alpha: .82)
              ..strokeWidth = 1.65;
            for (final sign in [-1.0, 1.0]) {
              c.drawLine(a + side * sign, z + side * sign, stroke);
            }
            final n = (delta.distance / (d * .29)).ceil();
            for (int k = 1; k < n; k++) {
              final r = a + delta * (k / n);
              c.drawLine(r - side, r + side, stroke);
            }
          } else {
            final path = Path()..moveTo(a.dx, a.dy);
            for (int k = 1; k <= 40; k++) {
              final q =
                  a + delta * (k / 40) + normal * (sin(k * pi / 10) * d * .2);
              path.lineTo(q.dx, q.dy);
            }
            c.drawPath(
                path,
                Paint()
                  ..color = const Color(0xffef795d)
                  ..strokeWidth = d * .12
                  ..style = PaintingStyle.stroke
                  ..strokeCap = StrokeCap.round);
            c.drawCircle(a, d * .155, Paint()..color = const Color(0xfffe9675));
            for (final sign in [-1.0, 1.0]) {
              c.drawCircle(
                  a + normal * (d * .07 * sign), d * .034, Paint()..color = bg);
            }
          }
        }
        for (int i = 0; i < b.length; i++) {
          final current = snake(b[i]);
          final old = previous == null ? current : snake(previous!['board'][i]);
          final start =
              previous != null && previous!['turn'] == i && v['landing'] > 0
                  ? snake(v['landing'])
                  : current;
          final pos = fraction < .45
              ? Offset.lerp(old, start, fraction / .45)!
              : Offset.lerp(start, current, (fraction - .45) / .55)!;
          final count = b.where((x) => x == b[i]).length;
          final spread = count == 1
              ? Offset.zero
              : Offset(cos(i * pi / 2), sin(i * pi / 2)) * d * .26;
          marble(c, pos + spread, count == 1 ? d * .32 : d * .2, colors[i % 4],
              '${i + 1}');
        }
      }
      return;
    }
    if (g == 'ludo') {
      final u = w / 17;
      Offset square(double x, double y, int p) => Board.square(w, x, y, p);
      Offset track(int i) => cross(w, i);
      void tile(Offset pt, Color color) {
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: pt, width: u - 1, height: u - 1),
                Radius.circular(u * .13)),
            paint..color = color);
      }

      final edge = RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(3), Radius.circular(u));
      c.drawRRect(edge, Paint()..color = const Color(0xff092720));
      c.drawRRect(
          edge,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = gold);
      for (int p = 0; p < 4; p++) {
        final center = square(2.5, 2.5, p);
        c.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: center, width: 5.5 * u, height: 5.5 * u),
                Radius.circular(u)),
            paint..color = colors[p].withValues(alpha: .25));
        for (int k = 0; k < 4; k++) {
          final pt = square(1.4 + 2.2 * (k % 2), 1.4 + 2.2 * (k ~/ 2), p);
          c.drawCircle(pt, u * .96, Paint()..color = bg);
          c.drawCircle(
              pt,
              u * .96,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.3
                ..color = colors[p]);
        }
        for (int j = 1; j <= 5; j++) {
          tile(square(j.toDouble(), 7, p), colors[p]);
        }
        final path = Path()..moveTo(w / 2, w / 2);
        for (final y in [5.5, 8.5]) {
          final pt = square(5.5, y, p);
          path.lineTo(pt.dx, pt.dy);
        }
        c.drawPath(path..close(), paint..color = colors[p]);
      }
      for (int j = 0; j < 52; j++) {
        tile(track(j), j % 13 == 0 ? colors[j ~/ 13] : cream);
        if (j % 13 == 8) {
          label(c, '★', track(j), u * .72, bg);
        }
      }
      for (int i = 0; i < b.length; i++) {
        final int x = b[i];
        final p = i ~/ 4;
        marble(c, animated(w, i), x == 0 ? u * .85 : u * .46, colors[p],
            '${i % 4 + 1}',
            hot: highlights.contains(i));
      }
      return;
    }
    final center = Offset(w / 2, w / 2);
    final box = RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(2), Radius.circular(w * .06));
    c.save();
    c.clipRRect(box);
    c.drawRRect(
        box,
        Paint()
          ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xff99532f),
                Color(0xff442118),
                Color(0xff773c21),
                Color(0xff422116)
              ]).createShader(Offset.zero & size));
    for (int k = 0; k < 4; k++) {
      c.save();
      c.translate(w / 2, w / 2);
      c.rotate(k * pi / 2);
      c.translate(-w / 2, -w / 2);
      final tray = RRect.fromRectAndRadius(
          Rect.fromLTWH(.027 * w, .027 * w, .174 * w, .174 * w),
          Radius.circular(.042 * w));
      c.drawRRect(tray, Paint()..color = const Color(0xff2e170f));
      c.drawRRect(
          tray,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = colors[k]);
      c.restore();
    }
    final rng = Random(521);
    for (int k = 0; k < 110; k++) {
      final y = rng.nextDouble() * w;
      c.drawPath(
          Path()
            ..moveTo(0, y)
            ..cubicTo(w * .24, y - 12, w * .54, y + 15, w, y - 7),
          Paint()
            ..color = Colors.black.withValues(alpha: rng.nextDouble() * .15)
            ..style = PaintingStyle.stroke
            ..strokeWidth = rng.nextDouble() * 1.4);
    }
    c.restore();
    c.drawRRect(
        box.deflate(4),
        Paint()
          ..color = gold.withValues(alpha: .62)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1);
    for (final radius in [.412, .476, .154]) {
      c.drawCircle(
          center,
          w * radius,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = gold.withValues(alpha: .72)
            ..strokeWidth = 1.1);
    }
    c.drawCircle(center, w * .145, Paint()..color = felt);
    for (int k = 0; k < 8; k++) {
      c.save();
      c.translate(w / 2, w / 2);
      c.rotate(k * pi / 4);
      c.drawPath(
          Path()
            ..moveTo(0, -w * .13)
            ..lineTo(w * .022, -w * .08)
            ..lineTo(0, -w * .046)
            ..lineTo(-w * .022, -w * .08)
            ..close(),
          Paint()..color = k.isEven ? gold : mint);
      c.restore();
    }
    for (int k = 0; k < 4; k++) {
      c.save();
      c.translate(center.dx, center.dy);
      c.rotate((k - 1) * pi / 2);
      c.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: w * .395),
          -.61,
          1.22,
          false,
          Paint()
            ..color = colors[k].withValues(alpha: .72)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = w * .006);
      c.restore();
    }
    label(c, '✦', center, w * .066, cream);
    void socket(Offset pt, Color edge) {
      c.drawCircle(pt.translate(0, 1), w * .019, Paint()..color = edge);
      c.drawCircle(pt, w * .016, Paint()..color = const Color(0xff21130d));
    }

    for (int j = 0; j < 64; j++) {
      socket(radial(w, 0, j + 1),
          j % 16 == 0 ? colors[j ~/ 16] : const Color(0xffc58e55));
    }
    for (int p = 0; p < 4; p++) {
      for (int k = 1; k <= 4; k++) {
        final pt = Offset.lerp(radial(w, p, 1), center, k * .134)!;
        socket(pt, colors[p]);
        c.drawCircle(
            pt, w * .009, Paint()..color = colors[p].withValues(alpha: .48));
      }
      final origin = Offset(
          w * (p == 0 || p == 3 ? 0.079 : .852), w * (p < 2 ? 0.079 : .852));
      for (int j = 0; j < 4; j++) {
        socket(origin + Offset(j % 2 * w * .069, j ~/ 2 * w * .069), colors[p]);
      }
    }
    for (int i = 0; i < b.length; i++) {
      marble(c, animated(w, i), w * (b[i] == 0 ? 0.027 : .021), colors[i ~/ 4],
          '${i + 1}',
          hot: highlights.contains(i), selected: focus == i);
    }
  }

  @override
  bool shouldRepaint(Board old) =>
      v != old.v ||
      fraction != old.fraction ||
      focus != old.focus ||
      highlights != old.highlights;
}

class Pips extends CustomPainter {
  const Pips(this.roll);
  final int roll;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width;
    final rect =
        RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(w * .2));
    c.drawRRect(rect.shift(const Offset(0, 2)), Paint()..color = gold);
    c.drawRRect(rect, Paint()..color = cream);
    for (final i in [
      if (roll.isOdd) 4,
      if (roll >= 2) ...[0, 8],
      if (roll >= 4) ...[2, 6],
      if (roll == 6) ...[3, 5]
    ]) {
      c.drawCircle(
          Offset(w * (.24 + .26 * (i % 3)), w * (.24 + .26 * (i ~/ 3))),
          w * .084,
          Paint()..color = roll == 1 ? rose : felt);
    }
  }

  @override
  bool shouldRepaint(Pips old) => roll != old.roll;
}

class Inlay extends CustomPainter {
  const Inlay();
  @override
  void paint(Canvas c, Size s) {
    final paint = Paint()
      ..color = gold.withValues(alpha: .38)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    c.drawRRect(
        RRect.fromRectAndRadius(
            (Offset.zero & s).deflate(8), const Radius.circular(16)),
        paint);
    for (final x in [0.0, s.width]) {
      for (final y in [0.0, s.height]) {
        c.save();
        c.translate(x, y);
        c.scale(x == 0 ? 1 : -1, y == 0 ? 1 : -1);
        c.drawPath(
            Path()
              ..moveTo(8, 66)
              ..lineTo(22, 52)
              ..lineTo(22, 22)
              ..lineTo(52, 22)
              ..lineTo(66, 8),
            paint);
        c.translate(22, 22);
        for (int i = 0; i < 2; i++) {
          c.drawRect(
              Rect.fromCenter(center: Offset.zero, width: 13, height: 13),
              paint);
          c.rotate(pi / 4);
        }
        c.restore();
      }
    }
    c.save();
    c.translate(s.width / 2, s.height / 2);
    paint.color = gold.withValues(alpha: .085);
    final r = s.shortestSide * .35;
    for (int k = 0; k < 12; k++) {
      c.drawPath(
          Path()
            ..moveTo(0, -r)
            ..lineTo(.24 * r, -.55 * r)
            ..lineTo(0, 0)
            ..lineTo(-.24 * r, -.55 * r)
            ..close(),
          paint);
      c.rotate(pi / 6);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(Inlay old) => false;
}
