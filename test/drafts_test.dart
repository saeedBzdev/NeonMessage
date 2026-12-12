import 'package:flutter_test/flutter_test.dart';
import 'package:neon_message/drafts.dart';

void main() {
  test('save, restore and clear a draft per thread', () {
    var persisted = '';
    final store = DraftStore(onPersist: (j) => persisted = j, clock: () => 42);
    expect(store.save('+98 912 345 6789', 'Hello th'), isTrue);
    // Same conversation written differently finds the same draft.
    expect(store.textOf('09123456789'), 'Hello th');
    expect(store.of('9123456789')!.at, 42);
    expect(persisted, contains('Hello th'));
    expect(store.save('09123456789', 'Hello th'), isFalse, reason: 'unchanged');
    expect(store.clear('09123456789'), isTrue);
    expect(store.textOf('+989123456789'), '');
    expect(store.isEmpty, isTrue);
  });

  test('whitespace-only text clears instead of saving', () {
    final store = DraftStore();
    store.save('MyBank', 'pay rent');
    expect(store.save('MyBank', '   \n '), isTrue);
    expect(store.of('mybank'), isNull);
  });

  test('persistence round trip survives a restart', () {
    var json = '';
    final a = DraftStore(onPersist: (j) => json = j, clock: () => 7);
    a.save('+1 555 010 0199', 'line one\nline two');
    a.save('Shortcode', 'سلام دوست من');
    final b = DraftStore()..loadFrom(json);
    expect(b.length, 2);
    expect(b.textOf('5550100199'), 'line one\nline two');
    expect(b.textOf('SHORTCODE'), 'سلام دوست من');
    expect(b.of('(555) 010-0199')!.at, 7);
  });

  test('corrupt or foreign data loads as empty', () {
    final s = DraftStore()..loadFrom('{not json');
    expect(s.isEmpty, isTrue);
    s.loadFrom('[1,2,3]');
    expect(s.isEmpty, isTrue);
    s.loadFrom(null);
    expect(s.isEmpty, isTrue);
  });

  test('keys and previews', () {
    expect(DraftStore.keyFor('+98 912 345 6789, +1 555'), '123456789');
    expect(DraftStore.keyFor('Neon-Bank'), 'neon-bank');
    expect(DraftStore.preview('a\n  b\nc'), 'a b c');
    expect(DraftStore.preview('x' * 130).length, 121);
  });
}
