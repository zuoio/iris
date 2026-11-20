import 'package:material_ui/material_ui.dart';

void main() => runApp(const IrisApp());

class IrisApp extends StatelessWidget {
  const IrisApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Iris Mobile',
      home: Scaffold(body: Center(child: Text('Iris Mobile'))),
    );
  }
}
