// Two-way sync between Nectar and a Google Sheet, worked out without
// touching anything: given what the sheet looks like now, what Nectar has,
// and what both looked like after the last sync, decide what to write to
// the sheet and what to bring back for you to approve.
//
// Every row Nectar knows gets its id in a "Nectar ID" column at the end, so
// rows are matched by id, never by guessing. Rows without an id (typed in
// the sheet, or there before the first sync) are matched to Nectar's
// records by content once, then labelled.
import 'values.dart';

/// A tab as read from Sheets (formulas as "=...", dates as day numbers).
class TabSnapshot {
  TabSnapshot(
    this.name,
    this.rows, {
    this.sheetId,
    this.rowCount,
    this.colCount,
  });
  final String name;
  final List<List<Object?>> rows;
  final int? sheetId;

  /// Columns in the grid (the id column may need one more).
  final int? colCount;

  /// Rows in the tab's grid (Sheets needs more added past it).
  final int? rowCount;

  Object? cell(int r, int c) {
    if (r < 0 || r >= rows.length) return null;
    final row = rows[r];
    return c < row.length ? row[c] : null;
  }
}

/// A record as one row: header -> value (text, number, date, true/false).
typedef Cells = Map<String, Object?>;

/// What reading a sheet row gave.
class Parsed {
  Parsed(this.record, [this.issues = const []]);
  Parsed.bad(this.issues) : record = null;
  final Object? record;
  final List<String> issues;
  bool get ok => record != null && issues.isEmpty;
}

/// One tab's mapping. Implementations live next to the data they map.
abstract class TabAdapter {
  String get tab;

  /// Columns Nectar fills, in order. Every other column is left alone.
  List<String> get inputs;

  /// Columns Nectar writes but never reads back (a link to the bill):
  /// changes typed there are written over, never brought in. Added at the
  /// end if the sheet doesn't have them.
  List<String> get outputs => const [];
  Set<String> get dateHeaders => const {};

  /// Nectar's records for this tab, by id.
  Map<String, Object> records();
  Cells toCells(Object record);

  /// Reads a row. [id] is the row's Nectar ID if it has one.
  Parsed parse(Cells c, {String? id});

  /// Rows that aren't records (a TOTAL row, a note).
  bool skip(Cells c) => false;

  /// A loose key for matching an unlabelled row to a record on first sync
  /// (e.g. date + amount + account). Null: match exact content only.
  String? matchKey(Cells c) => null;

  /// An unlabelled row that's already been replaced in Nectar (a tracker
  /// payment you settled with the bank's entries): remove it from the sheet.
  bool replaced(Cells c) => false;

  /// How a record reads in a list ("12 Nov · Lunch · ₹250").
  String describe(Cells c);

  /// A tab the sheet may not have: skipped then, not an error.
  bool get optional => false;

  /// Where this table's sync state is kept. Two tables in one tab need
  /// a key each.
  String get key => tab;

  /// A table beside another in the same tab: only the columns from the
  /// [fromHeader] heading to the [toHeader] heading are this table's. Rows
  /// are never deleted (that would cut through the other table): a record
  /// taken out clears its own cells.
  String? get fromHeader => null;
  String? get toHeader => null;
  bool get sideBySide => fromHeader != null || toHeader != null;

  /// The heading of the hidden column that holds each row's id.
  String get idColumn => idHeader;

  /// Single values beside a label above the table ("Monthly Limit" next to
  /// 60000): label -> Nectar's value. Synced both ways like rows.
  Map<String, Object?> fixedValues() => const {};

  /// Reads a fixed value from the sheet: a [FixedValue] record, or issues.
  Parsed parseFixed(String label, Object? value) =>
      Parsed(FixedValue(label, value));
}

/// A single value beside a label in a tab (see [TabAdapter.fixedValues]).
class FixedValue {
  FixedValue(this.label, this.value);
  final String label;
  final Object? value;
}

/// What changed in the sheet, waiting for you.
enum ChangeKind {
  /// A new row in the sheet.
  added,

  /// A row you changed in the sheet.
  changed,

  /// A row you deleted from the sheet.
  removed,

  /// Changed in both since the last sync: pick one.
  both,
}

class SheetChange {
  SheetChange({
    required this.kind,
    required this.tab,
    this.row,
    this.id,
    this.sheet,
    this.parsed,
    this.nectar,
    this.nectarRecord,
    required this.canon,
    required this.title,
    String? stateKey,
  }) : stateKey = stateKey ?? tab;
  final ChangeKind kind;
  final String tab;

