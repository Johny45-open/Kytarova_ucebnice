import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kytarova_ucebnice/chord_logic.dart';
import 'package:kytarova_ucebnice/main.dart';
import 'package:kytarova_ucebnice/services/backup_service.dart';
import 'package:kytarova_ucebnice/services/chord_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

ChordLibrary _library() {
  return ChordLibrary(
    folders: [ChordFolder(id: 'f1', name: 'Basové')],
    chords: [
      SavedChord('E', [0, 2, 2, 0, 0, 0], folderId: 'f1'),
      SavedChord('G', [3, 2, 0, 0, 0, 3]),
    ],
  );
}

Future<void> _pumpAppWith(WidgetTester tester, ChordLibrary library) async {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    SystemChannels.platform,
    (MethodCall call) async {
      if (call.method == 'Clipboard.setData') return null;
      return null;
    },
  );
  SharedPreferences.setMockInitialValues({
    ChordStorage.libraryKey: jsonEncode({
      'folders': library.folders.map((f) => f.toJson()).toList(),
      'chords': library.chords.map((c) => c.toJson()).toList(),
    }),
  });
  await tester.pumpWidget(const KytarovaUcebniceApp());
  await tester.pumpAndSettle();
}

Future<void> _openWizard(WidgetTester tester) async {
  await tester.tap(find.text('Záloha a obnova'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _choose(WidgetTester tester, bool backup) async {
  final label = backup ? 'Zálohovat akordy' : 'Obnovit zálohu';
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('průvodce zálohy nabídne obě akce a projde kroky', (tester) async {
    await _pumpAppWith(tester, _library());

    await _openWizard(tester);
    expect(find.text('Co chcete udělat?'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Zálohovat akordy'),
      ).autofocus,
      isTrue,
    );

    await _choose(tester, true);
    expect(find.text('Co obsahuje záloha'), findsOneWidget);
    expect(find.text('Záloha obsahuje 2 akordy ve 1 složce.'), findsOneWidget);

    await tester.tap(find.text('Zkopírovat zálohu'));
    await tester.pumpAndSettle();
    expect(find.text('Záloha ve schránce'), findsOneWidget);
    expect(
      find.textContaining('Text zálohy je v schránce'),
      findsOneWidget,
    );
    expect(
      tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Pokračovat'),
      ).autofocus,
      isTrue,
    );

    await tester.tap(find.text('Zobrazit text zálohy'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.textContaining('kytarova-ucebnice-backup'), findsOneWidget);

    await tester.tap(find.text('Skrýt text zálohy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pokračovat'));
    await tester.pumpAndSettle();
    expect(find.text('Uložte text zálohy'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Zavřít'),
      ).autofocus,
      isTrue,
    );

    await tester.tap(find.text('Zavřít'));
    await tester.pumpAndSettle();
    expect(find.text('Co obsahuje záloha'), findsNothing);
  });

  testWidgets('obnova ověří zálohu a nahradí data', (tester) async {
    final restored = ChordLibrary(
      folders: [ChordFolder(id: 'f2', name: 'Nová')],
      chords: [
        SavedChord('Nový', [1, 2, 3, 0, 0, 0], folderId: 'f2'),
      ],
    );
    await _pumpAppWith(tester, _library());

    await _openWizard(tester);
    await _choose(tester, false);
    expect(find.text('Vložte text zálohy'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).autofocus,
      isTrue,
    );

    await tester.enterText(find.byType(TextField), encodeBackup(restored));
    await tester.tap(find.text('Ověřit'));
    await tester.pumpAndSettle();

    expect(find.text('Ověřená záloha'), findsOneWidget);
    expect(find.textContaining('1 akord'), findsOneWidget);
    expect(find.textContaining('ve 1 složce'), findsOneWidget);
    expect(find.textContaining('nemožné vrátit zpět'), findsOneWidget);
    expect(
      tester.widget<TextButton>(
        find.widgetWithText(TextButton, 'Zpět'),
      ).autofocus,
      isTrue,
    );

    await tester.tap(find.text('Obnovit'));
    await tester.pumpAndSettle();

    expect(find.text('Data byla obnovena'), findsOneWidget);
    expect(mySavedChords.single.name, 'Nový');
    expect(myChordFolders.single.name, 'Nová');

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(ChordStorage.libraryKey)!;
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final savedChords = decoded['chords'] as List;
    expect(savedChords, hasLength(1));
    expect(savedChords.single['name'], 'Nový');

    await tester.tap(find.text('Zavřít'));
    await tester.pumpAndSettle();
    expect(find.text('Ověřená záloha'), findsNothing);
  });

  testWidgets('neplatná záloha zůstane v dialogu a data se nezmění',
      (tester) async {
    await _pumpAppWith(tester, _library());
    final before = mySavedChords.map((c) => c.name).toList();

    await _openWizard(tester);
    await _choose(tester, false);
    await tester.enterText(find.byType(TextField), 'neni-json');
    await tester.tap(find.text('Ověřit'));
    await tester.pumpAndSettle();

    expect(find.text('Vložte text zálohy'), findsOneWidget);
    expect(find.textContaining('není platný JSON'), findsOneWidget);
    expect(mySavedChords.map((c) => c.name).toList(), before);

    await tester.tap(find.text('Zrušit'));
    await tester.pumpAndSettle();
    expect(find.text('Vložit text zálohy'), findsNothing);
  });

  testWidgets('prázdný text zálohy hlásí chybu', (tester) async {
    await _pumpAppWith(tester, _library());

    await _openWizard(tester);
    await _choose(tester, false);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Ověřit'));
    await tester.pumpAndSettle();

    expect(find.text('Vložte text zálohy'), findsOneWidget);
    expect(find.text('Vložte text zálohy do pole.'), findsOneWidget);
  });
}