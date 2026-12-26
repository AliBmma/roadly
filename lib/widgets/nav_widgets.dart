import 'package:flutter/material.dart';

import '../models/nav_route.dart';
import '../models/report.dart';
import '../utils/format.dart';
import '../l10n.dart';

const kBrand = Color(0xFF0A4F4A); // ودّيني teal
const kBrandYellow = Color(0xFFFDB727);
const kBannerColor = Color(0xFF1F2A44);

IconData maneuverIcon(String? type, String? modifier) {
  switch (type) {
    case 'arrive':
      return Icons.flag;
    case 'roundabout':
    case 'rotary':
    case 'roundabout turn':
    case 'exit roundabout':
    case 'exit rotary':
      return (modifier ?? '').contains('left')
          ? Icons.roundabout_left
          : Icons.roundabout_right;
    case 'merge':
      return Icons.merge;
    case 'fork':
      return (modifier ?? '').contains('left') ? Icons.fork_left : Icons.fork_right;
    case 'off ramp':
    case 'on ramp':
      return (modifier ?? '').contains('left') ? Icons.ramp_left : Icons.ramp_right;
  }
  switch (modifier) {
    case 'left':
      return Icons.turn_left;
    case 'right':
      return Icons.turn_right;
    case 'slight left':
      return Icons.turn_slight_left;
    case 'slight right':
      return Icons.turn_slight_right;
    case 'sharp left':
      return Icons.turn_sharp_left;
    case 'sharp right':
      return Icons.turn_sharp_right;
    case 'uturn':
      return Icons.u_turn_left;
    default:
      return Icons.straight;
  }
}

/// Big top banner: next maneuver arrow, distance and street.
class ManeuverBanner extends StatelessWidget {
  final BannerInstruction? banner;
  final NavStep? fallbackStep;
  final double distance;
  final NavStep? thenStep;

  const ManeuverBanner({
    super.key,
    required this.banner,
    required this.fallbackStep,
    required this.distance,
    this.thenStep,
  });

  @override
  Widget build(BuildContext context) {
    final then = thenStep;
    final text = banner?.text ?? fallbackStep?.instruction ?? '';
    final icon = maneuverIcon(
      banner?.type ?? fallbackStep?.maneuverType,
      banner?.modifier ?? fallbackStep?.maneuverModifier,
    );
    return Material(
      color: kBannerColor,
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                // Arrows must never be mirrored in right-to-left layouts.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Icon(icon, color: Colors.white, size: 52),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatDistance(distance),
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 30,
                            fontWeight: FontWeight.w800),
                      ),
                      Text(
                        text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 18,
                            fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (then != null && distance < 500)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Text(tr('ثم ', 'Then '),
                        style: TextStyle(color: Colors.white54, fontSize: 14)),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Icon(
                          maneuverIcon(then.maneuverType, then.maneuverModifier),
                          color: Colors.white54,
                          size: 20),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bottom bar while navigating: arrival time, time and distance left.
class EtaBar extends StatelessWidget {
  final double durationLeft;
  final double distanceLeft;
  final bool muted;
  final VoidCallback onStop;
  final VoidCallback onToggleMute;

  const EtaBar({
    super.key,
    required this.durationLeft,
    required this.distanceLeft,
    required this.muted,
    required this.onStop,
    required this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    final arrival =
        DateTime.now().add(Duration(seconds: durationLeft.round()));
    return Material(
      color: Colors.white,
      elevation: 12,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            children: [
              IconButton.filledTonal(
                onPressed: onStop,
                icon: const Icon(Icons.close),
                tooltip: tr('إنهاء الرحلة', 'End navigation'),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(formatClock(arrival),
                        style: const TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w800)),
                    Text(
                      '${formatDuration(durationLeft)} · ${formatDistance(distanceLeft)}',
                      style: TextStyle(fontSize: 15, color: Colors.grey[700]),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: onToggleMute,
                icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
                tooltip: muted ? tr('تشغيل الصوت', 'Unmute') : tr('كتم الصوت', 'Mute'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Waze-style speed bubble with the road's speed limit.
class Speedometer extends StatelessWidget {
  final double speedKmh;
  final double? limitKmh;
  final int tolerance;
  const Speedometer(
      {super.key, required this.speedKmh, this.limitKmh, this.tolerance = 5});

  @override
  Widget build(BuildContext context) {
    final limit = limitKmh;
    final over = limit != null && speedKmh > limit + tolerance;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          width: 74,
          height: 74,
          decoration: BoxDecoration(
            color: over ? Colors.red : Colors.white,
            shape: BoxShape.circle,
            boxShadow: const [BoxShadow(blurRadius: 8, color: Colors.black26)],
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${speedKmh.round()}',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: over ? Colors.white : Colors.black87)),
              Text(tr('كم/س', 'km/h'),
                  style: TextStyle(
                      fontSize: 11,
                      color: over ? Colors.white70 : Colors.black54)),
            ],
          ),
        ),
        if (limit != null) ...[
          const SizedBox(width: 6),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.red, width: 5),
            ),
            alignment: Alignment.center,
            child: Text('${limit.round()}',
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800)),
          ),
        ],
      ],
    );
  }
}

/// Pill shown under the banner when a report is coming up.
class ReportAlert extends StatelessWidget {
  final Report report;
  final double distance;
  const ReportAlert({super.key, required this.report, required this.distance});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Color(report.type.color),
      elevation: 6,
      borderRadius: BorderRadius.circular(30),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(report.type.emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 10),
            Text('${report.type.label} · ${formatDistance(distance)}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

/// "Still there?" card after passing a report.
class ConfirmReportCard extends StatelessWidget {
  final Report report;
  final void Function(bool stillThere) onAnswer;
  const ConfirmReportCard(
      {super.key, required this.report, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 10,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Text(report.type.emoji, style: const TextStyle(fontSize: 30)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tr('هل ما زال ${report.type.label} موجوداً؟', '${report.type.label} still there?'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700)),
            ),
            IconButton.filled(
              onPressed: () => onAnswer(true),
              icon: const Icon(Icons.thumb_up),
              tooltip: tr('ما زال موجوداً', 'Still there'),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              onPressed: () => onAnswer(false),
              icon: const Icon(Icons.thumb_down),
              tooltip: tr('غير موجود', 'Not there'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One selectable route option in the preview panel.
class RouteOptionTile extends StatelessWidget {
  final NavRoute route;
  final bool selected;
  final bool fastest;
  final VoidCallback onTap;

  const RouteOptionTile({
    super.key,
    required this.route,
    required this.selected,
    required this.fastest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final heavy = route.congestion
            .where((c) => c == Congestion.heavy || c == Congestion.severe)
            .length >
        route.congestion.length * 0.15;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color: selected ? kBrand : Colors.grey.shade300,
              width: selected ? 2.5 : 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(formatDuration(route.duration),
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: heavy ? Colors.red[700] : Colors.black87)),
                  Text(
                    [
                      formatDistance(route.distance),
                      if (route.summary.isNotEmpty) tr('عبر ${route.summary}', 'via ${route.summary}'),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey[700]),
                  ),
                ],
              ),
            ),
            if (fastest)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.green.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(tr('الأسرع', 'Fastest'),
                    style: TextStyle(
                        color: Colors.green.shade800,
                        fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      ),
    );
  }
}
