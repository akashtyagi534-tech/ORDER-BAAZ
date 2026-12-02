import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_tts/flutter_tts.dart';

const String BASE_URL = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://order-baaz-production.up.railway.app',
);
const String APP_MODE = String.fromEnvironment('APP_MODE', defaultValue: 'client');
const int APP_BUILD = int.fromEnvironment('APP_BUILD', defaultValue: 1);
const String ADMIN_PASS = 'OrderBaaz@2026';
const String GITHUB_RELEASES_API = 'https://api.github.com/repos/akashtyagi534-tech/ORDER-BAAZ/releases/latest';

class AppUpdater {
  static const _channel = MethodChannel('com.orderbaaz.pro/dispatch');
  static bool _checkedThisSession = false;

  static Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
    if (!manual && _checkedThisSession) return;
    _checkedThisSession = true;

    try {
      final res = await http
          .get(Uri.parse(GITHUB_RELEASES_API), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not check updates right now')));
        }
        return;
      }

      final data = jsonDecode(res.body);
      final tagName = (data['tag_name'] ?? '').toString();
      final parts = tagName.split('.');
      final remoteBuild = int.tryParse(parts.isNotEmpty ? parts.last : '') ?? 0;

      if (remoteBuild <= APP_BUILD) {
        if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You are on the latest version (Build $APP_BUILD)')));
        }
        return;
      }

      final targetAssetName = APP_MODE == 'admin' ? 'OrderBaaz-Admin-arm64.apk' : 'OrderBaaz-Client-arm64.apk';
      final assets = (data['assets'] as List<dynamic>?) ?? [];
      final asset = assets.cast<Map<String, dynamic>>().firstWhere(
        (a) => (a['name'] ?? '').toString() == targetAssetName,
        orElse: () => <String, dynamic>{},
      );
      final downloadUrl = (asset['browser_download_url'] ?? '').toString();
      if (downloadUrl.isEmpty) return;

      await _channel.invokeMethod('showUpdateNotification', {
        'title': '🚀 OrderBaaz $tagName Update Ready!',
        'body': 'New update available. Open app and tap Update Now.',
      });

      if (!context.mounted) return;
      _showUpdateDialog(context, tagName, downloadUrl, (data['body'] ?? '').toString());
    } catch (_) {}
  }

  static void _showUpdateDialog(BuildContext context, String version, String url, String notes) {
    bool downloading = false;
    double progress = 0.0;
    String statusText = 'Tap UPDATE NOW to download & install directly.';

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            Future<void> startUpdate() async {
              setDialogState(() {
                downloading = true;
                progress = 0.0;
                statusText = 'Downloading $version...';
              });
              try {
                final dir = await _channel.invokeMethod<String>('getUpdateDir') ?? '';
                if (dir.isEmpty) throw Exception('Cache dir unavailable');
                final filePath = '$dir/orderbaaz_update.apk';
                final file = File(filePath);
                if (await file.exists()) await file.delete();

                final client = http.Client();
                final req = http.Request('GET', Uri.parse(url));
                final streamed = await client.send(req);
                final total = streamed.contentLength ?? 0;
                int received = 0;
                final sink = file.openWrite();

                await for (final chunk in streamed.stream) {
                  sink.add(chunk);
                  received += chunk.length;
                  if (total > 0) {
                    setDialogState(() {
                      progress = received / total;
                      statusText = 'Downloading: ${(progress * 100).toStringAsFixed(0)}%';
                    });
                  }
                }
                await sink.flush();
                await sink.close();
                client.close();

                setDialogState(() => statusText = 'Opening Android Installer...');
                final res = await _channel.invokeMethod<String>('installApk', {'path': filePath});
                if (res == 'PERMISSION_REQUIRED') {
                  setDialogState(() {
                    downloading = false;
                    statusText = 'Allow "Install unknown apps" in Settings, then tap UPDATE NOW again.';
                  });
                } else if (ctx.mounted) {
                  Navigator.of(ctx).pop();
                }
              } catch (e) {
                setDialogState(() {
                  downloading = false;
                  statusText = 'Download failed. Please check internet and retry.';
                });
              }
            }

            return AlertDialog(
              backgroundColor: const Color(0xFF111827),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFF00E676))),
              title: Text('🚀 Update Available ($version)', style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold, fontSize: 17)),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (notes.trim().isNotEmpty) ...[
                    Text(notes.trim(), maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white70)),
                    const SizedBox(height: 10),
                  ],
                  Text(statusText, style: const TextStyle(fontSize: 13, color: Colors.white)),
                  if (downloading) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: progress > 0 ? progress : null, color: const Color(0xFF00E676), backgroundColor: Colors.white12),
                  ],
                ],
              ),
              actions: [
                if (!downloading)
                  TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Later', style: TextStyle(color: Colors.white54))),
                if (!downloading)
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black),
                    onPressed: startUpdate,
                    child: const Text('UPDATE NOW', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OrderBaazApp());
}

