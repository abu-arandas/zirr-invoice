import 'package:get/get.dart';

import '../services/company_repository.dart';

/// Runs [action] with [busy] on, turning a failure into [error] (ARCHITECTURE.md, rule 9): a [ServiceFailure]'s
/// own message, anything else a general one. Returns false when it failed.
Future<bool> guarded(RxBool busy, RxnString error, Future<void> Function() action) async {
  busy.value = true;
  error.value = null;
  try {
    await action();
    return true;
  } on ServiceFailure catch (e) {
    error.value = e.message;
  } catch (_) {
    error.value = 'Something went wrong. Try again.';
  } finally {
    busy.value = false;
  }
  return false;
}
