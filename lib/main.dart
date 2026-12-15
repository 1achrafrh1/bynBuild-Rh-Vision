import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:permission_handler/permission_handler.dart';

const _native = MethodChannel('skv/native');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const SkApp());
}

class SkApp extends StatelessWidget {
  const SkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'SK Vision',
      theme: ThemeData.dark(useMaterial3: true),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const Gate(),
    );
  }
}

enum _S { checking, noNet, noPerm, ready }

class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  final InAppLocalhostServer _server =
      InAppLocalhostServer(documentRoot: 'assets/web');
  bool _started = false;
  _S _s = _S.checking;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    if (_started) _server.close();
    super.dispose();
  }

  Future<bool> _online() async {
    try {
      final r = await InternetAddress.lookup('cdn.jsdelivr.net')
          .timeout(const Duration(seconds: 6));
      return r.isNotEmpty && r.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _boot() async {
    setState(() => _s = _S.checking);
    final st = await [Permission.camera, Permission.locationWhenInUse].request();
    if (!(st[Permission.camera]?.isGranted ?? false)) {
      if (mounted) setState(() => _s = _S.noPerm);
      return;
    }
    if (!await _online()) {
      if (mounted) setState(() => _s = _S.noNet);
      return;
    }
    if (!_started) {
      await _server.start();
      _started = true;
    }
    if (mounted) setState(() => _s = _S.ready);
  }

  Widget _msg(IconData icon, String text, List<Widget> buttons) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64, color: const Color(0xFF5EE0FF)),
            const SizedBox(height: 16),
            Text(text,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, height: 1.5)),
            const SizedBox(height: 20),
            Wrap(spacing: 12, runSpacing: 12, children: buttons),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget body;
    switch (_s) {
      case _S.checking:
        body = const Center(child: CircularProgressIndicator());
        break;
      case _S.noNet:
        body = _msg(Icons.wifi_off, 'لا يوجد اتصال بالإنترنت.\nالتطبيق يحتاج الإنترنت لتحميل التتبّع والمكتبات.', [
          FilledButton(onPressed: _boot, child: const Text('إعادة المحاولة')),
        ]);
        break;
      case _S.noPerm:
        body = _msg(Icons.videocam_off, 'التطبيق يحتاج إذن الكاميرا ليعمل.', [
          FilledButton(onPressed: _boot, child: const Text('السماح')),
          OutlinedButton(
              onPressed: openAppSettings, child: const Text('فتح الإعدادات')),
        ]);
        break;
      case _S.ready:
        body = _WebScreen(onFail: () {
          if (mounted) setState(() => _s = _S.noNet);
        });
        break;
    }
    return Scaffold(backgroundColor: Colors.black, body: body);
  }
}

class _WebScreen extends StatelessWidget {
  const _WebScreen({required this.onFail});

  final VoidCallback onFail;

  @override
  Widget build(BuildContext context) {
    return InAppWebView(
      initialUrlRequest:
          URLRequest(url: WebUri('http://localhost:8080/index.html')),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        geolocationEnabled: true,
        supportMultipleWindows: true,
        javaScriptCanOpenWindowsAutomatically: true,
        disableContextMenu: true,
        transparentBackground: false,
        verticalScrollBarEnabled: false,
        horizontalScrollBarEnabled: false,
        overScrollMode: OverScrollMode.NEVER,
      ),
      onWebViewCreated: (c) {
        c.addJavaScriptHandler(
          handlerName: 'listApps',
          callback: (args) async {
            try {
              return await _native.invokeMethod('listApps');
            } catch (_) {
              return [];
            }
          },
        );
        c.addJavaScriptHandler(
          handlerName: 'launchApp',
          callback: (args) async {
            try {
              final ok = await _native.invokeMethod<bool>(
                  'launchApp', args.isNotEmpty ? args.first : null);
              return ok ?? false;
            } catch (_) {
              return false;
            }
          },
        );
        c.addJavaScriptHandler(
          handlerName: 'openUrl',
          callback: (args) async {
            try {
              final ok = await _native.invokeMethod<bool>(
                  'openUrl', args.isNotEmpty ? args.first : null);
              return ok ?? false;
            } catch (_) {
              return false;
            }
          },
        );
      },
      onPermissionRequest: (c, request) async => PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.GRANT,
      ),
      onGeolocationPermissionsShowPrompt: (c, origin) async =>
          GeolocationPermissionShowPromptResponse(
              origin: origin, allow: true, retain: true),
      onCreateWindow: (c, action) async {
        final u = action.request.url?.toString();
        if (u != null && u.isNotEmpty) {
          try {
            await _native.invokeMethod('openUrl', u);
          } catch (_) {}
        }
        return true;
      },
      onReceivedError: (c, request, error) {
        if (request.isForMainFrame ?? false) onFail();
      },
    );
  }
}
