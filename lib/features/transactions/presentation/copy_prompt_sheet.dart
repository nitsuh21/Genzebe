import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:genzeb/design_system/sheets.dart';
import 'package:genzeb/features/transactions/presentation/ledger_prompt.dart';

/// Asks how much to include, then copies the prompt.
Future<void> showCopyPromptSheet(
  BuildContext context,
  LedgerPrompt prompt,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final text = await showAppSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CopyPromptSheet(prompt: prompt),
  );
  if (text == null) return;
  await Clipboard.setData(ClipboardData(text: text));
  messenger.showSnackBar(
    const SnackBar(
      content: Text('Copied. Paste it into Claude or ChatGPT, then ask.'),
    ),
  );
}

class _CopyPromptSheet extends StatefulWidget {
  const _CopyPromptSheet({required this.prompt});

  final LedgerPrompt prompt;

  @override
  State<_CopyPromptSheet> createState() => _CopyPromptSheetState();
}

class _CopyPromptSheetState extends State<_CopyPromptSheet> {
  bool _withTransactions = true;
  bool _includeNames = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final prompt = widget.prompt;
    final count = prompt.transactions.length;
    final searching = prompt.search.isNotEmpty;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Copy as prompt',
            style: theme.textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            [
              prompt.dates,
              'Banks: ${prompt.banks}',
              if (prompt.show != null) prompt.show!,
              if (searching) 'Search: ${prompt.search}',
            ].join(' • '),
            style: muted,
          ),
          const SizedBox(height: 8),
          _choice(
            theme,
            title: 'Totals and transactions',
            subtitle: prompt.isCut
                ? 'Lists the newest ${LedgerPrompt.maxListed} of $count. '
                    'Totals cover all of them.'
                : count == 1
                    ? 'Lists 1 transaction'
                    : 'Lists $count transactions',
            withTransactions: true,
          ),
          _choice(
            theme,
            title: 'Totals only',
            subtitle: 'Income, spending and categories added up',
            withTransactions: false,
          ),
          if (_withTransactions || searching)
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              title: const Text('Include names'),
              subtitle: Text(
                [
                  if (_withTransactions)
                    'Who you paid or got money from, and notes',
                  if (searching) 'Your search words',
                ].join(' • '),
              ),
              value: _includeNames,
              onChanged: (value) => setState(() => _includeNames = value),
            ),
          const SizedBox(height: 12),
          Text(
            'Nothing is sent until you paste it. The chat you paste it into '
            'keeps it. SMS text, balances and account numbers are left out.',
            style: muted,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(
              prompt.build(
                withTransactions: _withTransactions,
                includeNames: _includeNames,
              ),
            ),
            icon: const Icon(Icons.copy_rounded, size: 19),
            label: const Text('Copy'),
          ),
        ],
      ),
    );
  }

  Widget _choice(
    ThemeData theme, {
    required String title,
    required String subtitle,
    required bool withTransactions,
  }) {
    final selected = _withTransactions == withTransactions;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      selected: selected,
      title: Text(
        title,
        style: TextStyle(
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(subtitle),
      trailing: selected
          ? Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary)
          : null,
      onTap: () => setState(() => _withTransactions = withTransactions),
    );
  }
}
