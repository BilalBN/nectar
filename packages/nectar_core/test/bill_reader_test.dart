import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

final today = DateTime.utc(2026, 12, 20);

void main() {
  test('a restaurant bill: grand total after taxes', () {
    final g = readBill([
      'TAX INVOICE',
      'GREEN LEAF RESTAURANT',
      'MG Road, Bengaluru',
      'GSTIN: 29ABCDE1234F1Z5',
      'Date: 18/12/2026   Time: 13:42',
      'Masala Dosa   2   180.00',
      'Filter Coffee  2   80.00',
      'Sub Total          260.00',
      'CGST 2.5%           6.50',
      'SGST 2.5%           6.50',
      'Round off           0.00',
      'Grand Total     ₹ 273.00',
      'Thank you, visit again',
    ], today: today);
    expect(g.amount, 27300);
    expect(g.date, DateTime.utc(2026, 12, 18));
    expect(g.shop, 'Green Leaf Restaurant');
  });

  test('a supermarket: "Total" on its own line, amount on the next', () {
    final g = readBill([
      'Fresh Basket Mart',
      'Bill No 4471  12-Dec-2026',
      'Total Items: 7   Total Qty: 9',
      'You saved Rs. 45.00',
      'Net Payable',
      'Rs. 1,245.50',
      'Cash tendered 1,300.00',
      'Change 54.50',
    ], today: today);
    expect(g.amount, 124550);
    expect(g.date, DateTime.utc(2026, 12, 12));
    expect(g.shop, 'Fresh Basket Mart');
  });

  test('a fuel slip with no total word: the clear rupee amount', () {
    final g = readBill([
      'WELCOME',
      'CITY FUELS',
      'Pump 3  Nozzle 2',
      'Rate 102.86',
      'Volume 4.86 L',
      'Sale Rs. 500.00',
      '20 Dec 2026',
    ], today: today);
    expect(g.amount, 50000);
    expect(g.date, DateTime.utc(2026, 12, 20));
    expect(g.shop, 'City Fuels');
  });

  test('dates in the future or years back are ignored', () {
    final g = readBill([
      'Shop',
      'Valid till 01/01/2030',
      'Printed 05/12/2026',
      'Total 10.00',
    ], today: today);
    expect(g.date, DateTime.utc(2026, 12, 5));
    expect(g.amount, 1000);
  });

  test('nothing readable', () {
    expect(readBill(['', '  '], today: today).isEmpty, isTrue);
  });

  test('pieces side by side are one line', () {
    final lines = linesFromBoxes([
      TextBox('273.00', 0.70, 0.502, 0.9, 0.532),
      TextBox('GREEN LEAF', 0.3, 0.05, 0.7, 0.09),
      TextBox('Grand Total', 0.05, 0.50, 0.35, 0.53),
      TextBox('Sub Total', 0.05, 0.45, 0.3, 0.48),
      TextBox('260.00', 0.7, 0.451, 0.9, 0.481),
    ]);
    expect(lines, ['GREEN LEAF', 'Sub Total 260.00', 'Grand Total 273.00']);
  });
}
