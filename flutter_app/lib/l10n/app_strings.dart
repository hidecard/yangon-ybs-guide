/// Minimal two-language string table for the app's main surfaces.
///
/// Burmese is the default and the original language of the app; English is
/// an opt-in alternative chosen in Settings (LocalStore.language). This is
/// intentionally NOT a full localization of every string in the app — it
/// covers the main navigation, home, find-route, plan-detail, favorites,
/// assistant composer, settings labels introduced alongside it, and the
/// trip-mode UI. Long-tail content (tips, about/privacy text, assistant
/// answers, stop/route data) stays Burmese, matching the data itself.
///
/// Usage: `final s = context.watch<AppState>().strings;` then `s.tabHome`.
/// When the setting is 'my' every getter returns exactly the Burmese text
/// the app shipped with, so default behaviour is unchanged.
class AppStrings {
  final bool en;
  const AppStrings._(this.en);

  factory AppStrings.of(bool english) => AppStrings._(english);

  /// Convenience for the common `language == 'en'` check.
  factory AppStrings.forLanguage(String language) =>
      AppStrings._(language == 'en');

  // ---- Bottom navigation / shell ----
  String get tabHome => en ? 'Home' : 'ပင်မ';
  String get tabAssistant => 'Assistant';
  String get tabRoutes => en ? 'Lines' : 'လိုင်းများ';
  String get tabFindRoute => en ? 'Find Route' : 'လမ်းကြောင်း';
  String get tabFavorites => en ? 'Favorites' : 'အကြိုက်';
  String get settings => en ? 'Settings' : 'ဆက်တင်များ';
  String get settingsTooltip => en ? 'Settings' : 'ဆက်တင်များ';
  String get currentPageHint => en ? 'Current page' : 'လက်ရှိစာမျက်နှာ';
  String get tapToOpenHint => en ? 'Tap to open' : 'ဖွင့်ရန်နှိပ်ပါ';

  // ---- Home ----
  String get homeTitle => en ? 'Yangon YBS Guide' : 'ရန်ကုန် YBS လမ်းညွှန်';
  String get homeSubtitle => en
      ? 'Bus lines, route finding and maps — all in one place'
      : 'ကားလိုင်းရှာဖွေခြင်း၊ လမ်းကြောင်းရှာခြင်းနှင့် မြေပုံကြည့်ရှုခြင်း — အားလုံးတစ်နေရာတည်း';
  String get homeFindRoute => en ? 'Find a Route' : 'လမ်းကြောင်း ရှာရန်';
  String get homeBusLines => en ? 'Bus Lines' : 'ကားလိုင်းများ';
  String get travelTips => en ? 'Travel Tips' : 'ခရီးသွားရန် အကြံပြုချက်များ';
  String get recentSearches => en ? 'Recent Searches' : 'မကြာခင် ရှာဖွေခဲ့';
  String get clearHistory => en ? 'Clear' : 'ဖယ်ရှားမည်';

