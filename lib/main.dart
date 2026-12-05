import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'bindings/app_binding.dart';
import 'config/brand.dart';
import 'config/env.dart';
import 'config/errors.dart';
import 'services/agent_service.dart';
import 'services/auth_service.dart';
import 'services/catalog_repository.dart';
import 'services/company_repository.dart';
import 'services/invoices_repository.dart';

/// Reads the build's keys, opens Supabase, and starts the app on it. A build without keys, or a server that does not
/// answer, shows why instead. Every error nothing else caught goes to the build's reporter (lib/config/errors.dart).
/// Routes, themes and text live in lib/config and lib/l10n, not here.
void main() => runReportingErrors(() async {
  const env = Env.current;
  final problem = env.problem;
  if (problem != null) return runApp(StartupProblem(problem));
  try {
    await Supabase.initialize(
      url: env.supabaseUrl,
      publishableKey: env.supabaseKey,
      // Tables and functions are read from Zirr Invoice's own schema of the shared Zirr project.
      postgrestOptions: const PostgrestClientOptions(schema: Brand.dbSchema),
    ).timeout(const Duration(seconds: 30));
  } catch (_) {
    return runApp(const StartupProblem('The server did not answer. Check the connection and reload.'));
  }
  final client = Supabase.instance.client;
  runApp(
    InvoiceApp(
      binding: AppBinding(
        auth: SupabaseAuthService(client),
        company: SupabaseCompanyRepository(client),
        catalog: SupabaseCatalogRepository(client),
        invoices: SupabaseInvoicesRepository(client),
        agent: SupabaseAgentService(client),
        authRedirectUrl: env.authRedirectUrl,
      ),
    ),
  );
});
