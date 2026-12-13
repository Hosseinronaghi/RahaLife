import 'package:flutter/material.dart';
import '../localization/locale_formatters.dart';

enum Area {
  calendar(Icons.calendar_month_outlined, 0xff3757af, 0xffb3c7ff),
  notes(Icons.sticky_note_2_outlined, 0xff874e08, 0xffffcc8a),
  projects(Icons.layers_outlined, 0xff69429c, 0xffd6b6ff),
  finance(Icons.account_balance_wallet_outlined, 0xff006859, 0xff80e3ce),
  medication(Icons.medication_outlined, 0xff006185, 0xff93d9ff);

  const Area(this.icon, this.day, this.night);
  final IconData icon;
  final int day, night;
  Color ink(BuildContext c) =>
      Color(Theme.of(c).brightness == Brightness.dark ? night : day);
}

class ModuleBand extends StatelessWidget {
  const ModuleBand(
    this.area,
    this.count,
    this.fa,
    this.en, {
    this.action,
    this.active = false,
    super.key,
  });
  final Area area;
  final int count;
  final String fa, en;
  final VoidCallback? action;
  final bool active;
  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context);
    final ink = area.ink(context);
    final label = locale.languageCode == 'fa' ? fa : en;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Material(
        color: ink.withValues(alpha: active ? 0.17 : 0.08),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: action,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
            child: Row(
              children: [
                Icon(area.icon, color: ink),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  localizedNumber(count, locale),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(color: ink),
                ),
                if (action != null) ...[
                  const SizedBox(width: 10),
                  Icon(
                    active
                        ? Icons.check_circle
                        : area == Area.calendar
                        ? Icons.today
                        : Icons.filter_list_rounded,
                    color: ink,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
