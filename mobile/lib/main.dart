import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'data.dart';
import 'game/game_tab.dart';
import 'game/records.dart';
import 'game/music.dart';
import 'remote_store.dart';

const blue = Color(0xFF0755F0);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Platform.isWindows || Platform.isLinux) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final dir = await getApplicationSupportDirectory();
    final local = await Store.open(p.join(dir.path, 'telecom_hunter.db'));
    final defaultUrl = Platform.isAndroid
        ? 'http://10.0.2.2:8080'
        : 'http://127.0.0.1:8080';
    final store = await RemoteStore.connect(
      local,
      const String.fromEnvironment('API_BASE_URL').isEmpty
          ? defaultUrl
          : const String.fromEnvironment('API_BASE_URL'),
    );
    runApp(HunterApp(store: store));
  } catch (e) {
    runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SelectableText('SQLite ашылмады.\n$e'),
            ),
          ),
        ),
      ),
    );
  }
}

class HunterApp extends StatelessWidget {
  final Store store;
  const HunterApp({super.key, required this.store});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Telecom Hunter',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: blue),
      scaffoldBackgroundColor: const Color(0xFFF5F7FC),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF5F7FC)),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFDDE5F0)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: blue,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
      ),
    ),
    home: AuthPage(store: store),
  );
}

void notify(BuildContext context, Object error) => ScaffoldMessenger.of(context)
    .showSnackBar(
      SnackBar(
        content: Text(
          error is AppFailure
              ? error.message
              : 'Қате орын алды. Қайта көріңіз.',
        ),
      ),
    );

