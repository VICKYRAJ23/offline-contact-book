import 'dart:io' as io;

import 'package:material_ui/material_ui.dart';
import 'package:contacts/data.dart';
import 'package:contacts/domain.dart';
import 'package:contacts/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';

const c = Contact('1', 'Anu', 'a@b.in', '12345678');

class Fake implements Remote {
  Issue? fail;
  final sent = <Contact>[];
  @override
  Future<List<Contact>> list(int offset) async => [c];
  @override
  Future<void> send(Contact entry) async {
    if (fail != null) throw fail!;
    sent.add(entry);
  }
}

void main() {
  late Box box;
  late LocalBook book;
  late Fake fake;
  setUp(() async {
    Hive.init(tempDir.path);
    box = await Hive.openBox('test');
    await box.clear();
    fake = Fake();
    book = LocalBook(box, fake);
  });
  tearDown(() async {
    await box.close();
  });
  tearDownAll(() => tempDir.deleteSync(recursive: true));
  test('coalesce offline changes and cancel unsent create', () async {
    await book.save(const Contact('local-1', 'Ana', '', ''));
    await book.save(const Contact('local-1', 'Ann', '', ''));
    expect(book.search('Ann').single.action, 'create');
    await book.remove(book.search('').single);
    await book.flush();
    expect(fake.sent, isEmpty);
  });
  test('offline record survives failure, backoff and refresh', () async {
    fake.fail = Issue.offline;
    await book.save(c);
    await expectLater(book.flush(), throwsA(Issue.offline));
    expect(book.failed, 1);
    fake.fail = null;
    await book.flush();
    expect(fake.sent, isEmpty);
    await book.flush(force: true);
    expect(book.failed, 0);
    await book.remove(c);
    await book.flush();
    await book.page(0);
    expect(book.search(''), isEmpty);
  });
  test('server errors remain visible', () async {
    await book.save(c);
    fake.fail = Issue.server;
    await book.flush();
    expect(book.failed, 1);
  });
  testWidgets('saved contact appears and invalid save stays on form', (
    t,
  ) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [source.overrideWithValue(Memory())],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Anu'), findsOneWidget);
    await t.tap(find.byType(FloatingActionButton));
    await t.pumpAndSettle();
    await t.tap(find.text('Save'));
    await t.pump();
    expect(find.text('Enter a name'), findsOneWidget);
  });
}

final tempDir = io.Directory.systemTemp.createTempSync();

class Memory implements Book {
  @override
  int get failed => 0;
  @override
  List<Contact> search(String query) => [c];
  @override
  Future<bool> page(int skip) async => false;
  @override
  Future<void> flush({bool force = false}) async {}
  @override
  Future<void> save(Contact entry) async {}
  @override
  Future<void> remove(Contact entry) async {}
}
