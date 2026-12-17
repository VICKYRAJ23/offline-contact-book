import 'package:equatable/equatable.dart';

class Contact extends Equatable {
  final String id, name, email, phone, image;
  final String action;
  final int attempts, retryAt;
  const Contact(
    this.id,
    this.name,
    this.email,
    this.phone, {
    this.image = '',
    this.action = '',
    this.attempts = 0,
    this.retryAt = 0,
  });
  factory Contact.read(Map m) => Contact(
    m['id'].toString(),
    m['name'] ?? "${m['firstName'] ?? ''} ${m['lastName'] ?? ''}".trim(),
    m['email'] ?? '',
    m['phone'] ?? '',
    image: m['image'] ?? '',
    action: m['action'] ?? '',
    attempts: m['attempts'] ?? 0,
    retryAt: m['retryAt'] ?? 0,
  );
  Map<String, dynamic> json() => {
    'id': id,
    'name': name,
    'email': email,
    'phone': phone,
    'image': image,
    'action': action,
    'attempts': attempts,
    'retryAt': retryAt,
  };
  Contact queue(String op, [int count = 0, int due = 0]) => Contact(
    id,
    name,
    email,
    phone,
    image: image,
    action: op,
    attempts: count,
    retryAt: due,
  );
  @override
  List<Object> get props => json().values.cast<Object>().toList();
}

abstract interface class Book {
  List<Contact> search(String query);
  Future<void> save(Contact entry);
  Future<void> remove(Contact entry);
  Future<bool> page(int skip);
  Future<void> flush({bool force = false});
  int get failed;
}
