import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:monetra/data/database/app_database.dart';
import 'package:monetra/data/models/profile_model.dart';
import 'package:monetra/data/services/backup_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    AppDatabase.testDbPath = inMemoryDatabasePath;
  });

  tearDownAll(() async {
    await AppDatabase.close();
  });

  group('AppDatabase Lifecycle & Concurrency Resilience Tests', () {
    test('Concurrent instance calls on startup resolve to the same open Database', () async {
      await AppDatabase.close();

      final dbs = await Future.wait(
        List.generate(8, (_) => AppDatabase.instance),
      );

      for (final db in dbs) {
        expect(db.isOpen, isTrue);
        expect(identical(db, dbs.first), isTrue);
      }
    });

    test('AppDatabase.instance automatically recovers if handle becomes closed', () async {
      final db1 = await AppDatabase.instance;
      expect(db1.isOpen, isTrue);

      // Simulasikan handle DB tertutup tak terduga
      await db1.close();
      expect(db1.isOpen, isFalse);

      // Panggil ulang tanpa switchProfile -> harus membuka handle baru yang sehat
      final db2 = await AppDatabase.instance;
      expect(db2.isOpen, isTrue);
      final accounts = await db2.query('accounts');
      expect(accounts, isNotEmpty);
    });

    test('BackupService.exportToJsonString does not close or switch active profile DB', () async {
      final activeDbBefore = await AppDatabase.instance;
      expect(await AppDatabase.getActiveProfileKey(), AppDatabase.defaultProfileKey);

      // Tambahkan profil bisnis kedua
      final existingBisnis = await AppDatabase.getProfileByKey('bisnis_backup_test');
      if (existingBisnis == null) {
        await AppDatabase.createProfile(
          ProfileModel(
            key: 'bisnis_backup_test',
            name: 'Bisnis Test',
            type: 'business',
            iconCodePoint: Icons.storefront_rounded.codePoint,
            colorHex: '0xFF3B82F6',
            createdAt: DateTime.now(),
          ),
        );
      }

      // Simulasikan export saat HomeScreen juga sedang membaca DB aktif secara paralel
      final results = await Future.wait([
        BackupService.exportToJsonString(),
        AppDatabase.instance.then((db) => db.query('accounts')),
        AppDatabase.instance.then((db) => db.query('categories')),
      ]);

      final jsonStr = results[0] as String;
      expect(jsonStr.contains('"bisnis_backup_test"'), isTrue);
      expect(activeDbBefore.isOpen, isTrue);
      expect(await AppDatabase.getActiveProfileKey(), AppDatabase.defaultProfileKey);
      expect(identical(await AppDatabase.instance, activeDbBefore), isTrue);
    });
  });
}
