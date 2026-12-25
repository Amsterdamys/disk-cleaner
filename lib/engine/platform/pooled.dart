/// Does [work] for each of [items], at most [width] at a time. Results keep their order.
Future<List<R>> pooled<T, R>(Iterable<T> items, Future<R> Function(T) work, {int width = 8}) async {
  final all = items.toList();
  final out = List<R?>.filled(all.length, null);
  var next = 0;
  Future<void> worker() async {
    while (next < all.length) {
      final i = next++;
      out[i] = await work(all[i]);
    }
  }

  await Future.wait([for (var i = 0; i < width; i++) worker()]);
  return out.cast<R>();
}
