import 'dart:async';

import 'package:get/get.dart';

import '../models/company.dart';
import '../services/company_repository.dart';
import 'guarded.dart';
import 'session_controller.dart';

/// The signed-in person's company. Loaded on sign-in; null until they set one up.
class CompanyController extends GetxController {
  CompanyController(this._repo, this._session);

  final CompanyRepository _repo;
  final SessionController _session;

  final company = Rxn<Company>();

  /// True until the first load after sign-in finishes, so the app does not flash the set-up page.
  final loading = true.obs;
  final busy = false.obs;
  final error = RxnString();
  Worker? _signIns;

  String get id => company.value!.id;

  @override
  void onInit() {
    super.onInit();
    _signIns = ever(_session.userId, (_) => unawaited(load()));
    unawaited(load());
  }

  @override
  void onClose() {
    _signIns?.dispose();
    super.onClose();
  }

  Future<void> load() async {
    if (!_session.signedIn) {
      company.value = null;
      loading.value = false;
      return;
    }
    loading.value = true;
    await guarded(busy, error, () async => company.value = await _repo.current());
    loading.value = false;
  }

  Future<bool> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address}) => guarded(
    busy,
    error,
    () async => company.value = await _repo.create(name: name, taxNumber: taxNumber, incomeSource: incomeSource, phone: phone, address: address),
  );

  Future<bool> saveProfile(Company changed) => guarded(busy, error, () async => company.value = await _repo.update(changed));

  Future<bool> linkJoFotara({required String clientId, required String secretKey}) => guarded(busy, error, () async {
    await _repo.linkJoFotara(id, clientId: clientId, secretKey: secretKey);
    company.value = company.value!.copyWith(jofotaraLinked: true);
  });

  Future<bool> unlinkJoFotara() => guarded(busy, error, () async {
    await _repo.unlinkJoFotara(id);
    company.value = company.value!.copyWith(jofotaraLinked: false);
  });
}
