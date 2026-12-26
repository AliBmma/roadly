import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show MapboxOptions;
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import 'config.dart';
import 'l10n.dart';
import 'settings.dart';
import 'services/favorites.dart';
import 'screens/map_screen.dart';
import 'screens/splash_screen.dart';
import 'widgets/nav_widgets.dart' show kBrand;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await L10n.load();
  await AppSettings.load();
  await Favorites.load();
  if (AppConfig.hasMapbox) {
    MapboxOptions.setAccessToken(AppConfig.mapboxToken);
  }
  if (AppConfig.hasBackend) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      anonKey: AppConfig.supabaseAnonKey,
    );
  }
  runApp(const TaizApp());
}

class TaizApp extends StatelessWidget {
  const TaizApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Rebuilds with right-to-left Arabic or English when the language changes.
    return ValueListenableBuilder<bool>(
      valueListenable: L10n.arabic,
      builder: (context, arabic, _) => MaterialApp(
        title: arabic ? 'ودّيني' : 'Waddini',
        debugShowCheckedModeBanner: false,
        locale: arabic ? const Locale('ar') : const Locale('en'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          colorSchemeSeed: kBrand,
          useMaterial3: true,
        ),
        home: AppConfig.hasMapbox
            ? const SplashScreen(next: MapScreen())
            : const _MissingToken(),
      ),
    );
  }
}

class _MissingToken extends StatelessWidget {
  const _MissingToken();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Mapbox token missing.\n\nBuild the app with\n'
            '--dart-define=MAPBOX_TOKEN=pk.xxxx\n\n'
            'or add the MAPBOX_TOKEN secret to your GitHub repository.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16),
          ),
        ),
      ),
    );
  }
}
