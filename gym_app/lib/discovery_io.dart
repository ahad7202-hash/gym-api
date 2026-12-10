import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds the PC running the Gym API on the same Wi-Fi, so nobody has to type an IP address.
/// 1) Shouts "GYM_API_DISCOVER" on the Wi-Fi (UDP broadcast); the server answers.
/// 2) If nothing answers (some routers block that), checks every address on the
///    phone's Wi-Fi network for a Gym API on port 3000.
/// Returns e.g. "http://192.168.0.166:3000/api", or null if no server was found.
Future<String?> findGymServer({int port = 3000, int discoveryPort = 3001}) async {
  final networks = await _localNetworks();
  return await _broadcast(networks, discoveryPort) ?? await _scan(networks, port);
}

/// The phone's own IPv4 addresses on Wi-Fi / hotspot / Ethernet (mobile data skipped).
Future<List<InternetAddress>> _localNetworks() async {
  const skip = ['rmnet', 'ccmni', 'pdp', 'v4-', 'dummy', 'tun', 'ppp', 'lo'];
  try {
    final list = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final result = <InternetAddress>[];
    for (final ni in list) {
      if (skip.any((s) => ni.name.toLowerCase().startsWith(s))) continue;
      for (final a in ni.addresses) {
        if (!a.isLoopback && !a.isLinkLocal) result.add(a);
      }
    }
    // Wi-Fi first.
    result.sort((a, b) => (a.address.startsWith('192.168.') ? 0 : 1) - (b.address.startsWith('192.168.') ? 0 : 1));
    return result.take(3).toList();
  } catch (_) {
    return [];
  }
}

Future<String?> _broadcast(List<InternetAddress> networks, int discoveryPort) async {
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final found = Completer<String?>();
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final d = socket!.receive();
      if (d == null || found.isCompleted) return;
      try {
        final j = jsonDecode(utf8.decode(d.data));
        if (j is Map && j['service'] == 'gym-api') {
          found.complete('http://${d.address.address}:${j['port'] ?? 3000}/api');
        }
      } catch (_) {}
    });
    final msg = utf8.encode('GYM_API_DISCOVER');
    final targets = {'255.255.255.255', for (final a in networks) '${_prefix(a)}.255'};
    for (var i = 0; i < 3 && !found.isCompleted; i++) {
      for (final t in targets) {
        try {
          socket.send(msg, InternetAddress(t), discoveryPort);
        } catch (_) {}
      }
      await Future.any([found.future, Future.delayed(const Duration(milliseconds: 700))]);
    }
    return found.isCompleted ? await found.future : null;
  } catch (_) {
    return null;
  } finally {
    socket?.close();
  }
}

Future<String?> _scan(List<InternetAddress> networks, int port) async {
  for (final net in networks) {
    final prefix = _prefix(net);
    final hosts = [for (var i = 1; i <= 254; i++) '$prefix.$i']..remove(net.address);
    // Check 64 addresses at a time; each gets 700 ms to answer.
    for (var start = 0; start < hosts.length; start += 64) {
      final batch = hosts.sublist(start, (start + 64).clamp(0, hosts.length));
      final open = await Future.wait(batch.map((h) => _portOpen(h, port)));
      for (var i = 0; i < batch.length; i++) {
        if (open[i] && await _isGymApi(batch[i], port)) return 'http://${batch[i]}:$port/api';
      }
    }
  }
  return null;
}

String _prefix(InternetAddress a) => a.address.substring(0, a.address.lastIndexOf('.'));

Future<bool> _portOpen(String host, int port) async {
  try {
    final s = await Socket.connect(host, port, timeout: const Duration(milliseconds: 700));
    s.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> _isGymApi(String host, int port) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    final req = await client.getUrl(Uri.parse('http://$host:$port/api/health'));
    final res = await req.close().timeout(const Duration(seconds: 3));
    final body = await res.transform(utf8.decoder).join();
    return body.contains('gym-api') || body.contains('"database"');
  } catch (_) {
    return false;
  } finally {
    client.close(force: true);
  }
}
