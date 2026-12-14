import 'dart:async';

import 'package:copymanga_reader/controllers/favorites_controller.dart';
import 'package:copymanga_reader/controllers/library_controller.dart';
import 'package:copymanga_reader/controllers/novel_controller.dart';
import 'package:copymanga_reader/controllers/session_controller.dart';
import 'package:copymanga_reader/models/comic.dart';
import 'package:copymanga_reader/models/novel.dart';
import 'package:copymanga_reader/pages/favorites_page.dart';
import 'package:copymanga_reader/pages/novel_pages.dart';
import 'package:copymanga_reader/services/account_store.dart';
import 'package:copymanga_reader/services/copy_api_transport.dart';
import 'package:copymanga_reader/services/copy_client.dart';
import 'package:copymanga_reader/services/copy_novel_client.dart';
import 'package:copymanga_reader/services/library_database.dart';
import 'package:copymanga_reader/services/library_locator.dart';
import 'package:copymanga_reader/services/local_app_database.dart';
import 'package:copymanga_reader/services/novel_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

class _Client extends CopyClient {
  int reads = 0;
  bool fail = false;

  @override
  Future<List<Comic>> favorites({
    String ordering = '-datetime_updated',
    Set<String> knownUuids = const {},
  }) async {
    reads++;
    if (fail) throw const CopyApiException('offline');
    return [];
  }
}

class _Books extends CopyNovelClient {
  _Books() : super(CopyApiTransport(), null);
  int reads = 0;
  @override
  Future<List<Novel>> favorites({Set<String> knownUuids = const {}}) async {
    reads++;
    return [];
  }
}

class _Local extends Fake implements LocalAppDatabase, Database {
  bool hasBooks = false;
  @override
  Database get database => this;
  @override
  Future<void> mergeFavoriteRows({
    required String table,
    required String libraryKey,
    required String? accountKey,
    required List<Map<String, Object?>> rows,
    Set<String> confirmedRemoved = const {},
  }) async {}
  @override
  Future<void> mergeFavorites(
    String libraryKey,
    List<Comic> favorites, {
    String? accountKey,
    Set<String> confirmedRemoved = const {},
  }) async {}
  @override
  Future<List<Map<String, Object?>>> query(
    String table, {
    bool? distinct,
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? groupBy,
    String? having,
    String? orderBy,
    int? limit,
    int? offset,
  }) async => [
    if (hasBooks) {'novel_uuid': 'book', 'title': '小说库${whereArgs!.first}'},
  ];
}

class _Library extends LibraryDatabase {
  _Library() : super(localDatabase: _Local());
  @override
  String libraryKey = 'one';
  bool broken = false;
  List<Comic> cache = [];
  Completer<void>? hold;
  @override
  Future<List<Comic>> loadFavorites({String? accountKey}) async {
    if (broken) throw StateError('broken cache');
    if (hold != null) await hold!.future;
    return cache;
  }
}

class _Session extends SessionController {
  _Session(super.client, {required super.store});
  @override
  String accountKey = 'alice';
  @override
  bool get isLoggedIn => accountKey.isNotEmpty;
  void change(String id) {
    accountKey = id;
    client.setToken(id);
    notifyListeners();
  }
}

