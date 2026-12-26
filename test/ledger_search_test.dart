import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genzeb/app/app.dart';
import 'package:genzeb/app/providers.dart';
import 'package:genzeb/core/utils/formatters.dart';
import 'package:genzeb/features/alerts/data/money_alert_repositories.dart';
import 'package:genzeb/features/budget/data/in_memory_budget_repository.dart';
import 'package:genzeb/features/reports/application/report_service.dart';
import 'package:genzeb/features/sms_ingestion/data/in_memory_sms_message_repository.dart';
import 'package:genzeb/features/transactions/data/in_memory_ledger_repository.dart';
import 'package:genzeb/features/transactions/domain/models/money.dart';
import 'package:genzeb/features/transactions/domain/models/transaction_models.dart';
import 'package:genzeb/features/transactions/presentation/ledger_search.dart';
import 'package:genzeb/features/transactions/presentation/transactions_screen.dart';

TransactionRecord _record(
  String id, {
  String? note,
  int minor = 50000,
  String category = 'food',
  String? sender,
  String? snippet,
  DateTime? at,
}) {
  return TransactionRecord(
    id: id,
    accountId: 'a',
    type: TransactionType.expense,
    amount: Money(minorUnits: minor),
    occurredAt: at ?? DateTime.now(),
    categoryId: category,
    source: sender == null ? TransactionSource.manual : TransactionSource.sms,
    note: note,
    smsSender: sender,
    smsSnippet: snippet,
  );
}

Widget _app(InMemoryLedgerRepository ledger) {
  return ProviderScope(
    overrides: [
      ledgerRepositoryProvider.overrideWithValue(ledger),
      budgetRepositoryProvider.overrideWithValue(InMemoryBudgetRepository()),
      smsMessageRepositoryProvider
          .overrideWithValue(InMemorySmsMessageRepository()),
      moneyAlertRepositoryProvider
          .overrideWithValue(InMemoryMoneyAlertRepository()),
    ],
    child: const GenzebApp(),
  );
}

