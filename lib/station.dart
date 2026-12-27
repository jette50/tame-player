/// "Raleigh North Carolina NBC 5 - WRAL HD" is too long for the guide, and the end of it is what matters.
/// The station goes first, and the place goes small underneath: ("NBC 5 WRAL", "Raleigh, NC").
/// Any other name comes back as it was, with no place.
(String, String) stationName(String name) => _seen[name] ??= _split(name);
final Map<String, (String, String)> _seen = {};

const _states = {
  'alabama': 'AL', 'alaska': 'AK', 'arizona': 'AZ', 'arkansas': 'AR', 'california': 'CA', 'colorado': 'CO', 'connecticut': 'CT', 'delaware': 'DE',
  'florida': 'FL', 'georgia': 'GA', 'hawaii': 'HI', 'idaho': 'ID', 'illinois': 'IL', 'indiana': 'IN', 'iowa': 'IA', 'kansas': 'KS', 'kentucky': 'KY',
  'louisiana': 'LA', 'maine': 'ME', 'maryland': 'MD', 'massachusetts': 'MA', 'michigan': 'MI', 'minnesota': 'MN', 'mississippi': 'MS', 'missouri': 'MO',
  'montana': 'MT', 'nebraska': 'NE', 'nevada': 'NV', 'new hampshire': 'NH', 'new jersey': 'NJ', 'new mexico': 'NM', 'new york': 'NY',
  'north carolina': 'NC', 'north dakota': 'ND', 'ohio': 'OH', 'oklahoma': 'OK', 'oregon': 'OR', 'pennsylvania': 'PA', 'rhode island': 'RI',
  'south carolina': 'SC', 'south dakota': 'SD', 'tennessee': 'TN', 'texas': 'TX', 'utah': 'UT', 'vermont': 'VT', 'virginia': 'VA', 'washington': 'WA',
  'west virginia': 'WV', 'wisconsin': 'WI', 'wyoming': 'WY',
};
final _net = RegExp(r'^(.+?)[\s,\-–|:]+((?:NBC|ABC|CBS|FOX|PBS|CW|ION|MYTV|MyNetworkTV|MNT|Telemundo|Univision)\b.*)$', caseSensitive: false);
final _codes = _states.values.toSet();

(String, String) _split(String name) {
  final m = _net.firstMatch(name.trim());
  if (m == null) return (name, '');
  final where = m[1]!.replaceAll(RegExp(r'[,\s]+'), ' ').trim(), low = where.toLowerCase();
  String? city, code;
  for (final e in _states.entries) {
    if (low.endsWith(' ${e.key}') && (code == null || e.key.length > _long(code).length)) {
      code = e.value;
      city = where.substring(0, where.length - e.key.length - 1);
    }
  }
  if (code == null) {
    final at = where.lastIndexOf(' ');
    if (at > 0 && _codes.contains(where.substring(at + 1))) {
      code = where.substring(at + 1);
      city = where.substring(0, at);
    }
  }
  if (code == null || city == null || city.trim().isEmpty) return (name, ''); // not a place after all
  final what = m[2]!
      .replaceAll(RegExp(r'\s*[\-–]\s*'), ' ')
      .replaceAll(RegExp(r'\s+(UHD|FHD|HD|SD|HEVC|4K|\d{3,4}p)\b', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  return (what, '${city.trim()}, $code');
}

String _long(String code) => _states.entries.firstWhere((e) => e.value == code).key;
