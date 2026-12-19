import 'model.dart';

/// "From this date, C4B is called Gridnova". Entries before the date keep
/// the old name; new ones use the new name.
class CompanyRename {
  CompanyRename({
    required this.from,
    required this.to,
    required DateTime fromDate,
  }) : fromDate = dateOnly(fromDate);

  final String from;
  final String to;
  final DateTime fromDate;

  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'date': fromDate.toIso8601String().substring(0, 10),
  };

  static CompanyRename fromJson(Map<String, Object?> j) {
    final p = (j['date'] as String).split('-').map(int.parse).toList();
    return CompanyRename(
      from: j['from'] as String,
      to: j['to'] as String,
      fromDate: DateTime.utc(p[0], p[1], p[2]),
    );
  }
}

/// How companies (the "entity" on an entry) relate: which ones are shown
/// together, and which names replaced which. Nothing here rewrites history:
/// entries keep the name they were saved with.
class Companies {
  Companies({Map<String, String>? groups, List<CompanyRename>? renames})
    : groups = groups ?? {},
      renames = renames ?? [];

  /// Company → the company it's shown under, e.g. Gridnova → C4B.
  final Map<String, String> groups;
  final List<CompanyRename> renames;

  bool _same(String a, String b) => normalizeName(a) == normalizeName(b);

  /// The name a new entry dated [date] should use: "C4B" becomes "Gridnova"
  /// from the rename date on.
  String nameOn(String entity, DateTime date) {
    var e = entity;
    final day = dateOnly(date);
    for (var hop = 0; hop < 5; hop++) {
      final r = renames
          .where((r) => _same(r.from, e) && !day.isBefore(r.fromDate))
          .firstOrNull;
      if (r == null) break;
      e = r.to;
    }
    return e;
  }

  /// Today's name for a company, following every rename.
  String currentName(String entity) {
    var e = entity;
    for (var hop = 0; hop < 5; hop++) {
      final r = renames.where((r) => _same(r.from, e)).firstOrNull;
      if (r == null) break;
      e = r.to;
    }
    return e;
  }

  /// The heading a company's totals sit under, e.g. Gridnova → C4B, and
  /// after C4B is replaced by Gridnova, both → Gridnova.
  String groupOf(String entity) {
    var e = currentName(entity);
    for (var hop = 0; hop < 5; hop++) {
      final g = groups.entries.where((x) => _same(x.key, e)).firstOrNull;
      if (g == null || _same(g.value, e)) break;
      final next = currentName(g.value);
      if (_same(next, e)) break;
      e = next;
    }
    return e;
  }

  /// Replaced on or before [date], so not offered for new entries.
  bool isRetired(String entity, DateTime date) => renames.any(
    (r) => _same(r.from, entity) && !dateOnly(date).isBefore(r.fromDate),
  );

  bool get isEmpty => groups.isEmpty && renames.isEmpty;

  Map<String, Object?> toJson() => {
    'groups': {...groups},
    'renames': [for (final r in renames) r.toJson()],
  };

  static Companies fromJson(Map<String, Object?>? j) => j == null
      ? Companies()
      : Companies(
          groups: {...?(j['groups'] as Map?)?.cast<String, String>()},
          renames: [
            for (final r in (j['renames'] as List?) ?? const [])
              CompanyRename.fromJson((r as Map).cast<String, Object?>()),
          ],
        );
}
