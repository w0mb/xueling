import 'entry.dart';
import 'session.dart';
import 'lodging.dart';
import 'lodging_api.dart';

import 'package:material_ui/material_ui.dart';

import 'translations.dart';

import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadTranslations();
  final prefs = await SharedPreferences.getInstance();
  final session = Session();
  await session.restore();
  runApp(GuideApp(prefs, session: session));
}

class GuideApp extends StatefulWidget {
  final SharedPreferences prefs;
  final String? country;
  final Session? session;
  const GuideApp(this.prefs, {this.country, this.session, super.key});
  @override
  State<GuideApp> createState() => _GuideAppState();
}

class _GuideAppState extends State<GuideApp> with WidgetsBindingObserver {
  late String? preference = widget.prefs.getString('language');
  late String? country = widget.country;
  late final session = widget.session ?? Session();
  late final api = LodgingApi(session, () => language);
  final navigator = GlobalKey<NavigatorState>();
  late bool wasSignedIn;

  void sessionChanged() {
    if (wasSignedIn && !session.signedIn) {
      navigator.currentState?.popUntil((route) => route.isFirst);
    }
    wasSignedIn = session.signedIn;
  }

  String get language => resolveLanguage(
    preference,
    WidgetsBinding.instance.platformDispatcher.locale,
    country: country,
  );

  @override
  void initState() {
    super.initState();
    wasSignedIn = session.signedIn;
    session.addListener(sessionChanged);
    WidgetsBinding.instance.addObserver(this);
    if (!supportedLanguages.contains(preference)) refreshCountry();
  }

  @override
  void dispose() {
    session.removeListener(sessionChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (preference == null) setState(() {});
  }

  Future<void> refreshCountry() async {
    if (country != null) return;
    final result = await detectCountry();
    if (mounted && result != null) setState(() => country = result);
  }

  void changeLanguage(String value) {
    setState(() => preference = value == 'automatic' ? null : value);
    if (preference == null) {
      widget.prefs.remove('language');
      refreshCountry();
    } else {
      widget.prefs.setString('language', value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigator,
      title: translate('appTitle', language),
      locale: language == 'ru' ? const Locale('ru') : const Locale('zh', 'CN'),
      supportedLocales: const [Locale('ru'), Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff205c56)),
        scaffoldBackgroundColor: const Color(0xfff6f4ed),
      ),
      home: EntryPage(
        api,
        changeLanguage,
        (api) => Guide(widget.prefs, changeLanguage, api),
      ),
    );
  }
}

const offers = [
  (
    'transport',
    'transfer',
    'transferInfo',
    'transferQuestion',
    Icons.airport_shuttle,
  ),
  (
    'skiing',
    'lessons',
    'lessonsInfo',
    'lessonsQuestion',
    Icons.downhill_skiing,
  ),
  ('skiing', 'rental', 'rentalInfo', 'rentalQuestion', Icons.snowboarding),
  (
    'experiences',
    'snowmobile',
    'snowmobileInfo',
    'snowmobileQuestion',
    Icons.terrain,
  ),
  ('experiences', 'snowcat', 'snowcatInfo', 'snowcatQuestion', Icons.landscape),
];

class Guide extends StatefulWidget {
  final SharedPreferences prefs;
  final ValueChanged<String> changeLanguage;
  final LodgingApi api;
  const Guide(this.prefs, this.changeLanguage, this.api, {super.key});
  @override
  State<Guide> createState() => _GuideState();
}

class _GuideState extends State<Guide> {
  String tr(String key) =>
      translate(key, Localizations.localeOf(context).languageCode);
  String planLabel(String entry) {
    final parts = entry.split(' · ');
    if (parts.length != 2) return entry;
    final date = DateTime.tryParse(parts.first);
    final label = date == null
        ? parts.first
        : MaterialLocalizations.of(context).formatMediumDate(date);
    return '$label · ${tr(parts.last)}';
  }

  int page = 0;
  String filter = 'accommodation';
  late List<String> plan = widget.prefs.getStringList('plan') ?? [];
  Future<void> save(List<String> next) async {
    final ok = await widget.prefs.setStringList('plan', next);
    if (!mounted) return;
    if (ok) {
      setState(() => plan = next);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('saveFailed'))));
    }
  }

  Future<void> details(int i) async {
    final o = offers[i];
    final add = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 28),
          children: [
            Text(tr(o.$1)),
            Text(tr(o.$2), style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 16),
            Text(tr(o.$3)),
            const Divider(height: 32),
            Text(tr('ask')),
            SelectableText(
              tr(o.$4),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.calendar_month),
              label: Text(tr('pickDate')),
            ),
          ],
        ),
      ),
    );
    if (add != true || !mounted) return;
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 3),
      initialDate: now,
    );
    if (date == null || !mounted) return;
    final entry = '${date.toIso8601String().substring(0, 10)} · ${o.$2}';
    await save({...plan, entry}.toList()..sort());
    if (mounted) setState(() => page = 1);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('appTitle')),
      centerTitle: false,
      actions: [LanguageMenu(widget.changeLanguage)],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: (v) => setState(() => page = v),
      destinations: [
        NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          label: tr('explore'),
        ),
        NavigationDestination(icon: Icon(Icons.event_note), label: tr('plan')),
        NavigationDestination(
          icon: const Icon(Icons.inbox_outlined),
          label: context.words('requests'),
        ),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: page == 2
              ? [
                  LodgingFeed(
                    widget.api,
                    requests: true,
                    key: const ValueKey('requests'),
                  ),
                ]
              : page == 0
              ? [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xff184942),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.landscape_outlined,
                          size: 54,
                          color: Color(0xffe6c895),
                        ),
                        SizedBox(height: 16),
                        Text(
                          tr('resort'),
                          style: TextStyle(
                            fontSize: 36,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          tr('guide'),
                          style: TextStyle(color: Colors.white70, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final f in [
                        'all',
                        'accommodation',
                        'transport',
                        'skiing',
                        'experiences',
                      ])
                        ChoiceChip(
                          label: Text(tr(f)),
                          selected: filter == f,
                          onSelected: (_) => setState(() => filter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (filter == 'all' || filter == 'accommodation')
                    LodgingFeed(widget.api),
                  for (final (i, o) in offers.indexed)
                    if (filter == 'all' || filter == o.$1)
                      Card(
                        child: ListTile(
                          leading: Icon(o.$5),
                          title: Text(tr(o.$2)),
                          subtitle: Text(tr(o.$1)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => details(i),
                        ),
                      ),
                ]
              : [
                  Text(
                    tr('plan'),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(tr('planHint')),
                  const SizedBox(height: 20),
                  if (plan.isEmpty)
                    TextButton(
                      onPressed: () => setState(() {
                        page = 0;
                        filter = 'all';
                      }),
                      child: Text(tr('addFirst')),
                    ),
                  for (final p in plan)
                    Card(
                      child: ListTile(
                        title: Text(planLabel(p)),
                        trailing: IconButton(
                          tooltip: tr('remove'),
                          icon: const Icon(Icons.close),
                          onPressed: () =>
                              save(plan.where((e) => e != p).toList()),
                        ),
                      ),
                    ),
                ],
        ),
      ),
    ),
  );
}
