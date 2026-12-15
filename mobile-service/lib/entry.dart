import 'package:material_ui/material_ui.dart';

import 'lodging_api.dart';
import 'auth_page.dart';
import 'lodging.dart';
import 'translations.dart';

class EntryPage extends StatefulWidget {
  final LodgingApi api;
  final ValueChanged<String> changeLanguage;
  final Widget Function(LodgingApi) guest;
  const EntryPage(this.api, this.changeLanguage, this.guest, {super.key});

  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  LodgingApi get api => widget.api;

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(
          translate('appTitle', Localizations.localeOf(context).languageCode),
        ),
        actions: [LanguageMenu(widget.changeLanguage)],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: CustomPaint(
                      painter: const _Peaks(),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 28, 24, 124),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tr('resortUpper'),
                              style: const TextStyle(
                                color: Color(0xfff0d09b),
                                letterSpacing: 3,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              tr('yourPlans'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  SessionButton(api.session),
                  const SizedBox(height: 12),
                  _choice(
                    Icons.add_home_work_outlined,
                    tr('createListing'),
                    tr('manageListing'),
                    () => HostPage(api, widget.changeLanguage),
                    requiresLogin: true,
                  ),
                  const SizedBox(height: 12),
                  _choice(
                    Icons.travel_explore,
                    tr('bookLodging'),
                    tr('chooseStay'),
                    () => widget.guest(api),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(
    IconData icon,
    String title,
    String subtitle,
    Widget Function() open, {
    bool requiresLogin = false,
  }) {
    const green = Color(0xff184942);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          if (requiresLogin && !api.session.signedIn) {
            await openAuth(context, api.session);
            if (!mounted || !api.session.signedIn) return;
          }
          if (context.mounted) {
            Navigator.push(context, MaterialPageRoute(builder: (_) => open()));
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: const Color(0xffe6efe6),
                foregroundColor: green,
                radius: 23,
                child: Icon(icon),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        color: green,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xff576864),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: green),
            ],
          ),
        ),
      ),
    );
  }
}

class _Peaks extends CustomPainter {
  const _Peaks();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff184942);
    canvas.drawRect(Offset.zero & size, paint);
    canvas.translate(0, size.height - 128);
    canvas.scale(size.width / 360, 1);
    canvas.drawCircle(
      const Offset(283, 51),
      29,
      paint..color = const Color(0xffebc88e),
    );
    void ridge(int color, List<Offset> points) {
      final path = Path()
        ..addPolygon([
          ...points,
          const Offset(360, 130),
          const Offset(0, 130),
        ], true);
      canvas.drawPath(path, paint..color = Color(color));
    }

    ridge(0xff66998e, const [
      Offset(0, 82),
      Offset(66, 43),
      Offset(120, 76),
      Offset(204, 8),
      Offset(261, 62),
      Offset(310, 35),
      Offset(360, 73),
    ]);
    canvas.drawPath(
      Path()..addPolygon(const [
        Offset(156, 47),
        Offset(204, 8),
        Offset(239, 41),
        Offset(210, 30),
        Offset(199, 41),
        Offset(192, 33),
      ], true),
      paint..color = const Color(0xfff6f4ed),
    );
    ridge(0xff366f67, const [
      Offset(0, 61),
      Offset(80, 98),
      Offset(132, 63),
      Offset(235, 105),
      Offset(320, 56),
      Offset(360, 76),
    ]);
    ridge(0xff103932, const [
      Offset(0, 86),
      Offset(105, 115),
      Offset(197, 89),
      Offset(255, 104),
      Offset(360, 77),
    ]);
  }

  @override
  bool shouldRepaint(_Peaks oldDelegate) => false;
}
