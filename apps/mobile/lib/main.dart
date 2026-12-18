import 'dart:async';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'art.dart';
import 'core/solo.dart';
import 'core/turn.dart';
import 'core/engine.dart';
import 'core/local.dart';
import 'core/packs.dart';
import 'core/media.dart';
import 'messages.dart';
part 'table.dart';

bool canUseBilling({required bool enabled, required String endpoint}) {
  final uri = Uri.tryParse(endpoint);
  return enabled &&
      uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

final billingEnabled = canUseBilling(
    enabled: const bool.fromEnvironment('ENABLE_BILLING'), endpoint: api);
const api = String.fromEnvironment('API', defaultValue: 'http://10.0.2.2:8080');
const games = {
  'uno': ['Colour Rush', 'ألوان'],
  'bluff': ['Bluff', 'كذاب'],
  'baloot': ['Baloot', 'بلوت'],
  'tarneeb': ['Tarneeb', 'طرنيب'],
  'rummy': ['Rummy', 'رومي'],
  'donkey': ['Donkey', 'حمار'],
  'jackaroo': ['Jackaroo', 'جاكارو'],
  'ludo': ['Ludo', 'لودو'],
  'snakes_ladders': ['Snakes & Ladders', 'السلم والثعبان'],
  'sequence': ['Sequence', 'سيكوينس'],
  'trivia_g5': ['Grade 5', 'الصف الخامس']
};
const core = {'uno', 'bluff', 'trivia_g5'};
final lang = StateProvider<String?>((ref) => null);
late SharedPreferences prefs;
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  hapticsEnabled = prefs.getBool("haptics") ?? true;
  effectsEnabled = prefs.getBool("effects") ?? true;
  runApp(ProviderScope(
      overrides: [lang.overrideWith((ref) => prefs.getString('lang'))],
      child: const Majlis()));
}

final router = GoRouter(routes: [
  GoRoute(
      path: '/', builder: (_, s) => Home(code: s.uri.queryParameters['code'])),
  GoRoute(
      path: '/join',
      builder: (_, s) => Home(code: s.uri.queryParameters['code']))
]);

class Majlis extends ConsumerWidget {
  const Majlis({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = ref.watch(lang) ?? 'ar';
    return MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: router,
        locale: Locale(l),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: ThemeData(
            brightness: Brightness.dark,
            scaffoldBackgroundColor: bg,
            fontFamily: l == 'ar' ? 'Plex' : 'Jakarta',
            fontFamilyFallback: const ['Plex', 'Jakarta', 'Symbols'],
            colorScheme: const ColorScheme.dark(
                primary: mint,
                onPrimary: bg,
                secondary: gold,
                surface: surface,
                error: rose),
            appBarTheme: const AppBarTheme(backgroundColor: bg),
            inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: surface,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16))),
            filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                    minimumSize: const Size(48, 54),
                    textStyle: TextStyle(
                        fontFamily: l == 'ar' ? 'Plex' : 'Jakarta',
                        fontFamilyFallback: const [
                          'Plex',
                          'Jakarta',
                          'Symbols'
                        ],
                        fontWeight: FontWeight.w800,
                        fontSize: 16)))));
  }
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key, this.code});
  final String? code;
  @override
  ConsumerState<Home> createState() => _Home();
}

