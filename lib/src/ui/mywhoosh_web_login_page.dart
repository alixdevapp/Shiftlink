// Connexion à MyWhoosh par son site (event.mywhoosh.com), ouvert dans ShiftLink.
// Utile quand MyWhoosh refuse l'e-mail et le mot de passe parce que le compte est déjà ouvert
// dans l'appli MyWhoosh : le site, lui, accepte une connexion en plus.
// ShiftLink ne lit pas ce que tu tapes : il attend le jeton de session que le site garde une fois
// connecté, puis ferme la page.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../i18n.dart';
import '../net/mywhoosh_account.dart';

/// Renvoie la session MyWhoosh, ou null si on a fermé la page.
class MyWhooshWebLoginPage extends StatefulWidget {
  const MyWhooshWebLoginPage({super.key});

  static final loginUri = Uri.parse('https://event.mywhoosh.com/auth/login');
  static final activitiesUri = Uri.parse('https://event.mywhoosh.com/user/activities');

  @override
  State<MyWhooshWebLoginPage> createState() => _MyWhooshWebLoginPageState();
}

class _MyWhooshWebLoginPageState extends State<MyWhooshWebLoginPage> {
  late final WebViewController _web;
  Timer? _poll;
  bool _loading = true;
  bool _done = false;
  bool _wentToActivities = false;
  DateTime? _tokenSeen;
  final _seen = StringBuffer();

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'ShiftLinkWhoosh',
        onMessageReceived: (m) {
          if (_seen.length < 200000) _seen.writeln(m.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) async {
            if (mounted) setState(() => _loading = false);
            try {
              await _web.runJavaScript(_listenScript);
            } catch (_) {}
          },
        ),
      );
    _setUp();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _look());
  }

  Future<void> _setUp() async {
    try {
      final ua = await _web.getUserAgent();
      if (ua != null) {
        await _web.setUserAgent(ua.replaceAll('; wv', '').replaceAll(RegExp(r'Version/[\d.]+ '), ''));
      }
    } catch (_) {}
    await _web.loadRequest(MyWhooshWebLoginPage.loginUri);
  }

  /// Écoute les réponses du site pour y trouver ton numéro MyWhoosh.
  static const _listenScript = '''
(function () {
  if (window.__shiftlinkWhoosh) return;
  window.__shiftlinkWhoosh = true;
  function look(t) {
    try { if (t && /hoosh_?id/i.test(String(t))) ShiftLinkWhoosh.postMessage(String(t).slice(0, 20000)); } catch (e) {}
  }
  var send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.send = function (body) {
    look(body);
    this.addEventListener('load', function () { try { look(this.responseText); } catch (e) {} });
    return send.apply(this, arguments);
  };
  if (window.fetch) {
    var f = window.fetch;
    window.fetch = function (u, o) {
      try { if (o && o.body) look(o.body); } catch (e) {}
      return f.apply(this, arguments).then(function (r) {
        try { r.clone().text().then(look); } catch (e) {}
        return r;
      });
    };
  }
})();
''';

  static const _readScript = '''
(function () {
  var all = [];
  try {
    for (var i = 0; i < localStorage.length; i++) {
      var k = localStorage.key(i);
      if (k !== 'webToken') all.push(k + '=' + String(localStorage.getItem(k)).slice(0, 5000));
    }
  } catch (e) {}
  return JSON.stringify({ t: localStorage.getItem('webToken') || '', all: all.join('\\n') });
})()
''';

  Future<void> _look() async {
    if (_done) return;
    try {
      final raw = await _web.runJavaScriptReturningResult(_readScript);
      var text = '$raw';
      // Android renvoie la chaîne entre guillemets, iOS telle quelle.
      if (text.startsWith('"')) text = jsonDecode(text) as String;
      final m = jsonDecode(text) as Map<String, dynamic>;
      final s = MyWhooshAccount.sessionFromWeb(m['t'] as String?, '${m['all']}\n$_seen');
      if (s == null) return;
      _tokenSeen ??= DateTime.now();
      if (s.whooshId.isNotEmpty || DateTime.now().difference(_tokenSeen!) > const Duration(seconds: 20)) {
        _finish(s);
        return;
      }
      // Connecté, mais le numéro MyWhoosh n'est pas encore passé : la page des sorties le demande.
      if (!_wentToActivities) {
        _wentToActivities = true;
        await _web.loadRequest(MyWhooshWebLoginPage.activitiesUri);
      }
    } catch (_) {}
  }

  void _finish(MyWhooshSession s) {
    if (_done) return;
    _done = true;
    _poll?.cancel();
    if (mounted) Navigator.of(context).pop(s);
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Connexion par le site MyWhoosh')),
      actions: [
        IconButton(
          tooltip: tr('Recommencer'),
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () async {
            await WebViewCookieManager().clearCookies();
            await _web.clearLocalStorage();
            _tokenSeen = null;
            _wentToActivities = false;
            await _web.loadRequest(MyWhooshWebLoginPage.loginUri);
          },
        ),
      ],
      bottom: _loading
          ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3))
          : null,
    ),
    body: WebViewWidget(controller: _web),
  );
}
