// Carrying out a sync plan through a Sheets connection, in an order that
// keeps row numbers right: edits to existing rows, then room for new rows
// (inserted above a TOTAL row if needed), formulas copied down, the new
// rows filled in, and deletions last, bottom first.
import 'plan.dart';
import 'values.dart';

sealed class SheetOp {
  const SheetOp(this.tab);
  final String tab;
}

/// Values into a row, from [col] rightwards (one call per run of cells).
class SetCells extends SheetOp {
  const SetCells(super.tab, this.row, this.col, this.values);
  final int row, col;
  final List<Object?> values;

  /// "Log!L2:L2" style range.
  String get a1 =>
      "'$tab'!${columnName(col)}${row + 1}:"
      '${columnName(col + values.length - 1)}${row + 1}';
}

class InsertRows extends SheetOp {
  const InsertRows(super.tab, this.at, this.count);
  final int at, count;
}

/// More rows at the end of the grid.
class GrowRows extends SheetOp {
  const GrowRows(super.tab, this.count);
  final int count;
}

/// Formulas from [from] into rows [to]..[to]+[count]-1, columns [cols].
class CopyFormulas extends SheetOp {
  const CopyFormulas(super.tab, this.from, this.to, this.count, this.cols);
  final int from, to, count;
  final List<int> cols;
}

/// Formatting (date and money formats) from [from] into the new rows.
class CopyFormat extends SheetOp {
  const CopyFormat(super.tab, this.from, this.to, this.count, this.cols);
  final int from, to, count, cols;
}

/// More columns at the right of the grid.
class GrowColumns extends SheetOp {
  const GrowColumns(super.tab, this.count);
  final int count;
}

class DeleteRow extends SheetOp {
  const DeleteRow(super.tab, this.row);
  final int row;
}

class HideColumn extends SheetOp {
  const HideColumn(super.tab, this.col);
  final int col;
}

/// A connection to one spreadsheet. The app talks to Google; tests use
/// [MemorySheets].
abstract class SheetsService {
  /// The named tabs as they are now (missing tabs are left out).
  Future<Map<String, TabSnapshot>> read(List<String> tabs);

  /// Carries out ops in order. Each list is one round trip.
  Future<void> apply(List<SheetOp> ops);
}

/// The ops for one tab's plan, in phases (each phase is one round trip).
List<List<SheetOp>> opsFor(TabPlan p, TabSnapshot snap) {
  final edits = <SheetOp>[];
  // Columns past the grid's edge: grown once for the id and new headings.
  final widest = [
    if (p.addIdHeader) p.idCol,
    ...p.newHeaders.keys,
  ].fold<int>(-1, (a, b) => a > b ? a : b);
  final cols = snap.colCount;
  if (cols != null && widest >= cols) {
    edits.add(GrowColumns(p.tab, widest - cols + 1));
  }
  if (p.addIdHeader) {
    edits
      ..add(SetCells(p.tab, p.headerRow, p.idCol, [p.idName]))
      ..add(HideColumn(p.tab, p.idCol));
  }
  for (final e in p.newHeaders.entries) {
    edits.add(SetCells(p.tab, p.headerRow, e.key, [e.value]));
  }
  for (final w in p.writes) {
    edits.add(SetCells(p.tab, w.row, w.col, [w.value]));
  }

  final room = <SheetOp>[];
  final fill = <SheetOp>[];
  final n = p.appends.length;
  if (n > 0) {
    var rows = snap.rowCount ?? snap.rows.length;
    if (p.insertAt != null) {
      room.add(InsertRows(p.tab, p.insertAt!, p.insertCount));
      rows += p.insertCount;
    }
    final need = p.appendAt + n - rows;
    if (need > 0) room.add(GrowRows(p.tab, need));
    // Beside another table, copying a whole row's look would restyle it.
    if (p.templateRow != null && !p.sideBySide) {
      room.add(CopyFormat(p.tab, p.templateRow!, p.appendAt, n, p.idCol));
    }
    if (p.templateRow != null && p.formulaCols.isNotEmpty) {
      room.add(
        CopyFormulas(p.tab, p.templateRow!, p.appendAt, n, p.formulaCols),
      );
    }
    for (var i = 0; i < n; i++) {
      final values = p.appends[i].values;
      final cols = values.keys.toList()..sort();
      // One call per run of side-by-side columns.
      var start = 0;
      for (var k = 1; k <= cols.length; k++) {
        if (k == cols.length || cols[k] != cols[k - 1] + 1) {
          fill.add(
            SetCells(p.tab, p.appendAt + i, cols[start], [
              for (var j = start; j < k; j++) values[cols[j]],
            ]),
          );
          start = k;
        }
      }
    }
  }
  final deletes = [for (final r in p.deletes) DeleteRow(p.tab, r)];
  return [edits, room, fill, deletes];
}

