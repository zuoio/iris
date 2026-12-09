import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../library/library.dart';
import '../providers/providers.dart';
import '../studio/controller.dart';
import 'generation_service.dart';
import 'preferences.dart';
import 'store.dart';

class IrisRuntime {
  IrisRuntime(
    this.store,
    this.preferences,
    this.providers,
    this.media,
    this.studio,
  );
  final IrisStore store;
  final AppPreferences preferences;
  final ProviderService providers;
  final MediaLibrary media;
  final StudioController studio;

  static Future<IrisRuntime> open() async {
    if (Platform.isIOS &&
        await const MethodChannel('iris/media')
                .invokeMethod<bool>('preparePrivateStorage') !=
            true) {
      throw StateError('Private storage unavailable');
    }
    final root = Directory(
      '${(await getApplicationSupportDirectory()).path}/iris',
    );
    final prefs = await AppPreferences.load();
    final store = await IrisStore.open(root);
    final providers = ProviderService(store);
    final media = MediaLibrary(store, root);
    final studio = StudioController(
      store,
      providers,
      media,
      protectGeneration: Platform.isAndroid ? protectAndroidGeneration : null,
    );
    final runtime = IrisRuntime(store, prefs, providers, media, studio);
    try {
      await providers.cleanUnusedCredentials();
      // Reconcile files and DB rows before deciding which attempts were interrupted.
      await media.recover();
      await studio.initialize();
      return runtime;
    } catch (_) {
      await runtime.close();
      rethrow;
    }
  }

  Future<void> close() async {
    studio.dispose();
    preferences.dispose();
    await store.close();
  }
}

final runtimeProvider = FutureProvider<IrisRuntime>((ref) async {
  final runtime = await IrisRuntime.open();
  ref.onDispose(runtime.close);
  return runtime;
}, retry: (_, _) => null);
