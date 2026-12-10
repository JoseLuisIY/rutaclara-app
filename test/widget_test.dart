import 'package:flutter_test/flutter_test.dart';

import 'package:rutaclara/main.dart';

void main() {
  testWidgets('La app arranca sin lanzar excepciones', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const RutaClaraApp());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
