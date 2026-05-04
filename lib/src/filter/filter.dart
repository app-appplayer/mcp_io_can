import '../can_frame.dart';

/// Common contract: a filter accepts or rejects a [CanFrame] based on
/// its identifier (and optionally extended-vs-standard kind).
abstract class CanFilter {
  bool matches(CanFrame frame);
}

/// Acceptance code / mask filter — matches when
/// `(frame.id & mask) == (code & mask)`.
class AcceptanceFilter implements CanFilter {
  const AcceptanceFilter({
    required this.code,
    required this.mask,
    this.extended = false,
    this.inverted = false,
  });

  final int code;
  final int mask;

  /// Restrict to extended (29-bit) or standard (11-bit) frames.
  final bool extended;

  /// When true, invert the match (frame is accepted on mismatch).
  final bool inverted;

  @override
  bool matches(CanFrame frame) {
    if (frame.extended != extended) return false;
    final hit = (frame.id & mask) == (code & mask);
    return inverted ? !hit : hit;
  }
}

/// Explicit ID list — matches when the frame's id is in the set.
class IdListFilter implements CanFilter {
  IdListFilter({required Iterable<int> ids, this.extended = false})
      : _ids = Set.of(ids);

  final Set<int> _ids;
  final bool extended;

  @override
  bool matches(CanFrame frame) =>
      frame.extended == extended && _ids.contains(frame.id);
}

/// Inclusive ID range filter.
class IdRangeFilter implements CanFilter {
  const IdRangeFilter({
    required this.min,
    required this.max,
    this.extended = false,
  });

  final int min;
  final int max;
  final bool extended;

  @override
  bool matches(CanFrame frame) =>
      frame.extended == extended &&
      frame.id >= min &&
      frame.id <= max;
}

/// Compose multiple filters with OR semantics: a frame is accepted
/// when any constituent filter accepts it.
class AnyOfFilter implements CanFilter {
  const AnyOfFilter(this.filters);
  final List<CanFilter> filters;

  @override
  bool matches(CanFrame frame) {
    for (final f in filters) {
      if (f.matches(frame)) return true;
    }
    return false;
  }
}
