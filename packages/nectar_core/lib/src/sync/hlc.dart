/// Hybrid logical clock: wall time plus a counter plus the device id.
///
/// Stamps from different devices always compare in one order, and a stamp
/// made after seeing another is always later, even if the clocks disagree.
/// The string form sorts the same way as the stamps, so it can be compared
/// directly.
class Hlc implements Comparable<Hlc> {
  const Hlc(this.millis, this.counter, this.device);

  final int millis;
  final int counter;
  final String device;

  static const zero = Hlc(0, 0, '');

  /// A new stamp for a change made on this device.
  Hlc send(int nowMillis) => nowMillis > millis
      ? Hlc(nowMillis, 0, device)
      : Hlc(millis, counter + 1, device);

  /// Moves this clock past a stamp received from another device.
  Hlc receive(Hlc remote, int nowMillis) {
    final m = [
      millis,
      remote.millis,
      nowMillis,
    ].reduce((a, b) => a > b ? a : b);
    int c;
    if (m == millis && m == remote.millis) {
      c = (counter > remote.counter ? counter : remote.counter) + 1;
    } else if (m == millis) {
      c = counter + 1;
    } else if (m == remote.millis) {
      c = remote.counter + 1;
    } else {
      c = 0;
    }
    return Hlc(m, c, device);
  }

  @override
  int compareTo(Hlc other) {
    if (millis != other.millis) return millis.compareTo(other.millis);
    if (counter != other.counter) return counter.compareTo(other.counter);
    return device.compareTo(other.device);
  }

  bool operator >(Hlc other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Hlc && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(millis, counter, device);

  /// "000001764870000000-0003-mac1"
  @override
  String toString() =>
      '${millis.toString().padLeft(15, '0')}-${counter.toRadixString(16).padLeft(4, '0')}-$device';

  static Hlc parse(String s) {
    final first = s.indexOf('-');
    final second = s.indexOf('-', first + 1);
    return Hlc(
      int.parse(s.substring(0, first)),
      int.parse(s.substring(first + 1, second), radix: 16),
      s.substring(second + 1),
    );
  }
}
