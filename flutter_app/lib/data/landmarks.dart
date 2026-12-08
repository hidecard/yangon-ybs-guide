import '../models.dart';
import 'route_finder.dart' show getDistance;

/// A well-known Yangon place that is not itself a bus stop name. Users
/// ask the Assistant for places ("ဆူးလေကနေ…") far more often than for
/// exact stop names, so a small built-in table maps each landmark to the
/// nearest actual stop in the loaded data at query time.
///
/// Coordinates are approximate landmark locations (hand-picked, accurate
/// to a few hundred metres — enough to pick the right nearest stop).
class Landmark {
  final String nameMm;
  final List<String> aliases;
  final double lat;
  final double lng;

  const Landmark({
    required this.nameMm,
    required this.aliases,
    required this.lat,
    required this.lng,
  });
}

const List<Landmark> kYangonLandmarks = [
  Landmark(
    nameMm: 'ဆူးလေ',
    aliases: ['ဆူးလေ', 'ဆူးလေဘုရား', 'Sule', 'Sule Pagoda'],
    lat: 16.7744,
    lng: 96.1588,
  ),
  Landmark(
    nameMm: 'မဟာဗန္ဓုလပန်းခြံ',
    aliases: ['မဟာဗန္ဓုလပန်းခြံ', 'Maha Bandula Park'],
    lat: 16.7720,
    lng: 96.1580,
  ),
  Landmark(
    nameMm: 'ရွှေတိဂုံ',
    aliases: ['ရွှေတိဂုံ', 'ရွှေတိဂုံဘုရား', 'Shwedagon', 'Shwedagon Pagoda'],
    lat: 16.7984,
    lng: 96.1496,
  ),
  Landmark(
    nameMm: 'ဗိုလ်ချုပ်စျေး',
    aliases: ['ဗိုလ်ချုပ်စျေး', 'ဗိုလ်ချုပ်အောင်ဆန်းစျေး', 'Bogyoke Market', 'Bogyoke'],
    lat: 16.7803,
    lng: 96.1556,
  ),
  Landmark(
    nameMm: 'Junction City',
    aliases: ['Junction City', 'ဂျန်းရှင်းစီးတီး'],
    lat: 16.7823,
    lng: 96.1540,
  ),
  Landmark(
    nameMm: 'Myanmar Plaza',
    aliases: ['Myanmar Plaza', 'မြန်မာပလာဇာ'],
    lat: 16.8295,
    lng: 96.1570,
  ),
  Landmark(
    nameMm: 'လှည်းတန်း',
    aliases: ['လှည်းတန်း', 'Hledan'],
    lat: 16.8280,
    lng: 96.1300,
  ),
  Landmark(
    nameMm: 'ဘူတာကြီး',
    aliases: ['ဘူတာကြီး', 'ရန်ကုန်ဘူတာကြီး', 'Yangon Central Station', 'Central Station'],
    lat: 16.7812,
    lng: 96.1617,
  ),
  Landmark(
    nameMm: 'အောင်ဆန်းကွင်း',
    aliases: ['အောင်ဆန်းကွင်း', 'အောင်ဆန်းအားကစားကွင်း', 'Aung San Stadium'],
    lat: 16.7836,
    lng: 96.1670,
  ),
  Landmark(
    nameMm: 'ကန်တော်ကြီး',
    aliases: ['ကန်တော်ကြီး', 'Kandawgyi'],
    lat: 16.7955,
    lng: 96.1660,
  ),
  Landmark(
    nameMm: 'အင်းလျားကန်',
    aliases: ['အင်းလျားကန်', 'အင်းလျား', 'Inya Lake', 'Inya'],
    lat: 16.8350,
    lng: 96.1450,
  ),
  Landmark(
    nameMm: 'လေဆိပ်',
    aliases: ['လေဆိပ်', 'ရန်ကုန်အပြည်ပြည်ဆိုင်ရာလေဆိပ်', 'Airport', 'Yangon Airport'],
    lat: 16.9073,
    lng: 96.1330,
  ),
  Landmark(
    nameMm: 'အောင်မင်္ဂလာ',
    aliases: ['အောင်မင်္ဂလာ', 'အောင်မင်္ဂလာအဝေးပြေးဂိတ်', 'Aung Mingalar'],
    lat: 16.9290,
    lng: 96.1690,
  ),
  Landmark(
    nameMm: 'ဒဂုန်စင်တာ',
    aliases: ['ဒဂုန်စင်တာ', 'Dagon Centre', 'Dagon Center'],
    lat: 16.8055,
    lng: 96.1410,
  ),
  Landmark(
    nameMm: 'ပုလဲကွန်ဒို',
    aliases: ['ပုလဲကွန်ဒို', 'Pearl Condo'],
    lat: 16.8125,
    lng: 96.1545,
  ),
  Landmark(
    nameMm: 'ဗိုလ်တစ်ထောင်',
    aliases: ['ဗိုလ်တစ်ထောင်', 'ဗိုလ်တစ်ထောင်ဘုရား', 'Botahtaung'],
    lat: 16.7684,
    lng: 96.1717,
  ),
  Landmark(
    nameMm: 'ရန်ကုန်တက္ကသိုလ်',
    aliases: ['ရန်ကုန်တက္ကသိုလ်', 'Yangon University'],
    lat: 16.8300,
    lng: 96.1365,
  ),
  Landmark(
    nameMm: 'Junction Square',
    aliases: ['Junction Square', 'ဂျန်းရှင်းစကွဲ'],
    lat: 16.8168,
    lng: 96.1295,
  ),
  Landmark(
    nameMm: 'ပြည်သူ့ရင်ပြင်',
    aliases: ['ပြည်သူ့ရင်ပြင်', "People's Square", 'People Square'],
    lat: 16.7940,
    lng: 96.1430,
  ),
];

/// Whether [value] consists solely of Latin letters, digits, spaces and
/// common punctuation — such aliases are matched case-insensitively so
/// "sule", "SULE" and "Sule" all resolve to the same landmark.
bool _isLatinAlias(String value) =>
    value.runes.every((r) => r < 0x80);

/// Returns the landmark whose alias appears in [text] (longest alias
/// wins, so "ဆူးလေဘုရား" beats "ဆူးလေ"), or null. Latin-script aliases
/// match case-insensitively; Burmese aliases match exactly.
Landmark? findLandmarkInText(String text) {
  final lowerText = text.toLowerCase();
  Landmark? best;
  var bestLen = 0;
  for (final landmark in kYangonLandmarks) {
    for (final alias in landmark.aliases) {
      if (alias.length <= bestLen) continue;
      final hit = _isLatinAlias(alias)
          ? lowerText.contains(alias.toLowerCase())
          : text.contains(alias);
      if (hit) {
        best = landmark;
        bestLen = alias.length;
      }
    }
  }
  return best;
}

/// The stop in [stops] geographically closest to ([lat], [lng]).
BusStop? nearestStopTo(List<BusStop> stops, double lat, double lng) {
  BusStop? best;
  var bestDist = double.infinity;
  for (final s in stops) {
    final d = getDistance(lat, lng, s.lat, s.lng);
    if (d < bestDist) {
      bestDist = d;
      best = s;
    }
  }
  return best;
}
