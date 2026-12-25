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
  LedgerSearch(this.flows);

  final FlowAnalysis flows;
  final Map<TransactionRecord, String> _textByRecord = Map.identity();

  static final _whitespace = RegExp(r'\s+');
  static final _amount = RegExp(r'^\d[\d,]*(\.\d{0,2})?$');
  static final _digit = RegExp(r'\d');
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
    // The rest of the SMS is boilerplate and balances, so it is only searched
    // for things that look like a reference, phone or account number.
    return word.length >= 6 &&
        _digit.hasMatch(word) &&
        (record.smsSnippet?.toLowerCase().contains(word) ?? false);
  }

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
    return [
      transactionTitle(record),
      categoryInfoFor(record.categoryId).label,
      if (flows.internalIds.contains(record.id)) kOwnTransferCategory.label,
      transactionSourceLabel(record),
      sender,
      if (institution != EthiopianInstitution.unknown)
        institutionInfo(institution).name,
      // Newlines keep a word from matching across two fields.
    ].join('\n').toLowerCase();
  }
}