class OrderBaazApp extends StatelessWidget {
  const OrderBaazApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: APP_MODE == 'admin' ? 'OrderBaaz Admin' : 'OrderBaaz Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF080C14),
        primaryColor: const Color(0xFF00E676),
        cardColor: const Color(0xFF111827),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E676),
          secondary: Color(0xFF00B0FF),
        ),
      ),
      home: APP_MODE == 'admin' ? const AdminShell() : const ClientShell(),
    );
  }
}

class ClientShell extends StatefulWidget {
  const ClientShell({super.key});
  @override
  State<ClientShell> createState() => _ClientShellState();
}

class _ClientShellState extends State<ClientShell> with WidgetsBindingObserver {
  static const platformChannel = MethodChannel('com.orderbaaz.pro/dispatch');
  final FlutterTts _tts = FlutterTts();

  String? _phone;
  String _name = '';
  String _deviceId = '';
  bool _loading = true;
  bool _subActive = false;
  bool _deviceMismatch = false;
  int _daysLeft = 0;
  bool _maintenanceMode = false;
  String _maintenanceB64 = '';
  String _broadcast = '';
  String _peakTip = '';
  String _upiId = 'orderbaaz@upi';
  List<dynamic> _plans = [];

  bool _autoPickEnabled = false;
  bool _accessibilityGranted = false;
  bool _notifWakeGranted = false;
  bool _autoPauseOthers = true;
  bool _tripPaused = false;
  bool _multiStoreRotate = false;
  int _rotateIndex = 0;
  DateTime _lastRotateAt = DateTime.now();

  String _filterMode = 'min';
  final _minPriceCtrl = TextEditingController(text: '40');
  final _maxPriceCtrl = TextEditingController(text: '100');
  final _minPerKmCtrl = TextEditingController(text: '10');
  final _fuelCostCtrl = TextEditingController(text: '150');

  String _lastPickedLog = '';
  int _lastAnnouncedTs = 0;
  int _todayEarnings = 0;
  int _todayOrders = 0;

  DateTime _zoneEnteredAt = DateTime.now();
  bool _dryZoneAlertShown = false;

  final Map<String, bool> _toggles = {
    'zomato': true,
    'swiggy': true,
    'instamart': true,
    'blinkit': true,
    'zepto': false,
    'bigbasket': true,
  };

  final Map<String, String> _packages = {
    'zomato': 'com.application.zomato.partner',
    'swiggy': 'in.swiggy.deliveryapp',
    'instamart': 'in.swiggy.deliveryapp',
    'blinkit': 'com.grofers.partner',
    'zepto': 'com.zeptorider.app',
    'bigbasket': 'com.bigbasket.delivery',
  };

  List<dynamic> _stores = [];
  Map<String, dynamic>? _pinnedStore;
  bool _autoReturnEnabled = true;
  Timer? _syncTimer;

  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _utrCtrl = TextEditingController();
  String _selectedPlanId = 'plan_30';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initTts();
    _initSession();
    WidgetsBinding.instance.addPostFrameCallback((_) => AppUpdater.checkForUpdate(context));
    _syncTimer = Timer.periodic(const Duration(seconds: 6), (_) => _heartbeatTick());
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('hi-IN');
    await _tts.setSpeechRate(0.52);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissionsAndLogs();
      _refreshStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _heartbeatTick() async {
    await _checkPermissionsAndLogs();
    if (!_subActive) return;

    if (_multiStoreRotate && _stores.length > 1 && !_tripPaused) {
      if (DateTime.now().difference(_lastRotateAt).inMinutes >= 4) {
        _lastRotateAt = DateTime.now();
        _rotateIndex = (_rotateIndex + 1) % (_stores.length > 3 ? 3 : _stores.length);
        await _activatePriorityPin(_stores[_rotateIndex]);
      }
    }

    if (_pinnedStore != null && !_dryZoneAlertShown) {
      final idleMins = DateTime.now().difference(_zoneEnteredAt).inMinutes;
      if (idleMins >= 20 && _stores.length > 1) {
        _dryZoneAlertShown = true;
        HapticFeedback.heavyImpact();
        await _tts.speak('Is store par 20 minute se order nahi aaya hai. Agle hotspot par shift hon.');
        if (mounted) {
          _snack('⚠️ Dry-Zone Alert (20m idle): Tap AUTO-PIN on #2 Hotspot!');
        }
      }
    }
  }

