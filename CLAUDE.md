# Claude notes for Zirr Invoice

Zirr Invoice is a Flutter app in Arandas Tech's Zirr line: GetX for state, routing and DI, the shared Zirr Supabase project, Arabic first and English second.

Read `ARCHITECTURE.md` first: its house rules win over anything below.

## Reviews and skills
- Load the `arandas-flutter-stack` skill (if installed) before any Flutter work or review. It overrides ECC's Flutter skills where they suggest BLoC, Riverpod, GoRouter, Dio or Freezed: we use GetX controllers, `GetPage` + `GetMiddleware`, `Bindings`, `supabase_flutter` and plain Dart models.
- Flutter reviews: `/flutter-review` or the `flutter-reviewer` agent, with `arandas-flutter-stack`. Build errors: `/flutter-build` or `dart-build-resolver`.
- SQL and Supabase: the `database-reviewer` agent or `postgres-patterns`. RLS on every table, `(select auth.uid())` in policies.
- Translations: English text is its own key (`'Text'.tr`), Arabic lives in `lib/l10n/`. Use `i18n-sync` on those Dart files, not JSON.

## Before a PR
- `flutter analyze`
- `node tool/check_arabic.mjs` (every visible string has Arabic)
- `bash tool/check_layers.sh` (models/services stay plain Dart)
- `bash tool/check_sql.sh` (SQL + RLS tests)

GitHub Actions is blocked by billing, so run these by hand and post the results on the PR. Never commit `.env` or a Supabase service-role key.
