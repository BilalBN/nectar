# Nectar

Personal and business money in one place: say or type a payment, Nectar fills in the rest, keeps your Google Sheets in sync both ways, and never locks you out of your own data.

Part of the same family as Hive and Comb.

## Layout

| Folder | What |
| --- | --- |
| `packages/nectar_core` | Shared Dart core: model, balances, import, checks, quick entry |
| `apps/nectar` | Mac app (Android in M2) |
| `server/` | Encrypted sync on the Comb droplet (later milestone) |

## Milestones

| | Scope | Status |
| --- | --- | --- |
| M0 | Core engine: model, balances matching the sheet, sheet import, quick entry | Done |
| M1 | Mac app: home, ledger, quick add, accounts, cards, dues, Needs review, backups | Done |
| M2 | Android app + widget, voice entry | Next |
| M3 | Encrypted sync via the droplet; two-way Google Sheets sync | |
| M4 | Nightly export to Obsidian and Google Drive; restore test | |

Phase 2 (business documents, receipts) and Phase 3 (statements) follow; see the spec.

## Your data stays out of this repo

`.gitignore` blocks spreadsheets and exports. Tests use made-up data only.
