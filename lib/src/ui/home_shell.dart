// Navigation principale : Rouler, Séances, Appareils, Réglages.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app_state.dart';
import '../i18n.dart';
import '../net/update_check.dart';
import 'brand.dart';
import 'devices_page.dart';
import 'ride_extras.dart' show WorkoutsTab;
import 'ride_page.dart';
import 'settings_page.dart';
import 'update_dialog.dart';
import 'whats_new.dart';

class HomeShell extends StatefulWidget {
  final AppState app;
  final int initialTab;
  const HomeShell({super.key, required this.app, this.initialTab = 0});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  late int tab = widget.initialTab;

  /// Dernière recherche de mise à jour (ouverture ou retour dans l'appli).
  DateTime? _lastUpdateCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _whatsNew());
    WidgetsBinding.instance.addObserver(this);
    widget.app.onNotice = _notice;
  }

  /// ShiftLink reste souvent en arrière-plan : revenir dans l'appli compte comme une
  /// ouverture (pas plus d'une recherche toutes les 30 min, pour ne pas gêner pendant la sortie).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final last = _lastUpdateCheck;
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 30)) return;
    _offerUpdate();
  }

  /// Message court en bas de l'écran (refus de Power Lock, verrou relâché…).
  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 4)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.app.onNotice == _notice) widget.app.onNotice = null;
    super.dispose();
  }

  Future<void> _whatsNew() async {
    if (widget.app.demo) return;
    unawaited(deleteDownloadedUpdates());
    String version;
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (widget.app.shouldShowWhatsNew(version)) await showWhatsNew(context, onlyLatest: true);
    await _offerUpdate(version);
  }

  /// Cherche une nouvelle version et propose « Mettre à jour ».
  Future<void> _offerUpdate([String? version]) async {
    if (widget.app.demo) return;
    _lastUpdateCheck = DateTime.now();
    if (version == null) {
      try {
        version = (await PackageInfo.fromPlatform()).version;
      } catch (_) {
        return;
      }
    }
    final u = await widget.app.checkForUpdate(version);
    if (u == null || !mounted || widget.app.update.value == null) return;
    // Fenêtre « Nouvelle version », sauf pendant une sortie ou juste après « Plus tard » :
    // un simple message en bas de l'écran suffit alors.
    if (widget.app.shouldShowUpdateSheet(u)) {
      await showUpdateSheet(context, widget.app, u, current: version);
      return;
    }
    final current = version;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 12),
        content: Text(tr('ShiftLink {0} est sortie.', [u.version])),
        action: SnackBarAction(
          label: tr('Voir'),
          onPressed: () => showUpdateSheet(context, widget.app, u, current: current),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: switch (tab) {
          0 => const BrandHeader(size: 32),
          1 => Text(tr('Séances')),
          2 => Text(tr('Appareils')),
          _ => Text(tr('Réglages')),
        },
      ),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: tab,
          children: [
            RidePage(app: app, onOpenDevices: () => setState(() => tab = 2)),
            WorkoutsTab(app: app),
            DevicesPage(app: app),
            SettingsPage(app: app),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.pedal_bike_outlined),
            selectedIcon: const Icon(Icons.pedal_bike),
            label: tr('Rouler'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.fitness_center_outlined),
            selectedIcon: const Icon(Icons.fitness_center),
            label: tr('Séances'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.bluetooth_outlined),
            selectedIcon: const Icon(Icons.bluetooth),
            label: tr('Appareils'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: tr('Réglages'),
          ),
        ],
      ),
    );
  }
}
