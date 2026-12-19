// Reads the Business Project Tracker workbook. Typed cells become records;
// formula cells are ignored for the data, but their saved results are kept
// so Nectar can show that its own figures match the sheet's, one by one.
import '../ids.dart';
import '../model.dart';
import '../money.dart';
import '../xlsx.dart';
import 'figures.dart';
import 'model.dart';

/// One figure the sheet shows and what Nectar worked out for it.
class FigureCheck {
  FigureCheck(this.label, this.sheet, this.nectar, {this.isCount = false});
  final String label;

  /// Paise, or a plain number when [isCount].
  final int sheet, nectar;
  final bool isCount;
  bool get matches => (sheet - nectar).abs() <= 1;

  String show(int v) => isCount ? '$v' : formatInr(v);

  @override
  String toString() =>
      '${matches ? 'ok ' : 'BAD'} $label: sheet ${show(sheet)}, '
      'Nectar ${show(nectar)}';
}

class BusinessSheetImport {
  BusinessSheetImport._(this.book, this.companies, this.notes, this._saved);

  final BusinessBook book;

  /// Companies from the Lists tab, in order.
  final List<String> companies;

  /// Things worth a look: vendors added because a cost line named them,
  /// lines with the same project, vendor and item, rows skipped.
  final List<String> notes;

  final _Saved _saved;

  /// Every figure the sheet had saved, against Nectar's.
  List<FigureCheck> check() {
    final f = BusinessFigures.of(book);
    final out = <FigureCheck>[];
    void add(String label, num? sheet, Paise nectar) {
      if (sheet == null) return;
      out.add(FigureCheck(label, rupeesToPaise(sheet), nectar));
    }

    final d = _saved.dashboard;
    add('Total selling price', d['selling'], f.selling);
    add('Total margin', d['margin'], f.margin);
    add('Clients still owe you', d['clientsOwe'], f.clientsOwe);
    add('You still owe vendors', d['vendorsOwed'], f.vendorsOwed);
    add('Money held by third parties', d['thirdParty'], f.heldByThirdParties);
    add('Project expenses', d['expenses'], f.expenses);
    add('Net GST position', d['netGst'], f.netGst(companies));
    add('Unrecoverable GST', d['unrecoverable'], f.unrecoverableGst(companies));
    add('TDS held from vendors', d['tdsHeld'], f.tdsHeld);
    add('TDS clients deducted (yours)', d['tdsClaimable'], f.tdsClaimable);
    add('TDS credited to third parties', d['tdsOthers'], f.tdsCreditedToOthers);
    add('Cash received from clients', d['received'], f.received);
    add('Cash paid to vendors (net)', d['paidNet'], f.paidVendorsNet);
    add('Cash profit so far', d['cashProfit'], f.cashProfit);
    if (d['active'] != null) {
      out.add(
        FigureCheck(
          'Active projects',
          d['active']!.round(),
          f.activeProjects,
          isCount: true,
        ),
      );
    }

    for (final p in book.projects) {
      final s = _saved.projects[p.id];
      final pf = f.projects[p.id]!;
      if (s == null) continue;
      String l(String what) => '${p.code} $what';
      add(l('vendor cost'), s['K'], pf.cost);
      add(l('selling price'), s['L'], pf.selling);
      add(l('margin'), s['M'], pf.margin);
      add(l('expected from client'), s['O'], pf.expected);
      add(l('received'), s['P'], pf.received);
      add(l('client balance'), s['Q'], pf.clientBalance);
      add(l('vendor payable'), s['R'], pf.payable);
      add(l('paid to vendors'), s['S'], pf.paidVendors);
      add(l('vendor balance'), s['T'], pf.vendorBalance);
      add(l('pending scope'), s['V'], pf.pendingScope);
      add(l('expenses'), s['W'], pf.expenses);
      add(l('billable expenses'), s['X'], pf.billableExpenses);
      add(l('net margin'), s['Y'], pf.netMargin);
      add(l('GST collected'), s['AA'], pf.gstCollected);
      add(l('TDS by client'), s['AB'], pf.tdsByClient);
      add(l('unrecoverable GST'), s['AC'], pf.unrecoverableGst);
      add(l('vendor TDS'), s['AD'], pf.vendorTds);
      add(l('GST on vendor bills'), s['AE'], pf.vendorGst);
      add(l('cash paid to vendors'), s['AF'], pf.vendorNet);
      add(l('cash profit'), s['AG'], pf.cashProfit);
    }
    for (final e in _saved.lines.entries) {
      final lf = f.lines[e.key];
      if (lf == null) continue;
      final ln = lf.line;
      final code = book.project(ln.projectId)?.code ?? '';
      final vn = book.vendor(ln.vendorId)?.name ?? '';
      String l(String what) => '$code ${ln.item} ($vn) $what';
      add(l('selling'), e.value['K'], ln.selling);
      add(l('payable'), e.value['M'], ln.payable);
      add(l('paid'), e.value['N'], lf.paid);
    }
    for (final e in _saved.vendors.entries) {
      final vf = f.vendors[e.key];
      if (vf == null) continue;
      add('${vf.vendor.name} cost', e.value['H'], vf.cost);
      add('${vf.vendor.name} payable', e.value['I'], vf.payable);
      add('${vf.vendor.name} paid', e.value['J'], vf.paid);
    }
    for (final e in _saved.accounts.entries) {
      final af = f.accounts[e.key];
      if (af == null) continue;
      add('${af.account.name} tracked balance', e.value['K'], af.tracked);
    }
    for (final e in _saved.payments.entries) {
      final p = book.payments.where((x) => x.id == e.key).firstOrNull;
      if (p == null) continue;
      final v = book.vendor(p.vendorId)?.name ?? '';
      add(
        'Payment ${p.date.toIso8601String().substring(0, 10)} $v net',
        e.value['O'],
        p.net,
      );
    }
    for (final e in _saved.receipts.entries) {
      final r = book.receipts.where((x) => x.id == e.key).firstOrNull;
      if (r == null) continue;
      add(
        'Receipt ${r.date.toIso8601String().substring(0, 10)} net expected',
        e.value['R'],
        r.netExpected,
      );
    }
    return out;
  }

