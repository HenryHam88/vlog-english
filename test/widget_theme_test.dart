import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vlog_english/theme/app_theme.dart';
import 'package:vlog_english/ui/widgets/app_buttons.dart';

void main() {
  testWidgets('primary actions use a stadium / pill shape', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: Center(
            child: PillButton(label: '影子跟读', icon: Icons.graphic_eq_rounded),
          ),
        ),
      ),
    );
    final material = tester.widget<Material>(
      find.descendant(of: find.byType(PillButton), matching: find.byType(Material)).first,
    );
    expect(material.shape, isA<StadiumBorder>());
  });
}
