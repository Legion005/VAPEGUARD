import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vapeguard_app/main.dart';

void main() {
  testWidgets('shows the VapeGuard admin login form', (tester) async {
    await tester.pumpWidget(const VapeGuardApp());

    expect(find.text('VapeGuard'), findsOneWidget);
    expect(find.text('Login Admin'), findsOneWidget);
    expect(find.text('URL server'), findsOneWidget);
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
  });

  testWidgets('uses the Vercel HTTPS URL by default', (tester) async {
    await tester.pumpWidget(const VapeGuardApp());

    final serverField = tester.widget<TextFormField>(
      find.byType(TextFormField).first,
    );
    expect(serverField.controller?.text, 'https://vapeguard.vercel.app');
  });

  testWidgets('requires a server URL before attempting login', (tester) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const VapeGuardApp());
    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.tap(find.text('Masuk'));
    await tester.pumpAndSettle();

    expect(find.text('URL server wajib diisi.'), findsOneWidget);
  });
}
