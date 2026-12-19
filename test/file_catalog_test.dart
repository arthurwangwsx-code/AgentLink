import 'package:agent_chat_flutter/ui/files/catalog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'favorites and recent visits survive reopen only on the original host',
    () async {
      SharedPreferences.setMockInitialValues({});
      final a = Catalog('a'), again = Catalog('a'), b = Catalog('b');
      await a.load();
      const e = Entry(name: 'doc.MD', path: '/doc.MD', isDirectory: false);
      expect(Kind.of(e), Kind.markdown);
      a.toggle(e);
      a.visit(e);
      await Future<void>.delayed(Duration.zero);
      await again.load();
      await b.load();
      expect(again.favorites.keys, [e.path]);
      expect(again.recent.keys, [e.path]);
      expect(b.favorites, isEmpty);
      expect(b.recent, isEmpty);
      for (final item in [a, b, again]) {
        item.dispose();
      }
    },
  );
}
