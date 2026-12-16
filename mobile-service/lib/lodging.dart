import 'package:material_ui/material_ui.dart';

import 'lodging_api.dart';
import 'auth_page.dart';
import 'chat.dart';
import 'session.dart';
import 'translations.dart';

class LanguageMenu extends StatelessWidget {
  final ValueChanged<String> change;
  const LanguageMenu(this.change, {super.key});
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: context.words('language'),
    icon: const Icon(Icons.language),
    onSelected: change,
    itemBuilder: (_) => [
      for (final code in ['automatic', 'ru', 'zh'])
        PopupMenuItem(value: code, child: Text(context.words(code))),
    ],
  );
}

String failure(BuildContext context, Object e) {
  final tr = context.words;
  return switch (e is ApiFailure ? e.code : '') {
    'own_listing' => tr('ownListing'),
    'unavailable' => tr('unavailable'),
    'expired' || 'invalid_dates' => tr('invalidDates'),
    'capacity' => tr('capacityError'),
    'already_decided' => tr('alreadyDecided'),
    'invalid' => tr('invalid'),
    'forbidden' => tr('forbidden'),
    'storage' => tr('storage'),
    'invalid_session' => tr('sessionExpired'),
    'account_blocked' => tr('blocked'),
    'invalid_input' => tr('invalid'),
    _ => tr('offline'),
  };
}

class HostPage extends StatefulWidget {
  final LodgingApi api;
  final ValueChanged<String> change;
  const HostPage(this.api, this.change, {super.key});
  @override
  State<HostPage> createState() => _HostPageState();
}

