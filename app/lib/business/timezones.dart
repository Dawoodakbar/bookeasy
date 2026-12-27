/// The server lists some time zones under an older city name. The app shows
/// the newer name, but always sends the server's own name back.
const _newerNames = {
  'Africa/Asmera': 'Africa/Asmara',
  'America/Coral_Harbour': 'America/Atikokan',
  'America/Godthab': 'America/Nuuk',
  'Asia/Calcutta': 'Asia/Kolkata',
  'Asia/Katmandu': 'Asia/Kathmandu',
  'Asia/Rangoon': 'Asia/Yangon',
  'Asia/Saigon': 'Asia/Ho_Chi_Minh',
  'Atlantic/Faeroe': 'Atlantic/Faroe',
  'Europe/Kiev': 'Europe/Kyiv',
  'Pacific/Enderbury': 'Pacific/Kanton',
  'Pacific/Ponape': 'Pacific/Pohnpei',
  'Pacific/Truk': 'Pacific/Chuuk',
};

/// `America/New_York` becomes `America/New York`.
String displayTimezone(String timezone) =>
    (_newerNames[timezone] ?? timezone).replaceAll('_', ' ');

/// `America/New_York` becomes `New York`.
String timezoneCity(String timezone) =>
    displayTimezone(timezone).split('/').last;

/// Keeps the time zones whose old or new name contains every typed word, in
/// the order they are shown. Returns the server's names.
List<String> searchTimezones(List<String> timezones, String query) {
  final words = query.toLowerCase().split(RegExp(r'[\s_/]+'));
  return [
    for (final timezone in timezones)
      if (words.every(
        '$timezone ${displayTimezone(timezone)}'.toLowerCase().contains,
      ))
        timezone,
  ]..sort((a, b) => displayTimezone(a).compareTo(displayTimezone(b)));
}
