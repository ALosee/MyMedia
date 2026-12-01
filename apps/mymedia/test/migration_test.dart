import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';

void main() {
  test(
    'migrates a v1 database through v4 without duplicating columns',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(
          setup: (db) {
            db.execute('''
            CREATE TABLE sources (
              id TEXT NOT NULL PRIMARY KEY,
              kind TEXT NOT NULL,
              label TEXT NOT NULL,
              base_url TEXT NULL,
              username TEXT NULL,
              root_path TEXT NOT NULL DEFAULT '/',
              created_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP)),
              last_connected_at INTEGER NULL
            )
          ''');
            db.execute('PRAGMA user_version = 1');
          },
        ),
      );
      addTearDown(database.close);

      expect(await database.getSources(), isEmpty);
      expect(await database.getVideos(), isEmpty);
      expect(await database.getVideoProgress('missing'), isNull);
    },
  );

  test('recovers when a previous migration added video_root_path', () async {
    final database = AppDatabase.forTesting(
      NativeDatabase.memory(
        setup: (db) {
          db.execute('''
            CREATE TABLE sources (
              id TEXT NOT NULL PRIMARY KEY,
              kind TEXT NOT NULL,
              label TEXT NOT NULL,
              base_url TEXT NULL,
              username TEXT NULL,
              root_path TEXT NOT NULL DEFAULT '/',
              video_root_path TEXT NOT NULL DEFAULT '/',
              created_at INTEGER NOT NULL DEFAULT (strftime('%s', CURRENT_TIMESTAMP)),
              last_connected_at INTEGER NULL
            )
          ''');
          db.execute('PRAGMA user_version = 1');
        },
      ),
    );
    addTearDown(database.close);

    expect(await database.getSources(), isEmpty);
    expect(await database.getVideos(), isEmpty);
  });
}