  static BusinessSheetImport fromXlsx(List<int> bytes) {
    final wb = XlsxWorkbook.decode(bytes);
    final notes = <String>[];
    final saved = _Saved();

    _Tab tab(String name) {
      final t = wb.sheets[name];
      if (t == null) {
        throw FormatException('The workbook has no "$name" tab');
      }
      return _Tab(name, t);
    }

    _Tab? maybe(String name) {
      final t = wb.sheets[name];
      return t == null ? null : _Tab(name, t);
    }

    // ---- Lists ----
    final companies = <String>[];
    final registered = <String>{};
    final expenseCats = <String>[];
    final lists = maybe('Lists');
    if (lists != null) {
      final h = lists.header('Company');
      for (final r in lists.rowsAfter(h)) {
        final c = r.str('Company');
        if (c != null) companies.add(c);
        final e = r.str('Expense Category');
        if (e != null) expenseCats.add(e);
        final ent = r.str('Entity');
        if (ent != null && r.str('GST Registered?') == 'Yes') {
          registered.add(ent);
        }
      }
    }

    // ---- Accounts ----
    final accounts = <BizAccount>[];
    final accTab = tab('Accounts');
    for (final r in accTab.rowsAfter(accTab.header('Account Nickname'))) {
      final name = r.str('Account Nickname');
      if (name == null) continue;
      if (name.toUpperCase() == 'TOTAL') break;
      final id = slugId('bacc', name);
      final last4 = r.number('Last 4 Digits');
      accounts.add(
        BizAccount(
          id: id,
          name: name,
          holder: r.str('Account Holder'),
          ownership: _ownership(r.str('Ownership')),
          usedFor: r.str('Mainly Used For'),
          bank: r.str('Bank / UPI')?.trim(),
          last4: last4 == null
              ? r.str('Last 4 Digits')
              : last4.toInt().toString().padLeft(4, '0'),
        ),
      );
      saved.accounts[id] = {'K': r.saved('Tracked Balance')};
    }
    String? accountId(String? name) {
      if (name == null) return null;
      final a = accounts
          .where((a) => normalizeName(a.name) == normalizeName(name))
          .firstOrNull;
      if (a != null) return a.id;
      final id = slugId('bacc', name);
      accounts.add(BizAccount(id: id, name: name));
      notes.add('Added account "$name": a row uses it but Accounts lacks it.');
      return id;
    }

    // ---- Vendors ----
    final vendors = <Vendor>[];
    final vTab = tab('Vendors');
    for (final r in vTab.rowsAfter(vTab.header('Vendor Name'))) {
      final name = r.str('Vendor Name');
      if (name == null) continue;
      if (name.toUpperCase() == 'TOTAL') break;
      final id = slugId('vendor', name);
      if (vendors.any((v) => v.id == id)) continue;
      vendors.add(
        Vendor(
          id: id,
          name: name.trim(),
          type: r.str('Type'),
          services: r.str('Services'),
          contact: r.str('Phone / Email'),
          paymentDetails: r.str('Payment Details (UPI / bank ref)'),
          notes: r.str('Notes'),
          defaultTdsPct: (r.number('Default TDS %') ?? 0).toDouble(),
          tdsSection: _noneToNull(r.str('TDS Section')),
        ),
      );
      saved.vendors[id] = {
        'H': r.saved('Total Cost (ex-GST)'),
        'I': r.saved('Total Payable'),
        'J': r.saved('Paid'),
      };
    }
    String vendorId(String name) {
      final v = vendors
          .where((v) => normalizeName(v.name) == normalizeName(name))
          .firstOrNull;
      if (v != null) return v.id;
      final id = slugId('vendor', name);
      vendors.add(Vendor(id: id, name: name.trim()));
      notes.add(
        'Added vendor "$name": a cost line names them but Vendors lacks them.',
      );
      return id;
    }

    // ---- Projects ----
    final projects = <Project>[];
    final pTab = tab('Projects');
    for (final r in pTab.rowsAfter(pTab.header('Project ID'))) {
      final code = r.str('Project ID');
      if (code == null) continue;
      if (code.toUpperCase() == 'TOTAL') {
        saved.dashboard.addAll({
          'selling': r.saved('Selling Price'),
          'margin': r.saved('Margin ₹'),
          'clientsOwe': r.saved('Client Balance'),
          'vendorsOwed': r.saved('Vendor Balance'),
          'expenses': r.saved('Project Expenses'),
          'received': r.saved('Received'),
        });
        break;
      }
      final id = slugId('proj', code);
      final status = r.str('Status');
      final parsed = ProjectStatus.parse(status);
      if (status != null && parsed == null) {
        notes.add('$code: status "$status" not recognised, kept as Lead.');
      }
      if (status == null) notes.add('$code has no status: kept as Lead.');
      if (r.str('Company') == null) notes.add('$code has no company.');
      projects.add(
        Project(
          id: id,
          code: code,
          name: r.str('Project Name') ?? code,
          company: r.str('Company'),
          client: r.str('Client'),
          status: parsed ?? ProjectStatus.lead,
          start: r.date('Start Date'),
          end: r.date('End Date'),
          clientGstPct: (r.number('Client GST %') ?? 0).toDouble(),
          tdsPct: (r.number('TDS %') ?? 0).toDouble(),
          paymentFlow: r
              .str('How Payment Flows (notes)')
              ?.replaceAll(RegExp(r'\s+'), ' '),
        ),
      );
      saved.projects[id] = {
        for (final (col, head) in const [
          ('K', 'Vendor Cost'),
          ('L', 'Selling Price'),
          ('M', 'Margin ₹'),
          ('O', 'Expected from Client'),
          ('P', 'Received'),
          ('Q', 'Client Balance'),
          ('R', 'Vendor Payable'),
          ('S', 'Paid to Vendors'),
          ('T', 'Vendor Balance'),
          ('V', 'Pending Scope (Quoted/Deferred)'),
          ('W', 'Project Expenses'),
          ('X', 'Billable Expenses'),
          ('Y', 'Net Margin ₹'),
          ('AA', 'GST Collected'),
          ('AB', 'TDS by Client'),
          ('AC', 'Unrecoverable Vendor GST'),
          ('AD', 'Vendor TDS Deducted'),
          ('AE', 'GST on Vendor Bills'),
          ('AF', 'Cash Paid to Vendors (net)'),
          ('AG', 'Cash Profit So Far'),
        ])
          col: r.saved(head),
      };
    }
    String? projectId(String? code) {
      if (code == null) return null;
      return projects
          .where((p) => normalizeName(p.code) == normalizeName(code))
          .firstOrNull
          ?.id;
    }

    // ---- Costs ----
    final lines = <CostLine>[];
    final cTab = tab('Costs');
    final seen = <String, int>{};
    for (final r in cTab.rowsAfter(cTab.header('Project ID'))) {
      final code = r.str('Project ID');
      final item = r.str('Line Item');
      final vendor = r.str('Vendor');
      if (code == null || item == null || vendor == null) continue;
      final pid = projectId(code);
      if (pid == null) {
        notes.add(
          'Costs: "$item" is for $code, which isn\'t in Projects. Skipped.',
        );
        continue;
      }
      final vid = vendorId(vendor);
      final key = '$pid|$vid|${normalizeName(item)}';
      seen[key] = (seen[key] ?? 0) + 1;
      if (seen[key] == 2) {
        notes.add(
          '$code has two "$item" lines for $vendor. The sheet counts payments '
          'against both; Nectar puts them on the first.',
        );
      }
      final status = r.str('Line Status');
      final cost = r.number('Vendor Cost (ex-GST)');
      final id = newId();
      lines.add(
        CostLine(
          id: id,
          projectId: pid,
          item: item.trim(),
          vendorId: vid,
          work: r.str('Work Done by This Vendor'),
          quoteRef: r.str('Quote Ref'),
          status: LineStatus.parse(status) ?? LineStatus.quoted,
          cost: rupeesToPaise(cost ?? 0),
          vendorGstPct: (r.number('Vendor GST %') ?? 0).toDouble(),
          markupPct: r.number('Markup %')?.toDouble(),
          sellingOverride: r.number('Selling Price (override)') == null
              ? null
              : rupeesToPaise(r.number('Selling Price (override)')!),
          notes: r.str('Notes'),
        ),
      );
      saved.lines[id] = {
        'K': r.saved('Selling Price'),
        'M': r.saved('Vendor Payable (incl. GST)'),
        'N': r.saved('Paid to Vendor'),
      };
    }
    CostLine? lineFor(String pid, String vid, String item) => lines
        .where(
          (l) =>
              l.projectId == pid &&
              l.vendorId == vid &&
              normalizeName(l.item) == normalizeName(item),
        )
        .firstOrNull;

    // ---- Vendor payments ----
    final payments = <VendorPayment>[];
    final vpTab = tab('Vendor Payments');
    for (final r in vpTab.rowsAfter(vpTab.header('Project ID'))) {
      final code = r.str('Project ID');
      final date = r.date('Date');
      final vendor = r.str('Vendor');
      if (code == null || vendor == null) continue;
      final pid = projectId(code);
      if (pid == null || date == null) {
        notes.add(
          'Vendor Payments: a $vendor row for $code has no '
          '${pid == null ? 'known project' : 'date'}. Skipped.',
        );
        continue;
      }
      final vid = vendorId(vendor);
      final item = r.str('Line Item');
      final line = item == null ? null : lineFor(pid, vid, item);
      if (item != null && line == null) {
        notes.add(
          'Vendor Payments: $code $vendor "$item" matches no cost line.',
        );
      }
      final pct = r.number('% of Line');
      final override = r.number('Base Override');
      final Paise base;
      if (override != null) {
        base = rupeesToPaise(override);
      } else if (pct != null && line != null) {
        base = roundRupee(line.cost * pct);
      } else {
        notes.add(
          'Vendor Payments: $code $vendor on ${_d(date)} has no amount. Skipped.',
        );
        continue;
      }
      final gstPct = line == null || line.cost == 0
          ? 0.0
          : line.payable / line.cost - 1;
      final id = newId();
      payments.add(
        VendorPayment(
          id: id,
          projectId: pid,
          date: date,
          vendorId: vid,
          lineId: line?.id,
          milestone: r.str('Milestone / Ref'),
          base: base,
          gstPct: gstPct,
          tdsPct: (r.number('TDS %') ?? 0).toDouble(),
          accountId: accountId(r.str('Paid From Account')) ?? '',
          vendorInvoiceNo: r.str('Vendor Invoice #'),
          notes: r.str('Notes'),
        ),
      );
      saved.payments[id] = {'O': r.saved('Net Paid (bank)')};
    }

    // ---- Receipts ----
    final receipts = <ClientReceipt>[];
    final rTab = tab('Receipts');
    for (final r in rTab.rowsAfter(rTab.header('Project ID'))) {
      final code = r.str('Project ID');
      final amount = r.number('Amount Received');
      if (code == null || amount == null) continue;
      final pid = projectId(code);
      final date = r.date('Date');
      if (pid == null || date == null) {
        notes.add(
          'Receipts: a row for $code has no '
          '${pid == null ? 'known project' : 'date'}. Skipped.',
        );
        continue;
      }
      final project = projects.firstWhere((p) => p.id == pid);
      final id = newId();
      final base = r.number('Invoice Base (ex-GST)');
      receipts.add(
        ClientReceipt(
          id: id,
          projectId: pid,
          date: date,
          amount: rupeesToPaise(amount),
          accountId: accountId(r.str('Received Into Account')) ?? '',
          description: r.str('Description / Milestone') ?? '',
          invoiceNo: _noneToNull(r.str('Invoice # (optional)')),
          mode: r.str('Payment Mode'),
          notes: r.str('Notes'),
          invoiceBase: base == null ? null : rupeesToPaise(base),
          gstPct: base == null ? 0 : project.clientGstPct,
          tdsPct: (r.number('TDS %') ?? 0).toDouble(),
        ),
      );
      saved.receipts[id] = {'R': r.saved('Net Expected')};
    }

    // ---- Transfers ----
    final transfers = <BizTransfer>[];
    final tTab = tab('Transfers');
    for (final r in tTab.rowsAfter(tTab.header('Date'))) {
      final date = r.date('Date');
      final amount = r.number('Amount');
      final from = r.str('From Account');
      final to = r.str('To Account');
      if (date == null || amount == null || from == null || to == null) {
        continue;
      }
      transfers.add(
        BizTransfer(
          id: newId(),
          date: date,
          fromId: accountId(from)!,
          toId: accountId(to)!,
          amount: rupeesToPaise(amount),
          projectId: projectId(r.str('Project ID (optional)')),
          notes: r.str('Notes'),
        ),
      );
    }

    // ---- Expenses ----
    final expenses = <ProjectExpense>[];
    final eTab = tab('Expenses');
    for (final r in eTab.rowsAfter(eTab.header('Project ID'))) {
      final code = r.str('Project ID');
      final amount = r.number('Amount (₹)');
      if (code == null || amount == null) continue;
      final pid = projectId(code);
      final date = r.date('Date');
      if (pid == null || date == null) {
        notes.add(
          'Expenses: a row for $code has no '
          '${pid == null ? 'known project' : 'date'}. Skipped.',
        );
        continue;
      }
      expenses.add(
        ProjectExpense(
          id: newId(),
          projectId: pid,
          date: date,
          item: (r.str('Expense Item') ?? '').trim(),
          category: r.str('Category'),
          amount: rupeesToPaise(amount),
          billable: r.str('Billable to Client?') == 'Yes',
          accountId: accountId(r.str('Paid From Account')) ?? '',
          paidBy: r.str('Paid By'),
          reimbursed: r.str('Reimbursed?') == 'Yes',
          notes: r.str('Notes'),
        ),
      );
    }

    // ---- Dashboard and Tax Position: the saved headline figures ----
    final dash = maybe('Dashboard');
    if (dash != null) {
      num? beside(String label, {int offset = 1}) {
        for (final row in dash.rows) {
          for (var c = 0; c < row.length; c++) {
            final v = row[c];
            if (v is XText && v.value.trim() == label) {
              final n = c + offset < row.length ? row[c + offset] : null;
              return _savedNum(n);
            }
          }
        }
        return null;
      }

      saved.dashboard.addAll({
        'active': beside('Active projects'),
        'thirdParty': beside('Money held by third parties'),
        'netGst': beside('Net GST position'),
        'unrecoverable': beside('Unrecoverable GST (cost)'),
        'tdsHeld': beside('TDS held from vendors'),
        'tdsClaimable': beside('TDS clients deducted (yours)'),
        'tdsOthers': beside('TDS credited to third parties'),
        'paidNet': beside('Cash paid to vendors (net)'),
        'cashProfit': beside('Cash profit so far'),
      });
    }

    final book = BusinessBook(
      projects: projects,
      vendors: vendors,
      lines: lines,
      accounts: accounts,
      receipts: receipts,
      payments: payments,
      transfers: transfers,
      expenses: expenses,
      gstRegistered: registered,
      expenseCategories: expenseCats.isEmpty ? null : expenseCats,
    );
    return BusinessSheetImport._(book, companies, notes, saved);
  }
}

