// Standalone Android debug target orchestrated by tool/verify_system_actions.ps1.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' show test;
import 'package:image_picker/image_picker.dart';
import 'package:iris_mobile/core/store.dart';
import 'package:iris_mobile/library/library.dart';
import 'package:share_plus/share_plus.dart' show ShareResultStatus;

import '../test/library/generated_image.dart' show png;

const run = String.fromEnvironment('IRIS_SYSTEM_ACTIONS_RUN');
const package = 'com.example.iris_mobile.qa.r$run';

Future<void> main() async {
  if (!kDebugMode ||
      !Platform.isAndroid ||
      !RegExp(r'^[a-f0-9]{32}$').hasMatch(run)) {
    test(
      'staged Android system actions',
      () {},
      skip: 'Requires verify_system_actions.ps1',
    );
    return;
  }
  if (utf8
          .decode(File('/proc/self/cmdline').readAsBytesSync())
          .split('\x00')
          .first !=
      package) {
    return;
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SizedBox.shrink());
  final root = Directory('/data/data/$package/files/actions-$run');
  if (root.existsSync()) return; // Never resume a partial native interaction.
  root.createSync(recursive: true);
  File marker(String name) => File('${root.path}/$name');
  Future<void> stage(String name, Future<bool> Function() action) async {
    marker('$name-ready').writeAsStringSync(run, flush: true);
    final wait = Stopwatch()..start();
    while (!marker('$name-go').existsSync()) {
      if (wait.elapsed.inMinutes >= 3) throw StateError('stage timeout: $name');
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    if (!await action()) throw StateError('unexpected result: $name');
    marker('$name-done').writeAsStringSync(run, flush: true);
  }

  try {
    final store = await IrisStore.open(root);
    final media = MediaLibrary(store, root);
    final staged = await media.staging(run);
    await staged.writeAsBytes(png(width: 5, height: 3), flush: true);
    await media.saveResult(run, staged, {'prompt': 'Synthetic QA image'});
    // Picker runs before export; the input image is never published to the gallery.
    await stage(
      'picker',
      () async => (await ImagePicker().pickMultiImage()).isEmpty,
    );
    await stage(
      'share',
      () async =>
          (await media.share(run)).status == ShareResultStatus.dismissed,
    );
    await stage('cancel', () async => !await media.exportFile(run));
    if (marker('manual-save').existsSync()) {
      await stage('save', () => media.exportFile(run));
    }
    await store.close();
    marker('pass').writeAsStringSync(run, flush: true);
  } catch (e) {
    marker('failed').writeAsStringSync(
      e is StateError ? e.message : '${e.runtimeType}',
      flush: true,
    );
  }
}
