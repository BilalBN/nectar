import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

void main() {
  group('formatInr', () {
    test('uses Indian grouping', () {
      expect(formatInr(rupeesToPaise(437027.2)), '₹4,37,027.20');
      expect(formatInr(rupeesToPaise(2052537)), '₹20,52,537');
      expect(formatInr(rupeesToPaise(999)), '₹999');
      expect(formatInr(rupeesToPaise(1000)), '₹1,000');
      expect(formatInr(rupeesToPaise(-48495.45)), '-₹48,495.45');
    });

    test('can drop the symbol or force decimals', () {
      expect(formatInr(12345, symbol: false), '123.45');
      expect(formatInr(10000, alwaysDecimals: true), '₹100.00');
    });
  });

  group('parseAmountToken', () {
    test('reads common spoken and typed forms', () {
      expect(parseAmountToken('21,600'), rupeesToPaise(21600));
      expect(parseAmountToken('13k'), rupeesToPaise(13000));
      expect(parseAmountToken('1.5L'), rupeesToPaise(150000));
      expect(
        parseAmountToken('2 lakh'.replaceAll(' ', '')),
        rupeesToPaise(200000),
      );
      expect(parseAmountToken('₹479'), rupeesToPaise(479));
      expect(parseAmountToken('rs.450'), rupeesToPaise(450));
      expect(parseAmountToken('135.05'), 13505);
    });

    test('rejects words', () {
      expect(parseAmountToken('i20'), isNull);
      expect(parseAmountToken('T5'), isNull);
      expect(parseAmountToken('lunch'), isNull);
    });
  });

  group('evaluateArithmetic', () {
    test('handles sums typed in a cell or entry', () {
      expect(evaluateArithmetic('=240+390'), 630);
      expect(evaluateArithmetic('411.85-138-140'), closeTo(133.85, 1e-9));
      expect(evaluateArithmetic('=440716+199467'), 640183);
      expect(evaluateArithmetic('(100+50)*2'), 300);
      expect(evaluateArithmetic('1,000/4'), 250);
    });

    test('refuses anything that is not plain arithmetic', () {
      expect(evaluateArithmetic('=SUM(A1:A3)'), isNull);
      expect(evaluateArithmetic('2+'), isNull);
      expect(evaluateArithmetic('1/0'), isNull);
      expect(evaluateArithmetic(''), isNull);
    });
  });
}
