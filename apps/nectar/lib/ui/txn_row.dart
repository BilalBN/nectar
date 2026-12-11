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
        : (t.type == TxnType.transfer ? '' : '-');
    final amountColor = t.type.isInflow ? NColors.accent : NColors.ink;

    final narrow = MediaQuery.sizeOf(context).width < 720;
    final dateText = showDate && narrow ? '${shortDate(t.date)} · ' : '';
    return Material(
      color: selected ? NColors.accentTint : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              if (showDate && !narrow)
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
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            t.description.isEmpty
                                ? t.type.label
                                : t.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                        if (book.attachments.any(
                          (a) => a.owner == 'txn:${t.id}',
                        ))
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.attach_file,
                              size: 14,
                              color: NColors.muted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$dateText$detail',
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
              if (t.type != TxnType.expense && !narrow)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Chip2.quiet(t.type.label),
                ),
              if (t.type != TxnType.transfer &&
                  !(narrow &&
                      (t.claim == Claim.toClaim ||
                          t.entity == null ||
                          normalizeName(t.entity!) == 'personal')))
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Chip2.entity(t.entity),
                ),
              if (t.business != null)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Chip2(
                    'Business',
                    fg: NColors.biz,
                    bg: NColors.bizTint,
                  ),
                ),
              // On a phone one chip says both: "CAX · claim".
              if (t.claim == Claim.toClaim)
                Padding(
                  padding: EdgeInsets.only(right: narrow ? 8 : 12),
                  child: Chip2.warn(
                    narrow ? '${t.entity ?? ''} · claim' : 'To claim',
                  ),
                ),
              SizedBox(
                width: narrow ? 92 : 110,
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
