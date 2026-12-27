import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:genzeb/app/app.dart';
import 'package:genzeb/app/providers.dart';
import 'package:genzeb/features/alerts/data/money_alert_repositories.dart';
import 'package:genzeb/features/budget/data/in_memory_budget_repository.dart';
import 'package:genzeb/features/reports/application/report_service.dart';
import 'package:genzeb/features/sms_ingestion/data/in_memory_sms_message_repository.dart';
import 'package:genzeb/features/transactions/data/in_memory_ledger_repository.dart';
import 'package:genzeb/features/transactions/domain/models/money.dart';
import 'package:genzeb/features/transactions/domain/models/transaction_models.dart';
import 'package:genzeb/features/transactions/presentation/ledger_prompt.dart';
import 'package:genzeb/features/transactions/presentation/transactions_screen.dart';

TransactionRecord _record(
  String id, {
  String? note,
  int minor = 50000,
  TransactionType type = TransactionType.expense,
  String category = 'food',
  String? sender,
  String? snippet,
  DateTime? at,
  TransactionReviewStatus review = TransactionReviewStatus.autoAccepted,
}) {
  return TransactionRecord(
    id: id,
    accountId: 'a',
    type: type,
    amount: Money(minorUnits: minor),
    occurredAt: at ?? DateTime(2026, 12, 5, 9),
    categoryId: category,
    source: sender == null ? TransactionSource.manual : TransactionSource.sms,
    note: note,
    smsSender: sender,
    smsSnippet: snippet,
    reviewStatus: review,
    statementBalanceMinor: 98765400,
  );
}

LedgerPrompt _prompt(
  List<TransactionRecord> records, {
  FlowAnalysis flows = FlowAnalysis.empty,
  List<Account> accounts = const [],
  String? show,
  String search = '',
}) {
  return LedgerPrompt(
    records: records,
    flows: flows,
    dates: 'Dec 1, 2026 – Dec 31, 2026',
    banks: 'CBE, telebirr',
    show: show,
    search: search,
    accounts: accounts,
  );
}

Widget _app(
  InMemoryLedgerRepository ledger, {
  Widget child = const GenzebApp(),
}) {
  return ProviderScope(
    overrides: [
      ledgerRepositoryProvider.overrideWithValue(ledger),
      budgetRepositoryProvider.overrideWithValue(InMemoryBudgetRepository()),
      smsMessageRepositoryProvider
          .overrideWithValue(InMemorySmsMessageRepository()),
      moneyAlertRepositoryProvider
          .overrideWithValue(InMemoryMoneyAlertRepository()),
    ],
    child: child,
  );
}