  Future<void> _checkPermissionsAndLogs() async {
    try {
      final accOk = await platformChannel.invokeMethod<bool>('isAccessibilityEnabled') ?? false;
      final notifOk = await platformChannel.invokeMethod<bool>('isNotificationListenerEnabled') ?? false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final ts = prefs.getInt('last_picked_ts') ?? 0;
      final logMsg = prefs.getString('last_picked_info') ?? '';
      final amt = prefs.getInt('last_picked_amount') ?? 0;
      final appName = prefs.getString('last_picked_app') ?? 'Delivery';

      if (ts > _lastAnnouncedTs && ts > 0) {
        _lastAnnouncedTs = ts;
        _zoneEnteredAt = DateTime.now();
        _dryZoneAlertShown = false;
        await _tts.speak('$appName ka $amt rupaye ka order auto pick ho gaya hai');
        if (_pinnedStore != null) {
          http.post(
            Uri.parse('$BASE_URL/api/radar/ping-order'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'platform': appName,
              'store_name': _pinnedStore!['name'],
              'lat': _pinnedStore!['store_lat'],
              'lng': _pinnedStore!['store_lng'],
              'payout': amt,
            }),
          ).catchError((_) => http.Response('', 500));
        }
      }

      if (mounted) {
        setState(() {
          _accessibilityGranted = accOk;
          _notifWakeGranted = notifOk;
          _lastPickedLog = logMsg;
          _todayEarnings = prefs.getInt('today_earnings') ?? 0;
          _todayOrders = prefs.getInt('today_orders') ?? 0;
          _tripPaused = prefs.getBool('trip_paused') ?? false;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveAutoPickerSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final minVal = int.tryParse(_minPriceCtrl.text.trim()) ?? 40;
    final maxVal = int.tryParse(_maxPriceCtrl.text.trim()) ?? 100;
    final perKmVal = int.tryParse(_minPerKmCtrl.text.trim()) ?? 0;
    await prefs.setBool('auto_pick_enabled', _autoPickEnabled);
    await prefs.setBool('auto_pause_others', _autoPauseOthers);
    await prefs.setString('filter_mode', _filterMode);
    await prefs.setInt('min_price', minVal);
    await prefs.setInt('max_price', maxVal);
    await prefs.setInt('min_per_km', perKmVal);
    for (final e in _toggles.entries) {
      await prefs.setBool('toggle_${e.key}', e.value);
    }
    _snack('Turbo Auto-Picker Saved! (${_filterMode.toUpperCase()} | Min ₹$perKmVal/km)');
  }

  Future<void> _preArmNextOrder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('trip_paused', false);
    await prefs.setBool('auto_pick_enabled', true);
    setState(() {
      _tripPaused = false;
      _autoPickEnabled = true;
    });
    _zoneEnteredAt = DateTime.now();
    _dryZoneAlertShown = false;
    if (_stores.isNotEmpty) {
      await _activatePriorityPin(_stores.first);
    }
    await _tts.speak('Next order ke liye sabhi apps pre arm ho gaye hain');
    _snack('⚡ Pre-Armed Next Order! Store Polygon & All Apps Active!');
  }

  Future<void> _initSession() async {
    try {
      _deviceId = await platformChannel.invokeMethod<String>('getDeviceId') ?? '';
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    _phone = prefs.getString('rider_phone');
    _name = prefs.getString('rider_name') ?? '';
    _autoPickEnabled = prefs.getBool('auto_pick_enabled') ?? false;
    _autoPauseOthers = prefs.getBool('auto_pause_others') ?? true;
    _filterMode = prefs.getString('filter_mode') ?? 'min';
    _minPriceCtrl.text = (prefs.getInt('min_price') ?? 40).toString();
    _maxPriceCtrl.text = (prefs.getInt('max_price') ?? 100).toString();
    _minPerKmCtrl.text = (prefs.getInt('min_per_km') ?? 10).toString();
    for (final k in _toggles.keys) {
      _toggles[k] = prefs.getBool('toggle_$k') ?? _toggles[k]!;
    }
    await _checkPermissionsAndLogs();
    await _fetchPublicConfig();
    if (_phone != null) {
      await _refreshStatus();
      await _loadNearbyStores();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _fetchPublicConfig() async {
    try {
      final res = await http.get(Uri.parse('$BASE_URL/api/config')).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        setState(() {
          _maintenanceMode = d['maintenance_mode'] ?? false;
          _maintenanceB64 = d['maintenance_image_b64'] ?? '';
          _upiId = d['upi_id'] ?? 'orderbaaz@upi';
          _plans = d['plans'] ?? [];
          _broadcast = d['broadcast_message'] ?? '';
          if (_plans.isNotEmpty) _selectedPlanId = _plans.first['id'];
        });
      }
    } catch (_) {}
  }

  Future<void> _refreshStatus() async {
    if (_phone == null) return;
    try {
      final res = await http.get(Uri.parse('$BASE_URL/api/rider/status/$_phone?device_id=$_deviceId')).timeout(const Duration(seconds: 15));
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _subActive = d['subscription_active'] ?? false;
            _deviceMismatch = d['device_mismatch'] ?? false;
            _daysLeft = d['days_left'] ?? 0;
            _maintenanceMode = d['maintenance_mode'] ?? false;
            _maintenanceB64 = d['maintenance_image_b64'] ?? '';
            _broadcast = d['broadcast_message'] ?? '';
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _loginOrRegister() async {
    setState(() => _loading = true);
    try {
      final res = await http.post(
        Uri.parse('$BASE_URL/api/auth/login-or-register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'name': _nameCtrl.text.trim(),
          'phone': _phoneCtrl.text.trim(),
          'password': _passCtrl.text.trim(),
          'device_id': _deviceId,
        }),
      );
      if (res.statusCode == 200) {
        final d = jsonDecode(res.body);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('rider_phone', d['phone']);
        await prefs.setString('rider_name', d['name']);
        setState(() {
          _phone = d['phone'];
          _name = d['name'];
          _subActive = d['subscription_active'] ?? false;
          _daysLeft = d['days_left'] ?? 0;
        });
        await _loadNearbyStores();
      } else {
        _snack(jsonDecode(res.body)['detail'] ?? 'Login failed');
      }
    } catch (_) {
      _snack('Server waking up, tap again in 5s');
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadNearbyStores({String platform = 'all'}) async {
    double lat = 23.1815, lng = 79.9864;
    try {
      final perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition();
        lat = pos.latitude;
        lng = pos.longitude;
      }
    } catch (_) {}

    try {
      final res = await http.get(Uri.parse('$BASE_URL/api/dispatch/nearby-stores?lat=$lat&lng=$lng&platform=$platform'));
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body);
        final list = body['stores'] ?? [];
        setState(() {
          _stores = list;
          _peakTip = body['peak_tip'] ?? '';
        });
        if (_autoReturnEnabled && list.isNotEmpty && _pinnedStore == null) {
          _activatePriorityPin(list.first);
        }
      }
    } catch (_) {}
  }

  Future<void> _activatePriorityPin(Map<String, dynamic> store) async {
    try {
      await platformChannel.invokeMethod('startPriorityPin', {
        'lat': (store['priority_pin_lat'] as num).toDouble(),
        'lng': (store['priority_pin_lng'] as num).toDouble(),
      });
      setState(() {
        _pinnedStore = store;
        _zoneEnteredAt = DateTime.now();
        _dryZoneAlertShown = false;
      });
      _snack('Zero-ETA Polygon Locked: ${store['name']}');
    } on PlatformException catch (e) {
      _snack(e.message ?? 'Enable OrderBaaz Pro in Developer Options -> Mock Location');
      await platformChannel.invokeMethod('openDeveloperSettings');
    }
  }

  Future<void> _resetRealGps() async {
    await platformChannel.invokeMethod('stopPriorityPin');
    setState(() => _pinnedStore = null);
    _snack('Switched back to Live Real GPS');
  }

  Future<void> _submitUtr() async {
    if (_utrCtrl.text.trim().length < 6) {
      _snack('Enter valid 12-digit UPI UTR number');
      return;
    }
    final res = await http.post(
      Uri.parse('$BASE_URL/api/rider/submit-payment'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'phone': _phone,
        'plan_id': _selectedPlanId,
        'utr_number': _utrCtrl.text.trim(),
      }),
    );
    if (res.statusCode == 200) {
      _utrCtrl.clear();
      _snack('UTR sent! Admin will unlock your ID shortly.');
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset('assets/icon/app_logo.png', width: 136, height: 136, fit: BoxFit.contain),
              ),
              const SizedBox(height: 18),
              const Text('OrderBaaz Pro v4.0', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF00E676))),
              const SizedBox(height: 16),
              const CircularProgressIndicator(color: Color(0xFF00E676)),
            ],
          ),
        ),
      );
    }

    if (_maintenanceMode) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_maintenanceB64.isNotEmpty)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Image.memory(base64Decode(_maintenanceB64.split(',').last), fit: BoxFit.contain),
                  ),
                )
              else
                const Expanded(child: Center(child: Text('Server Upgrade in Progress...', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)))),
              Padding(
                padding: const EdgeInsets.all(20),
                child: ElevatedButton.icon(onPressed: _refreshStatus, icon: const Icon(Icons.refresh), label: const Text('Refresh Status')),
              )
            ],
          ),
        ),
      );
    }

    if (_phone == null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Image.asset('assets/icon/app_logo.png', width: 112, height: 112, fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text('⚡ OrderBaaz Pro v4', textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Color(0xFF00E676))),
                  const SizedBox(height: 6),
                  const Text('Turbo Back-to-Back Order Grabber & Live Heat-Radar', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 24),
                  TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Rider Full Name', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile Number', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _passCtrl, obscureText: true, decoration: const InputDecoration(labelText: 'Create / Enter Password', border: OutlineInputBorder())),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 16)),
                    onPressed: _loginOrRegister,
                    child: const Text('ACTIVATE TURBO ORDER ENGINE', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    if (_deviceMismatch) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.phonelink_lock, size: 64, color: Colors.redAccent),
                const SizedBox(height: 16),
                const Text('1-Device Security Lock', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('This subscription is locked to another handset. Contact Admin to reset your Device Lock.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                const SizedBox(height: 20),
                ElevatedButton(onPressed: _refreshStatus, child: const Text('Check Again')),
              ],
            ),
          ),
        ),
      );
    }

    if (!_subActive) {
      return Scaffold(
        appBar: AppBar(
          title: Row(
            children: [
              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/icon/app_logo.png', width: 30, height: 30, fit: BoxFit.cover)),
              const SizedBox(width: 10),
              const Text('OrderBaaz Pro Pass'),
            ],
          ),
          actions: [IconButton(onPressed: _refreshStatus, icon: const Icon(Icons.refresh))],
        ),
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFF1A2234), borderRadius: BorderRadius.circular(14)),
              child: Row(
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.asset('assets/icon/app_logo.png', width: 64, height: 64, fit: BoxFit.contain)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text('Hello $_name ($_phone) — Activate your plan to unlock Notification Wake-Jump, 0.1s Voice Auto-Picker & Zero-ETA Polygon.', style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ..._plans.map((p) => Card(
              child: RadioListTile<String>(
                value: p['id'],
                groupValue: _selectedPlanId,
                onChanged: (v) => setState(() => _selectedPlanId = v!),
                title: Text('${p['name']} — ₹${p['price']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${p['days']} Days Unlimited Turbo Auto-Picker & Heat-Radar'),
              ),
            )),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pay to UPI ID: $_upiId', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00E676), fontSize: 16)),
                    const SizedBox(height: 10),
                    TextField(controller: _utrCtrl, decoration: const InputDecoration(labelText: 'Enter 12-Digit UPI UTR / Ref No.', border: OutlineInputBorder())),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black),
                        onPressed: _submitUtr,
                        child: const Text('SUBMIT UTR FOR INSTANT ACTIVATION', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ),
            )
          ],
        ),
      );
    }

    final fuelCost = int.tryParse(_fuelCostCtrl.text.trim()) ?? 0;
    final netProfit = _todayEarnings - fuelCost;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/icon/app_logo.png', width: 30, height: 30, fit: BoxFit.cover)),
            const SizedBox(width: 10),
            const Text('OrderBaaz Pro', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Check Update',
            icon: const Icon(Icons.system_update, color: Colors.cyanAccent),
            onPressed: () => AppUpdater.checkForUpdate(context, manual: true),
          ),
          IconButton(
            tooltip: 'Floating Capsule',
            icon: const Icon(Icons.picture_in_picture_alt, color: Color(0xFF00E676)),
            onPressed: () => platformChannel.invokeMethod('startFloatingCapsule'),
          ),
          Center(child: Padding(padding: const EdgeInsets.only(right: 12), child: Text('$_daysLeft d', style: const TextStyle(color: Color(0xFF00E676), fontWeight: FontWeight.bold)))),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (_peakTip.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(11),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: const Color(0xFF1F1A0D), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.amber)),
              child: Text('🔥 $_peakTip', style: const TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
            ),

          if (_tripPaused)
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(color: Colors.orange.withOpacity(0.18), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.orange)),
              child: Row(
                children: [
                  const Expanded(child: Text('⏸ Trip Active — Tap 90s Before Drop to Lock Next Order!', style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12))),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black),
                    onPressed: _preArmNextOrder,
                    child: const Text('PRE-ARM NEXT', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                  ),
                ],
              ),
            ),

          Card(
            color: const Color(0xFF131D2E),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _autoPickEnabled ? const Color(0xFF00E676) : Colors.white12)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('🤖 TURBO VOICE AUTO-PICKER', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00E676), fontSize: 14)),
                      Switch(
                        value: _autoPickEnabled,
                        activeColor: const Color(0xFF00E676),
                        onChanged: (val) async {
                          if (val && !_accessibilityGranted) {
                            await platformChannel.invokeMethod('openAccessibilitySettings');
                          }
                          setState(() => _autoPickEnabled = val);
                          await _saveAutoPickerSettings();
                        },
                      ),
                    ],
                  ),
                  if (!_accessibilityGranted)
                    Container(
                      padding: const EdgeInsets.all(8),
                      margin: const EdgeInsets.only(bottom: 6),
                      decoration: BoxDecoration(color: Colors.redAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        children: [
                          const Expanded(child: Text('1. Screen Reader OFF — Enable Accessibility', style: TextStyle(fontSize: 12, color: Colors.amber))),
                          TextButton(onPressed: () => platformChannel.invokeMethod('openAccessibilitySettings'), child: const Text('ENABLE')),
                        ],
                      ),
                    ),
                  if (!_notifWakeGranted)
                    Container(
                      padding: const EdgeInsets.all(8),
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(color: Colors.blueAccent.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        children: [
                          const Expanded(child: Text('2. Instant Wake-Jump OFF — Enable Notification Access', style: TextStyle(fontSize: 12, color: Colors.cyanAccent))),
                          TextButton(onPressed: () => platformChannel.invokeMethod('openNotificationListenerSettings'), child: const Text('ENABLE')),
                        ],
                      ),
                    ),
                  DropdownButtonFormField<String>(
                    value: _filterMode,
                    decoration: const InputDecoration(labelText: 'Order Payout Filter Rule', border: OutlineInputBorder(), isDense: true),
                    items: const [
                      DropdownMenuItem(value: 'min', child: Text('Minimum ₹ & Above (e.g. ₹40 ya ₹100+ hi uthe)')),
                      DropdownMenuItem(value: 'max', child: Text('Maximum ₹ & Below (e.g. sirf ₹30 tak uthe)')),
                      DropdownMenuItem(value: 'range', child: Text('Exact ₹ Range (Min se Max ke beech)')),
                    ],
                    onChanged: (v) => setState(() => _filterMode = v ?? 'min'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      if (_filterMode != 'max')
                        Expanded(
                          child: TextField(
                            controller: _minPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Min ₹', border: OutlineInputBorder(), isDense: true),
                          ),
                        ),
                      if (_filterMode == 'range') const SizedBox(width: 8),
                      if (_filterMode != 'min')
                        Expanded(
                          child: TextField(
                            controller: _maxPriceCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Max ₹', border: OutlineInputBorder(), isDense: true),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _minPerKmCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Min ₹/KM', border: OutlineInputBorder(), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black),
                        onPressed: _saveAutoPickerSettings,
                        child: const Text('SET', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Pause Other Apps When 1 Order Picked', style: TextStyle(fontSize: 12)),
                    value: _autoPauseOthers,
                    activeColor: const Color(0xFF00E676),
                    onChanged: (v) async {
                      setState(() => _autoPauseOthers = v);
                      await _saveAutoPickerSettings();
                    },
                  ),
                  if (_lastPickedLog.isNotEmpty)
                    Text('🔊 $_lastPickedLog', style: const TextStyle(fontSize: 11, color: Colors.cyanAccent)),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  Column(children: [const Text('Orders', style: TextStyle(fontSize: 11, color: Colors.white60)), Text('$_todayOrders', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))]),
                  Column(children: [const Text('Gross ₹', style: TextStyle(fontSize: 11, color: Colors.white60)), Text('₹$_todayEarnings', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF00E676)))]),
                  SizedBox(
                    width: 75,
                    child: TextField(
                      controller: _fuelCostCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(labelText: 'Fuel ₹', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  Column(children: [const Text('Net Profit', style: TextStyle(fontSize: 11, color: Colors.white60)), Text('₹$netProfit', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.cyanAccent))]),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),

          Card(
            color: _pinnedStore != null ? const Color(0xFF10281E) : const Color(0xFF161E2E),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _pinnedStore != null ? '🟢 ZERO-ETA POLYGON (800ms PULSE)' : '⚪ LIVE REAL GPS MODE',
                        style: TextStyle(fontWeight: FontWeight.bold, color: _pinnedStore != null ? const Color(0xFF00E676) : Colors.white70, fontSize: 13),
                      ),
                      if (_pinnedStore != null)
                        TextButton(onPressed: _resetRealGps, child: const Text('Real GPS', style: TextStyle(color: Colors.redAccent))),
                    ],
                  ),
                  Text(
                    _pinnedStore != null
                        ? 'Pinned: ${_pinnedStore!['name']} (${_pinnedStore!['surge_bonus']} | ETA: 1 MIN)'
                        : 'Select a Live Hotspot below or turn ON a platform to lock dispatch zone.',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Multi-Store Auto-Rotation (Top 3 Hotspots Every 4m)', style: TextStyle(fontSize: 12)),
                    value: _multiStoreRotate,
                    activeColor: const Color(0xFF00E676),
                    onChanged: (v) {
                      setState(() {
                        _multiStoreRotate = v;
                        _lastRotateAt = DateTime.now();
                      });
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-Return to Store Polygon After Drop', style: TextStyle(fontSize: 12)),
                    value: _autoReturnEnabled,
                    activeColor: const Color(0xFF00E676),
                    onChanged: (v) => setState(() => _autoReturnEnabled = v),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 10),
          const Text('PLATFORMS (ON / OFF + TAP TO OPEN)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white60)),
          const SizedBox(height: 8),

          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 2.15,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: _toggles.keys.map((key) {
              final active = _toggles[key]!;
              return InkWell(
                onTap: () => platformChannel.invokeMethod('launchApp', {'package': _packages[key]}),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFF162436) : const Color(0xFF111622),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: active ? const Color(0xFF00E676) : Colors.white12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(key.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          Text(active ? 'TURBO ON' : 'OFF', style: TextStyle(fontSize: 10, color: active ? const Color(0xFF00E676) : Colors.white38)),
                        ],
                      ),
                      Switch(
                        value: active,
                        activeColor: const Color(0xFF00E676),
                        onChanged: (val) async {
                          setState(() => _toggles[key] = val);
                          await _saveAutoPickerSettings();
                          if (val) _loadNearbyStores(platform: key);
                        },
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),

          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('LIVE HEAT-RADAR & SURGE HOTSPOTS', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white60)),
              TextButton.icon(onPressed: () => _loadNearbyStores(), icon: const Icon(Icons.radar, size: 16), label: const Text('Scan')),
            ],
          ),

          ..._stores.map((s) {
            final isPinned = _pinnedStore != null && _pinnedStore!['name'] == s['name'];
            return Card(
              child: ListTile(
                title: Text(s['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                subtitle: Text('🟢 ${s['live_orders_20m']} live orders | ${s['surge_bonus']} | ${s['distance_m']}m | ETA ${s['eta_min']}m', style: const TextStyle(color: Color(0xFF00E676), fontSize: 11)),
                trailing: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: isPinned ? Colors.orange : const Color(0xFF00E676), foregroundColor: Colors.black),
                  onPressed: () => _activatePriorityPin(s),
                  child: Text(isPinned ? 'PINNED' : 'AUTO-PIN', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  List<dynamic> _checks = [];
  List<dynamic> _errors = [];
  List<dynamic> _riders = [];
  List<dynamic> _payments = [];
  bool _maintenance = false;
  String _maintB64 = '';

  final _gkeyCtrl = TextEditingController();
  final _upiCtrl = TextEditingController();
  final _plansCtrl = TextEditingController();
  final _msgCtrl = TextEditingController();

  Map<String, String> get _headers => {'Content-Type': 'application/json', 'x-admin-secret': ADMIN_PASS};

  @override
  void initState() {
    super.initState();
    _loadAll();
    WidgetsBinding.instance.addPostFrameCallback((_) => AppUpdater.checkForUpdate(context));
  }

  Future<void> _loadAll() async {
    try {
      final ov = await http.get(Uri.parse('$BASE_URL/api/admin/overview'), headers: _headers);
      if (ov.statusCode == 200) {
        final d = jsonDecode(ov.body);
        final cfg = d['config'];
        setState(() {
          _gkeyCtrl.text = cfg['google_maps_api_key'] ?? '';
          _upiCtrl.text = cfg['upi_id'] ?? '';
          _plansCtrl.text = cfg['plans_json'] ?? '';
          _msgCtrl.text = cfg['broadcast_message'] ?? '';
          _maintenance = cfg['maintenance_mode'] ?? false;
          _maintB64 = cfg['maintenance_image_b64'] ?? '';
          _riders = d['riders'] ?? [];
          _payments = d['payments'] ?? [];
        });
      }
      final hl = await http.get(Uri.parse('$BASE_URL/api/admin/system-health'), headers: _headers);
      if (hl.statusCode == 200) {
        final hd = jsonDecode(hl.body);
        setState(() {
          _checks = hd['checks'] ?? [];
          _errors = hd['recent_errors'] ?? [];
        });
      }
    } catch (_) {}
  }

  Future<void> _saveConfig() async {
    await http.post(
      Uri.parse('$BASE_URL/api/admin/config'),
      headers: _headers,
      body: jsonEncode({
        'google_maps_api_key': _gkeyCtrl.text.trim(),
        'upi_id': _upiCtrl.text.trim(),
        'plans_json': _plansCtrl.text.trim(),
        'broadcast_message': _msgCtrl.text.trim(),
        'maintenance_mode': _maintenance,
        'maintenance_image_b64': _maintB64,
      }),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('OrderBaaz Admin Settings Saved Live!')));
    _loadAll();
  }

  Future<void> _pickMaintPhoto() async {
    final img = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (img != null) {
      final bytes = await img.readAsBytes();
      setState(() => _maintB64 = base64Encode(bytes));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/icon/app_logo.png', width: 30, height: 30, fit: BoxFit.cover)),
            const SizedBox(width: 10),
            const Text('OrderBaaz Admin', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Check Update',
            icon: const Icon(Icons.system_update, color: Colors.cyanAccent),
            onPressed: () => AppUpdater.checkForUpdate(context, manual: true),
          ),
          IconButton(onPressed: _loadAll, icon: const Icon(Icons.refresh)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('LIVE API KEYS & SYSTEM HEALTH', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00E676))),
                  const SizedBox(height: 8),
                  ..._checks.map((c) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      c['status'] == 'working' ? Icons.check_circle : (c['status'] == 'warning' ? Icons.warning : Icons.error),
                      color: c['status'] == 'working' ? Colors.greenAccent : (c['status'] == 'warning' ? Colors.amber : Colors.redAccent),
                    ),
                    title: Text(c['key'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    subtitle: Text('${c['detail']} (${c['latency_ms']}ms)'),
                  )),
                  if (_errors.isNotEmpty) ...[
                    const Divider(),
                    ..._errors.take(5).map((e) => Text('• [${e['component']}] ${e['error']}', style: const TextStyle(fontSize: 11, color: Colors.redAccent))),
                  ]
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Maintenance Mode (Server Work Photo)', style: TextStyle(fontWeight: FontWeight.bold)),
                    value: _maintenance,
                    activeColor: Colors.orange,
                    onChanged: (v) => setState(() => _maintenance = v),
                  ),
                  ElevatedButton.icon(onPressed: _pickMaintPhoto, icon: const Icon(Icons.photo), label: const Text('Pick Photo from Gallery')),
                  if (_maintB64.isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 8), child: SizedBox(height: 110, child: Image.memory(base64Decode(_maintB64.split(',').last)))),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('API KEYS, UPI & SUBSCRIPTION PLANS', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00E676))),
                  const SizedBox(height: 10),
                  TextField(controller: _gkeyCtrl, decoration: const InputDecoration(labelText: 'GOOGLE_MAPS_API_KEY', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: _upiCtrl, decoration: const InputDecoration(labelText: 'Admin UPI ID for Rider Payments', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: _plansCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Subscription Plans JSON (Edit Prices/Days)', border: OutlineInputBorder())),
                  const SizedBox(height: 10),
                  TextField(controller: _msgCtrl, decoration: const InputDecoration(labelText: 'Live Rider Broadcast Banner', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00E676), foregroundColor: Colors.black),
                      onPressed: _saveConfig,
                      child: const Text('SAVE ALL SETTINGS LIVE', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('RIDER UPI PAYMENTS', style: TextStyle(fontWeight: FontWeight.bold))),
          ..._payments.map((p) => Card(
            child: ListTile(
              title: Text('${p['rider_name']} (${p['rider_phone']}) — ₹${p['amount']}'),
              subtitle: Text('${p['plan_name']} (${p['days']}d) | UTR: ${p['utr_number']} | ${p['status']}'),
              trailing: p['status'] == 'pending'
                  ? ElevatedButton(
                      onPressed: () async {
                        await http.post(Uri.parse('$BASE_URL/api/admin/approve-payment/${p['id']}'), headers: _headers);
                        _loadAll();
                      },
                      child: const Text('APPROVE'),
                    )
                  : const Icon(Icons.verified, color: Colors.greenAccent),
            ),
          )),
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('ALL RIDERS (1-DEVICE LOCK CONTROL)', style: TextStyle(fontWeight: FontWeight.bold))),
          ..._riders.map((r) => Card(
            child: ListTile(
              title: Text('${r['name']} (${r['phone']})'),
              subtitle: Text('${r['active'] ? 'ACTIVE — ${r['days_left']}d left' : 'EXPIRED'} | Device: ${r['device_id'].toString().isEmpty ? 'Unbound' : 'Locked'}'),
              trailing: Wrap(
                spacing: 4,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      await http.post(Uri.parse('$BASE_URL/api/admin/rider-action'), headers: _headers, body: jsonEncode({'rider_id': r['id'], 'action': 'activate', 'days': 30}));
                      _loadAll();
                    },
                    child: const Text('+30d'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      await http.post(Uri.parse('$BASE_URL/api/admin/rider-action'), headers: _headers, body: jsonEncode({'rider_id': r['id'], 'action': 'reset_device'}));
                      _loadAll();
                    },
                    child: const Text('Reset ID', style: TextStyle(color: Colors.amber)),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      await http.post(Uri.parse('$BASE_URL/api/admin/rider-action'), headers: _headers, body: jsonEncode({'rider_id': r['id'], 'action': 'block'}));
                      _loadAll();
                    },
                    child: const Text('Block', style: TextStyle(color: Colors.redAccent)),
                  ),
                ],
              ),
            ),
          )),
        ],
      ),
    );
  }
}