class _HostPageState extends State<HostPage> {
  int tab = 0;
  int revision = 0;
  Future<void> publish() async {
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => StayForm(widget.api)),
    );
    if (mounted && added == true) {
      setState(() {
        revision++;
        tab = 0;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.words('published'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    final listings = tr('myListings');
    final requests = tr('requests');
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('hostCenter')),
        actions: [LanguageMenu(widget.change)],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            label: listings,
          ),
          NavigationDestination(
            icon: const Icon(Icons.inbox_outlined),
            label: requests,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              if (tab == 0) ...[
                FilledButton.icon(
                  onPressed: publish,
                  icon: const Icon(Icons.add),
                  label: Text(tr('newListing')),
                ),
                const SizedBox(height: 16),
              ],
              LodgingFeed(
                widget.api,
                host: true,
                requests: tab == 1,
                key: ValueKey((tab, revision)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SessionButton extends StatelessWidget {
  final Session session;
  const SessionButton(this.session, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, child) => Column(
      children: [
        if (session.message != null)
          Text(context.words(session.message!), textAlign: TextAlign.center),
        if (session.busy)
          const LinearProgressIndicator()
        else
          OutlinedButton.icon(
            onPressed: session.signedIn
                ? session.logout
                : () => openAuth(context, session),
            icon: Icon(session.signedIn ? Icons.logout : Icons.login),
            label: Text(context.words(session.signedIn ? 'logout' : 'login')),
          ),
      ],
    ),
  );
}

class LodgingFeed extends StatelessWidget {
  final LodgingApi api;
  final bool host, requests;
  const LodgingFeed(
    this.api, {
    this.host = false,
    this.requests = false,
    super.key,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: api.session,
    builder: (context, child) => api.session.signedIn
        ? _AuthenticatedFeed(api, host: host, requests: requests)
        : SessionButton(api.session),
  );
}

class _AuthenticatedFeed extends StatefulWidget {
  final LodgingApi api;
  final bool host, requests;
  const _AuthenticatedFeed(
    this.api, {
    required this.host,
    required this.requests,
  });
  @override
  State<_AuthenticatedFeed> createState() => _LodgingFeedState();
}

class _LodgingFeedState extends State<_AuthenticatedFeed> {
  late Future<List<Json>> rows = load();
  bool busy = false;
  Future<List<Json>> load() => widget.api.fetch(
    widget.requests
        ? '/bookings?role=${widget.host ? "host" : "guest"}'
        : widget.host
        ? '/listings?mine=true'
        : '/listings',
  );
  void refresh() => setState(() => rows = load());

  Future<void> decide(int id, String status) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.api.decide(id, status);
      if (mounted) refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failure(context, e))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> open(Json item) async {
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => StayForm(widget.api, listing: item)),
    );
    if (sent == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.words('requestSent'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    final title = widget.requests
        ? tr('requests')
        : widget.host
        ? tr('myListings')
        : tr('localLodging');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            IconButton(
              onPressed: busy ? null : refresh,
              tooltip: tr('refresh'),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        FutureBuilder<List<Json>>(
          future: rows,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return Text(failure(context, snapshot.error!));
            }
            final items = snapshot.requireData;
            if (items.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  widget.requests
                      ? tr('noBookings')
                      : widget.host
                      ? tr('addListingHint')
                      : tr('noListings'),
                ),
              );
            }
            return Column(
              children: [
                for (final item in items)
                  widget.requests ? booking(item) : listing(item),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget listing(Json item) {
    final tr = context.words;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.cottage_outlined),
        title: Text(item['title']),
        subtitle: Text(
          "${item['area']} · ${item['capacity']} ${tr('persons')}\n${item['price']} ₽ / ${tr('night')}",
        ),
        isThreeLine: true,
        trailing: widget.host ? null : const Icon(Icons.chevron_right),
        onTap: widget.host ? null : () => open(item),
      ),
    );
  }

  Widget booking(Json item) {
    final tr = context.words;
    final place = item['listing'];
    final status = item['status'];
    final label = switch (status) {
      'confirmed' => tr('confirmed'),
      'declined' => tr('declined'),
      'cancelled' => tr('cancelled'),
      _ => tr('pending'),
    };
    final date = MaterialLocalizations.of(context).formatShortDate;
    final start = DateTime.parse(item['arrival']);
    final end = DateTime.parse(item['departure']);
    final total = place['price'] * nights(start, end);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              label,
              style: TextStyle(
                color: status == 'pending'
                    ? const Color(0xff865409)
                    : const Color(0xff184942),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(place['title'], style: Theme.of(context).textTheme.titleLarge),
            Text(place['area']),
            Text('${date(start)} — ${date(end)}'),
            Text("${tr('guests')}: ${item['guests']} · $total ₽"),
            SelectableText("${tr('contact')}: ${item['contact']}"),
            OutlinedButton.icon(
              icon: const Icon(Icons.chat_bubble_outline),
              label: Text(tr(widget.host ? 'chatGuest' : 'chatHost')),
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => BookingChat(
                    widget.api.session, item['id'], place['title'],
                  ),
                ),
              ),
            ),
            if (status == 'pending') ...[
              const SizedBox(height: 10),
              if (widget.host)
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => decide(item['id'], 'confirmed'),
                      child: Text(tr('confirm')),
                    ),
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => decide(item['id'], 'declined'),
                      child: Text(tr('decline')),
                    ),
                  ],
                )
              else
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => decide(item['id'], 'cancelled'),
                  child: Text(tr('cancel')),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

int nights(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

class StayForm extends StatefulWidget {
  final LodgingApi api;
  final Json? listing;
  const StayForm(this.api, {this.listing, super.key});
  @override
  State<StayForm> createState() => _StayFormState();
}

class _StayFormState extends State<StayForm> {
  final form = GlobalKey<FormState>();
  final data = <String, dynamic>{};
  DateTimeRange? range;
  String? error;
  bool busy = false;
  Future<void> pick() async {
    final now = DateTime.now().toUtc().add(const Duration(hours: 7));
    final today = DateTime(now.year, now.month, now.day);
    final dates = await showDateRangePicker(
      context: context,
      firstDate: today,
      currentDate: today,
      lastDate: DateTime(now.year + 3, now.month, now.day),
      initialDateRange: range,
    );
    if (!mounted || dates == null) return;
    setState(() {
      range = dates.end.isAfter(dates.start) ? dates : null;
      error = range == null ? context.words('minimumNight') : null;
    });
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    final place = widget.listing;
    if (place != null && range == null) {
      setState(() => error = context.words('datesRequired'));
      return;
    }
    form.currentState!.save();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (place == null) {
        await widget.api.publish(data);
      } else {
        data['arrival'] = range!.start.toIso8601String().substring(0, 10);
        data['departure'] = range!.end.toIso8601String().substring(0, 10);
        await widget.api.book(place['id'], data);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = failure(context, e);
        });
      }
    }
  }

  Widget field(
    String name,
    String label,
    int length, {
    int? limit,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      enabled: !busy,
      initialValue: name == 'guests' ? '1' : null,
      maxLength: length,
      maxLines: lines,
      keyboardType: limit != null
          ? TextInputType.number
          : lines > 1
          ? TextInputType.multiline
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        final v = value!.trim();
        if (v.isEmpty) return context.words('required');
        if (name == 'contact' && v.length < 3) {
          return context.words('minLength');
        }
        if (limit != null) {
          final n = int.tryParse(v, radix: 10) ?? 0;
          if (n < 1 || n > limit) {
            return context
                .words('integerRange')
                .replaceAll('{limit}', '$limit');
          }
        }
        return null;
      },
      onSaved: (value) => data[name] = limit == null
          ? value!.trim()
          : int.parse(value!.trim(), radix: 10),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = context.words;
    final place = widget.listing;
    final dates = range;
    final date = MaterialLocalizations.of(context).formatShortDate;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(place == null ? tr('newListing') : tr('stayRequest')),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Form(
              key: form,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (place == null) ...[
                    field('title', tr('listingTitle'), 80),
                    field('area', tr('area'), 120),
                    field('description', tr('description'), 1500, lines: 4),
                    field('price', tr('nightPrice'), 8, limit: 10000000),
                    field('capacity', tr('maxGuests'), 3, limit: 100),
                  ] else ...[
                    Text(place['title'], style: theme.textTheme.headlineSmall),
                    Text(place['area']),
                    const SizedBox(height: 12),
                    Text(place['description']),
                    const SizedBox(height: 12),
                    Text(
                      "${place['price']} ₽ / ${tr('night')} · ${tr('upTo')} ${place['capacity']} ${tr('persons')}",
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      onPressed: busy ? null : pick,
                      icon: const Icon(Icons.calendar_month),
                      label: Text(
                        dates == null
                            ? tr('selectDates')
                            : '${date(dates.start)} — ${date(dates.end)}',
                      ),
                    ),
                    if (dates != null)
                      Text(
                        "${tr('total')} · ${nights(dates.start, dates.end) * place['price']} ₽",
                        style: theme.textTheme.titleLarge,
                      ),
                    const SizedBox(height: 20),
                    field(
                      'guests',
                      tr('guestCount'),
                      3,
                      limit: place['capacity'],
                    ),
                    field('contact', tr('phone'), 120),
                    Text(tr('contactHint')),
                  ],
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? tr('sending')
                          : place == null
                          ? tr('publish')
                          : tr('submit'),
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
}
