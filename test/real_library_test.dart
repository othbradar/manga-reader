import 'dart:io';

import 'package:copymanga_reader/core/file_names.dart';
import 'package:copymanga_reader/models/comic.dart';
import 'package:copymanga_reader/services/chinese_search_normalizer.dart';
import 'package:copymanga_reader/services/library_database.dart';
import 'package:copymanga_reader/services/local_app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['COPYMANGA_REAL_LIBRARY']?.trim() ?? '';
  test(
    '使用真实桌面版总索引的临时副本验证打开、查询和来源分类',
    () async {
      final source = await Directory(path).exists()
          ? File(p.join(path, libraryDatabaseName))
          : File(path);
      expect(await source.exists(), isTrue, reason: '请指定漫画目录或总索引文件');
      // Never open the source with SQLite: even a read can create sidecars.
      for (final suffix in ['-wal', '-journal']) {
        final sidecar = File('${source.path}$suffix');
        if (await sidecar.exists() && await sidecar.length() > 0) {
          fail('索引存在非空 $suffix，请先关闭写入该库的应用再运行');
        }
      }
      final temp = await Directory.systemTemp.createTemp('real-library-');
      addTearDown(() => temp.delete(recursive: true));
      final root = await Directory(p.join(temp.path, '漫画')).create();
      await source.copy(p.join(root.path, libraryDatabaseName));

      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final normalizer = ChineseSearchNormalizer();
      await normalizer.loadAssets();
      final local = LocalAppDatabase(
        factory: databaseFactoryFfi,
        supportDirectoryProvider: () async => temp,
      );
      final library = LibraryDatabase(
        normalizer: normalizer,
        localDatabase: local,
      );
      addTearDown(local.close);
      addTearDown(library.close);
      await library.open(root);

      final quickCheck = await library.database.rawQuery('PRAGMA quick_check');
      final comics = await library.loadComics();
      final simplifiedSearch = await library.loadComics(query: '水星领航员');
      final chapterCount = Sqflite.firstIntValue(
        await library.database.rawQuery('SELECT COUNT(*) FROM chapters'),
      );
      final sourceCounts = {
        for (final row in await library.database.rawQuery(
          'SELECT source_kind, COUNT(*) AS count '
          'FROM comics GROUP BY source_kind',
        ))
          row['source_kind']?.toString() ?? '':
              (row['count'] as num?)?.toInt() ?? 0,
      };
      final modern = await library.loadComic(
        'local-546w5Luj6a2U5aWz5Zu-6Ym0IC0g5LyK5ZKy5a6H5aSaKOS8iuWSsuOCpuOCvyk',
      );

      expect(quickCheck.first.values.first, 'ok');
      expect(comics.length, greaterThan(1000));
      expect(simplifiedSearch.map((comic) => comic.title), contains('水星領航員'));
      expect(chapterCount, greaterThan(70000));
      expect(comics.fold<int>(0, (n, c) => n + c.totalChapters), chapterCount);
      expect(sourceCounts.keys, unorderedEquals(['both', 'copy_manga', 'dmzj']));
      for (final source in ComicSource.values) {
        final expected = sourceCounts[source.databaseValue];
        expect(expected, greaterThan(0));
        expect(comics.where((c) => c.source == source).length, expected);
      }
      expect(modern?.title, '现代魔女图鉴');
      expect(modern?.source, ComicSource.dmzj);
      expect(modern?.libraryOrder, 1168);
      expect(modern?.titleSortKey, 'xiandaimonutujian');
    },
    skip: path.isEmpty ? '设置 COPYMANGA_REAL_LIBRARY 后运行真实库校验' : false,
  );
}
