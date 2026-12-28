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

/// Dark glass panel used by the trip screen.
const kNavPanel = Color(0xF20E1424);
const kNavBorder = Color(0x33FFFFFF);

/// Big top card: next maneuver arrow, distance, instruction and street.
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
    this.street = '',
    this.lanes = const [],
  });

  final String street;
  final List<LaneInfo> lanes;

  @override
  Widget build(BuildContext context) {
    final then = thenStep;
    final text = banner?.text ?? fallbackStep?.instruction ?? '';
    final icon = maneuverIcon(
      banner?.type ?? fallbackStep?.maneuverType,
      banner?.modifier ?? fallbackStep?.maneuverModifier,
    );
    return Container(
      decoration: BoxDecoration(
        color: kNavPanel,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: kNavBorder),
        boxShadow: const [BoxShadow(blurRadius: 18, color: Colors.black54)],
      ),
      padding: const EdgeInsets.fromLTRB(18, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              // Arrows must never be mirrored in right-to-left layouts.
              Directionality(
                textDirection: TextDirection.ltr,
                child: Icon(icon, color: Colors.white, size: 64),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      formatDistance(distance),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 34,
                          height: 1.05,
                          fontWeight: FontWeight.w800),
                    ),
                    Text(
                      text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700),
                    ),
                    if (street.isNotEmpty && !text.contains(street))
                      Text(
                        street,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Color(0xFFB4BCD0), fontSize: 16),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (lanes.length > 1 && distance < 700)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: LaneGuidance(lanes: lanes),
            ),
          if (then != null && distance < 500)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Text(tr('ثم ', 'Then '),
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 14)),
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
    );
  }
}

/// Row of lane arrows: lanes to use are bright, the others dim.
class LaneGuidance extends StatelessWidget {
  final List<LaneInfo> lanes;
  const LaneGuidance({super.key, required this.lanes});

  @override
  Widget build(BuildContext context) {
    // Lanes are listed left to right, whatever the app language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0x22FFFFFF),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < lanes.length; i++) ...[
              if (i > 0)
                Container(width: 1, height: 30, color: const Color(0x44FFFFFF)),
              Container(
                width: 40,
                height: 40,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: lanes[i].active
                    ? BoxDecoration(
                        color: const Color(0xFF2F80ED),
                        borderRadius: BorderRadius.circular(9))
                    : null,
                child: Icon(
                  maneuverIcon(
                      null,
                      lanes[i].active
                          ? (lanes[i].activeDirection ??
                              lanes[i].directions.firstOrNull)
                          : lanes[i].directions.firstOrNull),
                  size: 30,
                  color: lanes[i].active ? Colors.white : Colors.white38,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Orange warning: lanes merge / a lane ends ahead.
class LaneAlertChip extends StatelessWidget {
  final String text;
  final double distance;
  const LaneAlertChip({super.key, required this.text, required this.distance});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xF2FF9800),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black38)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.merge_type, color: Colors.white, size: 28),
          const SizedBox(width: 10),
          Flexible(
            child: Text(distance < 0 ? text : '$text · ${formatDistance(distance)}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

/// Bottom bar while navigating: distance left, arrival, current speed.
class EtaBar extends StatelessWidget {
  final double durationLeft;
  final double distanceLeft;
  final double speedKmh;
  final double? limitKmh;
  final int tolerance;
  final bool muted;
  final VoidCallback onStop;
  final VoidCallback onToggleMute;

  const EtaBar({
    super.key,
    required this.durationLeft,
    required this.distanceLeft,
    this.speedKmh = 0,
    this.limitKmh,
    this.tolerance = 999,
    required this.muted,
    required this.onStop,
    required this.onToggleMute,
  });

  Widget _stat(IconData icon, Color iconColor, String value, String label,
      {Color valueColor = Colors.white}) {
    return Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: iconColor, size: 30),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: TextStyle(
                          color: valueColor,
                          fontSize: 26,
                          height: 1.1,
                          fontWeight: FontWeight.w800)),
                ),
                Text(label,
                    maxLines: 1,
                    style: const TextStyle(
                        color: Color(0xFFB4BCD0), fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget get _divider =>
      Container(width: 1, height: 44, color: const Color(0x33FFFFFF));

  @override
  Widget build(BuildContext context) {
    final arrival =
        DateTime.now().add(Duration(seconds: durationLeft.round()));
    final over =
        limitKmh != null && speedKmh > limitKmh! + tolerance;
    return Container(
      decoration: BoxDecoration(
        color: kNavPanel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: const Border(top: BorderSide(color: kNavBorder)),
        boxShadow: const [BoxShadow(blurRadius: 18, color: Colors.black54)],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _stat(Icons.location_on, const Color(0xFFFF4757),
                      formatDistance(distanceLeft), tr('المتبقي', 'Arrive in')),
                  _divider,
                  _stat(Icons.schedule, Colors.white, formatDuration(durationLeft),
                      '${tr('الوصول', 'ETA')} ${formatClock(arrival)}'),
                  _divider,
                  _stat(Icons.speed, over ? const Color(0xFFFF4757) : Colors.white,
                      '${speedKmh.round()}',
                      limitKmh == null
                          ? tr('كم/س', 'km/h')
                          : '${tr('كم/س', 'km/h')} · ${tr('الحد', 'limit')} ${limitKmh!.round()}',
                      valueColor: over ? const Color(0xFFFF4757) : Colors.white),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: onStop,
                    style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFFF6B6B)),
                    icon: const Icon(Icons.close),
                    label: Text(tr('إنهاء الرحلة', 'End trip')),
                  ),
                  IconButton(
                    onPressed: onToggleMute,
                    color: Colors.white,
                    icon: Icon(muted ? Icons.volume_off : Icons.volume_up),
                    tooltip: muted
                        ? tr('تشغيل الصوت', 'Unmute')
                        : tr('كتم الصوت', 'Mute'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dark rounded square button for the trip screen (3D, layers, recenter...).
class NavSquareButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final VoidCallback onTap;
  final String tooltip;
  final bool active;
  const NavSquareButton(
      {super.key,
      required this.icon,
      this.label,
      required this.onTap,
      required this.tooltip,
      this.active = false});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 62,
          height: label == null ? 58 : 70,
          decoration: BoxDecoration(
            color: kNavPanel,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: active ? const Color(0xFF4DA3FF) : kNavBorder,
                width: active ? 2 : 1),
            boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black45)],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 28),
              if (label != null)
                Text(label!,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round compass: the red needle points north; tap to switch
/// between "heading up" and "north up".
class NavCompass extends StatelessWidget {
  final double mapBearing;
  final bool northUp;
  final VoidCallback onTap;
  const NavCompass(
      {super.key,
      required this.mapBearing,
      required this.northUp,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: kNavPanel,
          shape: BoxShape.circle,
          border: Border.all(
              color: northUp ? const Color(0xFF4DA3FF) : kNavBorder,
              width: northUp ? 2 : 1),
          boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black45)],
        ),
        child: Transform.rotate(
          angle: -mapBearing * 3.141592653589793 / 180,
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.navigation, color: Color(0xFFFF3B3B), size: 24),
              Text('N',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      height: 1,
                      fontWeight: FontWeight.w800)),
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
