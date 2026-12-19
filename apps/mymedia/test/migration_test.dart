import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymedia/data/app_database.dart';
import 'package:mymedia/domain/media.dart';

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

  test('migrates v4 by dropping legacy OpenList sources and adding options', () async {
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
          db.execute(
            'CREATE TABLE tracks (id TEXT NOT NULL PRIMARY KEY, account_id TEXT NOT NULL)',
          );
          db.execute(
            'CREATE TABLE videos (id TEXT NOT NULL PRIMARY KEY, account_id TEXT NOT NULL)',
          );
          db.execute(
            'CREATE TABLE video_progress (id TEXT NOT NULL PRIMARY KEY, account_id TEXT NOT NULL)',
          );
          db.execute(
            "INSERT INTO sources (id, kind, label, base_url) VALUES ('ol-1', 'openList', 'Old', 'http://host:5244')",
          );
          db.execute(
            "INSERT INTO sources (id, kind, label, base_url) VALUES ('dav-1', 'webdav', 'NAS', 'http://host:5006/dav')",
          );
          db.execute(
            "INSERT INTO tracks (id, account_id) VALUES ('t-legacy', 'ol-1'), ('t-keep', 'dav-1')",
          );
          db.execute(
            "INSERT INTO videos (id, account_id) VALUES ('v-legacy', 'ol-1'), ('v-keep', 'dav-1')",
          );
          db.execute(
            "INSERT INTO video_progress (id, account_id) VALUES ('p-legacy', 'ol-1')",
          );
          db.execute('PRAGMA user_version = 4');
        },
      ),
    );
    addTearDown(database.close);

    final sources = await database.getSources();
    expect(sources.map((row) => row.id), ['dav-1']);
    expect(sources.single.toDomain().kind, SourceKind.webdav);
    expect(sources.single.toDomain().options, isEmpty);

    // The legacy rows are gone; the surviving source keeps its data.
    final trackRows = await database.customSelect('SELECT id FROM tracks').get();
    expect(trackRows.map((row) => row.read<String>('id')), ['t-keep']);
    final videoRows = await database.customSelect('SELECT id FROM videos').get();
    expect(videoRows.map((row) => row.read<String>('id')), ['v-keep']);
    final progressRows = await database
        .customSelect('SELECT id FROM video_progress')
        .get();
    expect(progressRows, isEmpty);
  });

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
