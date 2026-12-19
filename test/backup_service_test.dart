import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kytarova_ucebnice/chord_logic.dart';
import 'package:kytarova_ucebnice/services/backup_service.dart';
import 'package:kytarova_ucebnice/services/chord_storage.dart';

ChordLibrary _library() {
  return ChordLibrary(
    folders: [ChordFolder(id: 'f1', name: 'Basové')],
    chords: [
      SavedChord('E', [0, 2, 2, 0, 0, 0], folderId: 'f1'),
      SavedChord('G', [3, 2, 0, 0, 0, 3]),
    ],
  );
}

void main() {
  group('textová záloha', () {
    test('roundtrip zachová složky, akordy a přiřazení ke složce', () {
      final library = _library();
      final decoded = decodeBackup(encodeBackup(library));

      expect(decoded.folders, hasLength(1));
      expect(decoded.folders.single.id, 'f1');
      expect(decoded.folders.single.name, 'Basové');
      expect(decoded.chords, hasLength(2));
      expect(decoded.chords[0].name, 'E');
      expect(decoded.chords[0].positions, [0, 2, 2, 0, 0, 0]);
      expect(decoded.chords[0].folderId, 'f1');
      expect(decoded.chords[1].name, 'G');
      expect(decoded.chords[1].folderId, isNull);
    });

    test('odstraní BOM a okraje', () {
      final encoded = encodeBackup(_library());
      final decoded = decodeBackup('\uFEFF  $encoded\n');
      expect(decoded.chords, hasLength(2));
    });

    test('doplní chybějící struny a oříznou přebytečné', () {
      final raw = jsonEncode({
        'format': 'kytarova-ucebnice-backup',
        'version': 1,
        'folders': <Map<String, dynamic>>[],
        'chords': [
          {'name': 'X', 'positions': [0, 2]},
          {'name': 'Y', 'positions': [0, 1, 2, 3, 4, 5, 6]},
        ],
      });

      final decoded = decodeBackup(raw);
      expect(decoded.chords[0].positions, [0, 2, -1, -1, -1, -1]);
      expect(decoded.chords[1].positions, [0, 1, 2, 3, 4, 5]);
    });

    test('siřetčí folderId převede na Bez složky', () {
      final raw = jsonEncode({
        'format': 'kytarova-ucebnice-backup',
        'version': 1,
        'folders': <Map<String, dynamic>>[],
        'chords': [
          {'name': 'X', 'positions': [0, 0, 0, 0, 0, 0], 'folderId': 'chyba'},
        ],
      });

      expect(decodeBackup(raw).chords.single.folderId, isNull);
    });

    test('zná české skloňování v shrnutí', () {
      expect(
        backupSummary(ChordLibrary(
          folders: const [],
          chords: [SavedChord('A', [0, 0, 0, 0, 0, 0])],
        )),
        contains('1 akord'),
      );
      expect(
        backupSummary(ChordLibrary(
          folders: const [],
          chords: [
            SavedChord('A', [0, 0, 0, 0, 0, 0]),
            SavedChord('E', [0, 0, 0, 0, 0, 0]),
          ],
        )),
        contains('2 akordy'),
      );
      expect(
        backupSummary(ChordLibrary(
          folders: const [],
          chords: [
            for (var i = 0; i < 5; i++) SavedChord('C$i', [0, 0, 0, 0, 0, 0]),
          ],
        )),
        contains('5 akordů'),
      );
      expect(
        backupSummary(ChordLibrary(
          folders: [ChordFolder(id: 'f', name: 'F')],
          chords: [SavedChord('A', [0, 0, 0, 0, 0, 0])],
        )),
        contains('ve 1 složce'),
      );
      expect(
        backupSummary(ChordLibrary(
          folders: [
            ChordFolder(id: 'f1', name: 'F1'),
            ChordFolder(id: 'f2', name: 'F2'),
          ],
          chords: [SavedChord('A', [0, 0, 0, 0, 0, 0])],
        )),
        contains('ve 2 složkách'),
      );
    });

    test('vrátí českou chybu pro neplatný JSON', () {
      expect(
        () => decodeBackup('tohle není json'),
        throwsA(isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('JSON'),
        )),
      );
    });

    test('vrátí chybu pro cizí formát', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'jiny-format',
          'version': 1,
          'folders': <Map<String, dynamic>>[],
          'chords': <Map<String, dynamic>>[],
        })),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('vrátí chybu pro neznámou verzi', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'kytarova-ucebnice-backup',
          'version': 2,
          'folders': <Map<String, dynamic>>[],
          'chords': <Map<String, dynamic>>[],
        })),
        throwsA(isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('novější'),
        )),
      );
    });

    test('vrátí chybu pro chybějící složky nebo akordy', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'kytarova-ucebnice-backup',
          'version': 1,
        })),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('vrátí chybu pro duplicitní id složky', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'kytarova-ucebnice-backup',
          'version': 1,
          'folders': [
            {'id': 'f1', 'name': 'A'},
            {'id': 'f1', 'name': 'B'},
          ],
          'chords': <Map<String, dynamic>>[],
        })),
        throwsA(isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('stejným id'),
        )),
      );
    });

    test('vrátí chybu pro neplatný pražec', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'kytarova-ucebnice-backup',
          'version': 1,
          'folders': <Map<String, dynamic>>[],
          'chords': [
            {'name': 'X', 'positions': [0, 0, 0, 0, 0, 99]},
          ],
        })),
        throwsA(isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('neplatný pražec'),
        )),
      );
    });

    test('vrátí chybu pro akord bez názvu', () {
      expect(
        () => decodeBackup(jsonEncode({
          'format': 'kytarova-ucebnice-backup',
          'version': 1,
          'folders': <Map<String, dynamic>>[],
          'chords': [
            {'name': '   ', 'positions': [0, 0, 0, 0, 0, 0]},
          ],
        })),
        throwsA(isA<BackupFormatException>()),
      );
    });
  });
}