import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import '../config/routes.dart';
import '../controllers/company_controller.dart';
import '../controllers/session_controller.dart';
import '../widgets/deferred.dart';
import 'auth/new_password_page.dart';
import 'auth/sign_in_page.dart';
import 'company/company_setup_page.dart' deferred as setup;
import 'not_found_page.dart';
import 'shell/shell_page.dart' deferred as shell;

/// Signed-out people see sign-in, someone who opened a password-reset link chooses a new password, and everyone else
/// sees the app: the company set-up first, then the invoices. A change of language builds the page again, so
/// every `.tr` text is read in the new language. The signed-in app and the company set-up are deferred (rule 11): the
/// sign-in page does not wait for them.
class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    // GetX opens the nearest known parent for an address it does not know, so `/nowhere` lands here on `/`. Anything
    // but `/` itself is the not-found page.
    final name = ModalRoute.of(context)?.settings.name;
    if (name != null && Uri.parse(name).path != Routes.home) return const NotFoundPage();
    final session = Get.find<SessionController>();
    final company = Get.find<CompanyController>();
    return Obx(
      () => KeyedSubtree(
        key: ValueKey(session.locale.value),
        child: switch ((session.recovering.value, session.signedIn)) {
          (true, true) => const NewPasswordPage(),
          // Until this person's own company has been looked up, nothing of the last one shows.
          (_, true) when company.loading.value || company.checkedFor.value != session.userId.value => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          (_, true) when company.company.value != null => Deferred(name: 'shell', load: shell.loadLibrary, builder: (_) => shell.ShellPage()),
          (_, true) => Deferred(name: 'setup', load: setup.loadLibrary, builder: (_) => setup.CompanySetupPage()),
          _ => const SignInPage(),
        },
      ),
    );
  }
}
