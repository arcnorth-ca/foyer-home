// Foyer Home: a calm Home Assistant wall panel in the style of Foyer TV.
//
//   main.dart      starts the app, picks setup or the panel, keeps the screen full and awake
//   ha.dart        Home Assistant: the live connection, floors, rooms and actions
//   home.dart      the panel: the clock face and the controls
//   tiles.dart     the light / thermostat / plug / lock tiles and the dialogs
//   scenes.dart    Foyer TV's photo scenery and big clock
//   setup.dart     first run;  settings.dart  Settings;  store.dart  saved settings and Android bits
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'glass.dart';
import 'ha.dart';
import 'home.dart';
import 'licenses.dart';
import 'setup.dart';
import 'stops.dart';
import 'store.dart';
import 'update.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // keep the last messages and errors for Settings → Report a problem
  final printer = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    if (message != null) logLine(message.replaceFirst('Foyer Home: ', ''));
    printer(message, wrapWidth: wrapWidth);
  };
  final flutterErrors = FlutterError.onError;
  FlutterError.onError = (d) {
    logLine('Error: ${d.exceptionAsString()}');
    flutterErrors?.call(d);
  };
  WidgetsBinding.instance.platformDispatcher.onError = (e, _) {
    logLine('Error: $e');
    return false;
  };
  // why the last run ended (crash, freeze…) and its last messages, for Report a problem
  unawaited(startStops());
  addLicenses();
  final prefs = Prefs();
  runApp(FoyerHomeApp(prefs: prefs, ha: HaClient(prefs)));
}

ThemeData foyerTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: kFont,
      colorScheme: const ColorScheme.dark(primary: Color(0xFF9DB2FF), secondary: kWarm),
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: Colors.white,
        selectionColor: Color(0x553D5AFE),
        selectionHandleColor: Colors.white,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? const Color(0xFF5B7CFA) : const Color(0x33FFFFFF),
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );

class FoyerHomeApp extends StatefulWidget {
  const FoyerHomeApp({super.key, required this.prefs, required this.ha});
  final Prefs prefs;
  final HaClient ha;
  @override
  State<FoyerHomeApp> createState() => _FoyerHomeAppState();
}

class _FoyerHomeAppState extends State<FoyerHomeApp> with WidgetsBindingObserver {
  String _orientation = '';
  late final UpdateWatcher _updates = UpdateWatcher(widget.prefs);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullScreen();
    widget.prefs.addListener(_prefsChanged);
    widget.prefs.load().then((_) {
      _prefsChanged();
      if (widget.prefs.configured) widget.ha.start();
      _updates.start();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.prefs.removeListener(_prefsChanged);
    _updates.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _fullScreen();
  }

  void _fullScreen() => SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  void _prefsChanged() {
    final o = widget.prefs.orientation;
    if (o == _orientation) return;
    _orientation = o;
    SystemChrome.setPreferredOrientations(switch (o) {
      'portrait' => const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown],
      'auto' => const <DeviceOrientation>[],
      _ => const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Foyer Home',
        debugShowCheckedModeBanner: false,
        theme: foyerTheme(),
        home: AnimatedBuilder(
          animation: widget.prefs,
          builder: (context, _) {
            final p = widget.prefs;
            if (!p.loaded) return const ColoredBox(color: Colors.black);
            if (!p.configured) return SetupScreen(prefs: p, ha: widget.ha);
            return HomeScreen(prefs: p, ha: widget.ha);
          },
        ),
      );
}
