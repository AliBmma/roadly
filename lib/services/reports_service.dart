import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../models/report.dart';
import '../utils/geo.dart';

/// Community reports (police, accidents, hazards...).
///
/// With Supabase configured, reports are shared live between all drivers.
/// Without it, reports are kept on this device only so the feature still
/// works for testing.
class ReportsService extends ChangeNotifier {
  final Map<String, Report> _reports = {};
  RealtimeChannel? _channel;
  Timer? _pruneTimer;
  int _localId = 0;

  bool get isShared => AppConfig.hasBackend;

  List<Report> get reports =>
      _reports.values.where((r) => r.isActive).toList(growable: false);

  SupabaseClient get _db => Supabase.instance.client;

  Future<void> start() async {
    _pruneTimer ??= Timer.periodic(const Duration(minutes: 1), (_) => _prune());
    if (!isShared || _channel != null) return;
    _channel = _db
        .channel('public:reports')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'reports',
          callback: (payload) {
            final row = payload.newRecord;
            if (row.isEmpty) {
              final oldId = payload.oldRecord['id']?.toString();
              if (oldId != null) _reports.remove(oldId);
            } else {
              final r = Report.fromRow(row);
              if (r != null) {
                if (r.isActive) {
                  _reports[r.id] = r;
                } else {
                  _reports.remove(r.id);
                }
              }
            }
            notifyListeners();
          },
        )
        .subscribe();
  }

  /// Loads active reports in a ~50 km box around [center].
  Future<void> loadAround(LatLng center) async {
    if (!isShared) return;
    try {
      const d = 0.45;
      final rows = await _db
          .from('reports')
          .select()
          .gt('expires_at', DateTime.now().toUtc().toIso8601String())
          .gte('lat', center.lat - d)
          .lte('lat', center.lat + d)
          .gte('lng', center.lng - d)
          .lte('lng', center.lng + d)
          .limit(500);
      for (final row in rows) {
        final r = Report.fromRow(row);
        if (r != null) _reports[r.id] = r;
      }
      notifyListeners();
    } catch (e) {
      debugPrint('loadAround failed: $e');
    }
  }

  Future<Report?> add(ReportType type, LatLng at) async {
    final now = DateTime.now().toUtc();
    final expires = now.add(type.lifetime);
    if (!isShared) {
      final r = Report(
        id: 'local-${_localId++}',
        type: type,
        location: at,
        createdAt: now,
        expiresAt: expires,
      );
      _reports[r.id] = r;
      notifyListeners();
      return r;
    }
    try {
      final row = await _db
          .from('reports')
          .insert({
            'type': type.key,
            'lat': at.lat,
            'lng': at.lng,
            'expires_at': expires.toIso8601String(),
          })
          .select()
          .single();
      final r = Report.fromRow(row);
      if (r != null) {
        _reports[r.id] = r;
        notifyListeners();
      }
      return r;
    } catch (e) {
      debugPrint('add report failed: $e');
      return null;
    }
  }

  /// "Still there?" feedback, like Waze's thumbs up / not there.
  Future<void> vote(Report r, {required bool stillThere}) async {
    if (!isShared) {
      if (!stillThere) {
        _reports.remove(r.id);
      }
      notifyListeners();
      return;
    }
    try {
      await _db.rpc('vote_report', params: {
        'report_id': r.id,
        'still_there': stillThere,
      });
      if (!stillThere) {
        // Hide immediately on this device; the server decides for everyone.
        _reports.remove(r.id);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('vote failed: $e');
    }
  }

  void _prune() {
    final before = _reports.length;
    _reports.removeWhere((_, r) => !r.isActive);
    if (_reports.length != before) notifyListeners();
  }

  @override
  void dispose() {
    _pruneTimer?.cancel();
    _channel?.unsubscribe();
    super.dispose();
  }
}
