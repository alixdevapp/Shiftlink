// Mise à jour depuis l'appli : fenêtre « Nouvelle version », téléchargement de l'APK de
// la release GitHub, puis installeur d'Android (qui garde les réglages et vérifie la signature).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../i18n.dart';
import '../net/update_check.dart';
import 'brand.dart';

/// Taille lisible : « 75 Mo ».
String formatSize(int bytes) {
  if (bytes <= 0) return '';
  final mb = bytes / (1024 * 1024);
  return tr('{0} Mo', [mb >= 10 ? mb.round() : mb.toStringAsFixed(1)]);
}

/// Ouvre la fenêtre « Nouvelle version » pour [u], avec le bouton « Mettre à jour ».
/// [current] : version installée, affichée à côté de la nouvelle.
Future<void> showUpdateSheet(BuildContext context, AppState? app, UpdateInfo u, {String current = ''}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => UpdateSheet(app: app, info: u, current: current),
  );
}

/// Compatibilité : propose puis lance la mise à jour vers [u].
Future<void> runUpdate(BuildContext context, UpdateInfo u) => showUpdateSheet(context, null, u);

enum _Phase { offer, downloading, failed, needsPermission }

class UpdateSheet extends StatefulWidget {
  final AppState? app;
  final UpdateInfo info;
  final String current;

  /// Télécharge et installe (remplacé dans les tests).
  final Future<UpdateResult> Function(UpdateInfo, {void Function(double?)? onProgress}) install;
  const UpdateSheet({
    super.key,
    required this.app,
    required this.info,
    this.current = '',
    this.install = downloadAndInstall,
  });

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  var _phase = _Phase.offer;
  double? _progress;

  Future<void> _start() async {
    setState(() {
      _phase = _Phase.downloading;
      _progress = null;
    });
    final r = await widget.install(
      widget.info,
      onProgress: (v) {
        if (mounted) setState(() => _progress = v);
      },
    );
    if (!mounted) return;
    switch (r) {
      case UpdateResult.started || UpdateResult.openedInBrowser:
        Navigator.of(context).pop();
      case UpdateResult.needsPermission:
        setState(() => _phase = _Phase.needsPermission);
      case UpdateResult.failed:
        setState(() => _phase = _Phase.failed);
    }
  }

  Future<void> _later() async {
    await widget.app?.postponeUpdate();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _skip() async {
    await widget.app?.skipUpdate();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final busy = _phase == _Phase.downloading;
    return PopScope(
      canPop: !busy,
      child: Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Header(info: widget.info, current: widget.current, progress: busy ? _progress : null, busy: busy),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                child: AnimatedSize(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: KeyedSubtree(key: ValueKey(_phase), child: _body(context)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) => switch (_phase) {
    _Phase.offer => _offer(context),
    _Phase.downloading => _downloading(context),
    _Phase.failed => _problem(
      context,
      Icons.wifi_off_rounded,
      tr('La mise à jour n’a pas pu être téléchargée. Vérifie ta connexion et réessaie.'),
    ),
    _Phase.needsPermission => _problem(
      context,
      Icons.admin_panel_settings_rounded,
      tr('Autorise ShiftLink à installer des applis, puis touche à nouveau « Mettre à jour ».'),
    ),
  };

  Widget _offer(BuildContext context) {
    final u = widget.info;
    final scheme = Theme.of(context).colorScheme;
    final notes = appLanguage.value == 'en' ? u.highlights : const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (u.size > 0) _Chip(Icons.download_rounded, formatSize(u.size)),
            _Chip(Icons.settings_backup_restore_rounded, tr('Réglages gardés')),
            _Chip(Icons.verified_user_rounded, tr('Signée ShiftLink')),
          ],
        ),
        if (notes.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(tr('Au programme'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 2),
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: Brand.orange.withValues(alpha: 0.14), shape: BoxShape.circle),
                    child: const Icon(Icons.check_rounded, size: 14, color: Brand.orange),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(n, style: const TextStyle(fontSize: 15, height: 1.35))),
                ],
              ),
            ),
        ] else ...[
          const SizedBox(height: 16),
          Text(
            tr('Nouvelles fonctions et corrections. Le téléchargement prend moins d’une minute en Wi-Fi.'),
            style: TextStyle(fontSize: 15, height: 1.4, color: scheme.onSurfaceVariant),
          ),
        ],
        if (u.page.isNotEmpty) ...[
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: () => openLink(u.page),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(tr('Toutes les nouveautés')),
            ),
          ),
        ],
        const SizedBox(height: 14),
        _GradientButton(icon: Icons.system_update_rounded, label: tr('Mettre à jour'), onPressed: _start),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextButton(onPressed: _later, child: Text(tr('Plus tard'))),
            ),
            if (widget.app != null)
              Expanded(
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
                  onPressed: _skip,
                  child: Text(tr('Ignorer cette version')),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _downloading(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = _progress;
    final size = widget.info.size;
    final detail = v != null && size > 0
        ? '${formatSize((v * size).round())} / ${formatSize(size)}'
        : tr('Téléchargement…');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(detail, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: v,
            minHeight: 10,
            backgroundColor: scheme.surfaceContainerHigh,
            valueColor: const AlwaysStoppedAnimation(Brand.orange),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.shield_rounded, size: 18, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('Tes données sont sauvegardées juste avant l’installation. Android te demandera de confirmer.'),
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.35),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _problem(BuildContext context, IconData icon, String text) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Brand.orange.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: Brand.orangeDeep),
              const SizedBox(width: 12),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.35))),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _GradientButton(icon: Icons.refresh_rounded, label: tr('Réessayer'), onPressed: _start),
        const SizedBox(height: 6),
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr('Fermer'))),
      ],
    );
  }
}

