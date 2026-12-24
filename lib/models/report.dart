import '../l10n.dart';
import '../utils/geo.dart';

enum ReportType { traffic, police, accident, hazard, closure, camera }

extension ReportTypeInfo on ReportType {
  String get key => name;

  String get label {
    switch (this) {
      case ReportType.traffic:
        return tr('زحام', 'Traffic jam');
      case ReportType.police:
        return tr('شرطة', 'Police');
      case ReportType.accident:
        return tr('حادث', 'Accident');
      case ReportType.hazard:
        return tr('خطر', 'Hazard');
      case ReportType.closure:
        return tr('طريق مغلق', 'Road closed');
      case ReportType.camera:
        return tr('كاميرا سرعة', 'Speed camera');
    }
  }

  String get emoji {
    switch (this) {
      case ReportType.traffic:
        return '🚗';
      case ReportType.police:
        return '🚓';
      case ReportType.accident:
        return '💥';
      case ReportType.hazard:
        return '⚠️';
      case ReportType.closure:
        return '⛔';
      case ReportType.camera:
        return '📷';
    }
  }

  /// ARGB colour for the report's marker / button.
  int get color {
    switch (this) {
      case ReportType.traffic:
        return 0xFFE53935;
      case ReportType.police:
        return 0xFF1E88E5;
      case ReportType.accident:
        return 0xFF8E24AA;
      case ReportType.hazard:
        return 0xFFFB8C00;
      case ReportType.closure:
        return 0xFFD32F2F;
      case ReportType.camera:
        return 0xFF546E7A;
    }
  }

  /// How long a fresh report stays on the map.
  Duration get lifetime {
    switch (this) {
      case ReportType.traffic:
        return const Duration(minutes: 30);
      case ReportType.police:
        return const Duration(hours: 1);
      case ReportType.accident:
        return const Duration(hours: 1);
      case ReportType.hazard:
        return const Duration(hours: 2);
      case ReportType.closure:
        return const Duration(hours: 6);
      case ReportType.camera:
        return const Duration(days: 30);
    }
  }

  String get spokenAlert {
    switch (this) {
      case ReportType.traffic:
        return tr('زحام أمامك', 'Traffic jam reported ahead');
      case ReportType.police:
        return tr('انتبه، شرطة أمامك', 'Police reported ahead');
      case ReportType.accident:
        return tr('حادث أمامك', 'Accident reported ahead');
      case ReportType.hazard:
        return tr('انتبه، خطر أمامك', 'Hazard reported ahead');
      case ReportType.closure:
        return tr('طريق مغلق أمامك', 'Road closure reported ahead');
      case ReportType.camera:
        return tr('كاميرا سرعة أمامك', 'Speed camera ahead');
    }
  }
}

ReportType? reportTypeFrom(String? s) {
  for (final t in ReportType.values) {
    if (t.key == s) return t;
  }
  return null;
}

class Report {
  final String id;
  final ReportType type;
  final LatLng location;
  final DateTime createdAt;
  final DateTime expiresAt;
  final int upvotes;
  final int downvotes;

  const Report({
    required this.id,
    required this.type,
    required this.location,
    required this.createdAt,
    required this.expiresAt,
    this.upvotes = 0,
    this.downvotes = 0,
  });

  bool get isActive => expiresAt.isAfter(DateTime.now());

  static Report? fromRow(Map<String, dynamic> row) {
    final type = reportTypeFrom(row['type']?.toString());
    if (type == null || row['id'] == null) return null;
    return Report(
      id: row['id'].toString(),
      type: type,
      location: LatLng(
        (row['lat'] as num).toDouble(),
        (row['lng'] as num).toDouble(),
      ),
      createdAt: DateTime.tryParse(row['created_at']?.toString() ?? '') ??
          DateTime.now(),
      expiresAt: DateTime.tryParse(row['expires_at']?.toString() ?? '') ??
          DateTime.now(),
      upvotes: (row['upvotes'] as num?)?.toInt() ?? 0,
      downvotes: (row['downvotes'] as num?)?.toInt() ?? 0,
    );
  }
}