  /// Where its table keeps its sync state ([TabAdapter.key]).
  final String stateKey;

  /// The sheet row (0-based), if the row exists.
  final int? row;
  final String? id;
  final Cells? sheet;
  final Parsed? parsed;
  final Cells? nectar;
  final Object? nectarRecord;

  /// The sheet row's content key, for "ignore this row".
  final String canon;
  final String title;

  /// "Antcep - Current: Receipts row 9".
  String get key => '$tab|${id ?? canon}';

  /// Fields that differ: header -> (Nectar, sheet).
  Map<String, (String, String)> get differences {
    final out = <String, (String, String)>{};
    final a = nectar ?? const {};
    final b = sheet ?? const {};
    for (final h in {...a.keys, ...b.keys}) {
      final x = norm(a[h]), y = norm(b[h]);
      if (x != y) out[h] = (x, y);
    }
    return out;
  }
}

class CellWrite {
  CellWrite(this.row, this.col, this.value);
  final int row, col;
  final Object? value;
}

class NewRow {
  NewRow(this.id, this.values);
  final String id;

  /// Column -> value for every input column.
  final Map<int, Object?> values;
}

/// What a tab remembers between syncs (kept on the device that syncs).
class TabState {
  TabState({
    Map<String, String>? synced,
    Set<String>? force,
    Set<String>? ignored,
  }) : synced = synced ?? {},
       force = force ?? {},
       ignored = ignored ?? {};

  /// Each record's content when the sheet and Nectar last agreed.
  final Map<String, String> synced;

  /// Records to write as Nectar has them, over what the sheet says.
  final Set<String> force;

  /// Sheet rows (by content) you said to leave alone.
  final Set<String> ignored;

  Map<String, Object?> toJson() => {
    'synced': synced,
    'force': [...force],
    'ignored': [...ignored],
  };

  factory TabState.fromJson(Map<String, Object?>? j) => TabState(
    synced: {...?(j?['synced'] as Map?)?.cast<String, String>()},
    force: {...?(j?['force'] as List?)?.cast<String>()},
    ignored: {...?(j?['ignored'] as List?)?.cast<String>()},
  );
}

class TabPlan {
  TabPlan(
    this.tab, {
    String? key,
    this.idName = idHeader,
    this.sideBySide = false,
  }) : key = key ?? tab;
  final String tab;
  final String key;

  /// The id column's heading.
  final String idName;

  /// Shares its rows with another table (see [TabAdapter.sideBySide]).
  final bool sideBySide;
  int headerRow = 0;
  int idCol = 0;

  /// The "Nectar ID" heading has to be added.
  bool addIdHeader = false;

  /// Output columns to add: column -> heading.
  final Map<int, String> newHeaders = {};

  /// Last row that holds anything typed (rows below are free).
  int lastUsedRow = 0;

  /// Where new rows go: just after the last record.
  int appendAt = 0;

  /// New rows need this many rows inserted at [insertAt] first (there's a
  /// TOTAL row or other content in the way).
  int? insertAt;
  int insertCount = 0;

  /// The row to copy formulas from for new rows, and its formula columns.
  int? templateRow;
  List<int> formulaCols = const [];

  final List<CellWrite> writes = [];
  final List<NewRow> appends = [];

  /// Rows to delete (0-based).
  final List<int> deletes = [];
  final List<SheetChange> incoming = [];

  /// The tab's state once this plan is carried out.
  TabState after = TabState();

  /// Columns of each heading.
  Map<String, int> columns = {};

  int get outgoing => writes.length + appends.length + deletes.length;
}

const idHeader = 'Nectar ID';
const skipId = 'skip';
const _sep = '␟';

String canonOf(TabAdapter a, Cells c) =>
    [for (final h in a.inputs) norm(c[h])].join(_sep);