void main() {
  group('LedgerSearch', () {
    final search = LedgerSearch(FlowAnalysis.empty);
    bool hit(TransactionRecord r, String q) => search.matches(r, q);

    test('matches name and category, any case, part of a word', () {
      final r = _record('1', note: 'Kaldis Coffee');
      expect(hit(r, 'KALDI'), isTrue);
      expect(hit(r, 'drink'), isTrue);
      expect(hit(r, 'taxi'), isFalse);
    });

    test('every word has to match, in any order', () {
      final r = _record('1', note: 'Kaldis Coffee');
      expect(hit(r, 'coffee kaldis'), isTrue);
      expect(hit(r, 'coffee tomoca'), isFalse);
    });

    test('amounts match whole birr, not a prefix', () {
      final r = _record('1', note: 'Rent', minor: 150050);
      expect(hit(r, '1500'), isTrue);
      expect(hit(r, '1,500'), isTrue);
      expect(hit(r, '1500.5'), isTrue);
      expect(hit(r, '1500 birr'), isTrue);
      expect(hit(r, 'ETB 1500'), isTrue);
      expect(hit(r, '150'), isFalse);
      expect(hit(r, '1500.6'), isFalse);
    });

    test('finds a bank by short and full name', () {
      final r = _record('1', note: 'Rent', sender: 'CBE');
      expect(hit(r, 'cbe'), isTrue);
      expect(hit(r, 'commercial bank'), isTrue);
      expect(hit(r, 'telebirr'), isFalse);
    });

    test('finds a manual entry by the bank of its account', () {
      final byAccount = LedgerSearch(
        FlowAnalysis.empty,
        accounts: [
          Account(
            id: 'a',
            name: 'Salary account',
            kind: 'bank',
            createdAt: DateTime(2026),
            institutionCode: 'cbe',
          ),
        ],
      );
      final r = _record('1', note: 'Rent');
      expect(byAccount.matches(r, 'cbe'), isTrue);
      expect(byAccount.matches(r, 'commercial bank'), isTrue);
      expect(byAccount.matches(r, 'salary'), isTrue);
      expect(byAccount.matches(r, 'telebirr'), isFalse);
    });

    test('SMS body is searched for references, not boilerplate', () {
      final r = _record(
        '1',
        note: 'Rent',
        sender: 'CBE',
        snippet: 'Dear customer, balance ETB 900.00. Ref FT25001ABCDE',
      );
      expect(hit(r, 'ft25001abcde'), isTrue);
      expect(hit(r, 'customer'), isFalse);
      expect(hit(r, '900'), isFalse);
    });

    test('a balance in the SMS is not the amount', () {
      final r = _record(
        '1',
        note: 'Rent',
        minor: 20000,
        sender: 'CBE',
        snippet: 'Debited with ETB200.00 to 251911234567. Total 100200.15. '
            'Your Current Balance is ETB 12,345.00. Loan 150000 birr. '
            'https://apps.cbe.com.et:100/?id=FT26140R3T8P13572468',
      );
      expect(hit(r, '200'), isTrue);
      expect(hit(r, '12,345'), isFalse);
      expect(hit(r, '12,345.00'), isFalse);
      expect(hit(r, '100200'), isFalse);
      expect(hit(r, '150000'), isFalse);
      expect(hit(r, '251911234567'), isTrue);
      expect(hit(r, 'ft26140r3t8p'), isTrue);
    });

    test('finds own transfers by label', () {
      final own = LedgerSearch(
        const FlowAnalysis(internalIds: {'1'}, pairFeeByOutflowId: {}),
      );
      expect(own.matches(_record('1', note: 'Me'), 'own transfer'), isTrue);
      expect(own.matches(_record('2', note: 'Me'), 'own transfer'), isFalse);
    });
  });

  testWidgets('results start at the top of a scrolled ledger', (tester) async {
    SharedPreferences.setMockInitialValues({
      'intro_seen': true,
      'sms_setup_done': true,
    });
    final ledger = InMemoryLedgerRepository();
    final now = DateTime.now();
    for (var i = 0; i < 40; i++) {
      await ledger.saveTransaction(_record(
        '$i',
        note: 'Shop $i',
        at: now.subtract(Duration(milliseconds: i)),
      ));
    }
    await tester.pumpWidget(_app(ledger));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('Shop 3'), const Offset(0, -900));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'shop');
    await tester.pumpAndSettle();
    expect(find.text('Shop 0').hitTestable(), findsOneWidget);
  });

  testWidgets('a month picked while searching does not stick', (tester) async {
    SharedPreferences.setMockInitialValues({
      'intro_seen': true,
      'sms_setup_done': true,
    });
    final ledger = InMemoryLedgerRepository();
    await ledger.saveTransaction(_record('new', note: 'Tomoca'));
    await tester.pumpWidget(_app(ledger));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final thisMonth = formatMonth(now);
    final lastMonth = formatMonth(DateTime(now.year, now.month - 1));
    final inLedger = find.byType(TransactionsScreen);
    Finder ledgerText(String text) =>
        find.descendant(of: inLedger, matching: find.text(text));
    expect(ledgerText(thisMonth), findsOneWidget);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.tap(ledgerText('All time'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Month'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: inLedger,
      matching: find.byIcon(Icons.chevron_left_rounded),
    ));
    await tester.pumpAndSettle();
    expect(ledgerText(lastMonth), findsOneWidget);

    await tester.tap(find.byTooltip('Close search'));
    await tester.pumpAndSettle();
    expect(ledgerText(thisMonth), findsOneWidget);
  });

  testWidgets('search reaches past months, and Back restores the month',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'intro_seen': true,
      'sms_setup_done': true,
    });
    final ledger = InMemoryLedgerRepository();
    await ledger.saveTransaction(_record('new', note: 'Tomoca'));
    await ledger.saveTransaction(_record(
      'old',
      note: 'Kaldis',
      at: DateTime.now().subtract(const Duration(days: 400)),
    ));
    await tester.pumpWidget(_app(ledger));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();
    expect(find.text('Kaldis'), findsNothing);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kaldi');
    await tester.pumpAndSettle();
    expect(find.text('Kaldis'), findsOneWidget);
    expect(find.text('Tomoca'), findsNothing);
    expect(find.text('1 transaction'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No matches for “zzz”'), findsOneWidget);
    expect(find.text('Clear filters'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Tomoca'), findsOneWidget);
    expect(find.text('Kaldis'), findsNothing);
  });
}
