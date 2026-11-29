import 'dart:ui' show Color, Locale;

/// Everything a rebrand changes in the Dart code, in one place. The files that ship outside Dart (the web page's
/// title and icons, the Android and iPhone app names and ids) are listed in docs/REBRAND.md.
class Brand {
  /// The product's name in English, also the translation key for [nameAr].
  static const name = 'Zirr Invoice';

  /// The product's name in Arabic.
  static const nameAr = 'زِرّ للفوترة';

  /// The product's short name in code: the developer log's name, and the prefix of an error report's release
  /// (`zirr-invoice@<commit>`), so reports from different products never mix in one Sentry project.
  static const slug = 'zirr-invoice';

  /// The database schema this product's tables live in: its product code in zirr.products. Every Zirr product shares
  /// one Supabase project, so each keeps to its own schema (zirr-starter docs/PLATFORM.md).
  static const dbSchema = 'invoice';

  /// The colour every screen's palette is made from: Zirr denim. Buttons and links use it as it is.
  static const seedColor = Color(0xFF2B4C8C);

  /// The one highlight colour (Zirr thread orange), and its lighter dark-mode shade. It carries dark text only.
  static const accentColor = Color(0xFFEE7B30);
  static const accentColorDark = Color(0xFFFF9F5A);

  /// A font bundled in pubspec.yaml, or null for the platform's own. Rubik draws Arabic and Latin in one family.
  static const String fontFamily = 'Rubik';

  /// The languages the app speaks. The first is the one it opens in.
  static const locales = [Locale('ar'), Locale('en')];

  /// Whether the sign-in page offers "Create an account". Turn it off for a product whose accounts are made by an
  /// admin, and also turn off "Allow new users to sign up" in the Supabase project, which is what really stops it.
  static const allowSignUp = true;
}