/// Works out one tab.
TabPlan planTab(TabAdapter a, TabSnapshot? snap, TabState state) {
  final plan = TabPlan(
    a.tab,
    key: a.key,
    idName: a.idColumn,
    sideBySide: a.sideBySide,
  );
  final rows = snap?.rows ?? const [];

  // Find the heading row: the first with the first two inputs in it.
  var h = -1;
  for (var r = 0; r < rows.length && r < 12; r++) {
    final texts = [for (final v in rows[r]) cellText(v)];
    if (texts.contains(a.inputs[0]) && texts.contains(a.inputs[1])) {
      h = r;
      break;
    }
  }
  if (h < 0) {
    throw FormatException('${a.tab}: couldn\'t find the headings row');
  }
  plan.headerRow = h;
  // This table's columns: all of them, or its window beside another table.
  final titles = [for (final v in rows[h]) cellText(v)];
  var from = 0, to = titles.length - 1;
  if (a.fromHeader != null) {
    from = titles.indexOf(a.fromHeader);
    if (from < 0) {
      throw FormatException('${a.tab}: no column "${a.fromHeader}"');
    }
  }
  if (a.toHeader != null) {
    to = titles.indexOf(a.toHeader, from);
    if (to < 0) throw FormatException('${a.tab}: no column "${a.toHeader}"');
  }
  final heads = <String, int>{};
  var lastHead = from;
  for (var c = from; c <= to; c++) {
    final t = titles[c];
    if (t == null) continue;
    heads.putIfAbsent(t, () => c);
    lastHead = c;
  }
  // Its id column is just past the window (found there on later syncs).
  final idAt = titles.indexOf(a.idColumn, from);
  if (idAt >= 0) heads[a.idColumn] = idAt;
  final missing = [
    for (final i in a.inputs)
      if (!heads.containsKey(i)) i,
  ];
  if (missing.isNotEmpty) {
    throw FormatException('${a.tab}: no column "${missing.first}"');
  }
  plan.columns = heads;
  final nextFree = () {
    var c = titles.length;
    while (c > 0 && titles[c - 1] == null) {
      c--;
    }
    return c;
  }();
  if (heads.containsKey(a.idColumn)) {
    plan.idCol = heads[a.idColumn]!;
  } else {
    plan.idCol = lastHead + 1;
    if (a.sideBySide && cellText(snap!.cell(h, plan.idCol)) != null) {
      throw FormatException(
        '${a.tab}: column ${plan.idCol + 1} needs to be empty for Nectar\'s ids',
      );
    }
    plan.addIdHeader = true;
  }
  // Output columns: where the sheet has them, else new ones at the end.
  var add = [nextFree, plan.idCol + 1].reduce((x, y) => x > y ? x : y);
  for (final o in a.outputs) {
    final at = titles.indexOf(o, from);
    if (at >= 0) {
      heads[o] = at;
    } else {
      heads[o] = add;
      plan.newHeaders[add] = o;
      add++;
    }
  }

  // Read the rows.
  Cells read(int r) {
    final c = <String, Object?>{};
    for (final i in a.inputs) {
      final v = snap!.cell(r, heads[i]!);
      c[i] = a.dateHeaders.contains(i) ? (cellDate(v) ?? v) : v;
    }
    return c;
  }

  final records = a.records();
  final nectarCells = {
    for (final e in records.entries) e.key: a.toCells(e.value),
  };
  // What a change shows: the columns that come back, not the outputs.
  Cells? shown(Cells? c) => c == null || a.outputs.isEmpty
      ? c
      : {
          for (final e in c.entries)
            if (!a.outputs.contains(e.key)) e.key: e.value,
        };
  final nectarCanon = {
    for (final e in nectarCells.entries) e.key: canonOf(a, e.value),
  };
  // A row as Nectar reads it, so two ways of writing the same thing match.
  String sheetCanon(Cells c, String? id) {
    final p = a.parse(c, id: id);
    return p.ok ? canonOf(a, a.toCells(p.record!)) : canonOf(a, c);
  }

  final after = TabState(force: {}, ignored: {...state.ignored});
  final seen = <String>{};
  final unlabelled = <(int, Cells)>[];

  void writeDiff(int r, Cells sheet, Cells want) {
    for (final i in a.inputs) {
      // Never over a formula of yours.
      if (isFormula(sheet[i]) && cellNum(sheet[i]) == null) continue;
      if (norm(sheet[i]) != norm(want[i])) {
        plan.writes.add(CellWrite(r, heads[i]!, toCell(want[i])));
      }
    }
  }

  // Where each record's row is, for its output columns.
  final rowOf = <String, int>{};
  var lastRecord = h;
  final blocking = <int>[];
  for (var r = h + 1; r < rows.length; r++) {
    final cells = read(r);
    final id = cellText(snap!.cell(r, plan.idCol));
    final empty = cells.values.every((v) => norm(v).isEmpty || isFormula(v));
    if (empty && id == null) continue;
    plan.lastUsedRow = r;
    if (a.skip(cells)) {
      blocking.add(r);
      continue;
    }
    lastRecord = r;
    if (id == skipId) continue;
    if (empty) {
      // Only an id left: the row was cleared in the sheet.
      if (id != null && records.containsKey(id)) {
        // Treated as deleted below (not seen).
      }
      continue;
    }
    if (id != null && records.containsKey(id) && !seen.contains(id)) {
      seen.add(id);
      rowOf[id] = r;
      final sc = sheetCanon(cells, id);
      final nc = nectarCanon[id]!;
      final last = state.synced[id];
      if (sc == nc) {
        after.synced[id] = nc;
      } else if (state.force.contains(id) || sc == last) {
        writeDiff(r, cells, nectarCells[id]!);
        after.synced[id] = nc;
      } else {
        final both = last != null && nc != last;
        plan.incoming.add(
          SheetChange(
            kind: both ? ChangeKind.both : ChangeKind.changed,
            tab: a.tab,
            stateKey: a.key,
            row: r,
            id: id,
            sheet: cells,
            parsed: a.parse(cells, id: id),
            nectar: shown(nectarCells[id]),
            nectarRecord: records[id],
            canon: sc,
            title: a.describe(cells),
          ),
        );
        if (last != null) after.synced[id] = last;
      }
      continue;
    }
    if (id != null &&
        !records.containsKey(id) &&
        state.synced.containsKey(id)) {
      // Deleted in Nectar. Remove it, unless it was changed in the sheet
      // since: then ask.
      final sc = sheetCanon(cells, id);
      if (sc == state.synced[id]) {
        plan.deletes.add(r);
      } else {
        unlabelled.add((r, cells));
      }
      continue;
    }
    unlabelled.add((r, cells));
  }

  // Match unlabelled rows to records not in the sheet yet.
  final free = {
    for (final id in records.keys)
      if (!seen.contains(id)) id,
  };
  final byCanon = <String, List<String>>{};
  final byKey = <String, List<String>>{};
  for (final id in free) {
    (byCanon[nectarCanon[id]!] ??= []).add(id);
    final k = a.matchKey(nectarCells[id]!);
    if (k != null) (byKey[k] ??= []).add(id);
  }
  String? take(Map<String, List<String>> m, String? k) {
    if (k == null) return null;
    final ids = m[k];
    while (ids != null && ids.isNotEmpty) {
      final id = ids.removeAt(0);
      if (free.remove(id)) return id;
    }
    return null;
  }

  final leftover = <(int, Cells, String)>[];
  for (final (r, cells) in unlabelled) {
    final sc = sheetCanon(cells, null);
    final exact = take(byCanon, sc);
    if (exact != null) {
      rowOf[exact] = r;
      plan.writes.add(CellWrite(r, plan.idCol, exact));
      after.synced[exact] = sc;
      seen.add(exact);
      continue;
    }
    leftover.add((r, cells, sc));
  }
  for (final (r, cells, sc) in leftover) {
    if (a.replaced(cells)) {
      plan.deletes.add(r);
      continue;
    }
    final loose = take(byKey, a.matchKey(cells));
    if (loose != null) {
      // The same entry, written differently in each. On a first sync
      // Nectar's version wins; after that, you choose.
      seen.add(loose);
      rowOf[loose] = r;
      plan.writes.add(CellWrite(r, plan.idCol, loose));
      if (state.synced.isEmpty || state.force.contains(loose)) {
        writeDiff(r, cells, nectarCells[loose]!);
        after.synced[loose] = nectarCanon[loose]!;
      } else {
        plan.incoming.add(
          SheetChange(
            kind: ChangeKind.both,
            tab: a.tab,
            stateKey: a.key,
            row: r,
            id: loose,
            sheet: cells,
            parsed: a.parse(cells, id: loose),
            nectar: shown(nectarCells[loose]),
            nectarRecord: records[loose],
            canon: sc,
            title: a.describe(cells),
          ),
        );
      }
      continue;
    }
    if (state.ignored.contains(sc)) {
      plan.writes.add(CellWrite(r, plan.idCol, skipId));
      continue;
    }
    plan.incoming.add(
      SheetChange(
        kind: ChangeKind.added,
        tab: a.tab,
        stateKey: a.key,
        row: r,
        sheet: cells,
        parsed: a.parse(cells),
        canon: sc,
        title: a.describe(cells),
      ),
    );
  }

  // Records the sheet doesn't have.
  for (final id in records.keys) {
    if (seen.contains(id)) continue;
    if (state.synced.containsKey(id) && !state.force.contains(id)) {
      plan.incoming.add(
        SheetChange(
          kind: ChangeKind.removed,
          tab: a.tab,
          stateKey: a.key,
          id: id,
          nectar: shown(nectarCells[id]),
          nectarRecord: records[id],
          canon: nectarCanon[id]!,
          title: a.describe(nectarCells[id]!),
        ),
      );
      after.synced[id] = state.synced[id]!;
      continue;
    }
    plan.appends.add(
      NewRow(id, {
        for (final i in a.inputs) heads[i]!: toCell(nectarCells[id]![i]),
        for (final o in a.outputs)
          if (nectarCells[id]![o] != null)
            heads[o]!: toCell(nectarCells[id]![o]),
        plan.idCol: id,
      }),
    );
    after.synced[id] = nectarCanon[id]!;
  }
  // Output columns, written as Nectar has them.
  for (final e in rowOf.entries) {
    for (final o in a.outputs) {
      final want = toCell(nectarCells[e.key]![o]);
      final col = heads[o]!;
      if (norm(snap!.cell(e.value, col)) != norm(want)) {
        plan.writes.add(CellWrite(e.value, col, want ?? ''));
      }
    }
  }
  plan.deletes.sort((x, y) => y.compareTo(x));
  if (a.sideBySide) {
    // Clear this table's cells; the other table's stay put.
    for (final r in plan.deletes) {
      for (final i in a.inputs) {
        plan.writes.add(CellWrite(r, heads[i]!, ''));
      }
      plan.writes.add(CellWrite(r, plan.idCol, ''));
    }
    plan.deletes.clear();
  }
  _fixed(a, snap!, h, state, plan, after);
  plan.after = after;

  // Where new rows go, and what's in the way.
  plan.appendAt = lastRecord + 1;
  if (lastRecord > h) {
    plan.templateRow = lastRecord;
    plan.formulaCols = [
      for (var c = 0; c < rows[lastRecord].length; c++)
        if (isFormula(rows[lastRecord][c]) &&
            c != plan.idCol &&
            (!a.sideBySide || (c >= from && c <= to)))
          c,
    ];
  }
  // (Beside another table too: a whole row is inserted above a total row
  // only when there's no free row left, which moves the other table down
  // but never writes over it.)
  if (plan.appends.isNotEmpty) {
    final next = blocking.where((r) => r >= plan.appendAt).firstOrNull;
    if (next != null && next - plan.appendAt < plan.appends.length) {
      plan.insertAt = next;
      plan.insertCount = plan.appends.length - (next - plan.appendAt);
    }
  }
  return plan;
}

