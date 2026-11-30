import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_theme.dart';

const defaultSchoolServerUrl = String.fromEnvironment('SCHOOLSYNC_URL');

String? validateSchoolServerUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !{'http', 'https'}.contains(uri.scheme)) {
    return 'Enter a complete server address, such as http://192.168.1.25:5000.';
  }

  if (uri.scheme == 'http') {
    final address = InternetAddress.tryParse(uri.host);
    if (address == null ||
        address.type != InternetAddressType.IPv4 ||
        !_isPrivateIpv4(address.rawAddress)) {
      return 'For HTTP, use your computer’s private Wi-Fi IPv4 address. '
          '127.0.0.1 only points back to the phone.';
    }
  }
  return null;
}

bool _isPrivateIpv4(List<int> octets) {
  return octets[0] == 10 ||
      (octets[0] == 172 && octets[1] >= 16 && octets[1] <= 31) ||
      (octets[0] == 192 && octets[1] == 168);
}

class ServerConnectScreen extends StatefulWidget {
  const ServerConnectScreen({
    this.initialUrl = defaultSchoolServerUrl,
    super.key,
  });

  final String initialUrl;

  @override
  State<ServerConnectScreen> createState() => _ServerConnectScreenState();
}

class _ServerConnectScreenState extends State<ServerConnectScreen> {
  late final TextEditingController _urlController;
  late final WebViewController _webViewController;
  bool _pageStarted = false;
  bool _connected = false;
  int _progress = 0;
  String? _error;
  Uri? _server;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(text: widget.initialUrl);
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _connected = false;
              _error = null;
              _progress = 0;
            });
          },
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageFinished: (_) {
            if (!mounted || _error != null) return;
            setState(() {
              _connected = true;
              _progress = 100;
              _error = null;
            });
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == false || !mounted) return;
            setState(() {
              _connected = false;
              _error =
                  'Could not reach the school server. Check the address and your connection.';
            });
          },
        ),
      );
    final platform = _webViewController.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector((params) async {
        final files = params.mode == FileSelectorMode.openMultiple
            ? await FilePicker.pickFiles()
            : [await FilePicker.pickFile()];
        return [for (final file in files) if (file?.path != null) Uri.file(file!.path!).toString()];
      });
    }
    _restoreServerUrl();
  }

  Future<void> _restoreServerUrl() async {
    final preferences = await SharedPreferences.getInstance();
    final savedUrl = preferences.getString('schoolsync_server_url');
    if (!mounted || savedUrl == null || savedUrl.isEmpty) return;
    _urlController.text = savedUrl;
  }

  Future<void> _connect() async {
    final value = _urlController.text.trim();
    final validationError = validateSchoolServerUrl(value);
    if (validationError != null) {
      setState(() {
        _error = validationError;
        _pageStarted = false;
        _connected = false;
      });
      return;
    }

    final uri = Uri.parse(value);
    setState(() {
      _server = uri;
      _error = null;
      _connected = false;
      _pageStarted = true;
      _progress = 0;
    });
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString('schoolsync_server_url', uri.toString());
      await _webViewController.loadRequest(uri);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _error = 'Unable to open the server: $error';
      });
    }
  }

  Future<void> _reload() async {
    if (await _webViewController.currentUrl() != null) {
      await _webViewController.reload();
    } else {
      await _connect();
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Connect to SchoolSync'),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: _pageStarted ? _reload : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _urlController,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _connect(),
                    decoration: const InputDecoration(
                      labelText: 'School server address',
                      hintText: 'https://your-school.example',
                      prefixIcon: Icon(Icons.wifi_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _connect,
                    icon: const Icon(Icons.link_rounded),
                    label: const Text('Connect'),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    _connected
                        ? 'School server: ${_server?.host}'
                        : 'Use the HTTPS address supplied by your school.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _connected
                          ? SchoolColors.success
                          : SchoolColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: SchoolColors.danger,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (_pageStarted && !_connected && _error == null)
              LinearProgressIndicator(
                value: _progress == 0 ? null : _progress / 100,
                minHeight: 2,
              ),
            Expanded(
              child: _pageStarted
                  ? WebViewWidget(controller: _webViewController)
                  : const _ConnectionHelp(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionHelp extends StatelessWidget {
  const _ConnectionHelp();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.devices_rounded,
            size: 54,
            color: SchoolColors.primary,
          ),
          const SizedBox(height: 16),
          const Text(
            'Open your live school website',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Enter the school website address to work with the same records as the web dashboard. Offline demo records stay on this phone.',
            textAlign: TextAlign.center,
            style: TextStyle(color: SchoolColors.muted),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7ED),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              '127.0.0.1 is the phone itself, not your computer.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFF9A3412),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
