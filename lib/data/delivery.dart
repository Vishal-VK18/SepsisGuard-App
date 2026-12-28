import 'packet.dart';
import 'store.dart';

/// Claim nothing until the server confirms its transaction. Lost responses
/// replay the exact record IDs, which the backend deduplicates transactionally.
class Delivery {
  Delivery(this.store, this.upload);
  final Store store;
  final Future<int> Function(List<RowData>) upload;
  int nextAttempt = 0, failures = 0, failedCount = 0, completed = 0;
  bool busy = false;
  bool due(int clock) => !busy && clock >= nextAttempt;
  Future<int?> batch({bool force = false}) async {
    if (busy || (!force && !due(now))) {
      return null;
    }
    busy = true;
    try {
      final batch = await store.read(queue: 'cloud', limit: 4);
      if (batch.isEmpty) {
        return null;
      }
      final ids = batch.map((e) => e['id'] as String).toList();
      try {
        final at = await upload(batch);
        if (at <= 0) {
          throw StateError('No receipt');
        }
        await store.delivery(ids, at);
        failures = 0;
        nextAttempt = 0;
        completed += ids.length;
        return at;
      } catch (_) {
        nextAttempt = now + (1 << failures.clamp(0, 6)) * 1000;
        failures++;
        await store.delivery(ids, null);
        rethrow;
      } finally {
        failedCount = await store.failed();
      }
    } finally {
      busy = false;
    }
  }
}