class AuthPage extends StatefulWidget {
  final Store store;
  const AuthPage({super.key, required this.store});
  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(),
      email = TextEditingController(),
      password = TextEditingController();
  bool register = false, busy = false, obscure = true;
  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final user = register
          ? await widget.store.register(name.text, email.text, password.text)
          : await widget.store.login(email.text, password.text);
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => Dashboard(store: widget.store, user: user),
        ),
      );
      await widget.store.logout();
      password.clear();
    } catch (e) {
      if (mounted) notify(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> configureServer() async {
    final store = widget.store;
    if (store is! RemoteStore) return;
    var address = store.base.toString();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сервер адресі'),
        content: TextFormField(
          initialValue: address,
          onChanged: (v) => address = v,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'API URL',
            helperText: 'Эмулятор: http://10.0.2.2:8080',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Бас тарту'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, address),
            child: const Text('Сақтау'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    try {
      store.changeAddress(value);
      setState(() {});
    } catch (e) {
      notify(context, e);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: CircleAvatar(
                      radius: 31,
                      backgroundColor: blue,
                      child: Icon(
                        Icons.wifi_rounded,
                        color: Colors.white,
                        size: 35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                  const Text(
                    'telecom hunter.',
                    style: TextStyle(
                      color: blue,
                      fontSize: 31,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    register ? 'Командаға қосылыңыз' : 'Жұмысқа қош келдіңіз',
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Клиент өтінімдерін қабылдап, жұмысыңызды бір жерден басқарыңыз.',
                    style: TextStyle(color: Colors.blueGrey, height: 1.6),
                  ),
                  const SizedBox(height: 28),
                  if (register) ...[
                    TextFormField(
                      controller: name,
                      decoration: const InputDecoration(
                        labelText: 'Аты-жөніңіз',
                      ),
                      validator: (v) => (v?.trim().length ?? 0) < 2
                          ? 'Аты-жөніңізді енгізіңіз'
                          : null,
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      prefixIcon: Icon(Icons.mail_outline),
                    ),
                    validator: (v) =>
                        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                            .hasMatch(v?.trim() ?? '')
                        ? 'Дұрыс email енгізіңіз'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: password,
                    obscureText: obscure,
                    decoration: InputDecoration(
                      labelText: 'Құпиясөз',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: 'Құпиясөзді көрсету/жасыру',
                        onPressed: () => setState(() => obscure = !obscure),
                        icon: Icon(
                          obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (v) => (v?.length ?? 0) < (register ? 8 : 1)
                        ? 'Құпиясөзді енгізіңіз (тіркелуге 8+ таңба)'
                        : null,
                    onFieldSubmitted: (_) {
                      if (!busy) submit();
                    },
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? 'Күте тұрыңыз…'
                          : register
                          ? 'Аккаунт ашу'
                          : 'Кіру',
                    ),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            register = !register;
                            form.currentState?.reset();
                          }),
                    child: Text(
                      register ? 'Аккаунтым бар · Кіру' : 'Жаңа аккаунт ашу',
                    ),
                  ),
                  const SizedBox(height: 25),
                  if (widget.store is RemoteStore)
                    TextButton.icon(
                      onPressed: busy ? null : configureServer,
                      icon: const Icon(Icons.dns_outlined),
                      label: Text(
                        (widget.store as RemoteStore).base.toString(),
                      ),
                    ),
                  const Text(
                    'Жергілікті сервер + SQLite кэш\nБір серверге қосылған хантерлер ортақ тізімді көреді.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.blueGrey,
                      fontSize: 13,
                      height: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class Dashboard extends StatefulWidget {
  final Store store;
  final Hunter user;
  final GameMusic? gameMusic;
  const Dashboard({
    super.key,
    required this.store,
    required this.user,
    this.gameMusic,
  });
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  int tab = 0;
  int navigation = 0;
  late final GameRecords gameRecords;
  String? service;
  String search = '';
  late Future<List<Lead>> results;
  Timer? poller;
  bool polling = false;
  Object? pollError;
  @override
  void dispose() {
    poller?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    if (polling || !mounted || navigation == 3) return;
    polling = true;
    final currentTab = tab, currentService = service, currentSearch = search;
    try {
      final rows = await widget.store.list(
        currentTab,
        widget.user.id,
        service: currentService,
        search: currentSearch,
      );
      if (mounted &&
          tab == currentTab &&
          service == currentService &&
          search == currentSearch) {
        setState(() {
          pollError = null;
          results = Future.value(rows);
        });
      }
    } catch (e) {
      if (mounted &&
          tab == currentTab &&
          service == currentService &&
          search == currentSearch) {
        setState(() {
          pollError = e;
        });
      }
    } finally {
      polling = false;
    }
  }

  @override
  void initState() {
    super.initState();
    final server = widget.store is RemoteStore
        ? (widget.store as RemoteStore).base.toString()
        : 'local';
    gameRecords = GameRecords(widget.store.db, '$server|${widget.user.id}');
    load();
    if (widget.store is RemoteStore) {
      poller = Timer.periodic(const Duration(seconds: 5), (_) => poll());
    }
  }

  void load() {
    pollError = null;
    results = widget.store.list(
      tab,
      widget.user.id,
      service: service,
      search: search,
    );
  }

  void refresh() => setState(load);
  Future<void> editor() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LeadEditor(store: widget.store, user: widget.user),
      ),
    );
    if (mounted) refresh();
  }

  Future<void> import() async {
    String text = '';
    final source = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('JSON импорттау'),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Сайт өтінімдерінің JSON массивін қойыңыз. Бар id қайталанбайды. Бұл қосымшадағы сайт өтінімдері автоматты жаңарады.',
                ),
                const SizedBox(height: 16),
                TextField(
                  maxLines: 8,
                  onChanged: (v) => text = v,
                  decoration: const InputDecoration(labelText: 'JSON массиві'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Бас тарту'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, text),
            child: const Text('Импорттау'),
          ),
        ],
      ),
    );
    if (source == null || !mounted) return;
    try {
      final count = await widget.store.importJson(source);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$count жаңа өтінім қосылды')));
      refresh();
    } catch (e) {
      if (mounted) notify(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Жаңа өтінімдер', 'Менің клиенттерім', 'Аяқталған'];
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text(
          'telecom hunter.',
          style: TextStyle(color: blue, fontWeight: FontWeight.w800),
        ),
        actions: [
          if (navigation != 3)
            IconButton(
              onPressed: refresh,
              icon: const Icon(Icons.refresh),
              tooltip: 'Жаңарту',
            ),
          PopupMenuButton<String>(
            tooltip: 'Аккаунт және әрекеттер',
            onSelected: (v) {
              if (v == 'import') import();
              if (v == 'logout') Navigator.pop(context);
            },
            itemBuilder: (_) => [
              PopupMenuItem(enabled: false, child: Text(widget.user.name)),
              const PopupMenuItem(
                value: 'import',
                child: Text('JSON импорттау'),
              ),
              const PopupMenuItem(value: 'logout', child: Text('Шығу')),
            ],
          ),
        ],
      ),
      body: IndexedStack(
        index: navigation == 3 ? 1 : 0,
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titles[tab],
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          tab == 0
                              ? 'Клиентті таңдап, жұмысқа алыңыз.'
                              : tab == 1
                              ? 'Сіз жауапты клиенттер.'
                              : 'Аяқталған жұмыстар тарихы.',
                          style: const TextStyle(color: Colors.blueGrey),
                        ),
                        const SizedBox(height: 18),
                        TextField(
                          onChanged: (v) => setState(() {
                            search = v;
                            load();
                          }),
                          decoration: const InputDecoration(
                            hintText: 'Аты, телефон немесе қала',
                            prefixIcon: Icon(Icons.search),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 57,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: const Text('Барлығы'),
                            selected: service == null,
                            onSelected: (_) => setState(() {
                              service = null;
                              load();
                            }),
                          ),
                        ),
                        ...services.entries.map(
                          (s) => Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(s.value),
                              selected: service == s.key,
                              onSelected: (_) => setState(() {
                                service = s.key;
                                load();
                              }),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: FutureBuilder<List<Lead>>(
                      future: results,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError || pollError != null) {
                          return Center(
                            child: TextButton(
                              onPressed: refresh,
                              child: Text(
                                '${(pollError ?? snapshot.error) is AppFailure ? ((pollError ?? snapshot.error) as AppFailure).message : 'Тізімді жүктеу қатесі.'}\nҚайта жүктеу',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }
                        final rows = snapshot.data!;
                        return RefreshIndicator(
                          onRefresh: () async {
                            refresh();
                            await results;
                          },
                          child: rows.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  children: [
                                    if (widget.store.offline)
                                      const Padding(
                                        padding: EdgeInsets.all(16),
                                        child: Text(
                                          'Байланыс жоқ · SQLite кэшіндегі соңғы деректер',
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    const SizedBox(height: 70),
                                    const Icon(
                                      Icons.inbox_outlined,
                                      size: 65,
                                      color: Color(0xFF9DB4D8),
                                    ),
                                    const SizedBox(height: 16),
                                    Text(
                                      search.isNotEmpty || service != null
                                          ? 'Сүзгіге сай өтінім жоқ'
                                          : 'Әзірге өтінім жоқ',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const Padding(
                                      padding: EdgeInsets.all(20),
                                      child: Text(
                                        'Өтінімді + батырмасымен қосыңыз\nнемесе мәзірден JSON импорттаңыз.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: Colors.blueGrey,
                                          height: 1.6,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    8,
                                    20,
                                    95,
                                  ),
                                  itemCount: rows.length + 1,
                                  itemBuilder: (_, i) {
                                    if (i == 0) {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 10,
                                        ),
                                        child: Text(
                                          widget.store.offline
                                              ? 'Байланыс жоқ · SQLite кэші · Өзгерістер үшін сервер қажет'
                                              : 'Сервермен байланыс бар · Әр 5 секунд сайын жаңарады',
                                          style: TextStyle(
                                            color: widget.store.offline
                                                ? Colors.deepOrange
                                                : Colors.blueGrey,
                                            fontSize: 12,
                                          ),
                                        ),
                                      );
                                    }
                                    final lead = rows[i - 1];
                                    return Card(
                                      color: Colors.white,
                                      elevation: 0,
                                      margin: const EdgeInsets.only(bottom: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(17),
                                        side: const BorderSide(
                                          color: Color(0xFFE2E9F4),
                                        ),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(17),
                                        onTap: () async {
                                          await Navigator.push<void>(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => DetailPage(
                                                store: widget.store,
                                                user: widget.user,
                                                lead: lead,
                                              ),
                                            ),
                                          );
                                          if (mounted) refresh();
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.all(18),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  CircleAvatar(
                                                    backgroundColor:
                                                        const Color(0xFFEBF2FF),
                                                    child: Text(
                                                      lead
                                                          .text('name')
                                                          .characters
                                                          .first,
                                                      style: const TextStyle(
                                                        color: blue,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Text(
                                                      lead.text('name'),
                                                      style: const TextStyle(
                                                        fontSize: 17,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                                  const Icon(
                                                    Icons.chevron_right,
                                                    color: Colors.blueGrey,
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 14),
                                              Text(
                                                services[lead.text(
                                                      'service',
                                                    )] ??
                                                    '',
                                                style: const TextStyle(
                                                  color: blue,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                '${lead.text('city')} · ${lead.text('phone')}',
                                                style: const TextStyle(
                                                  color: Colors.blueGrey,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                lead.text('address'),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          HunterGameTab(
            key: const ValueKey('hunter-game'),
            active: navigation == 3,
            records: gameRecords,
            music: widget.gameMusic,
          ),
        ],
      ),
      floatingActionButton: navigation == 3
          ? null
          : FloatingActionButton.extended(
              onPressed: editor,
              backgroundColor: blue,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add),
              label: const Text('Өтінім қосу'),
            ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigation,
        onDestinationSelected: (v) => setState(() {
          navigation = v;
          if (v < 3) {
            tab = v;
            load();
          }
        }),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.grid_view), label: 'Жаңа'),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            label: 'Менің',
          ),
          NavigationDestination(icon: Icon(Icons.task_alt), label: 'Аяқталған'),
          NavigationDestination(
            icon: Icon(Icons.sports_esports_outlined),
            label: 'Ойын',
          ),
        ],
      ),
    );
  }
}

class DetailPage extends StatefulWidget {
  final Store store;
  final Hunter user;
  final Lead lead;
  const DetailPage({
    super.key,
    required this.store,
    required this.user,
    required this.lead,
  });
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  bool busy = false;
  Future<void> act(Future<void> Function() action) async {
    setState(() => busy = true);
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        notify(context, e);
        setState(() => busy = false);
      }
    }
  }

  Future<bool> confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Бас тарту'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Растау'),
            ),
          ],
        ),
      ) ??
      false;
  @override
  Widget build(BuildContext context) {
    final lead = widget.lead, store = widget.store;
    final user = widget.user.id;
    final mine = lead.owner == user;
    final rows = {
      'Телефон': lead.text('phone'),
      'Қала': lead.text('city'),
      'Мекенжай': lead.text('address'),
      'Байланысу уақыты': lead.text('time'),
      'Сөйлесу тілі': lead.text('language'),
      'Клиент пікірі': lead.text('comment'),
      'Хантер ескертуі': lead.text('notes'),
      'Түскен күні': lead.text('created_at'),
      if (lead.status == 'done') 'Аяқталған күні': lead.text('completed_at'),
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Клиент туралы')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(22),
            children: [
              Text(
                lead.text('name'),
                style: const TextStyle(
                  fontSize: 29,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                services[lead.text('service')] ?? '',
                style: const TextStyle(color: blue, fontSize: 16),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Chip(
                  label: Text(
                    {
                      'new': 'Жаңа өтінім',
                      'active': 'Жұмыста',
                      'done': 'Аяқталған',
                    }[lead.status]!,
                  ),
                ),
              ),
              ...rows.entries
                  .where((r) => r.value.isNotEmpty)
                  .map(
                    (r) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r.key,
                            style: const TextStyle(
                              color: Colors.blueGrey,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SelectableText(
                            r.value,
                            style: const TextStyle(fontSize: 16),
                          ),
                        ],
                      ),
                    ),
                  ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(
                    ClipboardData(text: lead.text('phone')),
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Телефон көшірілді')),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Телефонды көшіру'),
              ),
              const SizedBox(height: 18),
              if (lead.status == 'new')
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => act(() => store.claim(lead.id, user)),
                  child: Text(busy ? 'Сақталуда…' : 'Өзіме алу'),
                ),
              if (mine && lead.status == 'active') ...[
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (await confirm(
                                'Жұмыс аяқталды ма?',
                                'Клиент аяқталған жұмыстар қатарына өтеді.',
                              ) &&
                              mounted) {
                            act(() => store.transition(lead, user, 'done'));
                          }
                        },
                  child: const Text('Жұмыс аяқталды'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          final changed = await Navigator.push<bool>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LeadEditor(
                                store: store,
                                user: widget.user,
                                lead: lead,
                              ),
                            ),
                          );
                          if (changed == true && context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                  child: const Text('Ақпаратты өңдеу'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (await confirm(
                                'Ортақ тізімге қайтару',
                                'Өтінімді басқа хантер ала алады.',
                              ) &&
                              mounted) {
                            act(() => store.transition(lead, user, 'new'));
                          }
                        },
                  child: const Text('Ортақ тізімге қайтару'),
                ),
              ],
              if (mine && lead.status == 'done') ...[
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => act(() => store.transition(lead, user, 'active')),
                  child: const Text('Жұмысты қайта ашу'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (await confirm(
                                'Өтінімді жою',
                                'Дерек біржола жойылады. Бұл әрекетті қайтару мүмкін емес.',
                              ) &&
                              mounted) {
                            act(() => store.delete(lead, user));
                          }
                        },
                  child: const Text(
                    'Өтінімді жою',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class LeadEditor extends StatefulWidget {
  final Store store;
  final Hunter user;
  final Lead? lead;
  const LeadEditor({
    super.key,
    required this.store,
    required this.user,
    this.lead,
  });
  @override
  State<LeadEditor> createState() => _LeadEditorState();
}

class _LeadEditorState extends State<LeadEditor> {
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  late String service;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    for (final k in [
      'name',
      'phone',
      'city',
      'address',
      'time',
      'language',
      'comment',
      'notes',
    ]) {
      controllers[k] = TextEditingController(
        text:
            widget.lead?.text(k) ??
            (k == 'language'
                ? 'Қазақша'
                : k == 'time'
                ? 'Кез келген уақытта'
                : ''),
      );
    }
    service = widget.lead?.text('service') ?? 'home';
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      final input = <String, dynamic>{
        for (final e in controllers.entries) e.key: e.value.text,
        'service': service,
      };
      if (widget.lead == null) {
        await widget.store.create(input);
      } else {
        await widget.store.edit(
          widget.lead!,
          widget.user.id,
          input,
          controllers['notes']!.text,
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        notify(context, e);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = {
      'name': 'Аты-жөні',
      'phone': 'Телефон',
      'city': 'Қала / елді мекен',
      'address': 'Қосылу мекенжайы',
      'time': 'Байланысу уақыты',
      'language': 'Сөйлесу тілі',
      'comment': 'Қосымша ақпарат',
      if (widget.lead != null) 'notes': 'Хантер ескертуі',
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lead == null ? 'Жаңа өтінім' : 'Клиентті өңдеу'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 650),
          child: Form(
            key: form,
            child: ListView(
              padding: const EdgeInsets.all(22),
              children: [
                if (widget.lead == null)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 18),
                    child: Text(
                      'Қолмен қосылған өтінім ортақ тізімге түседі.',
                      style: TextStyle(color: Colors.blueGrey),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: service,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Қызмет'),
                  items: services.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: busy ? null : (v) => setState(() => service = v!),
                ),
                const SizedBox(height: 18),
                ...labels.entries.map(
                  (e) => Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: TextFormField(
                      controller: controllers[e.key],
                      enabled: !busy,
                      maxLength: e.key == 'notes'
                          ? 2000
                          : e.key == 'comment'
                          ? 1000
                          : e.key == 'phone'
                          ? 30
                          : ['name', 'city', 'time'].contains(e.key)
                          ? 100
                          : e.key == 'language'
                          ? 50
                          : 250,
                      maxLines: ['comment', 'notes', 'address'].contains(e.key)
                          ? 3
                          : 1,
                      keyboardType: e.key == 'phone'
                          ? TextInputType.phone
                          : TextInputType.text,
                      decoration: InputDecoration(
                        labelText: e.value,
                        counterText: '',
                      ),
                      validator: (v) {
                        if ([
                              'name',
                              'phone',
                              'city',
                              'address',
                            ].contains(e.key) &&
                            (v?.trim().isEmpty ?? true)) {
                          return 'Міндетті өріс';
                        }
                        if (e.key == 'phone' &&
                            !RegExp(r'^[78]7\d{9}$')
                                .hasMatch(v!.replaceAll(RegExp(r'\D'), ''))) {
                          return '+7 7XX XXX XX XX форматында енгізіңіз';
                        }
                        return null;
                      },
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: busy ? null : save,
                  child: Text(busy ? 'Сақталуда…' : 'Сақтау'),
                ),
                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
