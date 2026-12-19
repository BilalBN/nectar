## 0.3.0 — M2 sync

- Sync engine: every change is an op with a hybrid clock; the later change wins per entry; deletes stay deleted.
- AES-256-GCM encryption on the device; join codes and recovery keys.
- Outbox survives restarts; pushes in batches, pulls in pages.

## 0.2.0 — M1 support

- `NectarBook`: everything the app keeps, with changes, statements, bank balances and Needs review.
- Save format (JSON) with a version number; newer files are refused rather than misread.
- Due soon: card bills after each statement (less what was paid) and recurring payments not yet logged that month.
- Drafts become entries only when complete; held-back rows import once fixed.

## 0.1.0 — M0 core

- Data model: accounts with aliases and ownership, transactions, parties, recurring payments, categories.
- Ledger: balances, money held, card outstanding, dues, card statement check and monthly summary, matching the Personal Finance sheet's formulas.
- Import of the Personal Finance workbook, with bad rows held back for review.
- Entry checks used for sheet rows and drafts.
- Quick entry: reads a typed or spoken sentence into a draft entry using your history.