void main() {
  group('LedgerPrompt', () {
    test('states the filters and the totals', () {
      final text = _prompt(
        [
          _record('1', note: 'Kaldis', minor: 30000),
          _record('2', note: 'Tomoca', minor: 20000),
          _record(
            '3',
            note: 'Employer',
            minor: 100000,
            type: TransactionType.income,
            category: 'salary',
          ),
        ],
        show: 'From SMS',
      ).build(withTransactions: false, includeNames: false);
      expect(text, contains('Dates: Dec 1, 2026 – Dec 31, 2026\n'));
      expect(text, contains('Banks: CBE, telebirr\n'));
      expect(text, contains('Show: From SMS\n'));
      expect(text, contains('TOTALS (3 transactions)\n'));
      expect(text, contains('Income: 1,000.00\n'));
      expect(text, contains('Spending: 500.00\n'));
      expect(text, contains('Net: 500.00\n'));
      expect(text, contains('Food & Drink: 500.00\n'));
      expect(text, contains('Salary: 1,000.00\n'));
      expect(text, isNot(contains('TRANSACTIONS, newest')));
      expect(text, endsWith('MY QUESTION: '));
    });

    test('names and search words go in only when asked for', () {
      final prompt = _prompt(
        [_record('1', note: 'Kaldis | Bole')],
        search: 'kaldi',
      );
      final without = prompt.build(withTransactions: true, includeNames: false);
      expect(without, contains('Search: on, words hidden\n'));
      expect(
        without,
        contains('2026-12-05 | out | Food & Drink | 500.00 | Other\n'),
      );
      expect(without.toLowerCase(), isNot(contains('kaldi')));

      final named = prompt.build(withTransactions: true, includeNames: true);
      expect(named, contains('Search: kaldi\n'));
      // A name can't break the columns.
      expect(named, contains('| 500.00 | Other | Kaldis Bole\n'));
    });

    test('own transfers are neither income nor spending', () {
      const flows = FlowAnalysis(internalIds: {'1'}, pairFeeByOutflowId: {});
      final text = _prompt([_record('1')], flows: flows)
          .build(withTransactions: true, includeNames: false);
      expect(text, contains('Spending: 0.00\n'));
      expect(text, contains('not income or spending: 500.00\n'));
      expect(text, contains('| out | Own transfer | 500.00 |'));
    });

    test('rows awaiting review are left out, and it says so', () {
      final prompt = _prompt([
        _record('1'),
        _record('2', review: TransactionReviewStatus.pendingReview),
      ]);
      expect(prompt.transactions.map((tx) => tx.id), ['1']);
      expect(
        prompt.build(withTransactions: false, includeNames: false),
        contains('still waiting for my review: 1\n'),
      );
    });

    test('a long list is cut out loud and its totals are not', () {
      const extra = 5;
      final prompt = _prompt([
        for (var i = 0; i < LedgerPrompt.maxListed + extra; i++)
          _record('$i', minor: 100),
      ]);
      final text = prompt.build(withTransactions: true, includeNames: false);
      expect(prompt.isCut, isTrue);
      expect(text, contains('Only the newest 300 of 305 are listed.'));
      expect(text, contains('Spending: 305.00\n'));
      expect('| 1.00 |'.allMatches(text), hasLength(LedgerPrompt.maxListed));
    });

    test('SMS text, balances and account details never go in', () {
      final text = _prompt(
        [
          _record(
            '1',
            sender: 'CBE',
            snippet: 'Dear Abebe, your Account 1000123456789 has been debited '
                'with ETB500.00. Your Current Balance is ETB 987,654.00. '
                'Ref FT25001ABCDE',
          ),
          _record('2', note: 'Abebe 0911 234 567'),
        ],
        accounts: [
          Account(
            id: 'a',
            name: 'Savings 1000123456789',
            kind: 'bank',
            createdAt: DateTime(2026),
            institutionCode: 'cbe',
          ),
        ],
      ).build(withTransactions: true, includeNames: true);
      expect(text, contains('Abebe [number]\n'));
      for (final secret in [
        '1000123456789',
        '0911',
        '987,654',
        'FT25001ABCDE',
        'Dear',
        'Savings 1000',
      ]) {
        expect(text, isNot(contains(secret)));
      }
    });
  });

  testWidgets('copies exactly what the Ledger shows', (tester) async {
    SharedPreferences.setMockInitialValues({
      'intro_seen': true,
      'sms_setup_done': true,
    });
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final now = DateTime.now();
    final ledger = InMemoryLedgerRepository();
    await ledger.saveTransaction(_record('new', note: 'Tomoca', at: now));
    await ledger.saveTransaction(_record(
      'old',
      note: 'Kaldis',
      minor: 70000,
      at: now.subtract(const Duration(days: 400)),
    ));
    await tester.pumpWidget(_app(ledger));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ledger'));
    await tester.pumpAndSettle();

    Future<void> openSheet() async {
      await tester.tap(find.descendant(
        of: find.byType(TransactionsScreen),
        matching: find.text('Copy as prompt'),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> copy() async {
      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();
      // Let the "Copied" message leave before the next tap.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    }

    // Only this month's row is listed, so only it is copied.
    await openSheet();
    await copy();
    expect(copied.single, contains('TOTALS (1 transaction)'));
    expect(copied.single, contains('Spending: 500.00'));
    expect(copied.single, isNot(contains('Tomoca')));

    // Closing the sheet copies nothing.
    await openSheet();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(copied, hasLength(1));

    // Search reaches the old row, and the copy follows it.
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'kaldi');
    await tester.pumpAndSettle();
    await openSheet();
    await tester.tap(find.text('Include names'));
    await tester.pumpAndSettle();
    await copy();
    expect(copied.last, contains('Dates: All time'));
    expect(copied.last, contains('Search: kaldi'));
    expect(copied.last, contains('| 700.00 | Other | Kaldis'));
  });

  testWidgets('the button shows on a small phone, and hides with no rows',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'intro_seen': true,
      'sms_setup_done': true,
    });
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final button = find.text('Copy as prompt');
    final ledger = InMemoryLedgerRepository();
    for (var i = 0; i < 2; i++) {
      await ledger.saveTransaction(
        _record('$i', note: 'Shop $i', minor: 5000, at: DateTime.now()),
      );
    }
    // The Ledger alone: the test font is far wider than the real one, and
    // Home's buttons don't fit 360 px in it.
    await tester.pumpWidget(_app(
      ledger,
      child: const MaterialApp(home: Scaffold(body: TransactionsScreen())),
    ));
    await tester.pumpAndSettle();
    expect(button.hitTestable(), findsOneWidget);

    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(button, findsNothing);
  });
}
