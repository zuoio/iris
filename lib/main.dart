import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/runtime.dart';
import 'core/theme.dart';
import 'l10n/strings.dart';
import 'library/library.dart';
import 'providers/providers.dart';
import 'settings/settings_page.dart';
import 'studio/studio.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: IrisApp()));
}

Locale _resolve(List<Locale>? preferred, Iterable<Locale> supported) {
  for (final locale in preferred ?? const <Locale>[]) {
    if (locale.languageCode == 'zh' || locale.languageCode == 'en') {
      return Locale(locale.languageCode);
    }
  }
  return const Locale('zh');
}

const _delegates = [...GlobalMaterialLocalizations.delegates, Strings.delegate];

class IrisApp extends ConsumerWidget {
  const IrisApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(runtimeProvider)
      .when(
        data: (r) => _Ready(runtime: r),
        loading: () => _Boot(),
        error: (_, _) => _Boot(retry: () => ref.invalidate(runtimeProvider)),
      );
}

class _Boot extends StatelessWidget {
  const _Boot({this.retry});
  final VoidCallback? retry;
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Iris Mobile',
    localizationsDelegates: _delegates,
    supportedLocales: Strings.supportedLocales,
    localeListResolutionCallback: _resolve,
    theme: irisTheme(Brightness.light),
    darkTheme: irisTheme(Brightness.dark),
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Builder(
            builder: (ctx) => Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Iris Mobile'),
                  const SizedBox(height: 16),
                  if (retry == null)
                    const CircularProgressIndicator()
                  else ...[
                    Text(Strings.of(ctx).startupError),
                    FilledButton(
                      onPressed: retry,
                      child: Text(Strings.of(ctx).retry),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Ready extends StatefulWidget {
  const _Ready({required this.runtime});
  final IrisRuntime runtime;
  @override
  State<_Ready> createState() => _ReadyState();
}

class _ReadyState extends State<_Ready> {
  late final GoRouter _router;
  IrisRuntime get r => widget.runtime;
  @override
  void initState() {
    super.initState();
    Future<void> reuse(Map<String, dynamic> ref) async {
      await r.studio.useReference(ref);
      // Let the preview close on its own branch before switching tabs.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _router.go('/studio');
      });
    }

    r.media.onUseReference = reuse;
    _router = GoRouter(
      initialLocation: '/studio',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (ctx, state, shell) {
            final t = Strings.of(ctx);
            return Scaffold(
              body: shell,
              bottomNavigationBar: NavigationBar(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (i) =>
                    shell.goBranch(i, initialLocation: i == shell.currentIndex),
                destinations: [
                  NavigationDestination(
                    key: const ValueKey('nav-studio'),
                    icon: const Icon(Icons.edit_outlined),
                    label: t.studio,
                  ),
                  NavigationDestination(
                    key: const ValueKey('nav-library'),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: t.library,
                  ),
                  NavigationDestination(
                    key: const ValueKey('nav-settings'),
                    icon: const Icon(Icons.tune),
                    label: t.settings,
                  ),
                ],
              ),
            );
          },
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/studio',
                  builder: (_, _) => StudioPage(controller: r.studio),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/library',
                  builder: (_, _) =>
                      LibraryPage(library: r.media, onUseReference: reuse),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/settings',
                  builder: (_, _) => SettingsPage(runtime: r),
                  routes: [
                    GoRoute(
                      path: 'providers',
                      builder: (_, _) => ProvidersPage(providers: r.providers),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    r.media.onUseReference = null;
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: r.preferences,
    builder: (ctx, _) => MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Iris Mobile',
      theme: irisTheme(Brightness.light),
      darkTheme: irisTheme(Brightness.dark),
      themeMode: r.preferences.mode,
      locale: r.preferences.locale,
      localeListResolutionCallback: _resolve,
      supportedLocales: Strings.supportedLocales,
      localizationsDelegates: _delegates,
      routerConfig: _router,
    ),
  );
}