/// Single values beside a label above the table: written from Nectar,
/// or brought back to approve when changed in the sheet.
void _fixed(
  TabAdapter a,
  TabSnapshot snap,
  int headerRow,
  TabState state,
  TabPlan plan,
  TabState after,
) {
  final values = a.fixedValues();
  if (values.isEmpty) return;
  for (final e in values.entries) {
    int? row, col;
    for (var r = 0; r < headerRow && row == null; r++) {
      final cells = snap.rows[r];
      for (var c = 0; c < cells.length; c++) {
        if (cellText(cells[c]) == e.key) {
          row = r;
          col = c + 1;
          break;
        }
      }
    }
    if (row == null || col == null) continue;
    final id = 'fixed:${e.key}';
    final sheet = snap.cell(row, col);
    final sc = norm(sheet), nc = norm(e.value);
    final last = state.synced[id];
    if (sc == nc) {
      after.synced[id] = nc;
    } else if (state.force.contains(id) ||
        sc == last ||
        last == null && sc.isEmpty) {
      if (!isFormula(sheet)) {
        plan.writes.add(CellWrite(row, col, toCell(e.value)));
      }
      after.synced[id] = nc;
    } else {
      plan.incoming.add(
        SheetChange(
          kind: last != null && nc != last
              ? ChangeKind.both
              : ChangeKind.changed,
          tab: a.tab,
          stateKey: a.key,
          row: row,
          id: id,
          sheet: {e.key: sheet},
          parsed: a.parseFixed(e.key, sheet),
          nectar: {e.key: e.value},
          canon: sc,
          title: '${e.key}: ${sc.isEmpty ? '(empty)' : sc}',
        ),
      );
      if (last != null) after.synced[id] = last;
    }
  }
}