String _d(DateTime d) => d.toIso8601String().substring(0, 10);

String? _noneToNull(String? s) {
  if (s == null) return null;
  final t = s.trim();
  return (t.isEmpty || t == 'None' || t == 'NA' || t == '-') ? null : t;
}

Ownership _ownership(String? s) => switch (normalizeName(s ?? '')) {
  'company' => Ownership.company,
  'third-party' || 'third party' || 'thirdparty' => Ownership.thirdParty,
  _ => Ownership.own,
};

num? _savedNum(XCell? c) => switch (c) {
  XNumber() => c.value,
  XFormula(cached: XNumber(:final value)) => value,
  _ => null,
};

class _Saved {
  final dashboard = <String, num?>{};
  final projects = <String, Map<String, num?>>{};
  final lines = <String, Map<String, num?>>{};
  final vendors = <String, Map<String, num?>>{};
  final accounts = <String, Map<String, num?>>{};
  final payments = <String, Map<String, num?>>{};
  final receipts = <String, Map<String, num?>>{};
}

class _Tab {
  _Tab(this.name, this.rows);
  final String name;
  final List<List<XCell?>> rows;

  /// Finds the header row containing [first] and maps headings to columns.
  _Header header(String first) {
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      for (final c in row) {
        if (c is XText && c.value.trim() == first) {
          final cols = <String, int>{};
          for (var i = 0; i < row.length; i++) {
            final v = row[i];
            if (v is XText) cols[v.value.trim()] = i;
          }
          return _Header(r, cols);
        }
      }
    }
    throw FormatException('Could not find the "$first" heading in $name');
  }

  Iterable<_Row> rowsAfter(_Header h) sync* {
    for (var r = h.row + 1; r < rows.length; r++) {
      yield _Row(rows[r], h.cols);
    }
  }
}

class _Header {
  _Header(this.row, this.cols);
  final int row;
  final Map<String, int> cols;
}

class _Row {
  _Row(this.cells, this.cols);
  final List<XCell?> cells;
  final Map<String, int> cols;

  XCell? _at(String heading) {
    final i = cols[heading];
    if (i == null || i >= cells.length) return null;
    return cells[i];
  }

  /// A typed value. Formula cells don't count as typed.
  String? str(String h) {
    final c = _at(h);
    if (c == null || c is XFormula) return null;
    final s = c is XNumber
        ? (c.value == c.value.roundToDouble()
              ? c.value.toInt().toString()
              : c.value.toString())
        : c.text;
    return s.trim().isEmpty ? null : s;
  }

  num? number(String h) => switch (_at(h)) {
    XNumber(:final value) => value,
    XText(:final value) => double.tryParse(value.replaceAll(',', '').trim()),
    _ => null,
  };

  DateTime? date(String h) => switch (_at(h)) {
    XDate(:final value) => DateTime.utc(value.year, value.month, value.day),
    _ => null,
  };

  /// What a formula cell last showed in the sheet (or a typed number).
  num? saved(String h) => _savedNum(_at(h));
}
