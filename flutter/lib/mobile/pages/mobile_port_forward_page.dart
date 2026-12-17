import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/models/model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

class _MobileTunnel {
  final int localPort;
  final String remoteHost;
  final int remotePort;
  _MobileTunnel(this.localPort, this.remoteHost, this.remotePort);
}

/// Mobile TCP tunneling page, so an Android client can carry RDP over a
/// RustDesk tunnel.
///
/// Upstream implements tunneling only on the desktop: `connect()` accepts
/// `isTcpTunneling`, but the mobile branch ignores it and falls through to
/// `RemotePage`, which then waits for a video stream that never comes.
/// Native side needs nothing new, `Session::add_port_forward()` and the
/// `PORT_FORWARD` connection type are already cross-platform,
/// `session_add_port_forward()` in `src/flutter_ffi.rs` carries no platform
/// cfg, and the listener is replayed on connect from the peer config
/// (`src/ui_session_interface.rs`, the `is_port_forward()` branch).
///
/// Keep this page in the foreground: leaving it disposes the FFI handle and
/// closes the tunnel session.
class MobilePortForwardPage extends StatefulWidget {
  final String id;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;
  final String loginMethod;

  const MobilePortForwardPage(
      {Key? key,
      required this.id,
      this.password,
      this.isSharedPassword,
      this.forceRelay,
      this.loginMethod = ''})
      : super(key: key);

  @override
  State<MobilePortForwardPage> createState() => _MobilePortForwardPageState();
}

class _MobilePortForwardPageState extends State<MobilePortForwardPage> {
  late final FFI _ffi;
  final _localPortController = TextEditingController(text: '3390');
  final _remoteHostController = TextEditingController(text: 'localhost');
  final _remotePortController = TextEditingController(text: '3389');
  final List<_MobileTunnel> _tunnels = [];
  String _status = '';

  @override
  void initState() {
    super.initState();
    _ffi = FFI(null);
    _ffi.start(
      widget.id,
      isPortForward: true,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
      loginMethod: widget.loginMethod,
    );
    Get.put<FFI>(_ffi, tag: 'pf_${widget.id}');
    _status = 'Connecting to ${widget.id} ...';
  }

  @override
  void dispose() {
    _ffi.close();
    _ffi.dialogManager.dismissAll();
    Get.delete<FFI>(tag: 'pf_${widget.id}');
    _localPortController.dispose();
    _remoteHostController.dispose();
    _remotePortController.dispose();
    super.dispose();
  }

  Future<void> _addTunnel() async {
    final localPort = int.tryParse(_localPortController.text.trim());
    final remotePort = int.tryParse(_remotePortController.text.trim());
    if (localPort == null || remotePort == null || localPort < 1 || remotePort < 1) {
      setState(() => _status = 'Invalid port');
      return;
    }
    final host = _remoteHostController.text.trim().isEmpty
        ? 'localhost'
        : _remoteHostController.text.trim();
    await bind.sessionAddPortForward(
        sessionId: _ffi.sessionId,
        localPort: localPort,
        remoteHost: host,
        remotePort: remotePort);
    setState(() {
      _tunnels.add(_MobileTunnel(localPort, host, remotePort));
      _status = 'Listening on 127.0.0.1:$localPort, point your RDP client there';
    });
  }

  Future<void> _removeTunnel(_MobileTunnel t) async {
    await bind.sessionRemovePortForward(
        sessionId: _ffi.sessionId, localPort: t.localPort);
    setState(() {
      _tunnels.removeWhere((e) => e.localPort == t.localPort);
      _status = 'Stopped 127.0.0.1:${t.localPort}';
    });
  }

  Widget _field(TextEditingController c, String label,
      {TextInputType type = TextInputType.text}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: TextField(
        controller: c,
        keyboardType: type,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          labelText: translate(label),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(translate('TCP Tunneling'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              formatID(widget.id),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Container(
              color: _tunnels.isEmpty
                  ? Colors.orange.withOpacity(0.15)
                  : Colors.green.withOpacity(0.15),
              padding: const EdgeInsets.all(10),
              child: Text(
                _status,
                style: const TextStyle(fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
            _field(_localPortController, 'Local Port',
                type: TextInputType.number),
            _field(_remoteHostController, 'Remote Host'),
            _field(_remotePortController, 'Remote Port',
                type: TextInputType.number),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _addTunnel,
                    child: Text(translate('Add')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              translate('Listening ...'),
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            for (final t in _tunnels)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                    '127.0.0.1:${t.localPort}  ->  ${t.remoteHost}:${t.remotePort}'),
                trailing: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => _removeTunnel(t),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Keep this page in the foreground, otherwise the tunnel closes.\n'
              'The RDP server must be enabled on the remote machine, '
              'and the peer must allow port forwarding.',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
