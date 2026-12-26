/// Myanmar public holidays 2026 (feature 52).
///
/// Dates are APPROXIMATE and subject to official announcement —
/// lunar-calendar festivals (Thingyan, Thadingyut, Tazaungdaing, Eid)
/// shift every year. The UI must always carry the wording that
/// schedules may differ; never present these as exact service changes.
class MyanmarHoliday {
  final String nameMm;
  final String nameEn;
  final DateTime start; // inclusive, date only
  final DateTime end; // inclusive, date only
  final bool approximate;

  const MyanmarHoliday({
    required this.nameMm,
    required this.nameEn,
    required this.start,
    required this.end,
    this.approximate = false,
  });

  bool contains(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return !d.isBefore(start) && !d.isAfter(end);
  }
}

DateTime _d(int month, int day) => DateTime(2026, month, day);

final List<MyanmarHoliday> myanmarHolidays2026 = [
  MyanmarHoliday(
    nameMm: 'နှစ်သစ်ကူးနေ့',
    nameEn: "New Year's Day",
    start: _d(1, 1),
    end: _d(1, 1),
  ),
  MyanmarHoliday(
    nameMm: 'လွတ်လပ်ရေးနေ့',
    nameEn: 'Independence Day',
    start: _d(1, 4),
    end: _d(1, 4),
  ),
  MyanmarHoliday(
    nameMm: 'ပြည်ထောင်စုနေ့',
    nameEn: 'Union Day',
    start: _d(2, 12),
    end: _d(2, 12),
  ),
  MyanmarHoliday(
    nameMm: 'တောင်သူလယ်သမားနေ့',
    nameEn: "Peasants' Day",
    start: _d(3, 2),
    end: _d(3, 2),
  ),
  MyanmarHoliday(
    nameMm: 'တပ်မတော်နေ့',
    nameEn: 'Armed Forces Day',
    start: _d(3, 27),
    end: _d(3, 27),
  ),
  MyanmarHoliday(
    nameMm: 'သင်္ကြန်',
    nameEn: 'Thingyan',
    start: _d(4, 13),
    end: _d(4, 16),
    approximate: true,
  ),
  MyanmarHoliday(
    nameMm: 'နှစ်ဆန်းတစ်ရက်နေ့',
    nameEn: 'Myanmar New Year',
    start: _d(4, 17),
    end: _d(4, 17),
    approximate: true,
  ),
  MyanmarHoliday(
    nameMm: 'အလုပ်သမားနေ့',
    nameEn: 'Labour Day',
    start: _d(5, 1),
    end: _d(5, 1),
  ),
  MyanmarHoliday(
    nameMm: 'အာဇာနည်နေ့',
    nameEn: "Martyrs' Day",
    start: _d(7, 19),
    end: _d(7, 19),
  ),
  MyanmarHoliday(
    nameMm: 'သီတင်းကျွတ်',
    nameEn: 'Thadingyut',
    start: _d(10, 25),
    end: _d(10, 27),
    approximate: true,
  ),
  MyanmarHoliday(
    nameMm: 'တန်ဆောင်တိုင်',
    nameEn: 'Tazaungdaing',
    start: _d(11, 23),
    end: _d(11, 24),
    approximate: true,
  ),
  MyanmarHoliday(
    nameMm: 'အမျိုးသားနေ့',
    nameEn: 'National Day',
    start: _d(12, 4),
    end: _d(12, 4),
    approximate: true,
  ),
  MyanmarHoliday(
    nameMm: 'ခရစ္စမတ်နေ့',
    nameEn: 'Christmas Day',
    start: _d(12, 25),
    end: _d(12, 25),
  ),
];

/// Holiday on [day], or null.
MyanmarHoliday? holidayOn(DateTime day) {
  for (final h in myanmarHolidays2026) {
    if (h.contains(day)) return h;
  }
  return null;
}

/// Holiday to warn about on [today]: one happening now, or starting
/// within [withinDays] days. Returns null otherwise.
MyanmarHoliday? upcomingHoliday(DateTime today, {int withinDays = 3}) {
  final d = DateTime(today.year, today.month, today.day);
  for (final h in myanmarHolidays2026) {
    if (h.contains(d)) return h;
    final daysUntil = h.start.difference(d).inDays;
    if (daysUntil > 0 && daysUntil <= withinDays) return h;
  }
  return null;
}

/// Banner wording — deliberately non-specific about service changes.
String holidayBannerMm(MyanmarHoliday h, DateTime today) {
  final d = DateTime(today.year, today.month, today.day);
  final daysUntil = h.start.difference(d).inDays;
  final when = h.contains(d)
      ? 'ဒီနေ့ ${h.nameMm} ရုံးပိတ်ရက် ဖြစ်ပါတယ်။'
      : daysUntil <= 3
      ? '${h.nameMm} ရုံးပိတ်ရက် နီးလာပါပြီ။'
      // Settings looks 60 days ahead; calling that "near" misleads,
      // so name the date instead.
      : '${h.nameMm} ရုံးပိတ်ရက်က ${h.start.month}/${h.start.day} မှာ ဖြစ်ပါတယ်။';
  return '$when ကား/ရထား အချိန်ဇယား ကွာနိုင်ပါတယ်။ '
      'ခရီးမစခင် စစ်ဆေးပါ။ (ရက်စွဲ အနီးစပ်ဆုံး)';
}
