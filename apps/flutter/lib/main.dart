import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/runtime.dart';
import 'core/sidebar.dart';
import 'core/theme.dart';
import 'gallery/gallery_page.dart';
import 'l10n/strings.dart';
import 'library/library.dart';
import 'providers/providers.dart';
import 'settings/creative_editor.dart';
import 'settings/directory.dart';
import 'settings/settings_page.dart';
import 'studio/studio.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Iris Gallery',
    ], await rootBundle.loadString('assets/gallery/notices.txt'));
    for (final name in ['instrument-serif', 'manrope', 'noto-serif-sc']) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/type/$name-OFL.txt'));
    }
  });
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
  final _studioKey = GlobalKey<ScaffoldState>();

  Widget get _menuButton => SidebarButton(
    onPressed: () {
      FocusManager.instance.primaryFocus?.unfocus();
      _studioKey.currentState?.openDrawer();
    },
  );
  IrisRuntime get r => widget.runtime;
  @override
  void initState() {
    super.initState();
    Future<void> reuse(Map<String, dynamic> ref) async {
      await r.studio.useReference(ref);
      // Allow the full-screen preview to close before returning to the studio.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _router.go('/studio');
      });
    }

    r.media.onUseReference = reuse;
    _router = GoRouter(
      initialLocation: '/studio',
      routes: [
        GoRoute(
          path: '/studio',
          builder: (ctx, _) => Scaffold(
            key: _studioKey,
            drawer: IrisSidebar(
              studio: r.studio,
              index: 0,
              onClose: () => _studioKey.currentState?.closeDrawer(),
              onDestination: (index) {
                _studioKey.currentState?.closeDrawer();
                if (index == 1) ctx.goNamed('library');
                if (index == 2) ctx.goNamed('settings');
                if (index == 3) ctx.goNamed('generationQueue');
                if (index == 4) ctx.goNamed('gallery');
              },
              onHistory: (id) {
                _studioKey.currentState?.closeDrawer();
                r.studio.openSession(id);
              },
            ),
            body: StudioPage(controller: r.studio, menuButton: _menuButton),
          ),
          // Real child routes give system gestures and the toolbar the same back stack.
          routes: [
            GoRoute(
              path: 'queue',
              name: 'generationQueue',
              builder: (ctx, _) => GenerationQueuePage(
                studio: r.studio,
                leading: BackButton(
                  key: const ValueKey('back-to-studio'),
                  onPressed: () => ctx.pop(),
                ),
              ),
            ),
            GoRoute(
              path: 'gallery',
              name: 'gallery',
              builder: (ctx, _) => GalleryPage(
                studio: r.studio,
                onStudio: () => ctx.go('/studio'),
              ),
            ),
            GoRoute(
              path: 'library',
              name: 'library',
              builder: (ctx, _) => LibraryPage(
                library: r.media,
                leading: BackButton(
                  key: const ValueKey('back-to-studio'),
                  onPressed: () => ctx.pop(),
                ),
                onUseReference: reuse,
                onCreate: () => _router.go('/studio'),
              ),
            ),
            GoRoute(
              path: 'settings',
              name: 'settings',
              builder: (ctx, _) => SettingsPage(
                runtime: r,
                leading: BackButton(
                  key: const ValueKey('back-to-studio'),
                  onPressed: () => ctx.pop(),
                ),
              ),
              routes: [
                GoRoute(
                  path: 'providers',
                  name: 'providers',
                  builder: (ctx, _) => ProvidersPage(
                    providers: r.providers,
                    onSection: (section) => ctx.goNamed(section.name),
                  ),
                ),
                for (final section in [
                  SettingsSection.templates,
                  SettingsSection.styles,
                ])
                  GoRoute(
                    path: section.name,
                    name: section.name,
                    builder: (ctx, _) => CreativeEditor(
                      key: ValueKey(section),
                      store: r.store,
                      section: section,
                      onSection: (target) => ctx.goNamed(target.name),
                    ),
                  ),
              ],
            ),
          ],
        ),
        for (final legacy in ['library', 'settings', 'settings/providers'])
          GoRoute(path: '/$legacy', redirect: (_, _) => '/studio/$legacy'),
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
