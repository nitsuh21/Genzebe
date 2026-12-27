import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:genzeb/app/providers.dart';
import 'package:genzeb/core/utils/formatters.dart';
import 'package:genzeb/design_system/sheets.dart';
import 'package:genzeb/design_system/widgets.dart';
import 'package:genzeb/features/reports/application/report_service.dart';
import 'package:genzeb/features/transactions/domain/models/transaction_models.dart';
import 'package:genzeb/features/transactions/presentation/add_transaction_sheet.dart';
import 'package:genzeb/features/transactions/presentation/copy_prompt_sheet.dart';
import 'package:genzeb/features/transactions/presentation/ledger_prompt.dart';
import 'package:genzeb/features/transactions/presentation/ledger_search.dart';
import 'package:genzeb/features/transactions/presentation/transaction_detail_sheet.dart';
import 'package:genzeb/features/transactions/presentation/transaction_tile.dart';

enum _LedgerFilter { all, income, expense, ownTransfers, sms, manual }

enum _LedgerPeriod {
  today,
  yesterday,
  thisWeek,
  thisMonth,
  quarter,
  semiAnnual,
  all,
  custom,
}

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  _LedgerFilter _filter = _LedgerFilter.all;
  _LedgerPeriod _period = _LedgerPeriod.thisMonth;
  DateTimeRange? _customRange;

  /// First day of the month shown when [_period] is `thisMonth`; the
  /// stepper moves it so any past month is one tap away.
  DateTime _monthAnchor = firstOfMonth(DateTime.now());

  final _searchController = TextEditingController();
  bool _searching = false;

  /// What to go back to when search closes. The month and range are kept
  /// too, since both can be changed while searching.
  ({_LedgerPeriod period, DateTime month, DateTimeRange? range})? _beforeSearch;

  LedgerSearch _search = LedgerSearch(FlowAnalysis.empty);

  String get _query => _searching ? _searchController.text.trim() : '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Search covers all time: whoever is looking for a payment rarely knows
  /// which month it was in. The period button can still narrow it.
  void _openSearch() {
    setState(() {
      _beforeSearch =
          (period: _period, month: _monthAnchor, range: _customRange);
      _period = _LedgerPeriod.all;
      _searching = true;
    });
  }

  void _closeSearch() {
    setState(() {
      _searchController.clear();
      if (_beforeSearch case final before?) {
        _period = before.period;
        _monthAnchor = before.month;
        _customRange = before.range;
      }
      _searching = false;
    });
  }

  bool get _isCurrentMonth => _monthAnchor == firstOfMonth(DateTime.now());

  void _shiftMonth(int delta) {
    setState(() {
      _monthAnchor = DateTime(_monthAnchor.year, _monthAnchor.month + delta, 1);
    });
  }

  bool _matches(TransactionRecord record, FlowAnalysis flows) {
    final ownTransfer = flows.internalIds.contains(record.id);
    switch (_filter) {
      case _LedgerFilter.all:
        return true;
      case _LedgerFilter.income:
        return isInflowType(record.type) && !ownTransfer;
      case _LedgerFilter.expense:
        return isOutflowType(record.type) && !ownTransfer;
      case _LedgerFilter.ownTransfers:
        return ownTransfer;
      case _LedgerFilter.sms:
        return record.source == TransactionSource.sms;
      case _LedgerFilter.manual:
        return record.source == TransactionSource.manual;
    }
  }

  /// The `[start, end)` days shown, or null for all time.
  (DateTime, DateTime)? _periodRange() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    DateTime dayAfter(DateTime day, [int days = 1]) =>
        DateTime(day.year, day.month, day.day + days);
    switch (_period) {
      case _LedgerPeriod.today:
        return (today, dayAfter(today));
      case _LedgerPeriod.yesterday:
        return (dayAfter(today, -1), today);
      case _LedgerPeriod.thisWeek:
        final weekStart = dayAfter(today, 1 - today.weekday);
        return (weekStart, dayAfter(weekStart, 7));
      case _LedgerPeriod.thisMonth:
        return (
          _monthAnchor,
          DateTime(_monthAnchor.year, _monthAnchor.month + 1, 1),
        );
      // Trailing windows ending today — a calendar quarter/half-year would
      // include months that haven't happened yet.
      case _LedgerPeriod.quarter:
        return trailingMonths(today, 3);
      case _LedgerPeriod.semiAnnual:
        return trailingMonths(today, 6);
      case _LedgerPeriod.custom:
        final range = _customRange;
        if (range == null) return null;
        return (DateUtils.dateOnly(range.start), dayAfter(range.end));
      case _LedgerPeriod.all:
        return null;
    }
  }

  bool _inRange(TransactionRecord record, (DateTime, DateTime)? range) {
    if (range == null) return true;
    final (start, end) = range;
    return !record.occurredAt.isBefore(start) &&
        record.occurredAt.isBefore(end);
  }

  /// Every bank picked, by name: "3 banks" would tell a chat nothing.
  String _bankNames(
    List<InstitutionFilterOption> options,
    Set<String> selected,
  ) {
    if (selected.isEmpty) return 'All';
    final labelByCode = {for (final o in options) o.code: o.label};
    return [
      for (final code in selected) labelByCode[code] ?? code.toUpperCase(),
    ].join(', ');
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final initial = _customRange ??
        DateTimeRange(
          start: now.subtract(const Duration(days: 30)),
          end: now,
        );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 3),
      lastDate: now,
      initialDateRange: initial,
    );
    if (picked == null) return;
    setState(() {
      _customRange = picked;
      _period = _LedgerPeriod.custom;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transactionsAsync = ref.watch(ledgerTransactionsProvider);
    final flows =
        ref.watch(flowAnalysisProvider).valueOrNull ?? FlowAnalysis.empty;
    final institutionOptionsAsync = ref.watch(institutionFilterOptionsProvider);
    final selectedInstitutionCodes =
        ref.watch(selectedInstitutionCodesProvider);
    final safeBottom = MediaQuery.of(context).viewPadding.bottom;
    final onLedgerTab = ref.watch(homeTabProvider) == 1;
    final accounts =
        ref.watch(accountsProvider).valueOrNull ?? const <Account>[];
    if (!identical(_search.flows, flows) ||
        !identical(_search.accounts, accounts)) {
      _search = LedgerSearch(flows, accounts: accounts);
    }
    final query = _query;

    final scaffold = Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: _searching
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                FloatingActionButton(
                  // Two buttons on one screen can't share the default tag.
                  heroTag: 'ledger-search',
                  tooltip: 'Search',
                  backgroundColor: theme.cardTheme.color,
                  foregroundColor: theme.colorScheme.primary,
                  onPressed: _openSearch,
                  child: const Icon(Icons.search_rounded),
                ),
                const SizedBox(height: 12),
                FloatingActionButton.extended(
                  onPressed: () => showAddTransactionSheet(context, ref),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add'),
                ),
              ],
            ),
      body: transactionsAsync.when(
        // A background sync must not swap the list for a spinner and take
        // the keyboard away mid-word.
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (allRecords) {
          final range = _periodRange();
          final records = allRecords
              .where((record) => _matches(record, flows))
              .where((record) => _inRange(record, range))
              .where(
                  (record) => query.isEmpty || _search.matches(record, query))
              .toList()
            ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
          final net = records.fold<int>(
            0,
            (sum, record) => sum + _countedMinor(record, flows),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                child: SizedBox(
                  height: 48,
                  child: _searching
                      ? _SearchField(
                          controller: _searchController,
                          onChanged: () => setState(() {}),
                          onClose: _closeSearch,
                        )
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Ledger',
                            style: theme.textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                ),
              ),
              // One compact filter bar — no horizontal scrolling. Each button
              // opens a bottom-sheet picker and shows the active value.
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: _FilterButton(
                        icon: Icons.tune_rounded,
                        label: _filterLabel(_filter),
                        active: _filter != _LedgerFilter.all,
                        onTap: _pickTypeFilter,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FilterButton(
                        icon: Icons.account_balance_rounded,
                        label: _institutionSummary(
                          institutionOptionsAsync.valueOrNull ?? const [],
                          selectedInstitutionCodes,
                        ),
                        active: selectedInstitutionCodes.isNotEmpty,
                        onTap: () => _pickInstitutions(
                          institutionOptionsAsync.valueOrNull ?? const [],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _FilterButton(
                        icon: Icons.calendar_month_rounded,
                        label: _period == _LedgerPeriod.custom &&
                                _customRange != null
                            ? '${formatDay(_customRange!.start)}–${formatDay(_customRange!.end)}'
                            : _period == _LedgerPeriod.thisMonth
                                ? formatShortMonth(_monthAnchor)
                                : _periodLabel(_period),
                        active: _period != _LedgerPeriod.all,
                        onTap: _pickPeriod,
                      ),
                    ),
                  ],
                ),
              ),
              if (_period == _LedgerPeriod.thisMonth)
                MonthStepper(
                  month: _monthAnchor,
                  canGoForward: !_isCurrentMonth,
                  onPrevious: () => _shiftMonth(-1),
                  onNext: () => _shiftMonth(1),
                ),
              const SizedBox(height: 4),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        records.length == 1
                            ? '1 transaction'
                            : '${records.length} transactions',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      formatSignedMinorEtb(net),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (records.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        foregroundColor: theme.colorScheme.primary,
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy as prompt'),
                      // Exactly the rows listed, whatever filter is on.
                      onPressed: () => showCopyPromptSheet(
                        context,
                        LedgerPrompt(
                          records: records,
                          flows: flows,
                          dates: range == null
                              ? 'All time'
                              : formatDayRange(range.$1, range.$2),
                          banks: _bankNames(
                            institutionOptionsAsync.valueOrNull ?? const [],
                            selectedInstitutionCodes,
                          ),
                          show: _filter == _LedgerFilter.all
                              ? null
                              : _filterLabel(_filter),
                          search: query,
                          accounts: accounts,
                        ),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: records.isEmpty && query.isNotEmpty
                    ? _NoMatches(
                        query: query,
                        // Null when no filter is hiding anything.
                        onClearFilters: _filter == _LedgerFilter.all &&
                                _period == _LedgerPeriod.all &&
                                selectedInstitutionCodes.isEmpty
                            ? null
                            : () {
                                clearInstitutionFilters(ref);
                                setState(() {
                                  _filter = _LedgerFilter.all;
                                  _period = _LedgerPeriod.all;
                                });
                              },
                      )
                    : records.isEmpty
                        ? _EmptyLedger(
                            // Filters hiding existing rows is a different story
                            // from a genuinely empty ledger.
                            filtered: allRecords.isNotEmpty,
                            periodLabel: _period == _LedgerPeriod.thisMonth
                                ? formatMonth(_monthAnchor)
                                : _periodLabel(_period).toLowerCase(),
                            onShowAll: () => setState(() {
                              _period = _LedgerPeriod.all;
                              _filter = _LedgerFilter.all;
                            }),
                            onAdd: () => showAddTransactionSheet(context, ref),
                          )
                        : RefreshIndicator(
                            onRefresh: () async => refreshAppData(ref),
                            child: _GroupedList(
                              // A different set of rows starts at the top.
                              key: ValueKey(
                                (query, _filter, _period, _monthAnchor),
                              ),
                              records: records,
                              bottomInset: safeBottom,
                            ),
                          ),
              ),
            ],
          );
        },
      ),
    );

    // Back closes the search first. The tab check matters because every tab
    // stays mounted: an open search here must not swallow Back elsewhere.
    return PopScope(
      canPop: !(_searching && onLedgerTab),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: scaffold,
    );
  }

  String _institutionSummary(
    List<InstitutionFilterOption> options,
    Set<String> selected,
  ) {
    if (selected.isEmpty) return 'All banks';
    if (selected.length == 1) {
      return options
          .firstWhere(
            (o) => o.code == selected.first,
            orElse: () => InstitutionFilterOption(
              code: selected.first,
              label: selected.first.toUpperCase(),
            ),
          )
          .label;
    }
    return '${selected.length} banks';
  }

  Future<void> _pickTypeFilter() async {
    final picked = await _showOptionsSheet<_LedgerFilter>(
      title: 'Show',
      options: [
        for (final filter in _LedgerFilter.values)
          _SheetOption(value: filter, label: _filterLabel(filter)),
      ],
      current: _filter,
    );
    if (picked != null) setState(() => _filter = picked);
  }

  Future<void> _pickPeriod() async {
    final picked = await _showOptionsSheet<_LedgerPeriod>(
      title: 'Period',
      options: [
        for (final period in _LedgerPeriod.values)
          if (period != _LedgerPeriod.custom)
            _SheetOption(value: period, label: _periodLabel(period)),
        const _SheetOption(
          value: _LedgerPeriod.custom,
          label: 'Custom range…',
        ),
      ],
      current: _period,
    );
    if (picked == null) return;
    if (picked == _LedgerPeriod.custom) {
      await _pickDateRange();
    } else {
      setState(() => _period = picked);
    }
  }

  Future<void> _pickInstitutions(
    List<InstitutionFilterOption> options,
  ) async {
    if (options.isEmpty) return;
    await showAppSheet<void>(
      context: context,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return Consumer(
          builder: (context, sheetRef, _) {
            final selected = sheetRef.watch(selectedInstitutionCodesProvider);
            return SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Institutions',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      value: selected.isEmpty,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('All institutions'),
                      onChanged: (_) => clearInstitutionFilters(ref),
                    ),
                    for (final option in options)
                      CheckboxListTile(
                        value: selected.contains(option.code),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(option.label),
                        onChanged: (_) =>
                            toggleInstitutionFilter(ref, option.code),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<T?> _showOptionsSheet<T>({
    required String title,
    required List<_SheetOption<T>> options,
    required T current,
  }) {
    return showAppSheet<T>(
      context: context,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                for (final option in options)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    title: Text(
                      option.label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: option.value == current
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    trailing: option.value == current
                        ? Icon(Icons.check_circle_rounded,
                            color: theme.colorScheme.primary)
                        : null,
                    onTap: () => Navigator.of(sheetContext).pop(option.value),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _filterLabel(_LedgerFilter filter) {
    switch (filter) {
      case _LedgerFilter.all:
        return 'All';
      case _LedgerFilter.income:
        return 'Income';
      case _LedgerFilter.expense:
        return 'Expense';
      case _LedgerFilter.ownTransfers:
        return 'Own transfers';
      case _LedgerFilter.sms:
        return 'From SMS';
      case _LedgerFilter.manual:
        return 'Manual';
    }
  }

  String _periodLabel(_LedgerPeriod period) {
    switch (period) {
      case _LedgerPeriod.today:
        return 'Today';
      case _LedgerPeriod.yesterday:
        return 'Yesterday';
      case _LedgerPeriod.thisWeek:
        return 'Week';
      case _LedgerPeriod.thisMonth:
        return 'Month';
      case _LedgerPeriod.quarter:
        return 'Last 3 months';
      case _LedgerPeriod.semiAnnual:
        return 'Last 6 months';
      case _LedgerPeriod.all:
        return 'All time';
      case _LedgerPeriod.custom:
        return 'Custom';
    }
  }
}

class _SheetOption<T> {
  const _SheetOption({required this.value, required this.label});

  final T value;
  final String label;
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color =
        active ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant;
    return Material(
      color: active
          ? theme.colorScheme.primary.withValues(alpha: 0.1)
          : theme.cardTheme.color,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: active
                  ? theme.colorScheme.primary.withValues(alpha: 0.5)
                  : theme.colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(Icons.arrow_drop_down_rounded, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a row adds to a ledger total, matching how Reports counts: pending
/// parses show in the list (badged) but count nothing, and an own transfer
/// counts only for what it cost.
int _countedMinor(TransactionRecord record, FlowAnalysis flows) {
  if (record.reviewStatus == TransactionReviewStatus.pendingReview) return 0;
  if (flows.internalIds.contains(record.id)) {
    return isOutflowType(record.type)
        ? -ReportService.feesFor(record, flows)
        : 0;
  }
  return signedMinorForRecord(record);
}

class _GroupedList extends ConsumerWidget {
  const _GroupedList({
    super.key,
    required this.records,
    required this.bottomInset,
  });

  final List<TransactionRecord> records;
  final double bottomInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final flows =
        ref.watch(flowAnalysisProvider).valueOrNull ?? FlowAnalysis.empty;
    final groups = <String, List<TransactionRecord>>{};
    for (final record in records) {
      final key = relativeDayLabel(record.occurredAt);
      groups.putIfAbsent(key, () => []).add(record);
    }

    final children = <Widget>[];
    groups.forEach((label, items) {
      var dayTotal = 0;
      for (final item in items) {
        dayTotal += _countedMinor(item, flows);
      }
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Row(
            children: [
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                formatSignedMinorEtb(dayTotal),
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      children.add(
        TransactionGroup(
          children: [
            for (final item in items)
              TransactionTile(
                record: item,
                grouped: true,
                onTap: () => showTransactionDetail(context, ref, item),
              ),
          ],
        ),
      );
    });

    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      // Room to scroll the last row clear of the floating buttons.
      padding: EdgeInsets.fromLTRB(16, 0, 16, 172 + bottomInset),
      children: children,
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final VoidCallback onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            autofocus: true,
            autocorrect: false,
            textInputAction: TextInputAction.search,
            onChanged: (_) => onChanged(),
            // Otherwise the keyboard comes back after closing a row's sheet.
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            decoration: InputDecoration(
              hintText: 'Name, amount, bank…',
              fillColor: theme.cardTheme.color,
              contentPadding: EdgeInsets.zero,
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Close search',
          icon: const Icon(Icons.close_rounded),
          onPressed: onClose,
        ),
      ],
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.query, required this.onClearFilters});

  final String query;
  final VoidCallback? onClearFilters;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 64, 32, 32),
      children: [
        Icon(
          Icons.search_off_rounded,
          size: 48,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 12),
        Text(
          'No matches for “$query”',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (onClearFilters != null) ...[
          const SizedBox(height: 16),
          Center(
            child: FilledButton.tonal(
              onPressed: onClearFilters,
              child: const Text('Clear filters'),
            ),
          ),
        ],
      ],
    );
  }
}

class _EmptyLedger extends StatelessWidget {
  const _EmptyLedger({
    required this.filtered,
    required this.periodLabel,
    required this.onShowAll,
    required this.onAdd,
  });

  /// True when the ledger has rows but none match the current filters.
  final bool filtered;
  final String periodLabel;
  final VoidCallback onShowAll;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      children: [
        const SizedBox(height: 100),
        Icon(
          filtered ? Icons.event_busy_rounded : Icons.swap_vert_rounded,
          size: 48,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            filtered ? 'No transactions in $periodLabel' : 'Nothing here yet',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: Text(
            filtered
                ? 'Try another month or clear the filters.'
                : 'Add a transaction or sync your SMS.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: filtered
              ? FilledButton.tonalIcon(
                  onPressed: onShowAll,
                  icon: const Icon(Icons.all_inclusive_rounded),
                  label: const Text('Show all time'),
                )
              : FilledButton.icon(
                  onPressed: onAdd,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add transaction'),
                ),
        ),
      ],
    );
  }
}
