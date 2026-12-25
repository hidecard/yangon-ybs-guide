/// Daily YBS tips (feature 37): one short Burmese tip per day,
/// rotating through the list. Pure logic so rotation/scheduling is
/// unit-testable without the notification plugin.
const List<String> kDailyTipsMm = [
  'ခရီးမစခင် လမ်းကြောင်းကို အကြိုက်စာရင်းမှာ သိမ်းထားရင် နောက်တစ်ခါ မြန်မြန် ရှာလို့ရပါတယ်။',
  'Trip Mode ဖွင့်ထားရင် ဆင်းမယ့် မှတ်တိုင် နီးလာတဲ့အခါ အသံနဲ့ သတိပေးပါမယ်။',
  'Offline အသံ pack ကြိုဒေါင်းထားရင် internet မရှိလည်း မှတ်တိုင် ကြေညာချက် ကြားရပါမယ်။',
  'Assistant ကို "မြေနီကုန်းကနေ ဆူးလေကို" လို့ မေးရင် လမ်းကြောင်း တန်းပြပေးပါမယ်။',
  'မနက် ရုံးတက်/ညနေ ရုံးဆင်း အချိန်တွေမှာ ကားပိုကြပ်တတ်လို့ အချိန် ပိုခွာပြီး ထွက်ပါ။',
  'အနီးဆုံး မှတ်တိုင် ကြည့်ချင်ရင် Home မှာ GPS ဖွင့်ပြီး ကြည့်လို့ရပါတယ်။',
  'ကားပေါ် တက်ပြီးရင် ကိုယ့်ပစ္စည်း ကိုယ်သတိထားပါ၊ ဖုန်းကို လက်မှာ မြဲမြဲ ကိုင်ထားပါ။',
  'ပြောင်းစီးရမယ့် လမ်းကြောင်းဆိုရင် ပြောင်းစီးမယ့် မှတ်တိုင်ကို ကြိုမှတ်ထားပါ။',
  'မိုးရွာတဲ့နေ့တွေမှာ ကားနှေးတတ်လို့ ခရီးချိန် ပိုတွက်ထားပါ။',
  'မှတ်တိုင်မှာ စောင့်နေတုန်း ကားလိုင်း နံပါတ်ကို သေချာ ကြည့်ပြီးမှ တက်ပါ။',
  'Floating Bar ဖွင့်ထားရင် တခြား app သုံးနေရင်းလည်း နောက်မှတ်တိုင် မြင်ရပါမယ်။',
  'ရထားနဲ့ ကား ပေါင်းစီးရင် အချိန်ကုန် သက်သာတတ်ပါတယ်၊ Assistant မှာ မေးကြည့်ပါ။',
  'ဆင်းခါနီးရင် တံခါးနား ကြိုရွှေ့ထားရင် လူများတဲ့အချိန် လွယ်ပါတယ်။',
  'ကားခ အကြွေဆောင်ထားရင် တက်တဲ့အခါ မြန်ပါတယ်။',
  'ညအချိန် ခရီးသွားရင် မှတ်တိုင် အလင်းရောင် ရှိတဲ့နေရာမှာ စောင့်ပါ။',
  'Data အသစ် ရှိမရှိ Settings → Application Data မှာ စစ်လို့ရပါတယ်။',
  'အကြိုက်ဆုံး မှတ်တိုင်ကို ကြယ်နှိပ် သိမ်းထားရင် Favorites မှာ တန်းတွေ့ပါမယ်။',
  'လမ်းလျှောက် လမ်းညွှန် လိုချင်ရင် မှတ်တိုင် အသေးစိတ်ကနေ ဖွင့်လို့ရပါတယ်။',
  'Arrival Alert အကွာအဝေးကို ကိုယ်နဲ့ ကိုက်အောင် Settings မှာ ပြင်လို့ရပါတယ်။',
  'ကားပေါ်မှာ ထိုင်ခုံ လိုအပ်တဲ့ လူကြီး/ကိုယ်ဝန်ဆောင်တွေကို နေရာပေးပါ။',
  'ခရီးစဉ်ကို သူငယ်ချင်းဆီ ပို့ချင်ရင် လမ်းကြောင်း အသေးစိတ်ကို screenshot ရိုက်ပို့ပါ။',
  'GPS ပိတ်ထားရင် အနီးဆုံး မှတ်တိုင်နဲ့ Trip Mode အလုပ်မလုပ်ပါဘူး။',
  'အသံ မကြားရရင် Settings → အသံနှင့် Vibration မှာ အသံ စမ်းကြည့်ပါ။',
  'မှတ်တိုင် နာမည် မသိရင် အနီးအနားက ထင်ရှားတဲ့ နေရာ နာမည်နဲ့ Assistant ကို မေးပါ။',
  'ကားကြပ်ချိန်မှာ တိုက်ရိုက်လိုင်း မရှိရင် ပြောင်းစီးတဲ့ လမ်းကြောင်းက ပိုမြန်တတ်ပါတယ်။',
  'ဖုန်း battery နည်းနေရင် Trip Mode က battery ပိုစားတတ်တာ သတိထားပါ။',
  'ဆင်းမယ့် မှတ်တိုင် လွန်သွားရင် နောက်မှတ်တိုင်မှာ ဆင်းပြီး ပြန်စီးလို့ ရပါတယ်။',
  'အရေးပေါ် နံပါတ်တွေကို Settings → အရေးပေါ် နံပါတ်များ မှာ တစ်ချက်နှိပ် ခေါ်လို့ရပါတယ်။',
  'ရထား အချိန်ဇယားကို Train tab မှာ ကြည့်လို့ရပါတယ်။',
  'နေ့တိုင်း ခရီးသွားတဲ့ လမ်းကြောင်းဆိုရင် အချိန်ခွာပြီး ထွက်တဲ့ အကျင့် လုပ်ထားပါ။',
];

/// Tip for a calendar [date]: rotates by day-of-epoch so consecutive
/// days never repeat until the whole list has cycled.
String dailyTipForDate(DateTime date) {
  final day = DateTime.utc(date.year, date.month, date.day)
      .difference(DateTime.utc(2024, 1, 1))
      .inDays;
  return kDailyTipsMm[day % kDailyTipsMm.length];
}

/// The next [count] daily-tip fire times (local wall clock [hour]:00),
/// starting today if that time is still ahead, otherwise tomorrow.
List<DateTime> nextDailyTipTimes(DateTime now, {int count = 30, int hour = 8}) {
  var first = DateTime(now.year, now.month, now.day, hour);
  if (!first.isAfter(now)) {
    first = first.add(const Duration(days: 1));
  }
  return [
    for (var i = 0; i < count; i++) first.add(Duration(days: i)),
  ];
}
