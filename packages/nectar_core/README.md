# nectar_core

Pure-Dart core shared by the Nectar Mac and phone apps. No Flutter, no network.

| File | What it does |
| --- | --- |
| `lib/src/model.dart` | Accounts, transactions, parties, recurring payments |
| `lib/src/ledger.dart` | Balances, dues, statement checks, monthly summary |
| `lib/src/import_personal_sheet.dart` | Reads the Personal Finance .xlsx |
| `lib/src/validate.dart` | Checks an entry before it is accepted (Needs review) |
| `lib/src/quick_entry.dart` | Turns "450 petrol on Octane" into a draft entry |
| `lib/src/money.dart` | Paise maths, ₹ formatting, amount parsing |

## Tools (run against your own sheet; nothing is uploaded)

```bash
dart run tool/verify_sheet.dart ~/Downloads/Personal_Finance.xlsx
dart run tool/try_entry.dart ~/Downloads/Personal_Finance.xlsx "450 petrol on Octane"
dart run tool/accuracy.dart ~/Downloads/Personal_Finance.xlsx --misses
```

## Tests

```bash
dart test
```
