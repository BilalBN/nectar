// An .xlsx workbook read the way Google Sheets returns tabs to the sync
// (formulas as "=...", dates as day numbers). Used for checks and tests.
import '../xlsx.dart';
import 'plan.dart';
import 'values.dart';

Map<String, TabSnapshot> tabsFromXlsx(List<int> bytes) {
  final wb = XlsxWorkbook.decode(bytes);
  Object? value(XCell? c) => switch (c) {
    null => null,
    XText() => c.value,
    XNumber() => c.value,
    XDate() => dateToSerial(c.value),
    XBool() => c.value,
    XFormula() => '=${c.formula}',
  };
  return {
    for (final e in wb.sheets.entries)
      e.key: TabSnapshot(e.key, [
        for (final row in e.value) [for (final c in row) value(c)],
      ], rowCount: e.value.length),
  };
}
