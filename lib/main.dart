import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;

import 'data.dart';
import 'domain.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Hive.initFlutter();
  final box = await Hive.openBox('contacts');
  runApp(
    ProviderScope(
      overrides: [source.overrideWithValue(LocalBook(box, Api(http.Client())))],
      child: const App(),
    ),
  );
}

final source = Provider<Book>((ref) => throw StateError('Missing Book'));
final directory = ChangeNotifierProvider((ref) => Directory(ref.watch(source)));

class Directory extends ChangeNotifier {
  final Book book;
  Directory(this.book) {
    timer = Timer.periodic(const Duration(seconds: 10), (_) => sync());
  }
  late Timer timer;
  Timer? debounce;
  bool more = true, loading = false, closed = false;
  String query = '', error = '';
  int offset = 0;
  List<Contact> get rows => book.search(query);
  void emit() {
    if (!closed) notifyListeners();
  }

  void filter(String s) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 350), () {
      query = s;
      emit();
    });
  }

  Future<void> load({bool reset = false}) async {
    if (loading || (!reset && !more)) return;
    loading = true;
    error = '';
    emit();
    final skip = reset ? 0 : offset;
    try {
      more = await book.page(skip);
      offset = skip + 20;
    } catch (_) {
      error = 'Could not load contacts. Showing saved entries.';
    } finally {
      loading = false;
      emit();
    }
  }

  Future<void> sync({bool force = false}) async {
    try {
      await book.flush(force: force);
      if (error.isNotEmpty && !loading) await load(reset: offset == 0);
    } catch (_) {
      error = 'Offline. Changes are saved on this device.';
    }
    emit();
  }

  Future<void> write(Contact c, {bool remove = false}) async {
    await (remove ? book.remove(c) : book.save(c));
    emit();
    unawaited(sync());
  }

  @override
  void dispose() {
    closed = true;
    timer.cancel();
    debounce?.cancel();
    super.dispose();
  }
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorSchemeSeed: const Color(0xff17645b),
      useMaterial3: true,
    ),
    routerConfig: GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Home()),
        GoRoute(
          path: '/detail',
          builder: (_, s) => Detail(s.extra! as Contact),
        ),
        GoRoute(path: '/edit', builder: (_, s) => Editor(s.extra as Contact?)),
      ],
    ),
  );
}

class Home extends ConsumerStatefulWidget {
  const Home({super.key});
  @override
  ConsumerState<Home> createState() => _Home();
}

class _Home extends ConsumerState<Home> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        final d = ref.read(directory);
        d.load();
        d.sync(force: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(directory), rows = d.rows;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        actions: [
          IconButton(
            tooltip: 'Sync now',
            onPressed: () => d.sync(force: true),
            icon: const Icon(Icons.sync),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push('/edit'),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => d.load(reset: true),
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 180 &&
                  d.more &&
                  d.error.isEmpty &&
                  d.query.isEmpty) {
                d.load();
              }
              return false;
            },
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 90),
              itemCount: rows.length + 2,
              itemBuilder: (ctx, i) {
                if (i == 0) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: TextField(
                          onChanged: d.filter,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Search saved names or emails',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      if (d.error.isNotEmpty || d.book.failed > 0)
                        ListTile(
                          title: Text(
                            d.error.isEmpty
                                ? 'Changes awaiting retry'
                                : d.error,
                          ),
                          subtitle: TextButton(
                            onPressed: () => d.sync(force: true),
                            child: const Text('Retry'),
                          ),
                        ),
                    ],
                  );
                }
                if (i > rows.length) {
                  return Center(
                    child: d.loading
                        ? const CircularProgressIndicator()
                        : rows.isEmpty
                        ? Text(
                            d.query.isEmpty
                                ? 'No saved contacts'
                                : 'No matches',
                          )
                        : d.more
                        ? TextButton(
                            onPressed: d.load,
                            child: const Text('Load more'),
                          )
                        : const SizedBox(),
                  );
                }
                final c = rows[i - 1];
                return ListTile(
                  leading: CircleAvatar(
                    foregroundImage: c.image.isEmpty
                        ? null
                        : NetworkImage(c.image),
                    onForegroundImageError: c.image.isEmpty ? null : (_, _) {},
                    child: const Icon(Icons.person_outline),
                  ),
                  title: Text(
                    c.name.isEmpty ? 'Unnamed' : c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      c.email,
                      c.phone,
                      c.attempts > 0
                          ? 'Retry needed'
                          : c.action.isEmpty
                          ? 'Synced'
                          : 'Pending',
                    ].where((s) => s.isNotEmpty).join('\n'),
                  ),
                  onTap: () => context.push('/detail', extra: c),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class Detail extends ConsumerWidget {
  final Contact c;
  const Detail(this.c, {super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Contact details')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        SelectableText(
          c.name,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 20),
        SelectableText(c.email),
        SelectableText(c.phone),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => context.replace('/edit', extra: c),
          child: const Text('Edit'),
        ),
        TextButton(
          onPressed: () async {
            final yes = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Delete this contact?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Delete'),
                  ),
                ],
              ),
            );
            if (yes == true && context.mounted) {
              await ref.read(directory).write(c, remove: true);
              if (context.mounted) context.pop();
            }
          },
          child: const Text('Delete contact'),
        ),
      ],
    ),
  );
}

class Editor extends ConsumerStatefulWidget {
  final Contact? c;
  const Editor(this.c, {super.key});
  @override
  ConsumerState<Editor> createState() => _Edit();
}

class _Edit extends ConsumerState<Editor> {
  final form = GlobalKey<FormState>();
  bool saving = false;
  final values = ['', '', ''];
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    return Scaffold(
      appBar: AppBar(title: Text(c == null ? 'New contact' : 'Edit contact')),
      body: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              for (int i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: TextFormField(
                    initialValue: [c?.name, c?.email, c?.phone][i],
                    decoration: InputDecoration(
                      labelText: ['Name', 'Email', 'Phone'][i],
                      border: const OutlineInputBorder(),
                    ),
                    onSaved: (s) => values[i] = s!.trim(),
                    validator: (s) {
                      final v = s!.trim();
                      if (i == 0 && v.isEmpty) return 'Enter a name';
                      if (i == 1 &&
                          !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
                        return 'Enter a valid email';
                      }
                      if (i == 2 &&
                          !RegExp(r'^\+?\d{7,15}$')
                              .hasMatch(v.replaceAll(RegExp(r'[ ()-]'), ''))) {
                        return 'Enter 7 to 15 digits';
                      }
                      return null;
                    },
                  ),
                ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        if (saving || !form.currentState!.validate()) return;
                        form.currentState!.save();
                        setState(() => saving = true);
                        try {
                          await ref
                              .read(directory)
                              .write(
                                Contact(
                                  c?.id ??
                                      'local-${DateTime.now().microsecondsSinceEpoch}',
                                  values[0],
                                  values[1],
                                  values[2],
                                  image: c?.image ?? '',
                                ),
                              );
                          if (context.mounted) context.pop();
                        } catch (_) {
                          if (mounted) setState(() => saving = false);
                        }
                      },
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