  // ---- Find Route ----
  String get findRouteTitle => en ? 'Find a Route' : 'လမ်းကြောင်း ရှာရန်';
  String get originLabel => en ? 'Boarding stop' : 'စတင်မည့်မှတ်တိုင်';
  String get destinationLabel => en ? 'Alighting stop' : 'ဆင်းမည့်မှတ်တိုင်';
  String get pickOnMap => en ? 'Pick on map' : 'မြေပုံမှ ရွေးမယ်';
  String get nearMe => 'Near Me';
  String get searchRoute => en ? 'Search Route' : 'လမ်းကြောင်းရှာပါ';
  String get searching => en ? 'Searching...' : 'ရှာဖွေနေပါသည်...';
  String get includeReturnTitle =>
      en ? 'Include return-direction routes' : 'အသွား / အပြန် လမ်းကြောင်းပါ ရှာမည်';
  String get includeReturnSubtitle => en
      ? 'Also show the opposite direction of the same bus line'
      : 'တူညီသောကားလိုင်း၏ အခြားဘက်ဦးတည်ချက်ကိုလည်း ပြမည်';
  String get noRouteFound => en ? 'No route found' : 'လမ်းကြောင်း မတွေ့ပါ';
  String get noRouteFoundHint =>
      en ? 'Please check the stop names and try again' : 'မှတ်တိုင်အမည် မှန်၊ မမှန် ပြန်စစ်ပေးပါ';
  String get directRoute => en ? 'Direct' : 'တိုက်ရိုက်';
  String transferPill(int n) => en ? '$n transfer${n == 1 ? '' : 's'}' : '$n ဆင့်ပြောင်း';
  String get directRouteDesc =>
      en ? 'A route you can ride without changing buses' : 'တိုက်ရိုက်စီးနိုင်သော လမ်းကြောင်း';
  String transferRouteDesc(int n) => en
      ? 'A route with $n bus change${n == 1 ? '' : 's'}'
      : '$n ကြိမ် ကားပြောင်းစီးရမည့် လမ်းကြောင်း';
  String estimatedDistance(String km) =>
      en ? 'Estimated distance $km km' : 'ခန့်မှန်းအကွာအဝေး $km km';
  String estimatedTimeStops(int minutes, int stops) => en
      ? 'About $minutes min • $stops stops to ride'
      : 'ခန့်မှန်းကြာချိန် $minutes မိနစ်ခန့် • စီးရမည့် မှတ်တိုင် $stops ခု';
  String get rideLabel => en ? 'Ride' : 'စီးရန်';
  String walkLeg(String from, String to, int meters, int minutes) => en
      ? '🚶 Walk $meters m from $from to $to ($minutes min)'
      : '🚶 $from မှ $to သို့ $meters m လမ်းလျှောက် ($minutes မိနစ်)';
  String get viewMapDetail => en ? 'View map & details' : 'မြေပုံနှင့် အသေးစိတ်ကြည့်ရန်';
  String lineStopsChip(String name) =>
      en ? '$name line — view stops' : '$name လိုင်း — မှတ်တိုင်စာရင်း ကြည့်ရန်';

  // ---- Route plan detail ----
  String get planDetailTitle => 'Route Plan Detail';
  String transfersLabel(int n) => en ? '$n Transfers' : 'ကားပြောင်း $n ကြိမ်';
  String summaryMinutes(int m) => en ? 'About $m min' : 'ခန့်မှန်း $m မိနစ်';
  String get summaryDirect => en ? 'Direct' : 'တိုက်ရိုက်';
  String summaryTransfers(int n) =>
      en ? '$n change${n == 1 ? '' : 's'}' : '$n ကြိမ် ပြောင်းစီးရန်';
  String summaryStops(int n) => en ? '$n stops' : 'မှတ်တိုင် $n ခု';

  // ---- Trip mode ----
  String get startTrip => en ? 'Start Trip' : 'ခရီးစပါ';
  String get endTrip => en ? 'End Trip' : 'ခရီးရပ်မယ်';
  String get tripInProgress => en ? 'Trip in progress' : 'ခရီးသွားနေဆဲပါ';
  String get nextStop => en ? 'Next stop' : 'နောက် မှတ်တိုင်';
  String stopsRemaining(int n) => en ? '$n stops left' : 'ကျန် $n မှတ်တိုင်';
  String get tripStarted =>
      en ? 'Trip started — stops will be announced as you approach them'
          : 'ခရီးစပါပြီ — မှတ်တိုင်နီးလာရင် အလိုအလျောက် ကြေညာပေးပါမယ်';
  String get tripEnded => en ? 'Trip ended' : 'ခရီးရပ်လိုက်ပါပြီ';
  String get locationPermissionNeeded =>
      en ? 'Location permission is required to start a trip'
          : 'ခရီးစရန် တည်နေရာ permission လိုအပ်ပါသည်';
  String get overlayPermissionTitle =>
      en ? 'Show floating overlay?' : 'Floating overlay ပြမလား?';
  String get overlayPermissionBody => en
      ? 'The overlay shows the next stop and remaining distance on top of other apps while you travel. Android needs the "Display over other apps" permission for this.'
      : 'Overlay က ခရီးသွားနေစဉ် အခြား app များပေါ်မှာ နောက် မှတ်တိုင်နှင့် ကျန်အကွာအဝေးကို ပြပေးပါမယ်။ ဒီအတွက် Android ရဲ့ "အခြား app များပေါ်တွင် ပြသခွင့်" permission လိုအပ်ပါတယ်။';
  String get overlayPermissionGrant =>
      en ? 'Grant permission' : 'ခွင့်ပြုချက် တောင်းမည်';
  String get overlayPermissionSkip => en ? 'Not now' : 'နောက်မှ';