class _Home extends ConsumerState<Home> {
  final phone = TextEditingController(),
      otp = TextEditingController(),
      name = TextEditingController();
  final http = Dio(BaseOptions(
      baseUrl: '$api/v1/',
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 10)));
  bool sent = false, busy = false;
  String? token, uid, mode;
  String? refreshToken;
  int avatar = 0;
  String prefix = '+966', level = 'Medium';
  List catalog = [];
  Packs? packs;
  final progress = <String, double>{};
  String tr(Msg message) => message.forArabic(ref.read(lang) == 'ar');
  String t(String en, String ar) => ref.read(lang) == 'en' ? en : ar;
  String title(String id) => games[id]![ref.read(lang) == 'en' ? 0 : 1];
  @override
  void initState() {
    super.initState();
    http.interceptors.add(QueuedInterceptorsWrapper(onError: (e, next) async {
      final req = e.requestOptions;
      final stored = refreshToken;
      if (e.response?.statusCode != 403 ||
          stored == null ||
          req.extra['retried'] == true ||
          req.path.startsWith('auth/') ||
          e.response?.data != 'FORBIDDEN') {
        next.next(e);
        return;
      }
      final recovery = Dio(BaseOptions(
          baseUrl: http.options.baseUrl,
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 10)));
      try {
        if (req.headers['Authorization'] == 'Bearer $token') {
          final r = await recovery
              .post('auth/refresh', data: {'refreshToken': stored});
          token = r.data['accessToken'];
          refreshToken = r.data['refreshToken'];
          http.options.headers['Authorization'] = 'Bearer $token';
        }
        req.extra['retried'] = true;
        req.headers['Authorization'] = 'Bearer $token';
        next.resolve(await recovery.fetch(req));
      } on DioException catch (failure) {
        next.next(failure);
      } finally {
        recovery.close();
      }
    }));
    guest = widget.code == null && (prefs.getBool('offlineHome') ?? false);
    level = prefs.getString('difficulty') ?? 'Medium';
    avatar = prefs.getInt('avatar') ?? 0;
    name.text = prefs.getString('name') ?? '';
    uid = prefs.getString('uid');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  @override
  void dispose() {
    purchases?.cancel();
    phone.dispose();
    otp.dispose();
    name.dispose();
    http.close(force: true);
    super.dispose();
  }

  Future<void> load() async {
    try {
      final root = await getApplicationSupportDirectory();
      packs = Packs(Directory('${root.path}/packs'),
          const String.fromEnvironment('PACK_PUBLIC'));
      catalog = jsonDecode(prefs.getString('manifest') ?? '[]');
      if (mounted) {
        setState(() {});
      }
      catalog = (await http.get('packs/manifest')).data;
      await prefs.setString('manifest', jsonEncode(catalog));
      if (mounted) {
        setState(() {});
      }
    } catch (_) {/* Bundled games remain available offline. */}
  }

  void error(Object e) {
    if (!mounted) {
      return;
    }
    final text = e is DioException && e.response?.statusCode == 403
        ? tr(Msg.labelAccessDeniedCheckYourCodeOr)
        : tr(Msg.labelCouldNotConnectCheckTheService);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) {
      return;
    }
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      error(e);
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> language(String l) async {
    await prefs.setString('lang', l);
    if (mounted) {
      ref.read(lang.notifier).state = l;
    }
  }

  Widget welcome() =>
      ListView(padding: const EdgeInsets.symmetric(vertical: 28), children: [
        const Center(
            child: Text('مَجْلِس   ✦   MAJLIS',
                style: TextStyle(
                    color: gold,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 2))),
        const SizedBox(height: 260, child: CustomPaint(painter: Oasis())),
        const Text('حيّاك في المجلس',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: 'Plex', fontSize: 32, fontWeight: FontWeight.bold)),
        const Text('Welcome to Majlis',
            textAlign: TextAlign.center,
            style:
                TextStyle(fontFamily: 'Jakarta', color: cream, fontSize: 18)),
        const SizedBox(height: 28),
        for (final l in ['ar', 'en'])
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 7),
              child: Directionality(
                  textDirection:
                      l == 'ar' ? TextDirection.rtl : TextDirection.ltr,
                  child: ListTile(
                      onTap: () => language(l),
                      tileColor: surface,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                          side: BorderSide(
                              color: l == 'ar' ? gold : Colors.white12)),
                      contentPadding: const EdgeInsets.all(18),
                      leading: CircleAvatar(
                          backgroundColor: felt,
                          foregroundColor: gold,
                          child: Text(l == 'ar' ? 'ض' : 'A')),
                      title: Text(l == 'ar' ? 'العربية' : 'English',
                          style: const TextStyle(
                              fontSize: 22, fontWeight: FontWeight.bold)),
                      subtitle: Text(l == 'ar'
                          ? 'المملكة العربية السعودية'
                          : 'Play in English'),
                      trailing: const Icon(Icons.arrow_forward, color: mint))))
      ]);
  Future<void> login() async {
    final number = prefix + phone.text.replaceFirst(RegExp('^0+'), '');
    if (!sent) {
      await http.post('auth/otp/request',
          data: {'phoneE164': number, 'lang': ref.read(lang)});
      sent = true;
      return;
    }
    final r = (await http.post('auth/otp/verify',
            data: {'phoneE164': number, 'code': otp.text}))
        .data;
    token = r['accessToken'];
    refreshToken = r['refreshToken'];
    uid = r['user']['id'];
    http.options.headers['Authorization'] = 'Bearer $token';
    if (billingEnabled) {
      purchases ??= InAppPurchase.instance.purchaseStream
          .listen(handlePurchases, onError: error);
    }
    await prefs.setString('uid', uid!);
    await prefs.setInt('avatar', avatar);
    await prefs.setString('name', name.text);
    await http.patch('profile',
        data: {'displayName': name.text, 'avatarId': 'portrait_$avatar'});
    try {
      final pass = await http.post('billing/host-pass');
      await prefs.setString('hostPass', jsonEncode(pass.data));
    } on DioException catch (e) {
      if (e.response?.statusCode == 403) {
        await prefs.remove('hostPass');
      }
    }
    if (widget.code != null) {
      await joinCode(widget.code!);
    }
  }

  StreamSubscription<List<PurchaseDetails>>? purchases;
  static const products = {'majlis_host_monthly', 'majlis_host_yearly'};
  Future<void> handlePurchases(List<PurchaseDetails> events) async {
    if (!billingEnabled || token == null) return;
    for (final purchase in events) {
      if (!products.contains(purchase.productID)) {
        continue;
      }
      if (purchase.status == PurchaseStatus.error) {
        error(purchase.error ?? StateError('STORE_ERROR'));
        continue;
      }
      if (purchase.status != PurchaseStatus.purchased &&
          purchase.status != PurchaseStatus.restored) {
        continue;
      }
      try {
        final verification = await http.post('billing/verify', data: {
          'platform': Platform.isIOS ? 'ios' : 'android',
          'productId': purchase.productID,
          'proof': Platform.isIOS
              ? purchase.purchaseID
              : purchase.verificationData.serverVerificationData
        });
        if (verification.data['verified'] != true) {
          throw StateError('UNVERIFIED');
        }
        final pass = await http.post('billing/host-pass');
        if (!await validPass(
            MapJson.from(pass.data),
            const String.fromEnvironment('HOST_PUBLIC'),
            uid ?? '',
            DateTime.now().millisecondsSinceEpoch ~/ 1000)) {
          throw StateError('PASS_REQUIRED');
        }
        await prefs.setString('hostPass', jsonEncode(pass.data));
        if (purchase.pendingCompletePurchase) {
          await InAppPurchase.instance.completePurchase(purchase);
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(tr(Msg.labelHostPassActivated))));
        }
      } catch (e) {
        error(e);
      }
    }
  }

  Future<void> store() async {
    if (!billingEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(t('Purchases are disabled in this test build.',
              'المشتريات معطلة في النسخة التجريبية.'))));
      return;
    }
    final billing = InAppPurchase.instance;
    if (!await billing.isAvailable()) {
      throw StateError('STORE_UNAVAILABLE');
    }
    final result = await billing.queryProductDetails(products);
    if (!mounted) {
      return;
    }
    await showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.workspace_premium, color: gold),
                  title: Text(tr(Msg.labelOfflineHostPass)),
                  subtitle: Text(tr(Msg.labelOnlyTheHostSubscribesGuestsJoin))),
              if (result.productDetails.isEmpty)
                Text(tr(Msg.labelSubscriptionsUnavailable)),
              for (final product in result.productDetails)
                ListTile(
                    title: Text(product.title),
                    subtitle: Text(product.description),
                    trailing: Text(product.price),
                    onTap: () async {
                      Navigator.pop(ctx);
                      try {
                        await billing.buyNonConsumable(
                            purchaseParam: PurchaseParam(
                                productDetails: product,
                                applicationUserName: uid));
                      } catch (e) {
                        error(e);
                      }
                    }),
              TextButton(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    try {
                      await billing.restorePurchases(applicationUserName: uid);
                    } catch (e) {
                      error(e);
                    }
                  },
                  child: Text(tr(Msg.labelRestorePurchases)))
            ])));
  }

  bool guest = false;
  Widget account() => ListView(padding: const EdgeInsets.all(22), children: [
        Align(
            alignment: AlignmentDirectional.centerStart,
            child: IconButton(
                onPressed: () => language(t('ar', 'en')),
                icon: const Icon(Icons.language, color: gold))),
        Text(tr(Msg.labelYourSeatAwaits),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        FilledButton.icon(
            onPressed: busy
                ? null
                : () {
                    prefs.setBool('offlineHome', true);
                    prefs.setInt('avatar', avatar);
                    setState(() => guest = true);
                  },
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(tr(Msg.labelContinueOffline))),
        const SizedBox(height: 8),
        Text(
            t('All 11 games and the Majlis Cup work offline.',
                'كل الألعاب الـ١١ وكأس المجلس متاحة دون اتصال.'),
            textAlign: TextAlign.center),
        if (api.startsWith('http://10.0.2.2'))
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                  t('Test build · Online sign-in requires the development server. Use test details only.',
                      'نسخة تجريبية · يتطلب تسجيل الدخول خادم التطوير. استخدم بيانات تجريبية فقط.'),
                  style: const TextStyle(color: gold))),
        const Divider(height: 24),
        Text(tr(Msg.labelChooseYourMajlisPortrait),
            style: const TextStyle(color: gold)),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 8, children: [
          for (int i = 0; i < 12; i++)
            InkWell(
                onTap: () => setState(() => avatar = i),
                child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                            width: 2,
                            color: i == avatar ? mint : Colors.transparent)),
                    child: Avatar(i, size: 42)))
        ]),
        const SizedBox(height: 18),
        TextField(
            controller: name,
            maxLength: 28,
            decoration: InputDecoration(labelText: tr(Msg.labelDisplayName))),
        Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              DropdownButton<String>(
                  value: prefix,
                  items: [
                    for (final v in [
                      '+966',
                      '+971',
                      '+965',
                      '+974',
                      '+973',
                      '+968',
                      '+20',
                      '+44',
                      '+1',
                      '+91',
                      '+92'
                    ])
                      DropdownMenuItem(value: v, child: Text(v))
                  ],
                  onChanged: sent ? null : (v) => setState(() => prefix = v!)),
              const SizedBox(width: 12),
              Expanded(
                  child: TextField(
                      controller: phone,
                      enabled: !sent,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                          labelText: tr(Msg.labelMobileNumber))))
            ])),
        if (sent)
          TextField(
              controller: otp,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.number,
              autofillHints: const [AutofillHints.oneTimeCode],
              maxLength: 6,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(labelText: tr(Msg.labelSmsCode))),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: busy ? null : () => run(login),
            child: Text(sent ? tr(Msg.labelVerify) : tr(Msg.labelSendCode))),
        if (sent)
          TextButton(
              onPressed: () => setState(() => sent = false),
              child: Text(tr(Msg.labelChangeNumber))),
      ]);
  MapJson? item(String id) =>
      catalog.where((v) => v['gameId'] == id).firstOrNull;
  bool ready(String id) =>
      core.contains(id) ||
      item(id) != null && packs!.dir(item(id)!).existsSync();
  Future<void> install(String id) async {
    if (item(id) == null) {
      await load();
    }
    if (item(id) == null) {
      throw StateError('MANIFEST');
    }
    try {
      await packs!.download(item(id)!, (v) {
        if (mounted) {
          setState(() => progress[id] = v);
        }
      });
    } finally {
      if (mounted) {
        setState(() => progress.remove(id));
      }
    }
  }

  Future<void> joinCode(String code) async {
    final id = (await http.post('rooms/$code/join')).data['roomId'];
    final room = (await http.get('rooms/$id')).data;
    if (!ready(room['gameId'])) {
      await install(room['gameId']);
    }
    await open(room['gameId'], 'private', id: id, code: code);
  }

  Future<void> open(String game, String kind,
      {String? id, String? code, Uri? invite, LocalHost? host}) async {
    if (!mounted) {
      return;
    }
    final asset = item(game);
    final art = asset == null || core.contains(game)
        ? null
        : File('${packs!.dir(asset).path}/textures/felt@2x.webp');
    if (kind == 'solo') {
      await prefs.setString('lastSolo', game);
      if (!mounted) return;
    }
    final feltFile = art != null && await art.exists() ? art : null;
    if (!mounted) return;
    final next = await Navigator.push<String>(
        context,
        MaterialPageRoute<String>(
            builder: (_) => Arena(
                saves: kind == 'solo' ? prefs : null,
                game: game,
                feltArt: feltFile,
                kind: kind,
                level: level,
                avatar: avatar,
                http: http,
                id: id,
                code: code,
                token: token,
                invite: invite,
                host: host)));
    if (mounted &&
        kind == 'solo' &&
        next != null &&
        next == SoloRecord(prefs).next) {
      await open(next, 'solo');
    }
  }

  Future<void> play(String game, String kind) async {
    if (kind == 'solo') {
      await open(game, kind);
      return;
    }
    if (kind == 'offline') {
      final host = LocalHost();
      final ip = (await NetworkInterface.list(type: InternetAddressType.IPv4))
          .expand((n) => n.addresses)
          .firstWhere((a) => privateAddress(a.address))
          .address;
      final invite = await host.start(
          cert: jsonDecode(prefs.getString('hostPass') ?? '{}'),
          key: const String.fromEnvironment('HOST_PUBLIC'),
          uid: uid ?? '',
          ip: ip,
          game: game,
          players: 4,
          stopMedia: media.leave);
      await open(game, kind, invite: invite, host: host);
      return;
    }
    if (token == null) {
      setState(() => guest = false);
      return;
    }
    if (kind == 'private') {
      final r = (await http.post('rooms', data: {
        'gameId': game,
        'mode': kind,
        'maxPlayers': 4,
        'botDifficulty': level.toLowerCase(),
        'allowOpenMic': false
      }))
          .data;
      await open(game, kind, id: r['roomId'], code: r['roomCode']);
    } else {
      while (mounted && mode == 'random') {
        final r =
            (await http.post('matchmaking/enqueue', data: {'gameId': game}))
                .data;
        if (r['roomId'] != null) {
          if (mode == kind) {
            await open(game, kind, id: r['roomId']);
          }
          return;
        }
        await Future.delayed(const Duration(seconds: 2));
      }
    }
  }

  Future<void> choose(String id) async {
    if (mode != null && !ready(id)) {
      await install(id);
    }
    if (!mounted) {
      return;
    }
    await play(id, mode ?? 'solo');
  }

  Future<void> offline() async {
    final invite = await Navigator.push<Uri>(context,
        MaterialPageRoute(builder: (_) => Nearby(ar: ref.read(lang) == 'ar')));
    if (invite == null) {
      return;
    }
    if (invite.host == 'host') {
      setState(() => mode = 'offline');
      return;
    }
    await media.leave();
    await open('uno', 'offline', invite: invite);
  }

  Widget quick(
          IconData icon, String title, String sub, String value, Color tint) =>
      Expanded(
          child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Material(
                  color: mode == value ? felt : surface,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () async {
                        if (value == 'offline') {
                          await run(offline);
                        } else {
                          setState(() => mode = mode == value ? null : value);
                        }
                      },
                      child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 3, vertical: 16),
                          child: Column(children: [
                            Icon(icon, color: tint, size: 30),
                            const SizedBox(height: 10),
                            Text(title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            Text(sub,
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11, color: tint))
                          ]))))));
  Future<void> profile() async {
    final r = SoloRecord(prefs);
    final game = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
            builder: (_, refresh) => SafeArea(
                child: SizedBox(
                    height: MediaQuery.sizeOf(ctx).height * .78,
                    child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        children: [
                          Text(t('Solo profile', 'الملف الفردي'),
                              style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: cream)),
                          Text(t('On this device', 'على هذا الجهاز')),
                          const SizedBox(height: 12),
                          SizedBox(
                              height: 60,
                              child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  children: [
                                    for (int i = 0; i < 12; i++)
                                      Semantics(
                                          button: true,
                                          selected: avatar == i,
                                          label: t('Avatar ${i + 1}',
                                              'صورة ${i + 1}'),
                                          child: InkWell(
                                              onTap: () {
                                                prefs.setInt('avatar', i);
                                                setState(() => avatar = i);
                                                refresh(() {});
                                              },
                                              child: Container(
                                                  padding:
                                                      const EdgeInsets.all(4),
                                                  decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                          width: 2,
                                                          color: avatar == i
                                                              ? gold
                                                              : Colors
                                                                  .transparent)),
                                                  child: Avatar(i, size: 44))))
                                  ])),
                          const SizedBox(height: 14),
                          Text(t('Level ${1 + r.xp ~/ 100}   ·   ${r.xp} XP',
                              'المستوى ${1 + r.xp ~/ 100}   ·   ${r.xp} نقطة')),
                          const SizedBox(height: 6),
                          LinearProgressIndicator(value: (r.xp % 100) / 100),
                          const SizedBox(height: 10),
                          Text(t(
                              '${r.wins} wins in ${r.played} games   ·   Streak ${r.streak}',
                              '${r.wins} فوز من ${r.played} مباراة   ·   سلسلة الفوز ${r.streak}')),
                          Card(
                              color: felt,
                              child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                            t('Majlis Cup   ·   ${r.trophies} trophies',
                                                'كأس المجلس   ·   ${r.trophies} كؤوس'),
                                            style: const TextStyle(
                                                color: gold,
                                                fontSize: 19,
                                                fontWeight: FontWeight.bold)),
                                        Text(t(
                                            'Win two of three games against bots. Saved games count.',
                                            'افز في لعبتين من ثلاث ضد الكمبيوتر. تُحتسب الألعاب المحفوظة.')),
                                        const SizedBox(height: 8),
                                        for (final (i, id)
                                            in SoloRecord.rounds.indexed)
                                          Row(children: [
                                            Icon(
                                                i < r.stage
                                                    ? Icons.check_circle
                                                    : id == r.next
                                                        ? Icons.play_circle
                                                        : Icons.circle_outlined,
                                                color:
                                                    id == r.next ? gold : mint,
                                                size: 18),
                                            const SizedBox(width: 8),
                                            Text(title(id))
                                          ]),
                                        const SizedBox(height: 8),
                                        if (r.stage >= 0)
                                          Text(t(
                                              '${r.cupWins} wins in ${r.stage} rounds',
                                              '${r.cupWins} فوز في ${r.stage} جولات')),
                                        if (r.stage == 3)
                                          Text(r.cupWins >= 2
                                              ? t('Cup won!', 'فزت بالكأس!')
                                              : t('Cup complete',
                                                  'انتهت البطولة')),
                                        FilledButton(
                                            onPressed: () {
                                              r.start();
                                              Navigator.pop(ctx, r.next);
                                            },
                                            child: Text(r.next == null
                                                ? t('Start cup', 'ابدأ البطولة')
                                                : t('Play ${title(r.next!)}',
                                                    'العب ${title(r.next!)}')))
                                      ]))),
                          for (final id in games.keys)
                            ListTile(
                                title: Text(title(id)),
                                trailing: Text(t(
                                    '${prefs.getInt("wins.$id") ?? 0} / ${prefs.getInt("played.$id") ?? 0} wins',
                                    '${prefs.getInt("wins.$id") ?? 0} فوز من ${prefs.getInt("played.$id") ?? 0}')))
                        ])))));
    if (game != null && mounted) {
      await run(() => play(game, 'solo'));
    }
  }

  void settings() {
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (context) => StatefulBuilder(
            builder: (_, refresh) => SafeArea(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(t('Majlis 2.0 · Test build', 'مجلس ٢٫٠ · نسخة تجريبية'),
                      style: const TextStyle(color: gold)),
                  SwitchListTile(
                      secondary: const Icon(Icons.volume_up_outlined),
                      title: Text(t('Sound effects', 'المؤثرات الصوتية')),
                      value: effectsEnabled,
                      onChanged: (v) {
                        refresh(() => effectsEnabled = v);
                        prefs.setBool('effects', v);
                      }),
                  SwitchListTile(
                      secondary: const Icon(Icons.vibration),
                      title: Text(t('Haptic feedback', 'الاهتزاز')),
                      value: hapticsEnabled,
                      onChanged: (v) {
                        refresh(() => hapticsEnabled = v);
                        prefs.setBool('haptics', v);
                        if (v) HapticFeedback.selectionClick();
                      }),
                ]))));
  }

  Widget spotlight() {
    final recent = prefs.getString('lastSolo');
    final game = games.containsKey(recent) ? recent! : 'baloot';
    final saved = prefs.containsKey(saveKey(game));
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Material(
            color: const Color(0xff124739),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: Color(0xff806539))),
            child: InkWell(
                onTap: () => run(() => play(game, 'solo')),
                child: Stack(
                    alignment: AlignmentDirectional.centerStart,
                    children: [
                      Positioned.fill(
                          child: RepaintBoundary(
                              child: CustomPaint(
                                  painter: Oasis(landscape: true)))),
                      PositionedDirectional(
                          end: 4,
                          top: 12,
                          bottom: 12,
                          width: 142,
                          child: GamePrint(game)),
                      Positioned.fill(
                          child: DecoratedBox(
                              decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                      begin: AlignmentDirectional.centerStart,
                                      end: AlignmentDirectional.centerEnd,
                                      colors: const [
                            Color(0xff123e32),
                            Color(0xe6123e32),
                            Colors.transparent
                          ],
                                      stops: const [
                            0,
                            .36,
                            .75
                          ])))),
                      FractionallySizedBox(
                          widthFactor: .58,
                          child: Padding(
                              padding: const EdgeInsets.all(17),
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(t('Solo table', 'لعب فردي'),
                                        style: const TextStyle(
                                            color: gold,
                                            fontWeight: FontWeight.bold)),
                                    FittedBox(
                                        child: Text(title(game),
                                            style: const TextStyle(
                                                fontSize: 27,
                                                fontWeight: FontWeight.w800,
                                                color: cream))),
                                    const SizedBox(height: 14),
                                    Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 9),
                                        decoration: BoxDecoration(
                                            color: gold,
                                            borderRadius:
                                                BorderRadius.circular(24)),
                                        child: FittedBox(
                                            child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                              const Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: bg),
                                              Text(
                                                  saved
                                                      ? t('Resume', 'متابعة')
                                                      : t('Play now',
                                                          'العب الآن'),
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: bg))
                                            ])))
                                  ])))
                    ]))));
  }

  Widget hub() => ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          InkWell(
              onTap: profile,
              child: Tooltip(
                  message: t('Solo profile', 'الملف الفردي'),
                  child: Avatar(avatar))),
          const SizedBox(width: 10),
          Expanded(
              child: Text(name.text.isEmpty ? tr(Msg.labelMajlis) : name.text,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 22))),
          IconButton(
              tooltip: t('Majlis Cup', 'كأس المجلس'),
              onPressed: profile,
              icon: const Icon(Icons.emoji_events_outlined, color: gold)),
          IconButton(
              tooltip: t('Settings', 'الإعدادات'),
              onPressed: settings,
              icon: const Icon(Icons.tune_rounded)),
          IconButton(
              onPressed: () => language(t('ar', 'en')),
              icon: const Icon(Icons.translate)),
          if (token != null)
            IconButton(
                onPressed: () => run(store),
                icon: const Icon(Icons.workspace_premium, color: gold)),
          if (token == null)
            IconButton(
                onPressed: () {
                  prefs.setBool('offlineHome', false);
                  setState(() => guest = false);
                },
                icon: const Icon(Icons.login))
        ]),
        if (mode == null) spotlight() else const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          quick(Icons.groups_rounded, tr(Msg.labelPrivate),
              tr(Msg.labelVoiceVideo), 'private', gold),
          quick(Icons.radar, tr(Msg.labelNearby), tr(Msg.labelJoinFree),
              'offline', mint),
          quick(Icons.bolt, tr(Msg.labelQuickMatch), tr(Msg.labelNoMedia),
              'random', rose)
        ]),
        const SizedBox(height: 12),
        if (mode == 'random')
          ListTile(
              leading: const Icon(Icons.lock, color: rose),
              title: Text(tr(Msg.labelRandomTableVoiceVideoPttOff)),
              trailing: IconButton(
                  onPressed: () => setState(() => mode = null),
                  icon: const Icon(Icons.close))),
        if (mode == 'offline') Text(tr(Msg.labelHostNearbySignedPassRequired)),
        if (mode == 'private') Text(tr(Msg.labelChooseAGameToCreateA)),
        if (mode == null)
          Row(children: [
            Expanded(
                child: Text(tr(Msg.labelSoloVsBots),
                    style: const TextStyle(
                        color: gold, fontWeight: FontWeight.bold))),
            DropdownButton<String>(
                value: level,
                items: [
                  for (final e in ['Easy', 'Medium', 'Hard'])
                    DropdownMenuItem(
                        value: e,
                        child: Text(t(
                            e,
                            {
                              'Easy': 'سهل',
                              'Medium': 'متوسط',
                              'Hard': 'صعب'
                            }[e]!)))
                ],
                onChanged: (v) {
                  prefs.setString('difficulty', v!);
                  setState(() => level = v);
                })
          ]),
        if (busy) const LinearProgressIndicator(),
        for (int group = 0; group < 3; group++) ...[
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text(
                  [
                    tr(Msg.labelCardGames),
                    tr(Msg.labelBoardGames),
                    tr(Msg.labelQuiz)
                  ][group],
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 20))),
          GridView.count(
              crossAxisCount: 2,
              childAspectRatio: 1.32,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              physics: const NeverScrollableScrollPhysics(),
              shrinkWrap: true,
              children: [
                for (final id in games.keys
                    .skip([0, 6, 10][group])
                    .take([6, 4, 1][group]))
                  tile(id)
              ])
        ]
      ]);
  Widget tile(String id) {
    final saved = mode == null && prefs.containsKey(saveKey(id));
    final downloadable = mode != null && !ready(id);
    return Material(
        color: surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xff264739))),
        child: InkWell(
            onTap: () => progress.containsKey(id)
                ? packs?.active[id]?.cancel()
                : run(() => choose(id)),
            onLongPress: !core.contains(id) && item(id) != null
                ? () => run(() async {
                      if (ready(id)) await packs!.uninstall(item(id)!);
                    })
                : null,
            child: Column(children: [
              Expanded(
                  child: Ink(
                      decoration: BoxDecoration(
                          gradient: RadialGradient(radius: .95, colors: [
                        GamePrint.tint(id).withValues(alpha: .28),
                        surface
                      ])),
                      child: SizedBox.expand(child: GamePrint(id)))),
              Padding(
                  padding: const EdgeInsets.fromLTRB(12, 3, 10, 10),
                  child: Row(children: [
                    Expanded(
                        child: FittedBox(
                            alignment: AlignmentDirectional.centerStart,
                            fit: BoxFit.scaleDown,
                            child: Text(title(id),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16)))),
                    if (progress[id] != null)
                      SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(value: progress[id]))
                    else if (saved)
                      Text(t('Resume', 'متابعة'),
                          style: const TextStyle(color: gold, fontSize: 12))
                    else
                      Icon(
                          downloadable
                              ? Icons.cloud_download_outlined
                              : Icons.play_circle_outline,
                          color: downloadable ? cream : mint,
                          size: 20)
                  ]))
            ])));
  }

  @override
  Widget build(BuildContext context) {
    final language = ref.watch(lang);
    return Scaffold(
        body: SafeArea(
            child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: KeyedSubtree(
                    key: ValueKey([language, guest, token != null].join()),
                    child: language == null
                        ? welcome()
                        : token == null && !guest
                            ? account()
                            : hub()))));
  }
}
