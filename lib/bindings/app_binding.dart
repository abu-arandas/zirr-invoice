import 'package:get/get.dart';

import '../controllers/company_controller.dart';
import '../controllers/session_controller.dart';
import '../services/agent_service.dart';
import '../services/auth_service.dart';
import '../services/catalog_repository.dart';
import '../services/company_repository.dart';
import '../services/invoices_repository.dart';

/// Registers the services and controllers. The only place that decides which implementation the app runs on:
/// main.dart passes the Supabase ones. The company's own controllers (catalog, invoices, agent) are made by the
/// shell page, so they start fresh for each company.
class AppBinding extends Bindings {
  AppBinding({required this.auth, required this.company, required this.catalog, required this.invoices, required this.agent, this.authRedirectUrl});

  final AuthService auth;
  final CompanyRepository company;
  final CatalogRepository catalog;
  final InvoicesRepository invoices;
  final AgentService agent;

  /// Where the links in sign-up and reset emails open; null for the Supabase project's Site URL.
  final String? authRedirectUrl;

  @override
  void dependencies() {
    final session = SessionController(auth, redirectTo: authRedirectUrl);
    Get
      ..put<AuthService>(auth)
      ..put<CompanyRepository>(company)
      ..put<CatalogRepository>(catalog)
      ..put<InvoicesRepository>(invoices)
      ..put<AgentService>(agent)
      ..put(session)
      ..put(CompanyController(company, session));
  }
}
