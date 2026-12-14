import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../controllers/library_controller.dart';
import '../controllers/session_controller.dart';

/// IndexedStack and TabBarView may both keep hidden favorites pages mounted.
/// Select the current page after the frame, then recheck after reading SQLite.
mixin FavoriteTab<T extends StatefulWidget> on State<T> {
  bool get active;
  int get tabIndex;
  Future<void> openFavorites(bool Function() visible);
  void resetFavorites() {}

  TabController? _tabs;
  (int, String, String)? _scope;
  bool _currentRoute = false;
  int _generation = 0;
  bool _selected = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tabs = DefaultTabController.maybeOf(context);
    if (tabs != _tabs) {
      _tabs?.removeListener(_select);
      _tabs = tabs;
      _tabs?.addListener(_select);
    }
    _currentRoute = ModalRoute.isCurrentOf(context) ?? true;
    final session = context.watch<SessionController>();
    final library = context.watch<LibraryController>();
    final scope = session.isLoggedIn && library.ready && !library.loading
        ? (
            session.client.sessionRevision,
            session.accountKey,
            library.database.libraryKey,
          )
        : null;
    if (scope != _scope) {
      _scope = scope;
      _selected = false;
      _generation++;
      resetFavorites();
    }
    _select();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _select();
  }

  void _select() {
    final tabs = _tabs;
    final selected =
        active &&
        _scope != null &&
        _currentRoute &&
        (tabs == null || (!tabs.indexIsChanging && tabs.index == tabIndex));
    if (_selected == selected) return;
    _selected = selected;
    final generation = ++_generation;
    if (!selected) return;
    final scope = _scope;
    bool visible() => mounted && _selected && _scope == scope;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_generation == generation && visible()) openFavorites(visible);
    });
  }

  @override
  void dispose() {
    _tabs?.removeListener(_select);
    super.dispose();
  }
}
