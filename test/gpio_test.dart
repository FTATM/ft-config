import 'package:flutter_test/flutter_test.dart';
import 'package:ftconfig/widgets/gpio.dart';

void main() {
  test('reserved and non-existent pins are rejected both ways', () {
    for (final p in [0, 1, 2, 3, 6, 11, 12, 15, 20, 24, 37, 40, -2]) {
      expect(gpioError('Pin', '$p'), isNotNull, reason: 'input $p');
      expect(gpioError('Pin', '$p', output: true), isNotNull, reason: 'output $p');
    }
  });

  test('input-only pins work as input but not as output', () {
    for (final p in [34, 35, 36, 39]) {
      expect(gpioError('Pin', '$p'), isNull);
      expect(gpioError('Pin', '$p', output: true), isNotNull);
    }
  });

  test('app defaults are accepted', () {
    for (final p in [4, 5, 16, 17, 26, 27]) {
      expect(gpioError('Pin', '$p', output: true), isNull);
    }
  });

  test('empty, -1 and non-numbers', () {
    expect(gpioError('Pin', ' '), isNull);
    expect(gpioError('Pin', '-1', allowUnused: true), isNull);
    expect(gpioError('Pin', '-1'), isNotNull);
    expect(gpioError('Pin', 'abc'), isNotNull);
  });
}
