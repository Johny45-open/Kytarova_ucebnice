import 'dart:convert';

import '../chord_logic.dart';
import 'chord_storage.dart';

/// Formát textové zálohy uložené knihovny akordů.
///
/// Záloha je obyčejný JSON, který lze snadno zkopírovat do poznámek,
/// e-mailu nebo do souboru. Nejde o binární soubor ani o databázi.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);

  final String message;

  @override
  String toString() => message;
}

const String _backupFormat = 'kytarova-ucebnice-backup';
const int _backupVersion = 1;

/// Zakóduje knihovnu (složky + akordy) do textu zálohy.
String encodeBackup(ChordLibrary library) {
  return jsonEncode({
    'format': _backupFormat,
    'version': _backupVersion,
    'exportedAt': DateTime.now().toIso8601String(),
    'folders': library.folders.map((f) => f.toJson()).toList(),
    'chords': library.chords.map((c) => c.toJson()).toList(),
  });
}

/// Dekoduje text zálohy a ověří, že odpovídá formátu aplikace.
///
/// Neplatný nebo úplně cizí text vrací [BackupFormatException] s českou
/// hláškou, kterou může přímo zobrazit uživatel. Siřetčí folderId se při
/// načtení nastaví na null (akord přejde do „Bez složky“), stejně jako
/// při běžném načtení z SharedPreferences.
ChordLibrary decodeBackup(String raw) {
  final text = raw.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) {
    throw const BackupFormatException('Text zálohy je prázdný.');
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const BackupFormatException(
      'Text není platný JSON. Zkontrolujte, že jste zkopírovali celou zálohu.',
    );
  }

  if (decoded is! Map<String, dynamic>) {
    throw const BackupFormatException(
      'Tento text není záloha této aplikace.',
    );
  }
  if (decoded['format'] != _backupFormat) {
    throw const BackupFormatException(
      'Tento text není záloha této aplikace.',
    );
  }
  if (decoded['version'] != _backupVersion) {
    throw const BackupFormatException(
      'Tato záloha je novější než tato verze aplikace.',
    );
  }

  final foldersRaw = decoded['folders'];
  final chordsRaw = decoded['chords'];
  if (foldersRaw is! List || chordsRaw is! List) {
    throw const BackupFormatException(
      'Záloha nemá správnou strukturu (chybí složky nebo akordy).',
    );
  }

  final folders = <ChordFolder>[];
  final folderIds = <String>{};
  for (final item in foldersRaw) {
    if (item is! Map<String, dynamic>) {
      throw const BackupFormatException('Složka v záloze má neplatný tvar.');
    }
    final id = (item['id'] ?? '').toString();
    final name = (item['name'] ?? '').toString().trim();
    if (id.isEmpty || name.isEmpty) {
      throw const BackupFormatException(
        'Složka v záloze má prázdné id nebo název.',
      );
    }
    if (!folderIds.add(id)) {
      throw const BackupFormatException(
        'V záloze jsou dvě složky se stejným id.',
      );
    }
    folders.add(ChordFolder(id: id, name: name));
  }

  final chords = <SavedChord>[];
  for (final item in chordsRaw) {
    if (item is! Map<String, dynamic>) {
      throw const BackupFormatException('Akord v záloze má neplatný tvar.');
    }
    final name = (item['name'] ?? '').toString().trim();
    if (name.isEmpty) {
      throw const BackupFormatException('Akord v záloze nemá název.');
    }
    final rawPositions = item['positions'];
    if (rawPositions is! List) {
throw BackupFormatException(
          'Akord ${_quote(name)} má neplatný pražec.',
        );
    }
    final positions = <int>[];
    for (final raw in rawPositions) {
      final value = raw is num ? raw.toInt() : int.tryParse(raw.toString());
      if (value == null || value < -1 || value > 24) {
        throw BackupFormatException(
          'Akord ${_quote(name)} má neplatný pražec.',
        );
      }
      positions.add(value);
    }
    while (positions.length < 6) {
      positions.add(-1);
    }
    final trimmed = positions.sublist(0, 6);

    String? folderId;
    final rawFolderId = item['folderId'];
    if (rawFolderId != null) {
      if (rawFolderId is! String || rawFolderId.isEmpty) {
        throw BackupFormatException(
          'Akord ${_quote(name)} má neplatnou složku.',
        );
      }
      if (folderIds.contains(rawFolderId)) {
        folderId = rawFolderId;
      }
      // Neexistující složka => Bez složky, jako při běžném načtení.
    }

    chords.add(SavedChord(name, trimmed, folderId: folderId));
  }

  return ChordLibrary(folders: folders, chords: chords);
}

/// Lidsky čitelné shrnutí zálohy pro ověření před obnovou.
String backupSummary(ChordLibrary library) {
  final chordCount = library.chords.length;
  final folderCount = library.folders.length;
  final chords =
      '$chordCount ${_pluralCz(chordCount, 'akord', 'akordy', 'akordů')}';

  if (folderCount == 0) {
    return 'Záloha obsahuje $chords (bez složek).';
  }
  if (folderCount == 1) {
    return 'Záloha obsahuje $chords ve 1 složce.';
  }
  return 'Záloha obsahuje $chords ve $folderCount složkách.';
}

String _pluralCz(int n, String one, String few, String many) {
  if (n == 1) return one;
  if (n >= 2 && n <= 4) return few;
  return many;
}

String _quote(String value) => '"$value"';