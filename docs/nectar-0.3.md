# Nectar 0.3: what's new and how to use it

## Adding entries
- **Phone:** type in the bar, or tap the mic inside it to speak. The round **+** offers Say it, Type it or Fill in the form. The bar is on Home, Ledger, Cards and Dues.
- **Mac:** the quick-add bar has a mic, and **Add entry** opens a blank form. ⌘K still jumps to the bar.
- "Food with Firu and Neethu 114 hdfc rupay" is now a Personal expense with no party. People only become the party for money owed (lent, borrowed, repaid, got back) or "paid for Neethu".

## Voice (Whisper)
Speech is turned into text on the device by Whisper (base English model). Tap the mic, speak, and tap **Done**: pauses don't stop it. Your account, people and company names are given to Whisper so it spells them right. Builds from GitHub include the model. A build without it offers a one-time 60 MB download.

## Accounts, cards and Dues
- **Accounts → Add account or card**, or tap any account to rename it or change its type, opening balance, other names, card limit and statement or due day. **Archive** hides a closed account from pickers but keeps its history.
- **Dues → Add person or company**, or tap a name to rename it or change its opening "owed me / I owed" amounts. Archive works the same way.

## Companies
**Settings → Companies**: choose which company another is shown under (Gridnova under C4B), add companies, and **Replace a company from a date**. After the date, new entries use the new name and the old one isn't offered; older entries keep the old name.

## Claims
**Claims** (sidebar, or the Claims tile on Home) lists everything to claim, by company, with To claim, Claimed and Received totals. Filter by dates and stage. Tick entries to **Mark claimed**. Use **Record payment** when a company pays you back: it adds the Got back entry in Dues and can mark the ticked claims received. **Export PDF** makes the claims PDF on the device (saved on the Mac, shared from the phone).

## Home and categories
- Home has more tiles (spent this month, came in, claims to come back, due soon) and **Where the money went**: a ring chart by category for this month, last month or 3 months; Personal, Business or All. Tap a slice or row to see its entries.
- **Categories**: every category with this month's spend. Tap one to see its entries and move them. Add or rename categories (renaming moves the entries). New: Clothing and Footwear, Cosmetics and Grooming, Home and Kitchen.
- **Mac: Suggest better categories** proposes clearer categories for old entries (e.g. Myntra shoes → Clothing and Footwear). Untick any, then Move.

## Checking an account against its statement (Mac)
**Accounts → ⋯ → Check with a statement…** and pick the PDF (password asked if needed), Excel (.xlsx) or CSV.
1. Nectar finds the columns itself and checks every row against the running balance, then says whether it read the whole statement correctly.
2. It compares rows from your start date: **matched**, **on the statement, not in Nectar** (with a suggested entry), **different amounts**, and **in Nectar, not on the statement**. It shows the balance gap and how much the items explain.
3. Nothing changes until you choose: Add (or Edit first), Skip, Use the statement's amount, Keep, Delete. Repeats like daily SIP debits are grouped with Add all and Skip all.
4. **Save bank balance** records the statement's closing balance so Accounts shows whether Nectar agrees.

A bank whose layout Nectar can't read asks you once which column is which and remembers it. Old .xls files: save as .xlsx or .csv first.
