import 'package:flutter/services.dart';

Future<void> protectAndroidGeneration(bool active) =>
    const MethodChannel('iris/generation')
        .invokeMethod<void>(active ? 'start' : 'stop')
        .timeout(const Duration(seconds: 8));