void main() {
  late _Client client;
  late _Books books;
  late _Library db;
  late _Session session;
  late LibraryController library;
  late FavoritesController comics;
  late NovelController novels;

  setUp(() {
    client = _Client();
    books = _Books();
    db = _Library();
    library = LibraryController(
      database: db,
      locator: LibraryLocator(),
      client: client,
      localDatabase: db.localDatabase,
    )..ready = true;
    comics = FavoritesController(database: db, client: client);
    novels = NovelController(store: NovelStore(db), client: books);
    session = _Session(client, store: AccountStore(db.localDatabase));
    session.addListener(() {
      comics.changeAccount(session.accountKey);
      novels.changeAccount(session.accountKey);
    });
    session.change('alice');
  });

  tearDown(() {
    session.dispose();
    comics.dispose();
    novels.dispose();
    library.dispose();
  });

  Future<void> show(WidgetTester tester, {bool active = true}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SessionController>.value(value: session),
          ChangeNotifierProvider.value(value: library),
          ChangeNotifierProvider.value(value: comics),
          ChangeNotifierProvider.value(value: novels),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MediaTabs(
              comics: FavoritesPage(active: active),
              novels: NovelFavoritesPage(active: active),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('隐藏页、拖动未完成、弹出其他路由时不发请求；空收藏仅请求一次', (tester) async {
    await show(tester, active: false);
    expect((client.reads, books.reads), (0, 0));
    await show(tester);
    expect((client.reads, books.reads), (1, 0));
    final drag = await tester.startGesture(
      tester.getCenter(find.byType(TabBarView)),
    );
    await drag.moveBy(const Offset(-180, 0));
    await tester.pump();
    expect(books.reads, 0);
    await drag.moveBy(const Offset(180, 0));
    await drag.up();
    await tester.pumpAndSettle();
    expect(books.reads, 0);
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();
    expect((client.reads, books.reads), (1, 1));
    await show(tester, active: false);
    await show(tester);
    expect((client.reads, books.reads), (1, 1));
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      nav.push<void>(MaterialPageRoute(builder: (_) => const Scaffold())),
    );
    await tester.pumpAndSettle();
    session.change('bob');
    await tester.pumpAndSettle();
    expect(books.reads, 1);
    nav.pop();
    await tester.pumpAndSettle();
    expect((client.reads, books.reads), (1, 2));
    await tester.tap(find.text('刷新收藏'));
    await tester.pumpAndSettle();
    expect(books.reads, 3);
  });

  testWidgets('本地非空不发请求；切换账号或库后重新判断；失败可手动重试', (tester) async {
    db.cache = [
      const Comic(uuid: 'one', pathWord: 'one', title: '缓存', authors: ''),
    ];
    await show(tester);
    expect(client.reads, 0);
    expect(comics.comics.single.title, '缓存');
    db.cache = [];
    client.fail = true;
    session.change('bob');
    await tester.pumpAndSettle();
    expect(client.reads, 1);
    expect(find.text('offline'), findsOneWidget);
    await show(tester, active: false);
    await show(tester);
    expect(client.reads, 1);
    client.fail = false;
    await tester.tap(find.text('刷新收藏'));
    await tester.pumpAndSettle();
    expect(client.reads, 2);
    db.libraryKey = 'two';
    await show(tester, active: false);
    await show(tester);
    expect(client.reads, 3);
  });

  testWidgets('读取缓存期间隐藏不触发同步；漫画缓存失败不影响小说', (tester) async {
    db.hold = Completer<void>();
    await show(tester);
    await show(tester, active: false);
    db.hold!.complete();
    await tester.pumpAndSettle();
    expect(client.reads, 0);
    db.broken = true;
    await show(tester);
    expect(find.textContaining('读取漫画收藏缓存失败'), findsOneWidget);
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();
    expect(books.reads, 1);
  });

  testWidgets('登录后只加载可见小说页，切回已核验的库仍读取正确历史', (tester) async {
    session.change('');
    (db.localDatabase as _Local).hasBooks = true;
    await show(tester);
    await tester.tap(find.text('小说'));
    await tester.pumpAndSettle();
    expect((client.reads, books.reads), (0, 0));
    session.change('alice');
    await tester.pumpAndSettle();
    expect(novels.favorites.single.title, '小说库one');
    expect((client.reads, books.reads), (0, 0));
    await novels.loadFavorites('alice', online: true, verify: true);
    for (final key in ['two', 'one']) {
      db.libraryKey = key;
      await show(tester, active: false);
      await show(tester);
      expect(novels.favorites.single.title, '小说库$key');
    }
    expect((client.reads, books.reads), (0, 1));
  });
}
