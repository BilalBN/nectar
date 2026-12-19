import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

Paise r(num x) => rupeesToPaise(x);
DateTime d(int m, int day) => DateTime.utc(2026, m, day);

NectarBook sample() {
  final book = NectarBook(
    startDate: d(10, 1),
    accounts: [
      Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
      Account(
        id: 'nis',
        name: 'Nisakka IDFC',
        kind: AccountKind.bank,
        ownership: Ownership.thirdParty,
      ),
    ],
  );
  final b = book.business;
  b.accounts.addAll([
    BizAccount(
      id: 'bacc-sree',
      name: 'Srilekshmi Amal Kotak',
      ownership: Ownership.thirdParty,
    ),
    // The tracker's own copy of Nisakka's account, set as the ledger one.
    BizAccount(
      id: 'bacc-nis',
      name: 'Nisakka (tracker)',
      ownership: Ownership.thirdParty,
      ledgerAccountId: 'nis',
    ),
  ]);
  b.projects.add(
    Project(
      id: 'ibm',
      code: 'IBM-009',
      name: 'IBM UI UX',
      company: 'Antcep',
      client: 'IBM',
      status: ProjectStatus.inProgress,
    ),
  );
  b.transfers.add(
    BizTransfer(
      id: 'x1',
      date: d(12, 15),
      fromId: 'bacc-sree',
      toId: ledgerBizId('nis'),
      amount: r(54000),
      projectId: 'ibm',
    ),
  );
  return book;
}

void main() {
  test('a transfer into a ledger account asks to go in the ledger', () {
    final book = sample();
    final todo = transferTodos(book);
    expect(todo.single.transfer.id, 'x1');
    expect(todo.single.match, isNull);
    expect(BizTodo.of(book).transfers.length, 1);

    final t = ledgerEntryForTransfer(book, todo.single.transfer, id: 'n1')!;
    expect(t.type, TxnType.income);
    expect(t.accountId, 'nis');
    expect(t.amount, r(54000));
    expect(t.category, businessCategory);
    expect(t.entity, 'Antcep');
    expect(t.description, 'IBM UI UX - from Srilekshmi Amal Kotak');
    expect(t.business!.kind, BizTagKind.transfer);
    expect(t.business!.account, 'bacc-sree');

    // Added: the business-only copy goes, and the business side still sees
    // the transfer, now from the ledger entry.
    book.txns.add(t);
    book.business.transfers.clear();
    expect(transferTodos(book), isEmpty);
    final eff = effectiveBusiness(book);
    final x = eff.transfers.single;
    expect(x.id, 'txn:n1');
    expect(x.fromId, 'bacc-sree');
    expect(x.toId, ledgerBizId('nis'));
    expect(x.projectId, 'ibm');
    expect(book.ledger.balance('nis'), r(54000));
    // And the tag survives saving.
    final back = bookFromJson(bookToJson(book));
    expect(back.txns.single.business!.account, 'bacc-sree');
    expect(back.txns.single.business!.kind, BizTagKind.transfer);
  });

  test('an entry you already typed is offered instead of a new one', () {
    final book = sample()
      ..txns.add(
        Txn(
          id: 'mine',
          date: d(12, 16),
          type: TxnType.income,
          amount: r(54000),
          accountId: 'nis',
          description: 'IBM money via Sree',
          category: businessCategory,
          entity: 'Antcep',
        ),
      );
    final todo = BizTodo.of(book);
    expect(todo.transfers.single.match!.id, 'mine');
    // Not asked about twice.
    expect(todo.inbox.where((s) => s.txn.id == 'mine'), isEmpty);
    final tagged = tagAsTransfer(
      book,
      todo.transfers.single.match!,
      todo.transfers.single.transfer,
    );
    expect(tagged.description, 'IBM money via Sree');
    expect(tagged.business!.account, 'bacc-sree');
  });

  test('tracker accounts set as a ledger account count too, both ways', () {
    final book = sample();
    book.business.transfers
      ..clear()
      ..add(
        BizTransfer(
          id: 'x2',
          date: d(12, 18),
          fromId: 'bacc-nis',
          toId: ledgerBizId('hdfc'),
          amount: r(10000),
        ),
      )
      ..add(
        BizTransfer(
          id: 'x3',
          date: d(12, 19),
          fromId: 'bacc-nis',
          toId: 'bacc-sree',
          amount: r(5000),
        ),
      )
      ..add(
        BizTransfer(
          id: 'old',
          date: d(9, 19),
          fromId: 'bacc-sree',
          toId: 'bacc-nis',
          amount: r(5000),
        ),
      );
    final todo = transferTodos(book);
    expect([for (final x in todo) x.transfer.id], ['x2', 'x3']);
    final both = ledgerEntryForTransfer(book, todo[0].transfer, id: 'a')!;
    expect(both.type, TxnType.transfer);
    expect(both.accountId, 'nis');
    expect(both.toAccountId, 'hdfc');
    final out = ledgerEntryForTransfer(book, todo[1].transfer, id: 'b')!;
    expect(out.type, TxnType.expense);
    expect(out.accountId, 'nis');
    expect(out.business!.account, 'bacc-sree');
    book.txns.addAll([both, out]);
    book.business.transfers.removeWhere((x) => x.id != 'old');
    final eff = effectiveBusiness(book);
    expect(
      {for (final x in eff.transfers) x.id: '${x.fromId}>${x.toId}'},
      {
        'old': 'bacc-sree>${ledgerBizId('nis')}',
        'txn:a': '${ledgerBizId('nis')}>${ledgerBizId('hdfc')}',
        'txn:b': '${ledgerBizId('nis')}>bacc-sree',
      },
    );
    // Kept on the business side when you say so.
    book.business.transfers.add(
      BizTransfer(
        id: 'x4',
        date: d(12, 20),
        fromId: 'bacc-sree',
        toId: 'bacc-nis',
        amount: r(1),
      ),
    );
    expect(transferTodos(book).length, 1);
    book.business.ignoredLinks.add(
      keepTransferKey(book.business.transfers.last),
    );
    expect(transferTodos(book), isEmpty);
  });

  test('using a debt entry keeps it a debt', () {
    final book = sample();
    book.parties.add(
      Party(id: 'pot', name: 'Business Pot', linkedAccountId: 'nis'),
    );
    book.business.transfers
      ..clear()
      ..add(
        BizTransfer(
          id: 'x5',
          date: d(10, 5),
          fromId: 'bacc-nis',
          toId: ledgerBizId('hdfc'),
          amount: r(60000),
        ),
      );
    book.txns.add(
      Txn(
        id: 'took',
        date: d(10, 5),
        type: TxnType.transfer,
        amount: r(60000),
        accountId: 'nis',
        toAccountId: 'hdfc',
        description: 'Took from Business Pot',
        partyId: 'pot',
      ),
    );
    final before = book.ledger.due('pot').net;
    final todo = transferTodos(book).single;
    expect(todo.match!.id, 'took');
    final tagged = tagAsTransfer(book, todo.match!, todo.transfer);
    book.txns[book.txns.indexWhere((t) => t.id == 'took')] = tagged;
    book.business.transfers.clear();
    expect(tagged.type, TxnType.transfer);
    expect(tagged.category, isNull);
    expect(tagged.partyId, 'pot');
    expect(book.ledger.due('pot').net, before);
    expect(before, -r(60000));
    final eff = effectiveBusiness(book).transfers.single;
    expect(eff.fromId, ledgerBizId('nis'));
    expect(eff.toId, ledgerBizId('hdfc'));
  });
}
