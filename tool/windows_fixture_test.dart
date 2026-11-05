// flutter test tool/windows_fixture_test.dart --dart-define=FIXTURE_ROOT=<new directory>
// Creates an explicitly requested, synthetic offline library (no real accounts).
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:copymanga_reader/services/library_database.dart';
import 'package:copymanga_reader/services/local_app_database.dart';
import 'package:copymanga_reader/services/novel_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('generate synthetic offline Windows test library', () async {
    const destination = String.fromEnvironment('FIXTURE_ROOT');
    expect(destination, isNotEmpty);
    final root = Directory(destination);
    expect(
      await root.exists(),
      isFalse,
      reason: 'Never overwrite an existing library',
    );
    final comic = await Directory(
      '${root.path}/漫画/測試漫畫 - 測試作者',
    ).create(recursive: true);
    final novel = await Directory(
      '${root.path}/小说/测试小说 - 测试作者',
    ).create(recursive: true);
    final archive = Archive();
    for (final (name, fixture) in [
      ('01.jxl', 'reversible.jxl'),
      ('02.jxl', 'rgba.jxl'),
      ('03.jpg', 'original.jpg'),
    ]) {
      final bytes = await File('test/fixtures/jxl/$fixture').readAsBytes();
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }
    await File(
      '${comic.path}/測試漫畫 - 測試作者 - 第01话.zip',
    ).writeAsBytes(ZipEncoder().encode(archive));
    await File(
      'test/fixtures/jxl/original.jpg',
    ).copy('${comic.path}/測試漫畫 - 測試作者 - 汇总.jpg');
    await File(
      'test/fixtures/jxl/original.jpg',
    ).copy('${novel.path}/测试小说 - 测试作者 - 汇总.jpg');
    await File('${novel.path}/第01卷.txt').writeAsString(
      '第一章 出发\n\n这是跨平台小说阅读测试。\n\n${List.filled(80, '中文段落、标点与滚动测试。').join('\n\n')}',
    );
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final localRoot = await Directory.systemTemp.createTemp(
      'reader-fixture-state-',
    );
    final local = LocalAppDatabase(
      supportDirectoryProvider: () async => localRoot,
    );
    final db = LibraryDatabase(localDatabase: local);
    try {
      await db.open(Directory('${root.path}/漫画'));
      await db.rebuildFromFolders();
      final novels = NovelStore(db);
      await novels.ensureSchema();
      await novels.importLocalFolders();
      expect((await db.loadComics()).length, 1);
      expect((await novels.books()).length, 1);
    } finally {
      await db.close();
      await local.close();
      await localRoot.delete(recursive: true);
    }
  });
}
