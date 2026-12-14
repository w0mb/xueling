import 'package:material_ui/material_ui.dart';

import 'translations.dart';

import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(GuideApp(prefs));
}

class GuideApp extends StatefulWidget {
  final SharedPreferences prefs;
  const GuideApp(this.prefs, {super.key});
  @override
  State<GuideApp> createState() => _GuideAppState();
}

class _GuideAppState extends State<GuideApp> {
  late String language = widget.prefs.getString('language') ?? 'ru';
  void changeLanguage(String value) {
    setState(() => language = value);
    widget.prefs.setString('language', value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: translate('雪岭手记', language),
    locale: language == 'ru' ? const Locale('ru') : const Locale('zh', 'CN'),
    supportedLocales: const [Locale('ru'), Locale('zh', 'CN')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff205c56)),
      scaffoldBackgroundColor: const Color(0xfff6f4ed),
    ),
    home: Guide(widget.prefs, changeLanguage),
  );
}

const offers = [
  (
    '住宿',
    '山间木屋',
    '适合结伴旅行。预订前可询问卧室数量、供暖和前往雪场的方式。',
    'Сколько спален в доме?',
    Icons.cabin,
  ),
  (
    '住宿',
    '双人客房',
    '适合双人短住。请向酒店确认早餐、入住时间和雪具寄存。',
    'Можно оставить лыжи в отеле?',
    Icons.hotel,
  ),
  (
    '交通',
    '机场接送',
    '向司机提供航班号、目的地和雪具数量，提前确认总价。',
    'В машине есть место для лыж?',
    Icons.airport_shuttle,
  ),
  (
    '滑雪',
    '滑雪课程',
    '选择双板或单板，联系教练确认授课语言与集合地点。',
    'На каком языке проходит занятие?',
    Icons.downhill_skiing,
  ),
  (
    '滑雪',
    '雪具租赁',
    '准备好身高、体重和鞋码，取装备时确认归还时间。',
    'Во сколько нужно вернуть снаряжение?',
    Icons.snowboarding,
  ),
  (
    '体验',
    '雪地摩托',
    '向运营方确认路线、时长、防寒装备和乘坐要求。',
    'Что входит в стоимость поездки?',
    Icons.terrain,
  ),
  (
    '体验',
    '雪地履带车',
    '出发前询问当天路线、集合地点及天气变化时的安排。',
    'Где место встречи?',
    Icons.landscape,
  ),
];

class Guide extends StatefulWidget {
  final SharedPreferences prefs;
  final ValueChanged<String> changeLanguage;
  const Guide(this.prefs, this.changeLanguage, {super.key});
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
  String filter = '全部';
  late List<String> plan = widget.prefs.getStringList('plan') ?? [];
  Future<void> save(List<String> next) async {
    final ok = await widget.prefs.setStringList('plan', next);
    if (!mounted) return;
    if (ok) {
      setState(() => plan = next);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('保存失败，请重试'))));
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
            Text(tr('可以这样问')),
            SelectableText(
              o.$4,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.calendar_month),
              label: Text(tr('选择日期，加入行程')),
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
      title: Text(tr('雪岭手记')),
      centerTitle: false,
      actions: [
        PopupMenuButton<String>(
          tooltip: tr('语言'),
          initialValue: Localizations.localeOf(context).languageCode,
          icon: const Icon(Icons.language),
          onSelected: widget.changeLanguage,
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'ru', child: Text('Русский')),
            PopupMenuItem(value: 'zh', child: Text('简体中文')),
          ],
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: page,
      onDestinationSelected: (v) => setState(() => page = v),
      destinations: [
        NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          label: tr('探索'),
        ),
        NavigationDestination(icon: Icon(Icons.event_note), label: tr('我的行程')),
      ],
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: page == 0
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
                          tr('谢列格什'),
                          style: TextStyle(
                            fontSize: 36,
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          tr('西伯利亚滑雪旅行指南'),
                          style: TextStyle(color: Colors.white70, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final f in ['全部', '住宿', '交通', '滑雪', '体验'])
                        ChoiceChip(
                          label: Text(tr(f)),
                          selected: filter == f,
                          onSelected: (_) => setState(() => filter = f),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final (i, o) in offers.indexed)
                    if (filter == '全部' || filter == o.$1)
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
                    tr('我的行程'),
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(tr('个人计划保存在此设备上。加入行程不会提交预订。')),
                  const SizedBox(height: 20),
                  if (plan.isEmpty)
                    TextButton(
                      onPressed: () => setState(() => page = 0),
                      child: Text(tr('去探索，添加第一项活动')),
                    ),
                  for (final p in plan)
                    Card(
                      child: ListTile(
                        title: Text(planLabel(p)),
                        trailing: IconButton(
                          tooltip: tr('移除'),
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