/// Grids in memory that behave like Sheets for these ops.
class MemorySheets implements SheetsService {
  MemorySheets(Map<String, TabSnapshot> tabs)
    : grids = {
        for (final e in tabs.entries)
          e.key: [
            for (final r in e.value.rows) [...r],
          ],
      },
      hidden = {};

  final Map<String, List<List<Object?>>> grids;
  final Map<String, Set<int>> hidden;
  int calls = 0;

  @override
  Future<Map<String, TabSnapshot>> read(List<String> tabs) async => {
    for (final t in tabs)
      if (grids[t] != null)
        t: TabSnapshot(t, [
          for (final r in grids[t]!) [...r],
        ], rowCount: grids[t]!.length),
  };

  void _set(List<List<Object?>> g, int r, int c, Object? v) {
    while (g.length <= r) {
      g.add([]);
    }
    final row = g[r];
    while (row.length <= c) {
      row.add(null);
    }
    row[c] = v == '' ? null : v;
  }

  /// Moves a copied formula's row numbers ("A5" in row 5 -> "A9" in 9).
  static String shift(String f, int by) => f.replaceAllMapped(
    RegExp(r"(\$?[A-Z]{1,3})(\$?)(\d+)"),
    (m) => m[2] == r'$' ? m[0]! : '${m[1]}${int.parse(m[3]!) + by}',
  );

  @override
  Future<void> apply(List<SheetOp> ops) async {
    if (ops.isEmpty) return;
    calls++;
    for (final op in ops) {
      final g = grids[op.tab]!;
      switch (op) {
        case SetCells():
          for (var i = 0; i < op.values.length; i++) {
            _set(g, op.row, op.col + i, op.values[i]);
          }
        case InsertRows():
          g.insertAll(op.at, [for (var i = 0; i < op.count; i++) <Object?>[]]);
        case GrowRows():
          g.addAll([for (var i = 0; i < op.count; i++) <Object?>[]]);
        case CopyFormulas():
          for (var i = 0; i < op.count; i++) {
            for (final c in op.cols) {
              final f = c < g[op.from].length ? g[op.from][c] : null;
              if (f is String && f.startsWith('=')) {
                _set(g, op.to + i, c, shift(f, op.to + i - op.from));
              }
            }
          }
        case DeleteRow():
          if (op.row < g.length) g.removeAt(op.row);
        case HideColumn():
          (hidden[op.tab] ??= {}).add(op.col);
        case CopyFormat() || GrowColumns():
          break;
      }
    }
  }
}

/// One sync of a spreadsheet: what was done and what waits for you.
class SheetRun {
  SheetRun(this.plans);
  final List<TabPlan> plans;

  List<SheetChange> get incoming => [for (final p in plans) ...p.incoming];
  int get written => plans.fold(0, (a, p) => a + p.writes.length);
  int get added => plans.fold(0, (a, p) => a + p.appends.length);
  int get removed => plans.fold(0, (a, p) => a + p.deletes.length);

  /// Each tab's state to keep for next time.
  Map<String, TabState> get states => {for (final p in plans) p.key: p.after};
}

/// Reads the tabs, plans each and carries the plans out. Tabs missing from
/// the spreadsheet are an error (the wrong sheet was linked).
Future<SheetRun> syncSheet(
  SheetsService sheets,
  List<TabAdapter> adapters,
  Map<String, TabState> states, {
  bool dryRun = false,
}) async {
  final tabs = await sheets.read({for (final a in adapters) a.tab}.toList());
  final missing = [
    for (final a in adapters)
      if (!tabs.containsKey(a.tab) && !a.optional) a.tab,
  ];
  adapters = [
    for (final a in adapters)
      if (tabs.containsKey(a.tab)) a,
  ];
  if (missing.isNotEmpty) {
    throw FormatException(
      'This spreadsheet has no ${missing.map((t) => '"$t"').join(', ')} tab',
    );
  }
  final plans = [
    for (final a in adapters)
      planTab(a, tabs[a.tab], states[a.key] ?? TabState()),
  ];
  if (!dryRun) {
    // Phase by phase across tabs, so each phase is one round trip.
    final phases = <List<SheetOp>>[[], [], [], []];
    for (final p in plans) {
      final ops = opsFor(p, tabs[p.tab]!);
      for (var i = 0; i < 4; i++) {
        phases[i].addAll(ops[i]);
      }
    }
    for (final ph in phases) {
      await sheets.apply(ph);
    }
  }
  return SheetRun(plans);
}
