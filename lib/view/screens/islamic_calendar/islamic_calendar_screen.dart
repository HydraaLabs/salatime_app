import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:salatime/helper/islamic_calendar.dart';
import 'package:salatime/helper/salat_waqt_service.dart';
import 'package:salatime/view/screens/prayer_share/prayer_month_screen.dart';

class IslamicCalendarScreen extends StatefulWidget {
  final DateTime Function() now;

  /// Day to show first, for example the day shown on the home screen.
  final DateTime? initialDate;
  const IslamicCalendarScreen({
    super.key,
    this.now = DateTime.now,
    this.initialDate,
  });

  @override
  State<IslamicCalendarScreen> createState() => _IslamicCalendarScreenState();
}

class _IslamicCalendarScreenState extends State<IslamicCalendarScreen> {
  static const _firstYear = 1358;
  static const _lastYear = 1498;

  late DateTime _selected = widget.initialDate ?? widget.now();
  // Hijri month shown in the grid; follows the selected day unless the user
  // browses to another month.
  int? _shownYear;
  int? _shownMonth;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await IslamicCalendarPreferences.initialize();
    } catch (_) {
      if (mounted) _error();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _error() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text('calendar_save_error'.tr)));

  String _hijri(HijriCalendar date) =>
      '${date.hDay} ${'hijri_month_${date.hMonth}'.tr} ${date.hYear}';

  void _select(DateTime day) => setState(() {
    _selected = day;
    _shownYear = null;
    _shownMonth = null;
  });

  Future<void> _save(Future<void> Function() change) async {
    setState(() => _saving = true);
    try {
      await change();
      await SalatWaqtService.initializeSalatWaqt();
    } catch (_) {
      if (mounted) _error();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickGregorian() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _selected,
      firstDate: IslamicCalendarPreferences.gregorian(1357, 1, 1),
      lastDate: IslamicCalendarPreferences.gregorian(1499, 12, 29),
      helpText: 'calendar_gregorian'.tr,
    );
    if (selected != null && mounted) _select(selected);
  }

  Future<void> _pickHijri() async {
    final current = IslamicCalendarPreferences.date(_selected);
    int year = current.hYear;
    int month = current.hMonth;
    int day = current.hDay;
    final selected = await showDialog<DateTime>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('calendar_hijri'.tr),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  initialValue: year,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: InputDecoration(labelText: 'calendar_year'.tr),
                  items: [
                    for (int y = 1357; y <= 1499; y++)
                      DropdownMenuItem(value: y, child: Text('$y')),
                  ],
                  onChanged: (value) => update(() {
                    year = value!;
                    day = day.clamp(
                      1,
                      IslamicCalendarPreferences.daysInMonth(year, month),
                    );
                  }),
                ),
                DropdownButtonFormField<int>(
                  initialValue: month,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: InputDecoration(labelText: 'calendar_month'.tr),
                  items: [
                    for (int m = 1; m <= 12; m++)
                      DropdownMenuItem(
                        value: m,
                        child: Text('hijri_month_$m'.tr),
                      ),
                  ],
                  onChanged: (value) => update(() {
                    month = value!;
                    day = day.clamp(
                      1,
                      IslamicCalendarPreferences.daysInMonth(year, month),
                    );
                  }),
                ),
                DropdownButtonFormField<int>(
                  key: ValueKey('hijri-day-$year-$month-$day'),
                  initialValue: day,
                  isExpanded: true,
                  itemHeight: null,
                  decoration: InputDecoration(labelText: 'calendar_day'.tr),
                  items: [
                    for (
                      int d = 1;
                      d <= IslamicCalendarPreferences.daysInMonth(year, month);
                      d++
                    )
                      DropdownMenuItem(value: d, child: Text('$d')),
                  ],
                  onChanged: (value) => update(() => day = value!),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                IslamicCalendarPreferences.gregorian(year, month, day),
              ),
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
            ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) _select(selected);
  }

  void _showMonth(int year, int month) => setState(() {
    if (month < 1) {
      year--;
      month = 12;
    } else if (month > 12) {
      year++;
      month = 1;
    }
    _shownYear = year.clamp(_firstYear, _lastYear);
    _shownMonth = month;
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('islamic_calendar_title'.tr)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ValueListenableBuilder<int>(
              valueListenable: IslamicCalendarPreferences.offset,
              builder: (context, correction, _) {
                final hijri = IslamicCalendarPreferences.date(_selected);
                final year = _shownYear ?? hijri.hYear;
                final month = _shownMonth ?? hijri.hMonth;
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _selectedDayCard(hijri),
                    const SizedBox(height: 12),
                    _MonthGrid(
                      year: year,
                      month: month,
                      today: widget.now(),
                      selected: _selected,
                      canGoBack: year > _firstYear || month > 1,
                      canGoForward: year < _lastYear || month < 12,
                      onPrevious: () => _showMonth(year, month - 1),
                      onNext: () => _showMonth(year, month + 1),
                      onSelect: _select,
                    ),
                    const SizedBox(height: 12),
                    _monthGuide(month),
                    const SizedBox(height: 12),
                    _correctionCard(correction),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          settings: const RouteSettings(name: '/prayerMonth'),
                          builder: (_) =>
                              PrayerMonthScreen(initialDate: _selected),
                        ),
                      ),
                      icon: const Icon(Icons.table_chart_outlined),
                      label: Text('prayer_month_title'.tr),
                    ),
                    const SizedBox(height: 20),
                    _yearHeader(year),
                    const SizedBox(height: 8),
                    for (final event in IslamicEvent.all)
                      _eventTile(event, year),
                  ],
                );
              },
            ),
    );
  }

  Widget _selectedDayCard(HijriCalendar hijri) {
    final theme = Theme.of(context);
    final events = IslamicEvent.on(hijri.hMonth, hijri.hDay);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(
              Icons.calendar_month_outlined,
              color: theme.colorScheme.primary,
              size: 36,
            ),
            const SizedBox(height: 12),
            Text(
              _hijri(hijri),
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text(
              MaterialLocalizations.of(context).formatFullDate(_selected),
              textAlign: TextAlign.center,
            ),
            for (final event in events) ...[
              const SizedBox(height: 8),
              Text(
                event.key.tr,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _pickGregorian,
                  child: Text('calendar_gregorian'.tr),
                ),
                OutlinedButton(
                  onPressed: _pickHijri,
                  child: Text('calendar_hijri'.tr),
                ),
                TextButton(
                  onPressed: () => _select(widget.now()),
                  child: Text('calendar_today'.tr),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _monthGuide(int month) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'calendar_about_month'.trParams({
                'month': 'hijri_month_$month'.tr,
              }),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'hijri_month_desc_$month'.tr,
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
            ),
          ],
        ),
      ),
    );
  }

  Widget _correctionCard(int correction) {
    final theme = Theme.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: IslamicCalendarPreferences.manual,
      builder: (context, manual, _) {
        final country = IslamicCalendarPreferences.country.value;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'calendar_correction'.tr,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'calendar_moon_note'.tr,
                  style: theme.textTheme.bodyMedium,
                ),
                if (country != null && !manual) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${_flag(country)} ${'calendar_country_auto'.tr}',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      onPressed: _saving || correction <= -2
                          ? null
                          : () => _save(
                              () => IslamicCalendarPreferences.setOffset(
                                correction - 1,
                              ),
                            ),
                      tooltip: 'calendar_previous_day'.tr,
                      icon: const Icon(Icons.remove),
                    ),
                    Flexible(
                      child: Text(
                        '${correction > 0 ? '+' : ''}$correction ${'calendar_days'.tr}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      onPressed: _saving || correction >= 2
                          ? null
                          : () => _save(
                              () => IslamicCalendarPreferences.setOffset(
                                correction + 1,
                              ),
                            ),
                      tooltip: 'calendar_next_day'.tr,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                if (manual && country != null)
                  Center(
                    child: TextButton.icon(
                      onPressed: _saving
                          ? null
                          : () => _save(
                              IslamicCalendarPreferences.useCountryDefault,
                            ),
                      icon: const Icon(Icons.restart_alt),
                      label: Text(
                        '${_flag(country)} ${'calendar_country_reset'.tr}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Flag emoji built from the two regional indicator letters.
  static String _flag(String country) => String.fromCharCodes(
    country.toUpperCase().codeUnits.map((unit) => 0x1F1E6 + unit - 0x41),
  );

  Widget _yearHeader(int year) {
    return Row(
      children: [
        IconButton(
          onPressed: year <= _firstYear
              ? null
              : () => _showMonth(year - 1, _shownMonth ?? 1),
          tooltip: 'calendar_previous_year'.tr,
          icon: const BackButtonIcon(),
        ),
        Expanded(
          child: Text(
            '${'calendar_events'.tr} · $year',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        IconButton(
          onPressed: year >= _lastYear
              ? null
              : () => _showMonth(year + 1, _shownMonth ?? 1),
          tooltip: 'calendar_next_year'.tr,
          icon: Transform.flip(flipX: true, child: const BackButtonIcon()),
        ),
      ],
    );
  }

  Widget _eventTile(IslamicEvent event, int year) {
    final theme = Theme.of(context);
    final date = event.dateInYear(year);
    final remaining = IslamicEvent.civilDaysBetween(widget.now(), date);
    final isPast = remaining < 0;
    final mutedColor = theme.brightness == Brightness.dark
        ? Colors.grey.shade500
        : Colors.grey.shade600;
    final dateStyle = isPast ? TextStyle(color: mutedColor) : null;
    final delta = remaining == 0
        ? 'calendar_today'.tr
        : (remaining > 0 ? 'calendar_in_days' : 'calendar_days_ago').trParams({
            'days': '${remaining.abs()}',
          });
    return Card(
      child: InkWell(
        onTap: () => _select(date),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                event.key.tr,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: isPast ? mutedColor : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${event.day} ${'hijri_month_${event.month}'.tr} $year',
                style: dateStyle,
              ),
              Text(
                MaterialLocalizations.of(context).formatFullDate(date),
                style: dateStyle,
              ),
              const SizedBox(height: 8),
              Text(
                delta,
                style: TextStyle(
                  color: isPast ? mutedColor : theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One Hijri month laid out by week, with the Gregorian day under each date.
class _MonthGrid extends StatelessWidget {
  final int year;
  final int month;
  final DateTime today;
  final DateTime selected;
  final bool canGoBack;
  final bool canGoForward;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final ValueChanged<DateTime> onSelect;

  const _MonthGrid({
    required this.year,
    required this.month,
    required this.today,
    required this.selected,
    required this.canGoBack,
    required this.canGoForward,
    required this.onPrevious,
    required this.onNext,
    required this.onSelect,
  });

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final material = MaterialLocalizations.of(context);
    final length = IslamicCalendarPreferences.daysInMonth(year, month);
    final first = IslamicCalendarPreferences.gregorian(year, month, 1);
    final last = DateTime(first.year, first.month, first.day + length - 1);
    final firstWeekday = material.firstDayOfWeekIndex; // 0 = Sunday
    final leading = (first.weekday % 7 - firstWeekday + 7) % 7;
    final span = first.month == last.month
        ? material.formatMonthYear(first)
        : '${material.formatMonthYear(first)} – ${material.formatMonthYear(last)}';
    final muted = theme.brightness == Brightness.dark
        ? Colors.grey.shade500
        : Colors.grey.shade600;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: canGoBack ? onPrevious : null,
                  tooltip: 'calendar_previous_month'.tr,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${'hijri_month_$month'.tr} $year',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        span,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: canGoForward ? onNext : null,
                  tooltip: 'calendar_next_month'.tr,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (int i = 0; i < 7; i++)
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        material.narrowWeekdays[(firstWeekday + i) % 7],
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: (firstWeekday + i) % 7 == 5
                              ? theme.colorScheme.primary
                              : muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 0.82,
              children: [
                for (int i = 0; i < leading; i++) const SizedBox.shrink(),
                for (int day = 1; day <= length; day++)
                  _cell(
                    context,
                    day,
                    DateTime(first.year, first.month, first.day + day - 1),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 16,
              runSpacing: 4,
              children: [
                _legend(
                  context,
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  'calendar_today'.tr,
                ),
                _legend(context, _dot(theme), 'calendar_legend_event'.tr),
                _legend(
                  context,
                  Text(
                    '1',
                    style: TextStyle(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  'calendar_legend_friday'.tr,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Widget _dot(ThemeData theme) => Container(
    width: 6,
    height: 6,
    decoration: const BoxDecoration(
      color: Color(0xFFE0A526),
      shape: BoxShape.circle,
    ),
  );

  Widget _legend(BuildContext context, Widget mark, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      mark,
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
    ],
  );

  Widget _cell(BuildContext context, int day, DateTime date) {
    final theme = Theme.of(context);
    final isToday = _sameDay(date, today);
    final isSelected = _sameDay(date, selected);
    final hasEvent = IslamicEvent.on(month, day).isNotEmpty;
    final isFriday = date.weekday == DateTime.friday;
    final primary = theme.colorScheme.primary;
    final foreground = isToday
        ? Colors.white
        : isFriday
        ? primary
        : theme.textTheme.bodyLarge?.color;
    final events = IslamicEvent.on(month, day).map((e) => e.key.tr).join(', ');
    return Semantics(
      button: true,
      selected: isSelected,
      label:
          '$day ${'hijri_month_$month'.tr} $year, '
          '${MaterialLocalizations.of(context).formatFullDate(date)}'
          '${events.isEmpty ? '' : ', $events'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onSelect(date),
        child: Container(
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: isToday ? primary : null,
            borderRadius: BorderRadius.circular(10),
            border: isSelected && !isToday
                ? Border.all(color: primary, width: 1.5)
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$day',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: foreground,
                      fontWeight: isFriday || isToday
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                  ),
                  Text(
                    '${date.day}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isToday ? Colors.white70 : Colors.grey.shade500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  SizedBox(
                    height: 6,
                    child: hasEvent ? _dot(theme) : const SizedBox(width: 6),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
