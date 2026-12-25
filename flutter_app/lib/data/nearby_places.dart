/// Nearby-place categories shown on Stop Detail (feature 30).
///
/// There is no places backend/API key in the app, so these are search
/// categories only: tapping one opens an external maps search centered
/// on the stop. No place names or distances are invented here — the
/// maps app shows whatever is actually nearby.
class NearbyPlaceCategory {
  final String labelMm;

  /// Query term sent to the maps search (English works best in
  /// Google Maps; the UI label stays Burmese).
  final String query;

  const NearbyPlaceCategory(this.labelMm, this.query);
}

const List<NearbyPlaceCategory> kNearbyPlaceCategories = [
  NearbyPlaceCategory('ဈေး', 'market'),
  NearbyPlaceCategory('ဆေးရုံ / ဆေးခန်း', 'hospital clinic'),
  NearbyPlaceCategory('ကျောင်း', 'school'),
  NearbyPlaceCategory('ဘဏ် / ATM', 'bank ATM'),
  NearbyPlaceCategory('စားသောက်ဆိုင်', 'restaurant'),
  NearbyPlaceCategory('ဆေးဆိုင်', 'pharmacy'),
];

/// Google Maps search URL for [category] around a stop at ([lat], [lng]).
Uri nearbyPlacesSearchUri(NearbyPlaceCategory category, double lat, double lng) {
  return Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': '${category.query} near $lat,$lng',
  });
}
