import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// The `yyyy-MM-dd` prefix every stored timestamp starts with, for matching a
/// day in SQL with `substr(column, 1, 10)`.
String dayKey(DateTime day) => DateFormat('yyyy-MM-dd').format(day);

/// ◀ Tue 24 Sep 2026 ▶ — step a day at a time, or tap the date for a
/// calendar. Never past today: nothing has been recorded there yet.
class DayPicker extends StatelessWidget {
  final DateTime day;
  final ValueChanged<DateTime> onChanged;

  const DayPicker({super.key, required this.day, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final isToday = day == today;
    Widget arrow(IconData icon, VoidCallback? onTap) => IconButton(
          icon: FaIcon(icon,
              size: 14,
              color: onTap == null
                  ? GlassLiquidTheme.textTertiary
                  : GlassLiquidTheme.textPrimary),
          onPressed: onTap,
        );
    return Container(
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfaceChip,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GlassLiquidTheme.borderStandard),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        arrow(FontAwesomeIcons.chevronLeft,
            () => onChanged(day.subtract(const Duration(days: 1)))),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: day,
              firstDate: DateTime(2020),
              lastDate: today,
            );
            if (picked != null) onChanged(dayOf(picked));
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              FaIcon(FontAwesomeIcons.calendarDay,
                  size: 13, color: GlassLiquidTheme.textSecondary),
              const SizedBox(width: 8),
              Text(
                isToday
                    ? 'Today · ${DateFormat('d MMM yyyy').format(day)}'
                    : DateFormat('EEE d MMM yyyy').format(day),
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary),
              ),
            ]),
          ),
        ),
        arrow(FontAwesomeIcons.chevronRight,
            isToday ? null : () => onChanged(day.add(const Duration(days: 1)))),
      ]),
    );
  }
}
