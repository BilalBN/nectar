import 'package:nectar_core/nectar_core.dart';

/// Made-up accounts shaped like a real setup: two HDFC accounts (bank and
/// card) so the "hdfc" ambiguity is exercised.
final hdfcBank = Account(
  id: 'acc-hdfc-bank',
  name: 'HDFC Bank',
  kind: AccountKind.bank,
  aliases: ['Bilal - HDFC Savings'],
  openingBalance: rupeesToPaise(10000),
);
final hdfcCard = Account(
  id: 'acc-hdfc-rupay-cc',
  name: 'HDFC RuPay CC',
  kind: AccountKind.creditCard,
  openingBalance: rupeesToPaise(2000),
  cardLimit: rupeesToPaise(50000),
  statementDay: 13,
  dueDay: 2,
);
final mayura = Account(
  id: 'acc-idfc-mayura-cc',
  name: 'IDFC Mayura CC',
  kind: AccountKind.creditCard,
);
final octane = Account(
  id: 'acc-sbi-octane-cc',
  name: 'SBI Octane CC',
  kind: AccountKind.creditCard,
);
final phonepe = Account(
  id: 'acc-phonepe-wallet',
  name: 'PhonePe Wallet',
  kind: AccountKind.wallet,
);
final friendBank = Account(
  id: 'acc-friend-idfc',
  name: 'Friend IDFC',
  kind: AccountKind.bank,
  ownership: Ownership.thirdParty,
  openingBalance: rupeesToPaise(5000),
);

final allAccounts = [hdfcBank, hdfcCard, mayura, octane, phonepe, friendBank];

final sajan = Party(id: 'party-sajan', name: 'Sajan');
final cax = Party(
  id: 'party-cax',
  name: 'CAX',
  kind: PartyKind.company,
  openingTheyOwe: rupeesToPaise(1000),
);
final pot = Party(
  id: 'party-pot',
  name: 'Business Pot',
  kind: PartyKind.ownFund,
  linkedAccountId: friendBank.id,
);
final allParties = [sajan, cax, pot];

DateTime day(int d, [int m = 11]) => DateTime.utc(2026, m, d);

var _n = 0;
Txn txn(
  TxnType type,
  num rupees,
  Account account, {
  DateTime? date,
  Account? to,
  String description = '',
  String? category,
  String? entity,
  Claim claim = Claim.none,
  Party? party,
  String? notes,
}) => Txn(
  id: 't${_n++}',
  date: date ?? day(5),
  type: type,
  amount: rupeesToPaise(rupees),
  accountId: account.id,
  toAccountId: to?.id,
  description: description,
  category: category,
  entity: entity,
  claim: claim,
  partyId: party?.id,
  notes: notes,
);
