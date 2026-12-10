import 'package:flutter_test/flutter_test.dart';

import 'package:rutaclara/main.dart';

void main() {
  testWidgets('La app arranca y muestra la pantalla de instalación', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const RutaClaraApp());

    expect(find.text('RutaClara'), findsOneWidget);
    expect(find.text('¡Instalación exitosa!'), findsOneWidget);
  });
}
