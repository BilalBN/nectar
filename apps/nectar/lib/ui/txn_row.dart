import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// One entry in a list: description, account and category, amount.
class TxnRow extends StatelessWidget {
  const TxnRow({
    super.key,
    required this.txn,
    required this.book,
    this.onTap,
    this.selected = false,
    this.showDate = true,
  });

  final Txn txn;
  final NectarBook book;
  final VoidCallback? onTap;
  final bool selected;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final t = txn;
    final from = book.account(t.accountId)?.name ?? '?';
    final to = book.account(t.toAccountId)?.name;
    final party = book.party(t.partyId)?.name;
    final where = t.type == TxnType.transfer ? '$from → ${to ?? '?'}' : from;
    final detail = [
      where,
      if (t.category != null) t.category!,
      if (party != null && t.type.needsParty) party,
    ].join(' · ');
    final sign = t.type.isInflow
        ? '+'
        : (t.type == TxnType.transfer ? '' : '−');
    final amountColor = t.type.isInflow ? NColors.accent : NColors.ink;

    return Material(
      color: selected ? NColors.accentTint : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              if (showDate)
                SizedBox(
                  width: 58,
                  child: Text(
                    shortDate(t.date),
                    style: const TextStyle(fontSize: 13, color: NColors.muted),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.description.isEmpty ? t.type.label : t.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: NColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (t.type != TxnType.expense)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Chip2.quiet(t.type.label),
                ),
              if (t.type != TxnType.transfer)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Chip2.entity(t.entity),
                ),
              if (t.claim == Claim.toClaim)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Chip2.warn('To claim'),
                ),
              SizedBox(
                width: 110,
                child: Text(
                  '$sign${moneyExact(t.amount)}',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: amountColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
