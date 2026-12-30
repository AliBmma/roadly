import 'package:flutter/material.dart';

import '../l10n.dart';
import '../settings.dart';
import '../services/local_places.dart';
import '../services/offline_maps.dart';

/// Settings: language, map look, voice & alerts, route options.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int? _offlineBytes; // downloaded size, null = not downloaded
  double? _offlineProgress; // non-null while downloading
  int _offlineSoFar = 0;

  @override
  void initState() {
    super.initState();
    OfflineMaps.downloadedSize().then((b) {
      if (mounted) setState(() => _offlineBytes = b);
    });
  }

  String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(0)} MB';

  Future<void> _downloadOffline() async {
    setState(() {
      _offlineProgress = 0;
      _offlineSoFar = 0;
    });
    try {
      final size = await OfflineMaps.download((p, bytes) {
        if (mounted) {
          setState(() {
            _offlineProgress = p;
            _offlineSoFar = bytes;
          });
        }
      });
      if (!mounted) return;
      setState(() {
        _offlineBytes = size;
        _offlineProgress = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('تم تنزيل خريطة بغداد', 'Baghdad map downloaded'))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _offlineProgress = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('تعذّر التنزيل، تأكد من الإنترنت وحاول مجدداً',
              'Download failed, check the internet and try again'))));
    }
  }

  Future<void> _removeOffline() async {
    await OfflineMaps.remove();
    if (mounted) setState(() => _offlineBytes = null);
  }

  Widget _offlineTile() {
    final downloading = _offlineProgress != null;
    return ListTile(
      leading: Icon(_offlineBytes != null
          ? Icons.offline_pin
          : Icons.download_for_offline_outlined),
      title: Text(tr('خريطة بغداد بدون إنترنت', 'Baghdad map offline')),
      subtitle: downloading
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 6),
                LinearProgressIndicator(value: _offlineProgress),
                const SizedBox(height: 4),
                Text('${(_offlineProgress! * 100).toStringAsFixed(0)}% · ${_mb(_offlineSoFar)}'),
              ],
            )
          : Text(_offlineBytes != null
              ? tr('تم التنزيل · ${_mb(_offlineBytes!)}\nالخريطة والبحث يعملان بدون إنترنت، وحساب طريق جديد يحتاج إنترنت',
                  'Downloaded · ${_mb(_offlineBytes!)}\nMap and search work offline; planning a new route needs internet')
              : tr('نزّل الخريطة لتعمل بدون إنترنت (يُفضّل عبر Wi-Fi)',
                  'Download the map to use it without internet (Wi-Fi recommended)')),
      isThreeLine: _offlineBytes != null,
      trailing: downloading
          ? null
          : _offlineBytes != null
              ? IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: tr('حذف', 'Delete'),
                  onPressed: _removeOffline)
              : FilledButton(
                  onPressed: _downloadOffline,
                  child: Text(tr('تنزيل', 'Download'))),
    );
  }

  void _set(VoidCallback change) {
    setState(change);
    AppSettings.save();
  }

  Widget _section(String title) => Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 22, 16, 6),
        child: Text(title,
            style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.primary)),
      );

  @override
  Widget build(BuildContext context) {
    final themeNames = {
      MapTheme.auto: tr('تلقائي (حسب الوقت)', 'Automatic (by time)'),
      MapTheme.day: tr('نهار', 'Day'),
      MapTheme.dusk: tr('غروب', 'Dusk'),
      MapTheme.night: tr('ليل', 'Night'),
    };
    return Scaffold(
      appBar: AppBar(title: Text(tr('الإعدادات', 'Settings'))),
      body: ListView(
        children: [
          _section(tr('عام', 'General')),
          ListTile(
            leading: const Icon(Icons.language),
            title: Text(tr('اللغة', 'Language')),
            trailing: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('عربي')),
                ButtonSegment(value: false, label: Text('EN')),
              ],
              selected: {L10n.ar},
              onSelectionChanged: (v) async {
                await L10n.setArabic(v.first);
                AppSettings.save(); // tells the map to refresh voice etc.
                if (mounted) setState(() {});
              },
            ),
          ),

          _section(tr('بدون إنترنت', 'Offline')),
          _offlineTile(),
          ListTile(
            leading: const Icon(Icons.travel_explore),
            title: Text(tr('أماكن العراق للبحث بدون إنترنت', 'Iraq places for offline search')),
            subtitle: Text(tr('بغداد والمدن المهمة موجودة. نزّل باقي المحافظات من هنا',
                'Baghdad and main cities are included. Download other governorates here')),
            trailing: const Icon(Icons.chevron_left),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const PlacesDownloadsPage())),
          ),
          _section(tr('شكل الخريطة', 'Map')),
          ListTile(
            leading: const Icon(Icons.brightness_6),
            title: Text(tr('المظهر', 'Theme')),
            trailing: DropdownButton<MapTheme>(
              value: AppSettings.theme,
              underline: const SizedBox(),
              items: [
                for (final t in MapTheme.values)
                  DropdownMenuItem(value: t, child: Text(themeNames[t]!)),
              ],
              onChanged: (v) {
                if (v != null) _set(() => AppSettings.theme = v);
              },
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.traffic),
            title: Text(tr('الزحام المباشر', 'Live traffic')),
            subtitle: Text(tr('أخضر سالك · أصفر متوسط · أحمر شديد',
                'Green clear · yellow moderate · red heavy')),
            value: AppSettings.traffic,
            onChanged: (v) => _set(() => AppSettings.traffic = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.location_city),
            title: Text(tr('مبانٍ ثلاثية الأبعاد', '3D buildings')),
            subtitle: Text(tr('المباني والمعالم بشكل مجسّم أثناء القيادة',
                'Buildings and landmarks in 3D while driving')),
            value: AppSettings.buildings3d,
            onChanged: (v) => _set(() => AppSettings.buildings3d = v),
          ),
          if (AppSettings.buildings3d)
            ListTile(
              leading: const Icon(Icons.height),
              title: Text(tr('ارتفاع المباني', 'Building height')),
              subtitle: Slider(
                value: AppSettings.buildingScale,
                min: 1.0,
                max: 3.0,
                divisions: 8,
                label: '×${AppSettings.buildingScale.toStringAsFixed(2)}',
                onChanged: (v) => setState(() => AppSettings.buildingScale = v),
                onChangeEnd: (_) => AppSettings.save(),
              ),
            ),
          SwitchListTile(
            secondary: const Icon(Icons.storefront),
            title: Text(tr('أسماء الأماكن على الخريطة', 'Place labels on map')),
            value: AppSettings.poiLabels,
            onChanged: (v) => _set(() => AppSettings.poiLabels = v),
          ),
          ListTile(
            leading: const Icon(Icons.threed_rotation),
            title: Text(tr('ميلان الخريطة أثناء القيادة', 'Driving view tilt')),
            subtitle: Slider(
              value: AppSettings.driveTilt,
              min: 30,
              max: 70,
              divisions: 8,
              label: '${AppSettings.driveTilt.round()}°',
              onChanged: (v) => setState(() => AppSettings.driveTilt = v),
              onChangeEnd: (_) => AppSettings.save(),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.zoom_out_map),
            title: Text(tr('تكبير تلقائي حسب السرعة', 'Auto-zoom by speed')),
            subtitle: Text(tr('تبتعد الخريطة كلما زادت سرعتك',
                'Zooms out as you drive faster')),
            value: AppSettings.autoZoom,
            onChanged: (v) => _set(() => AppSettings.autoZoom = v),
          ),

          _section(tr('القيادة', 'Driving')),
          ListTile(
            leading: const Icon(Icons.directions_car),
            title: Text(tr('شكل موقعي', 'My position marker')),
            trailing: SegmentedButton<Vehicle>(
              segments: [
                ButtonSegment(
                    value: Vehicle.arrow,
                    icon: const Icon(Icons.navigation),
                    label: Text(tr('سهم', 'Arrow'))),
                ButtonSegment(
                    value: Vehicle.car,
                    icon: const Icon(Icons.directions_car),
                    label: Text(tr('سيارة', 'Car'))),
              ],
              selected: {AppSettings.vehicle},
              onSelectionChanged: (v) => _set(() => AppSettings.vehicle = v.first),
            ),
          ),
          if (AppSettings.vehicle == Vehicle.car)
            ListTile(
              leading: const Icon(Icons.photo_size_select_small),
              title: Text(tr('حجم السيارة', 'Car size')),
              subtitle: Slider(
                value: AppSettings.carSize,
                min: 0.5,
                max: 2.5,
                divisions: 8,
                label: '×${AppSettings.carSize.toStringAsFixed(2)}',
                onChanged: (v) => setState(() => AppSettings.carSize = v),
                onChangeEnd: (_) => AppSettings.save(),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.route),
            title: Text(tr('لون خط الطريق', 'Route line colour')),
            subtitle: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 10,
                children: [
                  for (final col in routeColors)
                    GestureDetector(
                      onTap: () => _set(() => AppSettings.routeColor = col),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: Color(col),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppSettings.routeColor == col
                                ? Colors.black87
                                : Colors.white,
                            width: AppSettings.routeColor == col ? 3 : 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          _section(tr('الصوت والتنبيهات', 'Voice & alerts')),
          SwitchListTile(
            secondary: const Icon(Icons.record_voice_over),
            title: Text(tr('التوجيه الصوتي', 'Voice directions')),
            value: AppSettings.voice,
            onChanged: (v) => _set(() => AppSettings.voice = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.campaign),
            title: Text(tr('تنبيهات البلاغات', 'Report alerts')),
            subtitle: Text(tr('شرطة، حوادث، مخاطر أمامك',
                'Police, accidents, hazards ahead')),
            value: AppSettings.reportAlerts,
            onChanged: (v) => _set(() => AppSettings.reportAlerts = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.speed),
            title: Text(tr('تنبيه تجاوز السرعة', 'Speeding warning')),
            value: AppSettings.speedWarning,
            onChanged: (v) => _set(() => AppSettings.speedWarning = v),
          ),
          if (AppSettings.speedWarning)
            ListTile(
              leading: const SizedBox(width: 24),
              title: Text(tr('السماح بزيادة', 'Allowed over limit')),
              subtitle: Slider(
                value: AppSettings.speedTolerance.toDouble(),
                min: 0,
                max: 20,
                divisions: 4,
                label: '+${AppSettings.speedTolerance} ${tr('كم/س', 'km/h')}',
                onChanged: (v) =>
                    setState(() => AppSettings.speedTolerance = v.round()),
                onChangeEnd: (_) => AppSettings.save(),
              ),
            ),

          _section(tr('خيارات الطريق', 'Route options')),
          SwitchListTile(
            secondary: const Icon(Icons.toll),
            title: Text(tr('تجنّب الطرق بالرسوم', 'Avoid tolls')),
            value: AppSettings.avoidTolls,
            onChanged: (v) => _set(() => AppSettings.avoidTolls = v),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.add_road),
            title: Text(tr('تجنّب الطرق السريعة', 'Avoid highways')),
            value: AppSettings.avoidHighways,
            onChanged: (v) => _set(() => AppSettings.avoidHighways = v),
          ),
          ListTile(
            leading: const Icon(Icons.swap_horiz),
            title: Text(tr('موضع السهم على الطريق', 'Arrow position on road')),
            subtitle: Slider(
              value: AppSettings.laneOffset,
              min: 0,
              max: 6,
              divisions: 12,
              label: AppSettings.laneOffset == 0
                  ? tr('الوسط', 'Centre')
                  : '${AppSettings.laneOffset.toStringAsFixed(1)} ${tr('م يمينًا', 'm right')}',
              onChanged: (v) => setState(() => AppSettings.laneOffset = v),
              onChangeEnd: (_) => AppSettings.save(),
            ),
          ),
          const SizedBox(height: 30),
          Center(
            child: Text('ودّيني · Waddini · Ai Cell',
                style: TextStyle(color: Colors.grey[500], fontSize: 12)),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }
}


/// Lists Iraq's governorates and downloads their places for offline search.
class PlacesDownloadsPage extends StatefulWidget {
  const PlacesDownloadsPage({super.key});

  @override
  State<PlacesDownloadsPage> createState() => _PlacesDownloadsPageState();
}

class _PlacesDownloadsPageState extends State<PlacesDownloadsPage> {
  final _have = <String>{};
  final _progress = <String, double>{};
  bool _all = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await LocalPlaces.load();
    final have = <String>{};
    for (final g in LocalPlaces.governorates) {
      if (await LocalPlaces.isDownloaded(g.slug)) have.add(g.slug);
    }
    if (mounted) {
      setState(() => _have
        ..clear()
        ..addAll(have));
    }
  }

  Future<void> _get(String slug) async {
    setState(() => _progress[slug] = 0);
    final ok = await LocalPlaces.download(slug,
        onProgress: (p) {
      if (mounted) setState(() => _progress[slug] = p);
    });
    if (!mounted) return;
    setState(() {
      _progress.remove(slug);
      if (ok) _have.add(slug);
    });
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(tr('تعذّر التنزيل، تأكد من الإنترنت وحاول مجدداً',
              'Download failed, check the internet and try again'))));
    }
  }

  Future<void> _getAll() async {
    setState(() => _all = true);
    for (final g in LocalPlaces.governorates) {
      if (!_have.contains(g.slug) && g.slug != 'other') await _get(g.slug);
    }
    if (mounted) setState(() => _all = false);
  }

  String _size(int b) => b >= 1048576
      ? '${(b / 1048576).toStringAsFixed(1)} MB'
      : '${(b / 1024).toStringAsFixed(0)} KB';

  @override
  Widget build(BuildContext context) {
    final govs = LocalPlaces.governorates.where((g) => g.slug != 'other').toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('أماكن العراق', 'Iraq places')),
        actions: [
          TextButton(
            onPressed: _all ? null : _getAll,
            child: Text(tr('تنزيل الكل', 'Download all')),
          ),
        ],
      ),
      body: govs.isEmpty
          ? Center(child: Text(tr('القائمة غير متوفرة في هذه النسخة', 'List not available in this version')))
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(tr(
                      'البيانات من OpenStreetMap و Overture Maps و GeoNames و Wikidata، وأماكن من دهليز. '
                          'المحافظة التي تكون فيها تُنزَّل تلقائياً.',
                      'Data from OpenStreetMap, Overture Maps, GeoNames and Wikidata, plus places from Dahliz. '
                          'The governorate you are in downloads automatically.')),
                ),
                for (final g in govs)
                  ListTile(
                    leading: Icon(_have.contains(g.slug) ? Icons.offline_pin : Icons.location_city),
                    title: Text(L10n.ar ? g.nameAr : g.nameEn),
                    subtitle: _progress.containsKey(g.slug)
                        ? LinearProgressIndicator(value: _progress[g.slug])
                        : Text(tr('${g.count} مكان · ${_size(g.bytes)}', '${g.count} places · ${_size(g.bytes)}')),
                    trailing: _progress.containsKey(g.slug)
                        ? null
                        : g.slug == 'baghdad'
                            ? Text(tr('مضمّنة', 'Included'))
                            : _have.contains(g.slug)
                                ? IconButton(
                                    icon: const Icon(Icons.delete_outline),
                                    tooltip: tr('حذف', 'Delete'),
                                    onPressed: () async {
                                      await LocalPlaces.remove(g.slug);
                                      setState(() => _have.remove(g.slug));
                                    })
                                : IconButton(
                                    icon: const Icon(Icons.download),
                                    tooltip: tr('تنزيل', 'Download'),
                                    onPressed: () => _get(g.slug)),
                  ),
              ],
            ),
    );
  }
}
