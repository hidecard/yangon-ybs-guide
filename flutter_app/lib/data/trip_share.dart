/// Family share text (feature 45): a plain Burmese message sent via
/// the system share sheet. No server, no account, no live tracking —
/// just where the rider is now, at the moment they tap share.
const String kPlayStoreUrl =
    'https://play.google.com/store/apps/details?id=net.arkaryan.ybs_ai';

String buildTripShareText({
  required String nextStop,
  required String destination,
  required int remaining,
  String routeLabel = '',
  int? distanceMeters,
}) {
  final lines = <String>[
    'ကျွန်တော်/ကျွန်မ ခရီးသွားနေပါတယ် 🚌',
    if (routeLabel.trim().isNotEmpty) 'လိုင်း: ${routeLabel.trim()}',
    if (nextStop.trim().isNotEmpty)
      'နောက်မှတ်တိုင်: ${nextStop.trim()}'
      '${distanceMeters == null ? '' : ' (~$distanceMeters m)'}',
    if (destination.trim().isNotEmpty) 'ဆင်းမည့်မှတ်တိုင်: ${destination.trim()}',
    'ကျန်မှတ်တိုင်: $remaining ခု',
    '',
    'YBS AI app နဲ့ ပို့လိုက်တာပါ: $kPlayStoreUrl',
  ];
  return lines.join('\n');
}
