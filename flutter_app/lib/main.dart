import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

// OrderBaaz Pro v4.0 — Standalone Rider Build.
// Runs fully on-device: no backend server, no login, no payments, no admin panel.
const int appBuild = int.fromEnvironment('APP_BUILD', defaultValue: 1);
const String githubReleasesApi = 'https://api.github.com/repos/akashtyagi534-tech/ORDER-BAAZ/releases/latest';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OrderBaazApp());
}

class OrderBaazApp extends StatelessWidget {
  const OrderBaazApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OrderBaaz Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF5F7FB),
        primaryColor: const Color(0xFF2563EB),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF2563EB),
          surface: Colors.white,
        ),
      ),
      home: const ClientShell(),
    );
  }
}

class AppUpdater {
  static const _channel = MethodChannel('com.orderbaaz.pro/dispatch');
  static bool _checkedThisSession = false;

  static Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
    if (!manual && _checkedThisSession) return;
    _checkedThisSession = true;
    try {
      final res = await http
          .get(Uri.parse(githubReleasesApi), headers: {'Accept': 'application/vnd.github+json'})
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

      if (remoteBuild <= appBuild) {
        if (manual && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You are on the latest version (Build $appBuild)')));
        }
        return;
      }

      const targetAsset = 'OrderBaaz-Client-Universal.apk';
      const fallbackAsset = 'OrderBaaz-Client-arm64.apk';
      final assets = (data['assets'] as List<dynamic>?) ?? [];
      final asset = assets.cast<Map<String, dynamic>>().firstWhere(
        (a) => (a['name'] ?? '').toString() == targetAsset || (a['name'] ?? '').toString() == fallbackAsset,
        orElse: () => <String, dynamic>{},
      );
      final downloadUrl = (asset['browser_download_url'] ?? '').toString();
      if (downloadUrl.isEmpty) return;

      await _channel.invokeMethod('showUpdateNotification', {
        'title': 'OrderBaaz $tagName Update Ready',
        'body': 'Open app and tap Update & Install.',
      });

      if (!context.mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset('assets/icon/app_logo.png', width: 34, height: 34, fit: BoxFit.cover),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Update Ready ($tagName)', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
              ),
            ],
          ),
          content: Text(
            (data['body'] ?? '').toString().trim().isNotEmpty
                ? (data['body'] ?? '').toString().trim()
                : 'A new OrderBaaz Pro release is available with speed and stability improvements.',
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Later', style: TextStyle(color: Color(0xFF64748B)))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: () async {
                await launchUrl(Uri.parse(downloadUrl), mode: LaunchMode.externalApplication);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('Update & Install', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } catch (_) {}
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

  int _tabIndex = 0;
  bool _hindi = false;
  bool _darkMode = false;
  int _splashStep = 0;
  bool _loading = true;

  String _name = 'Rider';
  String _vehicle = '2-Wheeler Bike';
  String _deviceId = '';
  String _photoB64 = '';
  String _broadcast = '';
  String _peakTip = '';

  bool _accessibilityGranted = false;
  bool _accessibilitySheetOpen = false;
  bool _notifWakeGranted = false;
  bool _overlayGranted = false;
  bool _batteryExempt = false;
  bool _engineRunning = true;
  bool _keepScreenOn = true;
  bool _autoBringForeground = true;
  bool _olaTurboMode = false;
  bool _clashGuardEnabled = true;
  bool _clashGuardPaused = false;

  String _selectedPlatform = 'ola';
  int _reactionMs = 45;
  int _todayOrders = 0;
  int _todayEarnings = 0;
  int _olaCount = 0;
  int _uberCount = 0;
  int _rapidoCount = 0;
  int _deliveryCount = 0;
  int _minFare = 50;
  double _pickupRangeKm = 3.0;
  double _dropRangeKm = 15.0;

  DateTime _lastActivityUtc = DateTime.now().toUtc();
  bool _idleHotspotAlert = false;
  bool _idleAlertSpoken = false;

  final Map<String, bool> _appToggles = {
    'ola': true,
    'uber': true,
    'rapido': true,
    'blinkit': true,
    'zepto': true,
    'shadowfax': true,
    'zomato': true,
    'swiggy': true,
    'porter': true,
  };

  bool _minFareFilter = true;
  bool _pickupRangeLimit = true;
  bool _dropRangeLimit = true;
  bool _passengerRide = true;
  bool _parcelOrders = true;
  bool _goHomeFilter = false;
  String _homeArea = 'Home Zone';

  int _lastAnnouncedTs = 0;
  final List<Map<String, String>> _orderHistory = [];
  List<Map<String, dynamic>> _scannerFeed = [];
  final List<String> _scannerLogs = [];
  List<dynamic> _stores = [];
  Map<String, dynamic>? _pinnedStore;
  Timer? _syncTimer;

  Color get _scaffoldBg => _darkMode ? const Color(0xFF0B1220) : const Color(0xFFF5F7FB);
  Color get _cardBg => _darkMode ? const Color(0xFF131D31) : Colors.white;
  Color get _cardBorder => _darkMode ? const Color(0xFF23324D) : const Color(0xFFE2E8F0);
  Color get _txtPrimary => _darkMode ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
  Color get _txtSecondary => _darkMode ? const Color(0xFF94A3B8) : const Color(0xFF475569);
  Color get _accentColor => _darkMode ? const Color(0xFFF97316) : const Color(0xFF2563EB);

  final Map<String, String> _packages = {
    'ola': 'com.olacabs.oladriver',
    'uber': 'com.ubercab.driver',
    'rapido': 'com.rapido.rider',
    'blinkit': 'com.grofers.partner',
    'zepto': 'com.zeptorider.app',
    'shadowfax': 'in.shadowfax.gandalf',
    'zomato': 'com.application.zomato.partner',
    'swiggy': 'in.swiggy.deliveryapp',
    'porter': 'com.theporter.android.driverapp',
    'instamart': 'in.swiggy.deliveryapp',
  };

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
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncTimer?.cancel();
    super.dispose();
  }

  void _addLog(String msg) {
    final t = TimeOfDay.now();
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    _scannerLogs.insert(0, '[$hh:$mm] $msg');
    if (_scannerLogs.length > 50) _scannerLogs.removeLast();
    _persistEngineLogs();
  }

  Future<void> _persistEngineLogs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('engine_logs_json', jsonEncode(_scannerLogs));
    } catch (_) {}
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _initSession() async {
    if (mounted) setState(() => _splashStep = 0);
    final prefs = await SharedPreferences.getInstance();
    final savedDevId = prefs.getString('persistent_device_id') ?? '';
    if (savedDevId.isNotEmpty) {
      _deviceId = savedDevId;
    } else {
      try {
        _deviceId = await platformChannel.invokeMethod<String>('getDeviceId') ?? '';
      } catch (_) {}
      if (_deviceId.isNotEmpty) {
        await prefs.setString('persistent_device_id', _deviceId);
      }
    }
    _name = prefs.getString('rider_name') ?? 'Rider';
    _photoB64 = prefs.getString('rider_photo_b64') ?? '';
    final rawVeh = prefs.getString('rider_vehicle') ?? '2-Wheeler Bike';
    _vehicle = rawVeh == '2 Wheeler' ? '2-Wheeler Bike' : rawVeh;
    _darkMode = prefs.getBool('dark_mode') ?? false;
    _minFare = prefs.getInt('min_price') ?? 50;
    _pickupRangeKm = prefs.getDouble('pickup_range_km') ?? 3.0;
    _dropRangeKm = prefs.getDouble('drop_range_km') ?? (prefs.getInt('max_distance_km')?.toDouble() ?? 15.0);
    _reactionMs = prefs.getInt('reaction_delay_ms') ?? 45;
    _homeArea = prefs.getString('home_area') ?? 'Home Zone';
    _olaTurboMode = prefs.getBool('ola_turbo_mode') ?? false;
    _clashGuardEnabled = prefs.getBool('clash_guard_enabled') ?? true;
    _clashGuardPaused = prefs.getBool('clash_guard_paused') ?? false;
    _engineRunning = prefs.getBool('auto_pick_enabled') ?? true;
    _minFareFilter = (prefs.getString('filter_mode') ?? 'min') != 'all';
    _pickupRangeLimit = prefs.getBool('pickup_range_limit') ?? true;
    _dropRangeLimit = prefs.getBool('drop_range_limit') ?? true;
    _passengerRide = prefs.getBool('service_passenger') ?? true;
    _parcelOrders = prefs.getBool('service_parcel') ?? true;
    for (final k in _appToggles.keys.toList()) {
      _appToggles[k] = prefs.getBool('toggle_$k') ?? true;
    }
    try {
      final histRaw = prefs.getString('order_history_json') ?? '[]';
      final histList = jsonDecode(histRaw) as List<dynamic>;
      _orderHistory.clear();
      for (final h in histList) {
        if (h is Map) {
          _orderHistory.add(h.map((k, v) => MapEntry(k.toString(), v.toString())));
        }
      }
    } catch (_) {}
    try {
      final logsRaw = prefs.getString('engine_logs_json') ?? '[]';
      final logsList = jsonDecode(logsRaw) as List<dynamic>;
      _scannerLogs
        ..clear()
        ..addAll(logsList.map((l) => l.toString()));
    } catch (_) {}
    await _saveRulesToPrefs();

    if (mounted) setState(() => _splashStep = 1);
    await _checkPermissionsAndLogs();

    if (mounted) setState(() => _splashStep = 2);
    _addLog('OrderBaaz Auto-Dispatch Engine initialized (Standalone)');
    if (mounted) {
      setState(() => _loading = false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowWelcomeTour());
    }
  }

  Future<void> _heartbeatTick() async {
    await _checkPermissionsAndLogs();
  }

  Future<void> _checkPermissionsAndLogs() async {
    try {
      final accOk = await platformChannel.invokeMethod<bool>('isAccessibilityEnabled') ?? false;
      final notifOk = await platformChannel.invokeMethod<bool>('isNotificationListenerEnabled') ?? false;
      final ovOk = await platformChannel.invokeMethod<bool>('isOverlayEnabled') ?? false;
      final batOk = await platformChannel.invokeMethod<bool>('isBatteryOptimizationIgnored') ?? _batteryExempt;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();

      if (accOk && !_accessibilityGranted && _accessibilitySheetOpen && mounted) {
        _accessibilitySheetOpen = false;
        Navigator.of(context).pop();
        _snack('Accessibility Service ACTIVE! Sub-100ms Turbo unlocked.');
      }

      final ts = prefs.getInt('last_picked_ts') ?? 0;
      final amt = prefs.getInt('last_picked_amount') ?? 0;
      final appName = prefs.getString('last_picked_app') ?? 'Delivery';

      if (ts > _lastAnnouncedTs && ts > 0) {
        _lastAnnouncedTs = ts;
        _lastActivityUtc = DateTime.now().toUtc();
        _idleHotspotAlert = false;
        _idleAlertSpoken = false;
        _orderHistory.insert(0, {
          'app': appName,
          'amount': '₹$amt',
          'time': TimeOfDay.now().format(context),
          'status': 'Auto-Accepted',
        });
        _addLog('Auto-accepted $appName trip/order (₹$amt)');
        await _tts.speak('$appName ka $amt rupaye ka order auto pick ho gaya hai');
        try {
          await prefs.setString('order_history_json', jsonEncode(_orderHistory));
        } catch (_) {}
      }

      final idleSec = DateTime.now().toUtc().difference(_lastActivityUtc).inSeconds;
      final shouldAlertIdle = _engineRunning && !_clashGuardPaused && idleSec >= 600;
      if (shouldAlertIdle && !_idleAlertSpoken) {
        _idleAlertSpoken = true;
        _loadNearbyStores(platform: _olaTurboMode ? 'ola' : _selectedPlatform);
        _tts.speak('10 minute se koi booking nahi mili. Sabse tez 3 kilometer hotspot ki taraf jayein');
      }

      final cOla = prefs.getInt('count_ola') ?? 0;
      final cUber = prefs.getInt('count_uber') ?? 0;
      final cRapido = prefs.getInt('count_rapido') ?? 0;
      final cDelivery = (prefs.getInt('count_blinkit') ?? 0) +
          (prefs.getInt('count_zepto') ?? 0) +
          (prefs.getInt('count_shadowfax') ?? 0) +
          (prefs.getInt('count_zomato') ?? 0) +
          (prefs.getInt('count_swiggy') ?? 0) +
          (prefs.getInt('count_porter') ?? 0) +
          (prefs.getInt('count_bigbasket') ?? 0);

      List<Map<String, dynamic>> parsedFeed = _scannerFeed;
      try {
        final rawFeed = prefs.getString('scanner_events_json') ?? '[]';
        parsedFeed = (jsonDecode(rawFeed) as List<dynamic>).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      } catch (_) {}

      try {
        final histRaw = prefs.getString('order_history_json') ?? '[]';
        final histList = jsonDecode(histRaw) as List<dynamic>;
        if (histList.isNotEmpty) {
          _orderHistory
            ..clear()
            ..addAll(histList.map((h) => (h as Map).map((k, v) => MapEntry(k.toString(), v.toString()))));
        }
      } catch (_) {}

      if (mounted) {
        setState(() {
          _accessibilityGranted = accOk;
          _notifWakeGranted = notifOk;
          _overlayGranted = ovOk;
          _batteryExempt = batOk;
          _clashGuardPaused = prefs.getBool('clash_guard_paused') ?? false;
          _engineRunning = prefs.getBool('auto_pick_enabled') ?? _engineRunning;
          _todayEarnings = prefs.getInt('today_earnings') ?? 0;
          _todayOrders = prefs.getInt('today_orders') ?? 0;
          _olaCount = cOla;
          _uberCount = cUber;
          _rapidoCount = cRapido;
          _deliveryCount = cDelivery;
          _scannerFeed = parsedFeed;
          _idleHotspotAlert = shouldAlertIdle;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveRulesToPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark_mode', _darkMode);
    await prefs.setString('rider_vehicle', _vehicle);
    await prefs.setBool('auto_pick_enabled', _engineRunning);
    await prefs.setBool('auto_bring_foreground', _autoBringForeground);
    await prefs.setBool('ola_turbo_mode', _olaTurboMode);
    await prefs.setBool('clash_guard_enabled', _clashGuardEnabled);
    await prefs.setBool('clash_guard_paused', _clashGuardPaused);
    await prefs.setBool('pickup_range_limit', _pickupRangeLimit);
    await prefs.setBool('drop_range_limit', _dropRangeLimit);
    await prefs.setBool('service_passenger', _passengerRide);
    await prefs.setBool('service_parcel', _parcelOrders);
    await prefs.setString('filter_mode', _minFareFilter ? 'min' : 'all');
    await prefs.setInt('min_price', _minFare);
    await prefs.setInt('pickup_range_km_x10', (_pickupRangeKm * 10).round());
    await prefs.setInt('max_distance_km', _dropRangeKm.round());
    await prefs.setInt('reaction_delay_ms', _reactionMs);
    await prefs.setDouble('pickup_range_km', _pickupRangeKm);
    await prefs.setDouble('drop_range_km', _dropRangeKm);
    await prefs.setBool('go_home_filter', _goHomeFilter);
    await prefs.setString('home_area', _homeArea);
    for (final entry in _appToggles.entries) {
      await prefs.setBool('toggle_${entry.key}', entry.value);
    }
    await prefs.setBool('toggle_instamart', _appToggles['swiggy'] ?? true);
    await prefs.setBool('toggle_bigbasket', true);
    try {
      await platformChannel.invokeMethod('setKeepScreenOn', {'enabled': _engineRunning && _keepScreenOn});
      await platformChannel.invokeMethod(_engineRunning ? 'startKeepAlive' : 'stopKeepAlive');
      await platformChannel.invokeMethod('refreshFloatingCapsule');
    } catch (_) {}
  }

  Future<void> _uploadRiderPhoto(ImageSource source) async {
    try {
      final pic = await ImagePicker().pickImage(
        source: source,
        preferredCameraDevice: CameraDevice.front,
        imageQuality: 45,
        maxWidth: 600,
      );
      if (pic == null) return;
      final bytes = await pic.readAsBytes();
      final b64 = base64Encode(bytes);
      setState(() => _photoB64 = b64);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('rider_photo_b64', b64);
      _snack('Profile Photo Updated!');
    } catch (e) {
      _snack('Photo error: $e');
    }
  }


  void _showAccessibilityHelperSheet() {
    _accessibilitySheetOpen = true;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(Icons.accessibility_new, color: Color(0xFFDC2626)),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Enable Accessibility (Android 13/14/15)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFFBEB), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFFDE68A))),
                child: const Text(
                  'Android 13/14/15 (Samsung / Motorola) Setup:\n'
                  '1. Tap Step 1 → Open Installed Apps → Tap "OrderBaaz Pro" once (if Restricted Setting appears).\n'
                  '2. Tap Step 2 → Tap ⋮ (top-right) → "Allow restricted settings".\n'
                  '3. Tap Step 3 → Turn ON "OrderBaaz Pro" (returns & unlocks automatically).\n'
                  'Note (Samsung): If ⋮ menu is missing, turn OFF "Auto Blocker" in Security Settings.\n\n'
                  'हिंदी (Samsung): Installed apps में जाकर Step 1 से 1 बार टैप करें → Step 2 में ⋮ से Allow restricted settings ऑन करें → Step 3 से चालू करें। अगर न दिखे तो Auto Blocker बंद करें।',
                  style: TextStyle(fontSize: 11.5, height: 1.38, color: Color(0xFF78350F), fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => platformChannel.invokeMethod('openAccessibilitySettings'),
                  icon: const Icon(Icons.touch_app, size: 18),
                  label: const Text('Step 1: Open Accessibility & Tap OrderBaaz Pro Once', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF97316),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => platformChannel.invokeMethod('openAppInfoSettings'),
                  icon: const Icon(Icons.info_outline, size: 18),
                  label: const Text('Step 2: Open App Info (⋮ → Allow Restricted Settings)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => platformChannel.invokeMethod('openAccessibilitySettings'),
                  icon: const Icon(Icons.check_circle_outline, size: 18),
                  label: const Text('Step 3: Enable OrderBaaz Pro Now', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF2563EB),
                    side: const BorderSide(color: Color(0xFF93C5FD)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    _runSessionInstaller();
                  },
                  icon: const Icon(Icons.install_mobile, size: 18),
                  label: const Text('Still Restricted? Re-Install via Session Installer', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  onPressed: () => platformChannel.invokeMethod('openSecuritySettings'),
                  icon: const Icon(Icons.security_rounded, size: 17, color: Color(0xFF475569)),
                  label: const Text('Samsung Auto Blocker? Open Security Settings', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: Color(0xFF475569))),
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() => _accessibilitySheetOpen = false);
  }

  Future<void> _runSessionInstaller() async {
    _snack('Preparing in-app PackageInstaller session...');
    try {
      final res = await http
          .get(Uri.parse(githubReleasesApi), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        _snack('Could not fetch latest APK (${res.statusCode})');
        return;
      }
      final data = jsonDecode(res.body);
      final assets = (data['assets'] as List<dynamic>?) ?? [];
      const targetAsset = 'OrderBaaz-Client-Universal.apk';
      const fallbackAsset = 'OrderBaaz-Client-arm64.apk';
      final asset = assets.cast<Map<String, dynamic>>().firstWhere(
        (a) => (a['name'] ?? '').toString() == targetAsset,
        orElse: () => assets.cast<Map<String, dynamic>>().firstWhere(
          (a) => (a['name'] ?? '').toString() == fallbackAsset,
          orElse: () => <String, dynamic>{},
        ),
      );
      final url = (asset['browser_download_url'] ?? '').toString();
      if (url.isEmpty) {
        _snack('APK asset not found in latest release');
        return;
      }
      _snack('Downloading APK into Android Session Installer...');
      final status = await platformChannel.invokeMethod<String>('installApkViaSession', {'url': url});
      if (status == 'needs_unknown_apps_permission') {
        _snack('Allow "Install unknown apps" for OrderBaaz Pro, then tap Session Installer again.');
      } else if (status == 'session_started') {
        _snack('Session Installer launched — tap Install/Update to bypass browser locks.');
      }
    } catch (e) {
      _snack('Session Installer error: $e');
    }
  }

  Future<void> _loadNearbyStores({String platform = 'all'}) async {
    try {
      final perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.always || perm == LocationPermission.whileInUse) {
        await Geolocator.getCurrentPosition();
      }
    } catch (_) {}
  }

  Future<void> _activatePriorityPin(Map<String, dynamic> store) async {
    setState(() => _pinnedStore = store);
    _addLog('Navigating to hotspot: ${store['name']}');
    _snack('Opening Maps to ${store['name']} (${store['distance_m']}m)');
    final lat = (store['store_lat'] ?? store['priority_pin_lat'] ?? 23.1815);
    final lng = (store['store_lng'] ?? store['priority_pin_lng'] ?? 79.9864);
    final mapsUri = Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng&travelmode=two_wheeler');
    await launchUrl(mapsUri, mode: LaunchMode.externalApplication);
  }

  void _openSpeedAndPermissionsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Widget speedChip(String label, int ms, Color color) {
            final selected = _reactionMs == ms;
            return Expanded(
              child: InkWell(
                onTap: () async {
                  setState(() => _reactionMs = ms);
                  setSheetState(() {});
                  await _saveRulesToPrefs();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: selected ? color.withValues(alpha: 0.14) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: selected ? color : const Color(0xFFE2E8F0), width: selected ? 2 : 1),
                  ),
                  child: Column(
                    children: [
                      Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: selected ? color : const Color(0xFF334155)), overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text('${ms}ms', style: TextStyle(fontSize: 10, color: selected ? color : const Color(0xFF64748B))),
                    ],
                  ),
                ),
              ),
            );
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 14),
                const Text('⚡ Max-Priority Speed & Permissions', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                const SizedBox(height: 12),
                Row(
                  children: [
                    speedChip('VIP First', 35, const Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    speedChip('Sub-100 Turbo', 45, const Color(0xFFF97316)),
                    const SizedBox(width: 6),
                    speedChip('Balanced', 165, const Color(0xFF2563EB)),
                    const SizedBox(width: 6),
                    speedChip('Natural', 320, const Color(0xFF10B981)),
                  ],
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Keep Screen On & Anti-Idle', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: const Text('Prevents phone Doze/sleep while engine is LIVE', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _keepScreenOn,
                  activeThumbColor: const Color(0xFFF59E0B),
                  onChanged: (v) async {
                    setState(() => _keepScreenOn = v);
                    setSheetState(() {});
                    await _saveRulesToPrefs();
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-Bring App to Foreground', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: const Text('Opens delivery app + 15ms burst scan on alert', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _autoBringForeground,
                  activeThumbColor: const Color(0xFFEC4899),
                  onChanged: (v) async {
                    setState(() => _autoBringForeground = v);
                    setSheetState(() {});
                    await _saveRulesToPrefs();
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Accessibility Permission', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: Text(_accessibilityGranted ? 'Active & Scanning' : 'Required for 1-Tap Auto-Accept', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _accessibilityGranted,
                  activeThumbColor: const Color(0xFF10B981),
                  onChanged: (_) => _accessibilityGranted
                      ? platformChannel.invokeMethod('openAccessibilitySettings')
                      : _showAccessibilityHelperSheet(),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('24×7 Background Battery', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: const Text('Unrestricted background execution', style: TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _batteryExempt,
                  activeThumbColor: const Color(0xFF2563EB),
                  onChanged: (v) {
                    setState(() => _batteryExempt = v);
                    setSheetState(() {});
                    platformChannel.invokeMethod('openBatterySettings');
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Floating Overlay Permission', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: Text(_overlayGranted ? 'Overlay Enabled' : 'Required for Floating HUD', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _overlayGranted,
                  activeThumbColor: const Color(0xFFF97316),
                  onChanged: (_) => platformChannel.invokeMethod('startFloatingCapsule'),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Notification Wake-Jump', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xFF0F172A))),
                  subtitle: Text(_notifWakeGranted ? 'Wake-Jump Active' : 'Tap to enable instant screen wake', style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
                  value: _notifWakeGranted,
                  activeThumbColor: const Color(0xFF8B5CF6),
                  onChanged: (_) => platformChannel.invokeMethod('openNotificationListenerSettings'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _editNumericSetting(String title, String currentVal, Function(double) onSave) async {
    final ctrl = TextEditingController(text: currentVal);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
        content: TextField(controller: ctrl, keyboardType: TextInputType.number, decoration: const InputDecoration(border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
            onPressed: () {
              final v = double.tryParse(ctrl.text.trim());
              if (v != null) onSave(v);
              Navigator.of(ctx).pop();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  String _platformLabel(String id) {
    switch (id) {
      case 'ola':
        return 'Ola';
      case 'uber':
        return 'Uber';
      case 'rapido':
        return 'Rapido';
      case 'porter':
        return 'Porter';
      case 'blinkit':
        return 'Blinkit';
      case 'zepto':
        return 'Zepto';
      case 'shadowfax':
        return 'Shadowfax';
      case 'zomato':
        return 'Zomato';
      case 'swiggy':
        return 'Swiggy';
      default:
        return 'OrderBaaz';
    }
  }

  Widget _platformLogoTile(String id, String label, Color bg, Color border, Widget glyph) {
    final selected = _selectedPlatform == id;
    final enabled = _olaTurboMode ? (id == 'ola') : (_appToggles[id] ?? true);
    return GestureDetector(
      onTap: () {
        final wasSelected = _selectedPlatform == id;
        setState(() {
          _selectedPlatform = id;
          if (_olaTurboMode && id != 'ola') {
            _olaTurboMode = false;
          }
          if (!enabled) {
            _appToggles[id] = true;
          } else if (wasSelected) {
            _appToggles[id] = false;
          }
        });
        _saveRulesToPrefs();
        _loadNearbyStores(platform: id);
      },
      onDoubleTap: () => platformChannel.invokeMethod('launchApp', {'package': _packages[id]}),
      child: Opacity(
        opacity: enabled ? 1.0 : 0.42,
        child: Container(
          width: 68,
          margin: const EdgeInsets.only(right: 8),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? border : _cardBorder, width: selected ? 2.2 : 1.1),
            boxShadow: [
              BoxShadow(color: (selected ? border : Colors.black).withValues(alpha: selected ? 0.16 : 0.04), blurRadius: 8, offset: const Offset(0, 3)),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                    child: Center(child: glyph),
                  ),
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: enabled ? const Color(0xFF10B981) : const Color(0xFF94A3B8),
                        shape: BoxShape.circle,
                        border: Border.all(color: _cardBg, width: 1.5),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _txtPrimary), overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }

  Widget _telemetryMiniCard({
    required String title,
    required String value,
    required IconData icon,
    required Color accent,
    VoidCallback? onTap,
  }) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _cardBorder, width: 1.2),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: _darkMode ? 0.18 : 0.04), blurRadius: 6, offset: const Offset(0, 2))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 16),
              ),
              const SizedBox(height: 5),
              Text(title, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w600, color: _txtSecondary), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(value, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: _txtPrimary), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickChip(String label, bool selected, VoidCallback onTap) {
    final activeBg = _accentColor.withValues(alpha: _darkMode ? 0.22 : 0.14);
    final activeBr = _accentColor;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? activeBg : (_darkMode ? const Color(0xFF1A263D) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? activeBr : _cardBorder, width: selected ? 1.5 : 1.0),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? (_darkMode ? const Color(0xFFFDBA74) : const Color(0xFF1D4ED8)) : _txtSecondary,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      final stepIdx = _splashStep.clamp(0, 2);
      final pct = stepIdx == 0 ? 0.34 : (stepIdx == 1 ? 0.72 : 1.0);
      final steps = ['1. Initialize', '2. Check Services', '3. Prepare'];
      const splashPlatforms = ['Ola', 'Uber', 'Rapido', 'Porter', 'Blinkit', 'Zepto', 'Shadowfax'];
      return Scaffold(
        backgroundColor: const Color(0xFF0B1220),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(26),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.88, end: 1.0),
                  duration: const Duration(milliseconds: 900),
                  curve: Curves.easeOutBack,
                  builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 146,
                        height: 146,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [const Color(0xFFF97316).withValues(alpha: 0.35), Colors.transparent],
                          ),
                        ),
                      ),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: Image.asset('assets/icon/app_logo.png', width: 112, height: 112, fit: BoxFit.contain),
                      ),
                      Positioned(
                        right: 4,
                        bottom: 4,
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(color: Color(0xFFF97316), shape: BoxShape.circle),
                          child: const Icon(Icons.bolt, color: Colors.white, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                RichText(
                  text: const TextSpan(
                    style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 0.6),
                    children: [
                      TextSpan(text: 'ORDERBAAZ ', style: TextStyle(color: Colors.white)),
                      TextSpan(text: 'PRO', style: TextStyle(color: Color(0xFFF97316))),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                const Text('Turbo Core • Sub-100ms Dispatch Engine', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: splashPlatforms
                      .map((p) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF131D31),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFF23324D)),
                            ),
                            child: Text(p, style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 11, fontWeight: FontWeight.w700)),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 24),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 8,
                    backgroundColor: const Color(0xFF1E293B),
                    color: const Color(0xFFF97316),
                  ),
                ),
                const SizedBox(height: 8),
                Text('${(pct * 100).round()}% Ready', style: const TextStyle(color: Color(0xFFF97316), fontWeight: FontWeight.w800, fontSize: 12)),
                const SizedBox(height: 14),
                ...List.generate(3, (i) {
                  final done = i < stepIdx || (i == 2 && stepIdx == 2);
                  final active = i == stepIdx;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          done ? Icons.check_circle_rounded : (active ? Icons.bolt_rounded : Icons.radio_button_unchecked),
                          size: 17,
                          color: done ? const Color(0xFF10B981) : (active ? const Color(0xFFF97316) : const Color(0xFF475569)),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          steps[i],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: active || done ? FontWeight.w800 : FontWeight.w500,
                            color: done ? const Color(0xFF34D399) : (active ? Colors.white : const Color(0xFF64748B)),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
      );
    }

    final isLive = _engineRunning && !_clashGuardPaused;
    return Scaffold(
      backgroundColor: _scaffoldBg,
      body: SafeArea(
        child: IndexedStack(
          index: _tabIndex,
          children: [
            _buildHomeTab(),
            _buildOrdersTab(),
            _buildLogsTab(),
            _buildProfileTab(),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: GestureDetector(
        onTap: () async {
          HapticFeedback.heavyImpact();
          SystemSound.play(SystemSoundType.click);
          setState(() {
            if (_clashGuardPaused) {
              _clashGuardPaused = false;
              _engineRunning = true;
            } else {
              _engineRunning = !_engineRunning;
            }
            if (_engineRunning) {
              _lastActivityUtc = DateTime.now().toUtc();
              _idleHotspotAlert = false;
            }
          });
          await _saveRulesToPrefs();
          _addLog('Power Button -> ${_engineRunning ? "POWER ON (SCANNING)" : "PAUSED"}');
          _snack(_engineRunning ? '⚡ POWER ON: Auto-Accept Active' : '⏸ Auto-Accept PAUSED');
        },
        onLongPress: _openSpeedAndPermissionsSheet,
        child: Container(
          width: 70,
          height: 70,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: isLive
                  ? [const Color(0xFFFF7A18), const Color(0xFFF97316), const Color(0xFFEA580C)]
                  : [const Color(0xFF475569), const Color(0xFF334155)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border.all(color: Colors.white.withValues(alpha: _darkMode ? 0.25 : 0.85), width: 3),
            boxShadow: [
              BoxShadow(
                color: (isLive ? const Color(0xFFF97316) : Colors.black).withValues(alpha: isLive ? 0.55 : 0.25),
                blurRadius: isLive ? 20 : 8,
                spreadRadius: isLive ? 2 : 0,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.bolt_rounded, color: Colors.white, size: 28),
              Text(
                isLive ? 'POWER ON' : 'PAUSED',
                style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: 0.3),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        color: _cardBg,
        surfaceTintColor: _cardBg,
        elevation: 12,
        height: 66,
        padding: EdgeInsets.zero,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _navItem(0, Icons.home_rounded, _hindi ? 'होम' : 'Home'),
            _navItem(1, Icons.assignment_rounded, _hindi ? 'ऑर्डर' : 'Orders'),
            const SizedBox(width: 66),
            _navItem(2, Icons.article_rounded, _hindi ? 'लॉग' : 'Logs'),
            _navItem(3, Icons.person_outline_rounded, _hindi ? 'प्रोफाइल' : 'Profile'),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int idx, IconData icon, String label) {
    final active = _tabIndex == idx;
    final color = active ? _accentColor : _txtSecondary;
    return InkWell(
      onTap: () => setState(() => _tabIndex = idx),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 23),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: active ? FontWeight.w800 : FontWeight.w500, color: color)),
          ],
        ),
      ),
    );
  }

  Future<void> _maybeShowWelcomeTour() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('seen_welcome_tour') == true || !mounted) return;
    int slide = 0;
    bool hi = _hindi;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final slides = [
            {
              'icon': Icons.bolt_rounded,
              'color': const Color(0xFFF97316),
              'titleEn': 'Welcome to OrderBaaz Pro',
              'titleHi': 'OrderBaaz Pro में आपका स्वागत है',
              'bodyEn': 'Smart auto-dispatch assistant for Zomato, Swiggy, Blinkit, Zepto & Instamart riders. Never miss high-value orders while riding.',
              'bodyHi': 'ज़ोमैटो, स्विगी, ब्लिंकिट, ज़ेप्टो और इंस्टामार्ट राइडर्स के लिए स्मार्ट ऑटो-ऑर्डर असिस्टेंट। राइड के दौरान कभी अच्छा ऑर्डर मिस न करें।',
            },
            {
              'icon': Icons.security_rounded,
              'color': const Color(0xFF2563EB),
              'titleEn': 'Grant 2 Key Permissions',
              'titleHi': '2 ज़रूरी परमिशन चालू करें',
              'bodyEn': '1. Enable Accessibility Service so OrderBaaz can read & accept order popups.\n2. Enable Floating HUD & Unrestricted Battery for 24×7 scanning.',
              'bodyHi': '1. एक्सेसिबिलिटी सर्विस चालू करें ताकि ऐप ऑर्डर पॉपअप पढ़कर अपने-आप स्वीकार कर सके।\n2. 24×7 स्कैनिंग के लिए फ्लोटिंग HUD और बैटरी परमिशन दें।',
            },
            {
              'icon': Icons.tune_rounded,
              'color': const Color(0xFF10B981),
              'titleEn': 'Set Filters & Go Live',
              'titleHi': 'फ़िल्टर सेट करें और LIVE हों',
              'bodyEn': 'Set your Minimum Fare (₹), Pickup Range (km), Drop Range (km), and Go-Home Route — then tap LIVE on Home!',
              'bodyHi': 'अपना न्यूनतम किराया (₹), पिकअप रेंज (km), ड्रॉप रेंज (km) और घर वापसी रूट सेट करें — फिर होम पर LIVE दबाएं!',
            },
          ];
          final cur = slides[slide];
          final color = cur['color'] as Color;
          return AlertDialog(
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${slide + 1} / 3', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF64748B))),
                InkWell(
                  onTap: () => setDlg(() => hi = !hi),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(14)),
                    child: Text(hi ? 'हिंदी' : 'EN', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(radius: 34, backgroundColor: color.withValues(alpha: 0.14), child: Icon(cur['icon'] as IconData, color: color, size: 36)),
                const SizedBox(height: 14),
                Text((hi ? cur['titleHi'] : cur['titleEn']) as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                const SizedBox(height: 10),
                Text((hi ? cur['bodyHi'] : cur['bodyEn']) as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, color: Color(0xFF475569), height: 1.45)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  await prefs.setBool('seen_welcome_tour', true);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                },
                child: Text(hi ? 'छोड़ें' : 'Skip', style: const TextStyle(color: Color(0xFF64748B))),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: () async {
                  if (slide < 2) {
                    setDlg(() => slide++);
                  } else {
                    await prefs.setBool('seen_welcome_tour', true);
                    if (ctx.mounted) Navigator.of(ctx).pop();
                  }
                },
                child: Text(slide < 2 ? (hi ? 'आगे बढ़ें' : 'Next') : (hi ? 'शुरू करें' : 'Got It'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openBilingualGuide() {
    bool hi = _hindi;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF5F7FB),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Widget guideCard({
            required IconData icon,
            required Color color,
            required String titleEn,
            required String titleHi,
            required String bodyEn,
            required String bodyHi,
            bool initiallyExpanded = false,
          }) {
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: color.withValues(alpha: 0.35), width: 1.3),
              ),
              child: ExpansionTile(
                initiallyExpanded: initiallyExpanded,
                leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color, size: 20)),
                title: Text(hi ? titleHi : titleEn, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF0F172A))),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                children: [
                  Text(hi ? bodyHi : bodyEn, style: const TextStyle(fontSize: 13, color: Color(0xFF334155), height: 1.5)),
                ],
              ),
            );
          }

          return DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.85,
            maxChildSize: 0.94,
            builder: (_, scrollCtrl) => ListView(
              controller: scrollCtrl,
              padding: const EdgeInsets.all(18),
              children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(4)))),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        hi ? 'OrderBaaz Pro गाइड (मदद)' : 'OrderBaaz Pro App Guide',
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                      ),
                    ),
                    InkWell(
                      onTap: () => setSheetState(() => hi = !hi),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: const Color(0xFF2563EB), borderRadius: BorderRadius.circular(20)),
                        child: Text(hi ? 'Switch to English' : 'हिंदी में पढ़ें', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                guideCard(
                  icon: Icons.info_outline_rounded,
                  color: const Color(0xFF2563EB),
                  initiallyExpanded: true,
                  titleEn: '1. What is OrderBaaz Pro?',
                  titleHi: '1. OrderBaaz Pro क्या है?',
                  bodyEn: 'OrderBaaz Pro is a smart auto-dispatch assistant for Zomato, Swiggy, Blinkit, Zepto, and Instamart riders. It automatically scans incoming orders based on your rules (minimum fare, pickup distance, drop range, and Go-Home route) and accepts high-value orders within milliseconds so you never miss good trips while riding.',
                  bodyHi: 'OrderBaaz Pro ज़ोमैटो, स्विगी, ब्लिंकिट, ज़ेप्टो और इंस्टामार्ट राइडर्स के लिए एक स्मार्ट ऑटो-ऑर्डर असिस्टेंट है। यह आपके सेट किए गए नियमों (न्यूनतम किराया, पिकअप दूरी, ड्रॉप रेंज और घर जाने का रूट) के हिसाब से आने वाले ऑर्डर को मिलीसेकंड में स्कैन करके अपने-आप स्वीकार (Accept) कर लेता है।',
                ),
                guideCard(
                  icon: Icons.checklist_rounded,
                  color: const Color(0xFF10B981),
                  titleEn: '2. 4-Step Quick Setup',
                  titleHi: '2. शुरू करने के 4 आसान स्टेप्स',
                  bodyEn:
                      '• Step 1 — Accessibility Service: Tap Activate on Home → Installed Apps → Turn ON OrderBaaz Pro (required to read & accept order popups).\n'
                      '• Step 2 — Floating HUD & Battery: Enable Floating Overlay so a mini ON/OFF button stays over Zomato/Swiggy, and allow Unrestricted Battery for 24×7 background scanning.\n'
                      '• Step 3 — Select Apps & Filters: Choose your delivery apps (Zomato, Swiggy, Blinkit, Zepto, Instamart) and set Min Fare (₹), Pickup Range (km), and Drop Range (km).\n'
                      '• Step 4 — Turn ON Turbo Engine: Tap the LIVE toggle on Home (or from the Floating HUD) and keep your delivery partner app online.',
                  bodyHi:
                      '• स्टेप 1 — एक्सेसिबिलिटी परमिशन: होम पर Activate दबाएं → Installed Apps → OrderBaaz Pro को ON करें (ऑर्डर पॉपअप पढ़ने और Accept करने के लिए ज़रूरी)।\n'
                      '• स्टेप 2 — फ्लोटिंग बटन और बैटरी: Floating Overlay चालू करें ताकि मिनी ON/OFF बटन स्क्रीन पर रहे, और 24×7 स्कैनिंग के लिए Unrestricted Battery ऑन करें।\n'
                      '• स्टेप 3 — प्लेटफ़ॉर्म और फ़िल्टर: अपने डिलीवरी ऐप्स चुनें और न्यूनतम किराया (₹), पिकअप रेंज (km), और ड्रॉप रेंज (km) सेट करें।\n'
                      '• स्टेप 4 — टर्बो इंजन चालू करें: होम पर LIVE बटन चालू करें और अपना डिलीवरी पार्टनर ऐप ऑनलाइन रखें।',
                ),
                guideCard(
                  icon: Icons.auto_awesome_rounded,
                  color: const Color(0xFFF97316),
                  titleEn: '3. Key Features Explained',
                  titleHi: '3. सभी मुख्य फ़ीचर्स की जानकारी',
                  bodyEn:
                      '• Minimum Fare Filter: Only accepts orders equal to or above your chosen ₹ amount; low-fare orders are skipped.\n'
                      '• Pickup & Drop Range: Prevents long-distance pickups or far-away drop locations outside your km limit.\n'
                      '• Go-Home Route Lock: Turn this ON at shift end so only orders moving toward your home area are accepted.\n'
                      '• Speed Engine (Turbo 165ms / Balanced 260ms / Natural 420ms): Adjust reaction speed from the center ⚡ button.\n'
                      '• Live Plan Countdown & Keys: Check live remaining time on Home & Profile, or unlock plans via View All Plans / Use Key.',
                  bodyHi:
                      '• न्यूनतम किराया फ़िल्टर: केवल आपके तय किए गए ₹ या उससे ज़्यादा किराए वाले ऑर्डर स्वीकार करता है; कम किराए वाले ऑर्डर छोड़ देता है।\n'
                      '• पिकअप और ड्रॉप दूरी: आपकी तय km सीमा से ज़्यादा दूर के पिकअप या ड्रॉप ऑर्डर को रोकता है।\n'
                      '• घर वापसी मोड (Go-Home): शिफ्ट खत्म होने पर इसे ON करें ताकि सिर्फ आपके घर की तरफ जाने वाले ऑर्डर ही Accept हों।\n'
                      '• स्पीड इंजन (Turbo 165ms / Balanced 260ms / Natural 420ms): बीच वाले ⚡ बटन से रिएक्शन स्पीड बदलें।\n'
                      '• लाइव प्लान टाइमर और की: होम और प्रोफाइल पर बचा हुआ समय देखें, या View All Plans / Use Key से प्लान अनलॉक करें।',
                ),
                guideCard(
                  icon: Icons.health_and_safety_rounded,
                  color: const Color(0xFF9333EA),
                  titleEn: '4. Important Safety Tips & FAQ',
                  titleHi: '4. ज़रूरी सावधानियां',
                  bodyEn:
                      '• Keep your delivery app open or in the background with mobile internet ON.\n'
                      '• Pause the Turbo Engine (OFF) whenever you are taking a break, eating, or fueling up so unwanted orders are not accepted automatically.',
                  bodyHi:
                      '• अपने डिलीवरी पार्टनर ऐप को मोबाइल इंटरनेट के साथ बैकग्राउंड में खुला रखें।\n'
                      '• ब्रेक, खाना खाने या पेट्रोल भरवाते समय टर्बो इंजन को OFF (Pause) कर दें ताकि अनचाहे ऑर्डर अपने-आप स्वीकार न हों।',
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHomeTab() {
    const vehicleOptions = ['2-Wheeler Bike', '3-Wheeler Auto', 'Mini Truck / Porter'];
    final currentVeh = vehicleOptions.contains(_vehicle) ? _vehicle : vehicleOptions.first;
    final selectedMeta = <String, dynamic>{
      'ola': ['OLA', const Color(0xFF111827), const Color(0xFFA3E635)],
      'uber': ['Uber', const Color(0xFF000000), Colors.white],
      'rapido': ['Rapido', const Color(0xFFFACC15), const Color(0xFF0F172A)],
      'porter': ['P', const Color(0xFF1D4ED8), Colors.white],
      'blinkit': ['blinkit', const Color(0xFFF8CB46), const Color(0xFF0F172A)],
      'zepto': ['Z', const Color(0xFF4C1D95), const Color(0xFFF97316)],
      'shadowfax': ['SFX', const Color(0xFF0F766E), Colors.white],
      'zomato': ['Z', const Color(0xFFE23744), Colors.white],
      'swiggy': ['S', const Color(0xFFFC8019), Colors.white],
    }[_selectedPlatform] ?? ['OB', const Color(0xFF2563EB), Colors.white];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
      children: [
        // TOP APP BAR
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset('assets/icon/app_logo.png', width: 38, height: 38, fit: BoxFit.cover),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RichText(
                    text: TextSpan(
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: 0.2),
                      children: [
                        TextSpan(text: 'OrderBaaz ', style: TextStyle(color: _txtPrimary)),
                        const TextSpan(text: 'Pro', style: TextStyle(color: Color(0xFFF97316))),
                      ],
                    ),
                  ),
                  Text(
                    '${_platformLabel(_selectedPlatform)} • ${_olaTurboMode ? "Ola Turbo Exclusive" : "All-Apps Parallel"}',
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: _txtSecondary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: () => setState(() => _hindi = !_hindi),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardBorder)),
                child: Text(_hindi ? 'हिं' : 'EN', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: _txtPrimary)),
              ),
            ),
            IconButton(
              tooltip: _hindi ? 'मदद / गाइड' : 'App Guide',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.help_outline_rounded, color: _accentColor, size: 22),
              onPressed: _openBilingualGuide,
            ),
            IconButton(
              tooltip: 'Speed & Permissions',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.settings_outlined, color: _txtPrimary, size: 22),
              onPressed: _openSpeedAndPermissionsSheet,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.notifications_none_rounded, color: _txtPrimary, size: 23),
              onPressed: () {
                showDialog(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: _cardBg,
                    title: Text('Cloud Alerts', style: TextStyle(fontWeight: FontWeight.bold, color: _txtPrimary)),
                    content: Text(
                      '${_broadcast.isNotEmpty ? "📢 $_broadcast\n\n" : ""}${_peakTip.isNotEmpty ? "🔥 $_peakTip" : "All dispatch services running normally."}',
                      style: TextStyle(color: _txtSecondary, fontSize: 13),
                    ),
                    actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
                  ),
                );
              },
            ),
          ],
        ),
        const SizedBox(height: 8),

        // VEHICLE SELECTOR + DAY/NIGHT THEME ROW
        Row(
          children: [
            Expanded(
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: _cardBorder)),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: currentVeh,
                    isExpanded: true,
                    dropdownColor: _cardBg,
                    icon: Icon(Icons.keyboard_arrow_down_rounded, color: _txtPrimary, size: 20),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _txtPrimary),
                    items: vehicleOptions
                        .map((v) => DropdownMenuItem<String>(
                              value: v,
                              child: Row(
                                children: [
                                  Icon(
                                    v.contains('Truck')
                                        ? Icons.local_shipping_rounded
                                        : (v.contains('Auto') ? Icons.electric_rickshaw_rounded : Icons.two_wheeler_rounded),
                                    size: 16,
                                    color: _accentColor,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(child: Text(v, overflow: TextOverflow.ellipsis)),
                                ],
                              ),
                            ))
                        .toList(),
                    onChanged: (v) async {
                      if (v == null) return;
                      setState(() => _vehicle = v);
                      await _saveRulesToPrefs();
                      _snack('Vehicle updated: $v');
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: _cardBorder)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_darkMode ? Icons.nightlight_round : Icons.wb_sunny_rounded, size: 16, color: _darkMode ? const Color(0xFFFBBF24) : const Color(0xFFF97316)),
                  const SizedBox(width: 5),
                  Text(_darkMode ? 'Night' : 'Day', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _txtPrimary)),
                  const SizedBox(width: 4),
                  SizedBox(
                    width: 40,
                    child: Switch(
                      value: _darkMode,
                      activeThumbColor: const Color(0xFFF97316),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      onChanged: (v) async {
                        setState(() => _darkMode = v);
                        await _saveRulesToPrefs();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // ACCESSIBILITY STATUS BANNER CARD
        InkWell(
          onTap: () => _accessibilityGranted ? platformChannel.invokeMethod('openAccessibilitySettings') : _showAccessibilityHelperSheet(),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: _accessibilityGranted
                  ? (_darkMode ? const Color(0xFF064E3B) : const Color(0xFFDCFCE7))
                  : (_darkMode ? const Color(0xFF451A03) : const Color(0xFFFFEDD5)),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _accessibilityGranted ? const Color(0xFF10B981) : const Color(0xFFF97316),
                width: 1.4,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _accessibilityGranted ? Icons.verified_user_rounded : Icons.warning_amber_rounded,
                  color: _accessibilityGranted ? const Color(0xFF10B981) : const Color(0xFFEA580C),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _accessibilityGranted ? 'Accessibility: ACTIVE' : 'Accessibility: ENABLE',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: _accessibilityGranted
                              ? (_darkMode ? const Color(0xFF6EE7B7) : const Color(0xFF065F46))
                              : (_darkMode ? const Color(0xFFFDBA74) : const Color(0xFF9A3412)),
                        ),
                      ),
                      Text(
                        _accessibilityGranted
                            ? 'Sub-100ms Catch Engine ready • NotificationTimeout 0ms'
                            : 'Tap to unlock Restricted Settings & enable instant auto-accept',
                        style: TextStyle(
                          fontSize: 11,
                          color: _accessibilityGranted
                              ? (_darkMode ? const Color(0xFFA7F3D0) : const Color(0xFF047857))
                              : (_darkMode ? const Color(0xFFFED7AA) : const Color(0xFFC2410C)),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _accessibilityGranted ? const Color(0xFF10B981) : const Color(0xFFEA580C),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_accessibilityGranted ? 'ACTIVE' : 'ENABLE', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // SMART ORDER AUTOMATION HERO BANNER
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: const Color(0xFF2563EB).withValues(alpha: 0.25), blurRadius: 12, offset: const Offset(0, 5))],
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _hindi ? 'स्मार्ट ऑर्डर ऑटोमेशन' : 'Smart Order Automation',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Auto Scan & Accept Orders • $currentVeh',
                      style: const TextStyle(color: Color(0xFFDBEAFE), fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Runs in Background 24×7 • Zero-Sleep GPS Active',
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 10.5),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
                ),
                child: Column(
                  children: [
                    Icon(Icons.bolt_rounded, color: _engineRunning ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24), size: 22),
                    Text(_engineRunning ? 'LIVE' : 'OFF', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (_clashGuardPaused) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _darkMode ? const Color(0xFF3B2409) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFF59E0B), width: 1.5),
            ),
            child: Row(
              children: [
                const Icon(Icons.pause_circle_filled, color: Color(0xFFF59E0B), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Multi-App Clash Guard: PAUSED', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: _txtPrimary)),
                      Text('Ride/order auto-accepted! Paused to avoid double-booking.', style: TextStyle(fontSize: 11, color: _txtSecondary)),
                    ],
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF10B981), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8)),
                  onPressed: () async {
                    setState(() {
                      _clashGuardPaused = false;
                      _engineRunning = true;
                      _lastActivityUtc = DateTime.now().toUtc();
                      _idleHotspotAlert = false;
                    });
                    await _saveRulesToPrefs();
                    _snack('Resumed searching across enabled apps!');
                  },
                  child: const Text('Resume', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        if (_idleHotspotAlert && _stores.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _darkMode ? const Color(0xFF172554) : const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF60A5FA), width: 1.4),
            ),
            child: Row(
              children: [
                const Icon(Icons.radar, color: Color(0xFF3B82F6), size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('3-km High-Demand Hotspot Alert (>10m Idle)', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: _txtPrimary)),
                      Text('${_stores.first['name']} • ${_stores.first['distance_m']}m', style: TextStyle(fontSize: 11, color: _txtSecondary), overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                  onPressed: () => _activatePriorityPin(_stores.first),
                  icon: const Icon(Icons.navigation, size: 14),
                  label: const Text('Maps', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // HORIZONTAL MULTI-APP PLATFORM SELECTOR STRIP
        SizedBox(
          height: 68,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _platformLogoTile('ola', 'Ola', const Color(0xFF111827), const Color(0xFF84CC16), const Text('OLA', style: TextStyle(color: Color(0xFFA3E635), fontWeight: FontWeight.w900, fontSize: 12))),
              _platformLogoTile('uber', 'Uber', const Color(0xFF000000), const Color(0xFF3B82F6), const Text('Uber', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11))),
              _platformLogoTile('rapido', 'Rapido', const Color(0xFFFACC15), const Color(0xFFEAB308), const Text('Rapido', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 10))),
              _platformLogoTile('porter', 'Porter', const Color(0xFF1D4ED8), const Color(0xFF3B82F6), const Text('P', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17))),
              _platformLogoTile('blinkit', 'Blinkit', const Color(0xFFF8CB46), const Color(0xFFEAB308), const Text('blinkit', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 9))),
              _platformLogoTile('zepto', 'Zepto', const Color(0xFF4C1D95), const Color(0xFF7C3AED), const Text('Z', style: TextStyle(color: Color(0xFFF97316), fontWeight: FontWeight.w900, fontSize: 17))),
              _platformLogoTile('shadowfax', 'Shadowfax', const Color(0xFF0F766E), const Color(0xFF14B8A6), const Text('SFX', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11))),
              _platformLogoTile('zomato', 'Zomato', const Color(0xFFE23744), const Color(0xFFE23744), const Text('Z', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17))),
              _platformLogoTile('swiggy', 'Swiggy', const Color(0xFFFC8019), const Color(0xFFFC8019), const Text('S', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 17))),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 1-TAP OLA TURBO VS ALL-APPS PARALLEL + CLASH GUARD SWITCH
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _olaTurboMode ? const Color(0xFF10B981) : _cardBorder, width: 1.3),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('1-Tap Ola Turbo Only', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _olaTurboMode ? const Color(0xFF10B981) : _txtPrimary)),
                  Switch(
                    value: !_olaTurboMode,
                    activeThumbColor: const Color(0xFFF97316),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: (parallelOn) async {
                      setState(() {
                        _olaTurboMode = !parallelOn;
                        if (_olaTurboMode) _selectedPlatform = 'ola';
                      });
                      await _saveRulesToPrefs();
                      _snack(_olaTurboMode ? 'Ola Turbo Mode ON (Exclusive)' : 'All-Apps Parallel Mode ON');
                    },
                  ),
                  Text('All-Apps Parallel', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: !_olaTurboMode ? const Color(0xFFF97316) : _txtSecondary)),
                ],
              ),
              Divider(height: 10, color: _cardBorder),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('🛡️ Multi-App Clash Guard (Auto-Pause)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _txtSecondary)),
                  SizedBox(
                    height: 26,
                    child: Switch(
                      value: _clashGuardEnabled,
                      activeThumbColor: _accentColor,
                      onChanged: (v) {
                        setState(() => _clashGuardEnabled = v);
                        _saveRulesToPrefs();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 4-CARD LIVE TELEMETRY STRIP
        Row(
          children: [
            _telemetryMiniCard(
              title: 'Today Orders',
              value: '($_todayOrders) • ₹$_todayEarnings',
              icon: Icons.receipt_long_rounded,
              accent: const Color(0xFF10B981),
              onTap: () => setState(() => _tabIndex = 1),
            ),
            const SizedBox(width: 6),
            _telemetryMiniCard(
              title: 'Min Fare',
              value: '₹$_minFare',
              icon: Icons.currency_rupee_rounded,
              accent: const Color(0xFFF59E0B),
              onTap: () => _editNumericSetting('Set Minimum Fare (₹)', '$_minFare', (v) {
                setState(() => _minFare = v.toInt());
                _saveRulesToPrefs();
              }),
            ),
            const SizedBox(width: 6),
            _telemetryMiniCard(
              title: 'Pickup Range',
              value: '${_pickupRangeKm.toStringAsFixed(1)} km',
              icon: Icons.my_location_rounded,
              accent: const Color(0xFF3B82F6),
              onTap: () => _editNumericSetting('Set Pickup Range (km)', '$_pickupRangeKm', (v) {
                setState(() => _pickupRangeKm = v);
                _saveRulesToPrefs();
              }),
            ),
            const SizedBox(width: 6),
            _telemetryMiniCard(
              title: 'Drop Range',
              value: '${_dropRangeKm.toStringAsFixed(1)} km',
              icon: Icons.place_rounded,
              accent: const Color(0xFFA855F7),
              onTap: () => _editNumericSetting('Set Drop Range (km)', '$_dropRangeKm', (v) {
                setState(() => _dropRangeKm = v);
                _saveRulesToPrefs();
              }),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // MASTER PLATFORM AUTO ACCEPT + QUICK-CHIP FILTERS CARD
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: _cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _cardBorder),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: _darkMode ? 0.2 : 0.04), blurRadius: 10, offset: const Offset(0, 4))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: selectedMeta[1] as Color, borderRadius: BorderRadius.circular(10)),
                    child: Center(
                      child: Text(
                        selectedMeta[0] as String,
                        style: TextStyle(color: selectedMeta[2] as Color, fontWeight: FontWeight.w900, fontSize: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_platformLabel(_selectedPlatform)} Auto Accept', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _txtPrimary)),
                        Text('Tap & Swipe Mode • $currentVeh • ${_reactionMs}ms', style: TextStyle(fontSize: 11, color: _txtSecondary)),
                      ],
                    ),
                  ),
                  Switch(
                    value: _engineRunning,
                    activeThumbColor: _accentColor,
                    onChanged: (v) async {
                      setState(() {
                        _engineRunning = v;
                        if (v) _clashGuardPaused = false;
                      });
                      await _saveRulesToPrefs();
                      _addLog('${_platformLabel(_selectedPlatform)} Auto Accept -> ${v ? "ON" : "OFF"}');
                    },
                  ),
                ],
              ),
              Divider(height: 18, color: _cardBorder),

              // MINIMUM FARE FILTER + QUICK CHIPS + SLIDER
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Minimum Fare Filter (₹$_minFare)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _txtPrimary)),
                  SizedBox(
                    height: 28,
                    child: Switch(
                      value: _minFareFilter,
                      activeThumbColor: const Color(0xFFF97316),
                      onChanged: (v) {
                        setState(() => _minFareFilter = v);
                        _saveRulesToPrefs();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [30, 50, 80, 100, 150]
                    .map((amt) => _quickChip('₹$amt', _minFare == amt, () {
                          setState(() {
                            _minFare = amt;
                            _minFareFilter = true;
                          });
                          _saveRulesToPrefs();
                        }))
                    .toList(),
              ),
              Slider(
                value: _minFare.clamp(20, 500).toDouble(),
                min: 20,
                max: 500,
                divisions: 48,
                activeColor: const Color(0xFFF97316),
                onChanged: (v) => setState(() => _minFare = v.round()),
                onChangeEnd: (_) => _saveRulesToPrefs(),
              ),
              Divider(height: 14, color: _cardBorder),

              // PICKUP RANGE FILTER + QUICK CHIPS + SLIDER
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Pickup Range Filter (${_pickupRangeKm.toStringAsFixed(1)} km)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _txtPrimary)),
                  SizedBox(
                    height: 28,
                    child: Switch(
                      value: _pickupRangeLimit,
                      activeThumbColor: const Color(0xFF10B981),
                      onChanged: (v) {
                        setState(() => _pickupRangeLimit = v);
                        _saveRulesToPrefs();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [1.5, 3.0, 5.0]
                    .map((km) => _quickChip('$km km', (_pickupRangeKm - km).abs() < 0.05, () {
                          setState(() {
                            _pickupRangeKm = km;
                            _pickupRangeLimit = true;
                          });
                          _saveRulesToPrefs();
                        }))
                    .toList(),
              ),
              Slider(
                value: _pickupRangeKm.clamp(1.0, 10.0),
                min: 1.0,
                max: 10.0,
                divisions: 18,
                activeColor: const Color(0xFF10B981),
                onChanged: (v) => setState(() => _pickupRangeKm = double.parse(v.toStringAsFixed(1))),
                onChangeEnd: (_) => _saveRulesToPrefs(),
              ),
              Divider(height: 14, color: _cardBorder),

              // DROP RANGE FILTER + QUICK CHIPS + SLIDER
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Drop Range Filter (${_dropRangeKm.round()} km)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _txtPrimary)),
                  SizedBox(
                    height: 28,
                    child: Switch(
                      value: _dropRangeLimit,
                      activeThumbColor: const Color(0xFF2563EB),
                      onChanged: (v) {
                        setState(() => _dropRangeLimit = v);
                        _saveRulesToPrefs();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [8.0, 15.0, 25.0]
                    .map((km) => _quickChip('${km.round()} km', (_dropRangeKm - km).abs() < 0.5, () {
                          setState(() {
                            _dropRangeKm = km;
                            _dropRangeLimit = true;
                          });
                          _saveRulesToPrefs();
                        }))
                    .toList(),
              ),
              Slider(
                value: _dropRangeKm.clamp(2.0, 35.0),
                min: 2.0,
                max: 35.0,
                divisions: 33,
                activeColor: const Color(0xFF2563EB),
                onChanged: (v) => setState(() => _dropRangeKm = v.roundToDouble()),
                onChangeEnd: (_) => _saveRulesToPrefs(),
              ),
              Divider(height: 14, color: _cardBorder),

              // SERVICE CATEGORY TOGGLES (PASSENGER RIDE VS PARCEL / GOODS)
              Text('Service Category Toggles', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _txtSecondary)),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: Text('Passenger Ride', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _txtPrimary))),
                        Switch(
                          value: _passengerRide,
                          activeThumbColor: _accentColor,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            setState(() => _passengerRide = v);
                            _saveRulesToPrefs();
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(child: Text('Parcel / Goods', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _txtPrimary))),
                        Switch(
                          value: _parcelOrders,
                          activeThumbColor: const Color(0xFF10B981),
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          onChanged: (v) {
                            setState(() => _parcelOrders = v);
                            _saveRulesToPrefs();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              _ruleToggle('Go-Home Route Lock ($_homeArea)', _goHomeFilter, const Color(0xFF8B5CF6), (v) {
                setState(() => _goHomeFilter = v);
                _saveRulesToPrefs();
              }),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // TODAY'S SHIFT SUMMARY CARD
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFF1E293B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text("Today's Shift Summary", style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
                  Text('$_todayOrders Accepted • ₹$_todayEarnings', style: const TextStyle(color: Color(0xFF34D399), fontWeight: FontWeight.w900, fontSize: 13)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _shiftPill('Ola', _olaCount, const Color(0xFFA3E635)),
                  const SizedBox(width: 6),
                  _shiftPill('Uber', _uberCount, const Color(0xFF93C5FD)),
                  const SizedBox(width: 6),
                  _shiftPill('Rapido', _rapidoCount, const Color(0xFFFACC15)),
                  const SizedBox(width: 6),
                  _shiftPill('Delivery', _deliveryCount, const Color(0xFFF97316)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shiftPill(String label, int count, Color dotColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
        child: Column(
          children: [
            Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: dotColor)),
            Text('$count', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _ruleToggle(String title, bool val, Color color, ValueChanged<bool> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _txtPrimary)),
          Switch(value: val, activeThumbColor: color, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _buildOrdersTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Auto-Accepted Orders & Hotspots', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _txtPrimary)),
        const SizedBox(height: 10),
        if (_orderHistory.isEmpty)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(16), border: Border.all(color: _cardBorder)),
            child: Text('Today: $_todayOrders trips/orders (₹$_todayEarnings). Waiting for live rides/orders across Ola, Uber, Rapido, Porter & Delivery.', style: TextStyle(color: _txtSecondary)),
          )
        else
          ..._orderHistory.map((o) => Card(
            color: _cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _cardBorder)),
            child: ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0xFFECFDF5), child: Icon(Icons.bolt, color: Color(0xFF10B981))),
              title: Text('${o['app']} — ${o['amount']}', style: TextStyle(fontWeight: FontWeight.bold, color: _txtPrimary)),
              subtitle: Text('${o['km'] ?? 'Nearby'} • ${o['status']} at ${o['time']}', style: TextStyle(color: _txtSecondary)),
            ),
          )),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('3-km Nearby Hotspots', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _txtPrimary)),
            TextButton.icon(onPressed: () => _loadNearbyStores(platform: _selectedPlatform), icon: const Icon(Icons.radar), label: const Text('Scan')),
          ],
        ),
        ..._stores.map((s) {
          final isPinned = _pinnedStore != null && _pinnedStore!['name'] == s['name'];
          return Card(
            color: _cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: _cardBorder)),
            child: ListTile(
              title: Text(s['name'], style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: _txtPrimary)),
              subtitle: Text('${s['surge_bonus']} • ${s['distance_m']}m • ETA ${s['eta_min']}m', style: const TextStyle(fontSize: 11, color: Color(0xFF10B981))),
              trailing: ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: isPinned ? const Color(0xFFF97316) : const Color(0xFF2563EB), foregroundColor: Colors.white),
                onPressed: () => _activatePriorityPin(s),
                child: Text(isPinned ? 'ROUTING' : 'NAVIGATE', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildLogsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Accessibility Scanner Feed', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _txtPrimary)),
            TextButton(
              onPressed: () async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString('scanner_events_json', '[]');
                setState(() {
                  _scannerFeed = [];
                  _scannerLogs.clear();
                });
              },
              child: const Text('Clear'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_scannerFeed.isEmpty && _scannerLogs.isEmpty)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(14), border: Border.all(color: _cardBorder)),
            child: Text('No popups scanned yet. Every detected Ola / Uber / Rapido / Delivery popup will appear here with fare, km, and filter result.', style: TextStyle(color: _txtSecondary, fontSize: 12.5)),
          )
        else ...[
          ..._scannerFeed.map((ev) {
            final dec = (ev['decision'] ?? '').toString();
            final isAccepted = dec.startsWith('ACCEPTED');
            final isKeepOnline = dec.startsWith('KEEP-ONLINE');
            final badgeColor = isAccepted ? const Color(0xFF10B981) : (isKeepOnline ? const Color(0xFF3B82F6) : const Color(0xFFF59E0B));
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: _cardBorder)),
              child: Row(
                children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('[${ev['time']}] ${ev['app']} • ₹${ev['fare']} • ${ev['km']} km', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _txtPrimary)),
                        Text(dec, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: badgeColor)),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
          if (_scannerLogs.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Engine Activity', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _txtSecondary)),
            const SizedBox(height: 6),
            ..._scannerLogs.map((l) => Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: _cardBorder)),
              child: Text(l, style: TextStyle(fontSize: 11.5, fontFamily: 'monospace', color: _txtPrimary)),
            )),
          ],
        ],
      ],
    );
  }

  Widget _buildProfileTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(18)),
          child: Row(
            children: [
              CircleAvatar(
                radius: 32,
                backgroundColor: const Color(0xFF1E293B),
                backgroundImage: _photoB64.isNotEmpty ? MemoryImage(base64Decode(_photoB64.split(',').last)) : null,
                child: _photoB64.isEmpty
                    ? ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.asset('assets/icon/app_logo.png', width: 46, height: 46, fit: BoxFit.contain))
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(_name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17), overflow: TextOverflow.ellipsis)),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: const Color(0xFF10B981), borderRadius: BorderRadius.circular(8)),
                          child: const Text('STANDALONE', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
                        ),
                      ],
                    ),
                    Text('$_vehicle • Local Mode', style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
                    const SizedBox(height: 4),
                    Text(
                      _deviceId.isEmpty ? 'On-Device Engine • No Server Required' : 'Device: $_deviceId',
                      style: const TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.w700, fontSize: 11),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0F172A), side: const BorderSide(color: Color(0xFFE2E8F0)), padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: () => _uploadRiderPhoto(ImageSource.camera),
                icon: const Icon(Icons.camera_alt, color: Color(0xFF2563EB), size: 18),
                label: const Text('Take Photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0F172A), side: const BorderSide(color: Color(0xFFE2E8F0)), padding: const EdgeInsets.symmetric(vertical: 12)),
                onPressed: () => _uploadRiderPhoto(ImageSource.gallery),
                icon: const Icon(Icons.photo_library, color: Color(0xFFF97316), size: 18),
                label: const Text('Upload Photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          color: _cardBg,
          child: SwitchListTile(
            secondary: Icon(Icons.bubble_chart_rounded, color: _accentColor),
            title: Text('Floating Bubble (ON/PAUSE) Overlay', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _txtPrimary)),
            subtitle: Text(_overlayGranted ? 'Permission Granted — 1-Tap Pill Ready' : 'Tap to allow Display Over Other Apps', style: TextStyle(fontSize: 11.5, color: _txtSecondary)),
            value: _overlayGranted && _engineRunning,
            activeThumbColor: const Color(0xFF10B981),
            onChanged: (v) async {
              if (v) {
                await platformChannel.invokeMethod('startFloatingCapsule');
              } else {
                await platformChannel.invokeMethod('stopFloatingCapsule');
              }
              await _checkPermissionsAndLogs();
            },
          ),
        ),
        Card(
          color: _cardBg,
          child: ListTile(
            leading: Icon(_batteryExempt ? Icons.battery_charging_full_rounded : Icons.battery_alert_rounded, color: _batteryExempt ? const Color(0xFF10B981) : const Color(0xFFF59E0B)),
            title: Text('Battery Optimization: ${_batteryExempt ? 'UNRESTRICTED' : 'RESTRICTED'}', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: _txtPrimary)),
            subtitle: Text(_batteryExempt ? 'Zero-Sleep 24×7 background keep-alive protected' : 'Tap to set OrderBaaz Pro to Unrestricted Battery', style: TextStyle(fontSize: 11.5, color: _txtSecondary)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => platformChannel.invokeMethod('openBatterySettings'),
          ),
        ),
        Card(
          color: _cardBg,
          child: ListTile(
            leading: const Icon(Icons.speed_rounded, color: Color(0xFFF97316)),
            title: Text('Sub-100ms Turbo Speed & Permissions', style: TextStyle(fontWeight: FontWeight.bold, color: _txtPrimary)),
            subtitle: Text('Current Delay: ${_reactionMs}ms', style: TextStyle(color: _txtSecondary)),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openSpeedAndPermissionsSheet,
          ),
        ),
        Card(
          color: _cardBg,
          child: ListTile(
            leading: const Icon(Icons.support_agent_rounded, color: Color(0xFF16A34A)),
            title: Text('Rider Support (WhatsApp)', style: TextStyle(fontWeight: FontWeight.bold, color: _txtPrimary)),
            subtitle: Text('Direct help for setup or permissions', style: TextStyle(color: _txtSecondary)),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () async {
              final msg = Uri.encodeComponent('Hi, OrderBaaz Pro ($_name) rider needs support.');
              await launchUrl(Uri.parse('https://wa.me/?text=$msg'), mode: LaunchMode.externalApplication);
            },
          ),
        ),
        Card(
          color: Colors.white,
          child: ListTile(
            leading: const Icon(Icons.menu_book_rounded, color: Color(0xFF2563EB)),
            title: const Text('App Guide & How to Use / ऐप कैसे इस्तेमाल करें', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
            subtitle: const Text('Hindi + English step-by-step walkthrough'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _openBilingualGuide,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          color: Colors.white,
          child: ListTile(
            leading: const Icon(Icons.install_mobile, color: Color(0xFF059669)),
            title: const Text('Install / Re-install via Session Installer', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: const Text('Uses Android PackageInstaller Session (helps bypass Restricted Settings on Android 13/14/15)'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _runSessionInstaller,
          ),
        ),
        Card(
          color: Colors.white,
          child: ListTile(
            leading: const Icon(Icons.system_update, color: Color(0xFF2563EB)),
            title: const Text('Check for App Update', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: const Text('Current Build $appBuild'),
            onTap: () => AppUpdater.checkForUpdate(context, manual: true),
          ),
        ),
      ],
    );
  }
}
