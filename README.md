# Nectar

Personal and business money in one place: say or type a payment, Nectar fills in the rest, keeps your Google Sheets in sync both ways, and never locks you out of your own data.

Part of the same family as Hive and Comb.

## Layout

| Folder | What |
| --- | --- |
| `packages/nectar_core` | Shared Dart core: model, balances, import, checks, quick entry |
| `apps/nectar` | Mac and Android app |
| `server/` | Sync server: stores only encrypted changes |
| `deploy/droplet` | Scripts to run the server next to Comb on the droplet |
| `tools/` | `test-server.sh` to try sync on the Mac |

## Milestones

| | Scope | Status |
| --- | --- | --- |
| M0 | Core engine: model, balances matching the sheet, sheet import, quick entry | Done |
| M1 | Mac app: home, ledger, quick add, accounts, cards, dues, Needs review, backups | Done |
| M2 | Android app, voice entry, widget, app lock; encrypted Mac–phone sync via the droplet | Done |
| M3 | Two-way Google Sheets sync | Next |
| M4 | Nightly export to Obsidian and Google Drive; restore test | |

Phase 2 (business documents, receipts) and Phase 3 (statements) follow; see the spec.

## Your data stays out of this repo

`.gitignore` blocks spreadsheets and exports. Tests use made-up data only.

## How sync works

Each device keeps the whole book. Every change is recorded with a timestamp, encrypted on the device (AES-256-GCM, key never leaves your devices), and sent to the server, which only stores the sealed text. Other devices fetch and apply it; if the same entry changed in two places, the later change wins. The server is a relay and a backup of sealed changes, not the source of truth: if it is down, every device keeps working offline.