  // ---- Favorites ----
  String get favoritesTitle => en ? 'Favorites' : 'အကြိုက်များ';
  String get favoritesEmpty => en
      ? 'Save stops, lines or trips to open them quickly from here.'
      : 'မှတ်တိုင်၊ လိုင်း သို့မဟုတ် ခရီးစဉ်များကို သိမ်းဆည်းပြီး ဤနေရာမှ အမြန်ဖွင့်နိုင်ပါသည်။';
  String get savedTrips => en ? 'Saved Trips' : 'သိမ်းဆည်းထားသော ခရီးစဉ်များ';
  String get savedTripsHint => en
      ? 'Drag the handle on the right of a card to reorder • Tap the pencil to rename • Tap a card to open the route'
      : 'အစဉ်ပြောင်းရန် ကတ်ညာဘက်က လက်ကိုင်ကို ဆွဲပါ • အမည်ပြောင်းရန် ခဲတံခလုတ်ကို နှိပ်ပါ • ကတ်ကို တစ်ချက်နှိပ်ရင် လမ်းကြောင်း ဖွင့်ပါမယ်';
  String get favStopsTitle => en ? 'Favorite Stops' : 'အကြိုက်မှတ်တိုင်များ';
  String get favRoutesTitle => en ? 'Favorite Lines' : 'အကြိုက်လိုင်းများ';
  String get renameTrip => en ? 'Rename trip' : 'ခရီးစဉ် အမည်ပြောင်းရန်';

  // ---- Assistant ----
  String get assistantHint =>
      en ? 'Type your question...' : 'မေးမြန်းလိုသည်များကို ရိုက်ထည့်ပါ...';

  // ---- Settings (new/changed labels) ----
  String get languageTitle => en ? 'Language' : 'ဘာသာစကား';
  String get languageSubtitle =>
      en ? 'App language — မြန်မာ / English' : 'App ဘာသာစကား — မြန်မာ / English';
  String get languageBurmese => 'မြန်မာ';
  String get languageEnglish => 'English';
  String get gpsIntervalTitle => en ? 'GPS check interval' : 'GPS စစ်ဆေးမှု ကြားကာလ';
  String get gpsIntervalHint => en
      ? 'How often GPS is checked for arrival alerts and trip tracking. Shorter intervals are more accurate but use more battery. With Battery Saver on, the interval is tripled (at least 90 s, at most 180 s).'
      : 'Arrival Alert နှင့် ခရီးနောက်လိုက်မှုအတွက် GPS ကို ဘယ်နှစ်စက္ကန့်တစ်ခါ စစ်မလဲ။ ကြားကာလတိုလေ တိကျလေဖြစ်သော်လည်း battery ပိုကုန်ပါတယ်။ Battery Saver ဖွင့်ထားရင် ကြားကာလကို ၃ ဆ (အနည်းဆုံး 90 စက္ကန့်၊ အများဆုံး 180 စက္ကန့်) ဖြစ်သွားပါမယ်။';
  String secondsLabel(int s) => en ? '$s s' : '$s စက္ကန့်';
  String get overlayToggleTitle => en ? 'Show floating overlay' : 'Floating overlay ပြပါ';
  String get overlayToggleSubtitle => en
      ? 'While a trip is active, show the next stop and remaining distance over other apps (needs the "Display over other apps" permission, asked when a trip starts)'
      : 'ခရီးသွားနေစဉ် အခြား app များပေါ်မှာ နောက် မှတ်တိုင်နှင့် ကျန်အကွာအဝေးကို ပြပါ ("အခြား app များပေါ်တွင် ပြသခွင့်" လိုအပ်ပြီး ခရီးစချိန်မှာ တောင်းပါမယ်)';

  // ---- Common buttons ----
  String get save => en ? 'Save' : 'သိမ်းမည်';
  String get cancel => en ? 'Cancel' : 'မလုပ်တော့ပါ';
  String get close => en ? 'Close' : 'ပိတ်မည်';
  String get delete => en ? 'Delete' : 'ဖျက်မည်';
  String get start => en ? 'Start' : 'စမည်';
  String get stop => en ? 'Stop' : 'ရပ်မည်';
}
