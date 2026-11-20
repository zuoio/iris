import 'package:flutter_test/flutter_test.dart';
import 'package:iris_mobile/main.dart';

void main() {
  testWidgets('shows the Iris Mobile launch screen', (tester) async {
    await tester.pumpWidget(const IrisApp());

    expect(find.text('Iris Mobile'), findsOneWidget);
  });
}
