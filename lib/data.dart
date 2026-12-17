import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:hive_flutter/hive_flutter.dart';

import 'domain.dart';

abstract interface class Remote {
  Future<List<Contact>> list(int offset);
  Future<void> send(Contact entry);
}

enum Issue implements Exception { offline, server, invalid }

class Api implements Remote {
  final http.Client client;
  Api(this.client);
  Future<http.Response> call(Future<http.Response> request) async {
    try {
      final r = await request.timeout(const Duration(seconds: 8));
      if (r.statusCode < 200 || r.statusCode >= 300) throw Issue.server;
      return r;
    } on TimeoutException {
      throw Issue.offline;
    } on http.ClientException {
      throw Issue.offline;
    }
  }

  @override
  Future<List<Contact>> list(int offset) async {
    final response = await call(
      client.get(
        Uri.https('dummyjson.com', '/users', {
          'skip': '$offset',
          'limit': '20',
        }),
      ),
    );
    try {
      return (jsonDecode(response.body)['users'] as List)
          .cast<Map>()
          .map(Contact.read)
          .toList();
    } catch (_) {
      throw Issue.invalid;
    }
  }

  @override
  Future<void> send(Contact entry) async {
    final create = entry.action == 'create';
    final url = Uri.https(
      'dummyjson.com',
      create ? '/users/add' : '/users/${entry.id}',
    );
    final parts = entry.name.split(' ');
    final body = jsonEncode({
      'firstName': parts.first,
      'lastName': parts.skip(1).join(' '),
      'phone': entry.phone,
      'email': entry.email,
    });
    const headers = {'Content-Type': 'application/json'};
    await call(
      entry.action == 'delete'
          ? client.delete(url)
          : create
          ? client.post(url, body: body, headers: headers)
          : client.put(url, body: body, headers: headers),
    );
  }
}

class LocalBook implements Book {
  final Box box;
  final Remote remote;
  LocalBook(this.box, this.remote);
  Iterable<Contact> get all => box.values.cast<Map>().map(Contact.read);
  @override
  int get failed => all.where((c) => c.attempts > 0).length;
  @override
  List<Contact> search(String query) => all
      .where(
        (c) =>
            c.action != 'delete' &&
            c.action != 'hidden' &&
            ('${c.name} ${c.email}').toLowerCase().contains(
              query.trim().toLowerCase(),
            ),
      )
      .toList();
  @override
  Future<bool> page(int skip) async {
    final items = await remote.list(skip);
    for (final item in items) {
      if (box.get(item.id)?['dirty'] != true) {
        await box.put(item.id, item.json());
      }
    }
    return items.length == 20;
  }

  // Keep queue state in the same atomic Hive record as the visible contact.
  Future<void> store(Contact c) => box.put(c.id, {...c.json(), 'dirty': true});
  @override
  Future<void> save(Contact c) =>
      store(c.queue(c.id.startsWith('local-') ? 'create' : 'update'));
  @override
  Future<void> remove(Contact c) =>
      c.id.startsWith('local-') ? box.delete(c.id) : store(c.queue('delete'));
  bool busy = false;
  @override
  Future<void> flush({bool force = false}) async {
    if (busy) return;
    busy = true;
    try {
      for (final c in all.toList()) {
        if (c.action.isEmpty ||
            c.action == 'hidden' ||
            (!force &&
                (c.attempts >= 5 ||
                    c.retryAt > DateTime.now().millisecondsSinceEpoch))) {
          continue;
        }
        bool same() =>
            box.containsKey(c.id) && Contact.read(box.get(c.id)) == c;
        if (!same()) continue;
        try {
          await remote.send(c);
        } on Issue catch (e) {
          final n = e == Issue.offline
              ? (c.attempts + 1).clamp(1, 4)
              : c.attempts + 1;
          if (same()) {
            await store(
              c.queue(
                c.action,
                n,
                DateTime.now().millisecondsSinceEpoch +
                    5000 * (1 << (n.clamp(1, 5) - 1)),
              ),
            );
          }
          if (e == Issue.offline) rethrow;
          continue;
        }
        if (same()) await store(c.queue(c.action == 'delete' ? 'hidden' : ''));
      }
    } finally {
      busy = false;
    }
  }
}
