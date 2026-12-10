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

  /// Before set-up: companies the person already runs in other Zirr products, which can add Zirr Invoice.
  final others = <OtherCompany>[].obs;

  /// True until the first load after sign-in finishes, so the app does not flash the set-up page.
  final loading = true.obs;
  final busy = false.obs;
  final error = RxnString();
  Worker? _signIns;

  /// The person whose company was last looked up. Until it is the one signed in, the app does not know yet whether
  /// they have a company, so it shows neither the set-up nor the app.
  final checkedFor = RxnString();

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
      others.clear();
      loading.value = false;
      return;
    }
    loading.value = true;
    final user = _session.userId.value;
    await guarded(busy, error, () async {
      company.value = await _repo.current();
      others.assignAll(company.value == null ? await _repo.others() : const <OtherCompany>[]);
    });
    checkedFor.value = user;
    loading.value = false;
  }

  Future<bool> create({required String name, required String taxNumber, required String incomeSource, String? phone, String? address}) => guarded(
    busy,
    error,
    () async => company.value = await _repo.create(name: name, taxNumber: taxNumber, incomeSource: incomeSource, phone: phone, address: address),
  );

  Future<bool> addTo(OtherCompany other, {required String incomeSource, String? taxNumber}) =>
      guarded(busy, error, () async => company.value = await _repo.addTo(other.id, incomeSource: incomeSource, taxNumber: taxNumber));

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
