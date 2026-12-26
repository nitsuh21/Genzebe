import 'package:genzeb/core/utils/formatters.dart';
import 'package:genzeb/features/reports/application/report_service.dart';
import 'package:genzeb/features/sms_ingestion/domain/models/institutions.dart';
import 'package:genzeb/features/sms_ingestion/domain/models/sms_models.dart';
import 'package:genzeb/features/transactions/domain/models/categories.dart';
import 'package:genzeb/features/transactions/domain/models/transaction_models.dart';
import 'package:genzeb/features/transactions/presentation/transaction_tile.dart';

/// Finds ledger rows by what a person sees on them: name, note, category,
/// bank or amount. Every word typed has to match something on the row.
///
/// Reading the merchant out of an SMS is regex work, so each row's text is
/// built once and reused on every keystroke.
class LedgerSearch {
  LedgerSearch(this.flows, {this.accounts = const []});

  final FlowAnalysis flows;
  final List<Account> accounts;
  late final _accountById = {for (final a in accounts) a.id: a};
  final Map<TransactionRecord, String> _textByRecord = Map.identity();
  final Map<TransactionRecord, String> _smsByRecord = Map.identity();

  static final _whitespace = RegExp(r'\s+');
  static final _amount = RegExp(r'^\d[\d,]*(\.\d{0,2})?$');
  static final _digit = RegExp(r'\d');

  /// Money as bank messages write it: "320 birr", "ETB5,000.00", "6746.14".
  static final _money = RegExp(
    r'\b\d[\d,]*(?:\.\d+)?\s*(?:birr\b|ብር)'
    r'|(?:\b(?:etb|birr|br)|ብር)[\s.:-]*\d[\d,]*(?:\.\d+)?'
    r'|\b\d[\d,]*\.\d{1,2}(?!\d)'
    r'|\b\d{1,3}(?:,\d{3})+\b',
  );
  static const _currencyWords = {'etb', 'birr', 'br', 'ብር'};

  bool matches(TransactionRecord record, String query) {
    final typed = query
        .toLowerCase()
        .split(_whitespace)
        .where((word) => word.isNotEmpty)
        .toList();
    // "500 birr" means 500; a lone "birr" is still searched as typed.
    final words =
        typed.where((word) => !_currencyWords.contains(word)).toList();
    return (words.isEmpty ? typed : words)
        .every((word) => _matchesWord(record, word));
  }

  bool _matchesWord(TransactionRecord record, String word) {
    final text = _textByRecord[record] ??= _textFor(record);
    if (text.contains(word)) return true;
    if (_amount.hasMatch(word) && _matchesAmount(record, word)) return true;
    // The rest of the SMS is boilerplate, so it is only searched for things
    // that look like a reference, phone or account number.
    if (word.length < 6 || !_digit.hasMatch(word)) return false;
    return (_smsByRecord[record] ??= _smsWithoutMoney(record)).contains(word);
  }

  /// Balances and fees go, or searching 12,345 would find every payment
  /// that happened to leave that much in the account.
  String _smsWithoutMoney(TransactionRecord record) =>
      (record.smsSnippet ?? '').toLowerCase().replaceAll(_money, '\n');

  /// "500" finds any 500-something-cents amount but not 5,000.
  bool _matchesAmount(TransactionRecord record, String word) {
    final typed = word.replaceAll(',', '');
    final amount =
        formatMinorPlain(record.amount.minorUnits.abs()).replaceAll(',', '');
    return typed.contains('.')
        ? amount.startsWith(typed)
        : amount.split('.').first == typed;
  }

  String _textFor(TransactionRecord record) {
    final sender = record.smsSender?.trim() ?? '';
    final institution = institutionForSender(sender);
    // Rows added by hand have no sender; their account names the bank.
    final account = _accountById[record.accountId];
    final accountBank = institutionInfoForCode(account?.institutionCode);
    return [
      transactionTitle(record),
      categoryInfoFor(record.categoryId).label,
      if (flows.internalIds.contains(record.id)) kOwnTransferCategory.label,
      transactionSourceLabel(record),
      sender,
      if (institution != EthiopianInstitution.unknown)
        institutionInfo(institution).name,
      if (account != null) account.name,
      if (accountBank.id != EthiopianInstitution.unknown) ...[
        accountBank.shortName,
        accountBank.name,
      ],
      // Newlines keep a word from matching across two fields.
    ].join('\n').toLowerCase();
  }
}
