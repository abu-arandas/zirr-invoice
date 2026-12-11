import 'package:flutter/widgets.dart';

/// Hands back the same widget for the same record, so a list that redraws (a search, a filter, a streamed reply)
/// lets Flutter skip every row whose record did not change: Flutter does not rebuild a widget it was given before.
///
/// Records are immutable, so a changed record is a new object and gets a new row. Cache a row widget class whose own
/// `build` reads the texts (`.tr`), the theme and the screen size, so a change of any of those still redraws it; never
/// a tree of `Text`s built here, whose words would stay in the old language. Anything else a row shows that can change
/// (pay, a balance, a busy flag) is read inside the row, in its own `Obx`. A row opens dialogs with its own context,
/// never one passed in from the list's builder, which may be gone by the time the row is shown again.
class RowCache<T extends Object> {
  final _rows = Expando<Widget>();

  Widget of(T record, Widget Function() build) => _rows[record] ??= build();
}