/// Bandeau en dégradé : logo, « Nouvelle version », versions avant / après, anneau de progression.
class _Header extends StatelessWidget {
  final UpdateInfo info;
  final String current;
  final double? progress;
  final bool busy;
  const _Header({required this.info, required this.current, required this.progress, required this.busy});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: Brand.gradient),
      clipBehavior: Clip.hardEdge,
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _RingsPainter())),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    _LogoBadge(progress: progress, busy: busy),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              busy ? tr('Téléchargement…') : tr('Nouvelle version'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'ShiftLink ${info.version}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (current.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Text(
                                  current,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.lineThrough,
                                    decorationColor: Colors.white.withValues(alpha: 0.8),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Icon(Icons.arrow_forward_rounded, size: 16, color: Colors.white),
                                ),
                                Text(
                                  info.version,
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Logo dans une pastille blanche, entouré de l'anneau de progression pendant le téléchargement.
class _LogoBadge extends StatelessWidget {
  final double? progress;
  final bool busy;
  const _LogoBadge({required this.progress, required this.busy});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 84,
      height: 84,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (busy)
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 5,
                strokeCap: StrokeCap.round,
                backgroundColor: Colors.white.withValues(alpha: 0.25),
                valueColor: const AlwaysStoppedAnimation(Colors.white),
              ),
            ),
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 12, offset: const Offset(0, 3)),
              ],
            ),
            alignment: Alignment.center,
            child: busy && progress != null
                ? Text(
                    '${(progress! * 100).round()} %',
                    style: const TextStyle(color: Brand.orangeDeep, fontWeight: FontWeight.w800, fontSize: 17),
                  )
                : const ShiftLinkLogo(size: 48),
          ),
        ],
      ),
    );
  }
}

/// Cercles clairs en fond du bandeau, comme un plateau qui tourne.
class _RingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..color = Colors.white.withValues(alpha: 0.10);
    final c = Offset(size.width - 30, size.height * 0.35);
    for (var i = 1; i <= 4; i++) {
      p.strokeWidth = 14.0 - i * 2;
      canvas.drawCircle(c, 34.0 * i, p);
    }
    final dots = Paint()..color = Colors.white.withValues(alpha: 0.12);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * 102, 4, dots);
    }
  }

  @override
  bool shouldRepaint(covariant _RingsPainter old) => false;
}

class _Chip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _Chip(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: scheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Brand.orange),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5)),
        ],
      ),
    );
  }
}

/// Grand bouton orange en dégradé.
class _GradientButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  const _GradientButton({required this.icon, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: Brand.gradient,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: Brand.orange.withValues(alpha: 0.28), blurRadius: 20, offset: const Offset(0, 8))],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: SizedBox(
            height: 54,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
