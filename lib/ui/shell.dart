import 'package:flutter/material.dart';

import '../auth.dart';
import '../receipt_ai.dart';
import '../store.dart';
import '../sync.dart';
import '../texts.dart';
import 'bought_page.dart';
import 'history_page.dart';
import 'list_page.dart';
import 'photo_list_page.dart';
import 'receipt_page.dart';
import 'sections_page.dart';
import 'theme.dart';
import 'widgets.dart';

/// Theme chosen on this device (light / dark), kept in the local preferences.
class ThemeController extends ValueNotifier<ThemeMode> {
  ThemeController(this.store) : super(store.local['theme'] == 'dark' ? ThemeMode.dark : ThemeMode.light);
  final ShopStore store;

  void toggle() {
    value = value == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    store.setLocal('theme', value == ThemeMode.dark ? 'dark' : 'light');
  }
}

/// Main screen: top bar + two tabs (list, נקנו).
class Shell extends StatefulWidget {
  const Shell({super.key, required this.store, required this.sync, this.auth, required this.theme});
  final ShopStore store;
  final SyncEngine sync;
  final AuthService? auth;
  final ThemeController theme;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _index = 0;

  ShopStore get store => widget.store;

  String _syncText() {
    final s = widget.sync;
    switch (s.state) {
      case SyncState.localOnly:
        return t('s_local');
      case SyncState.syncing:
        return t('s_syncing');
      case SyncState.offline:
        return t('s_offline');
      case SyncState.denied:
        return t('s_denied');
      case SyncState.error:
        return '${t('s_error')}: ${s.lastError ?? ''}';
      case SyncState.idle:
        if (s.hasPending) return t('s_pending');
        final last = s.lastSuccess;
        return last == null
            ? t('s_ok')
            : '${t('s_ok')} – ${t('s_last')}${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}';
    }
  }

  Widget _syncIcon(Pal p) {
    final s = widget.sync;
    IconData icon;
    Color? color;
    switch (s.state) {
      case SyncState.localOnly:
        icon = Icons.phone_android;
      case SyncState.syncing:
        icon = Icons.sync;
      case SyncState.offline:
        icon = Icons.cloud_off;
        color = Colors.orange;
      case SyncState.denied:
      case SyncState.error:
        icon = Icons.error_outline;
        color = p.red;
      case SyncState.idle:
        icon = s.hasPending ? Icons.cloud_upload_outlined : Icons.cloud_done_outlined;
    }
    return IconButton(
      icon: Icon(icon, color: color),
      tooltip: _syncText(),
      onPressed: () async {
        await widget.sync.syncNow();
        if (mounted) toast(context, _syncText());
      },
    );
  }

  Future<void> _scanReceipt() async {
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final rid = await Navigator.push<String>(
        context, MaterialPageRoute<String>(builder: (_) => ReceiptPage(store: store)));
    if (rid == null) return;
    final n = store.history().where((h) => h.receiptId == rid).length;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: HText(t('rc_saved', {'n': '$n'})),
        action: SnackBarAction(label: t('undo'), onPressed: () => store.undoReceipt(rid)),
      ));
  }

  Future<void> _photoList() async {
    FocusScope.of(context).unfocus();
    final messenger = ScaffoldMessenger.of(context);
    final n = await Navigator.push<int>(
        context, MaterialPageRoute<int>(builder: (_) => PhotoListPage(store: store)));
    if (n == null || n <= 0) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: HText(t('pl_added', {'n': '$n'}))));
  }

  Future<void> _menu(String key) async {
    FocusScope.of(context).unfocus();
    switch (key) {
      case 'theme':
        widget.theme.toggle();
      case 'sections':
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SectionsPage(store: store)));
      case 'logout':
        if (await confirm(context, '${t('m_logout')}?')) {
          widget.sync.stop();
          await widget.auth?.signOut();
        }
      case 'version':
        final mail = widget.auth?.email;
        await info(context, '${t('m_version')} $appVersion${mail == null ? '' : '\n$mail'}', title: appName);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, widget.sync, widget.theme]),
      builder: (context, _) {
        final p = pal(context);
        final dark = widget.theme.value == ThemeMode.dark;
        final count = store.toBuyCount;
        return Scaffold(
          appBar: AppBar(
            title: HText(_index == 0 ? appName : (_index == 1 ? t('nav_bought') : t('nav_history'))),
            actions: [
              if (_index == 0 && receiptScanAvailable)
                IconButton(
                  icon: const Icon(Icons.add_a_photo_outlined),
                  tooltip: t('pl_tooltip'),
                  onPressed: _photoList,
                ),
              if (_index == 0 && receiptScanAvailable)
                IconButton(
                  icon: const Icon(Icons.receipt_long),
                  tooltip: t('rc_tooltip'),
                  onPressed: _scanReceipt,
                ),
              _syncIcon(p),
              PopupMenuButton<String>(
                onSelected: _menu,
                itemBuilder: (c) => [
                  PopupMenuItem(value: 'theme', child: HText(dark ? t('m_theme_light') : t('m_theme_dark'))),
                  PopupMenuItem(value: 'sections', child: HText(t('m_sections'))),
                  if (widget.auth != null) PopupMenuItem(value: 'logout', child: HText(t('m_logout'))),
                  PopupMenuItem(value: 'version', child: HText('${t('m_version')} $appVersion')),
                ],
              ),
            ],
          ),
          body: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: IndexedStack(index: _index, children: [
                ListPage(store: store),
                BoughtPage(store: store),
                HistoryPage(store: store),
              ]),
            ),
          ),
          floatingActionButton: _index == 0
              ? FloatingActionButton.extended(
                  onPressed: () => addProduct(context, store),
                  icon: const Icon(Icons.add),
                  label: HText(t('p_add')),
                )
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) {
              FocusScope.of(context).unfocus();
              setState(() => _index = i);
            },
            destinations: [
              NavigationDestination(
                icon: Badge(
                  label: Text('$count'),
                  isLabelVisible: count > 0,
                  child: const Icon(Icons.shopping_cart_outlined),
                ),
                selectedIcon: Badge(
                  label: Text('$count'),
                  isLabelVisible: count > 0,
                  child: const Icon(Icons.shopping_cart),
                ),
                label: t('nav_list'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.check_circle_outline),
                selectedIcon: const Icon(Icons.check_circle),
                label: t('nav_bought'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.history_outlined),
                selectedIcon: const Icon(Icons.history),
                label: t('nav_history'),
              ),
            ],
          ),
        );
      },
    );
  }
}
