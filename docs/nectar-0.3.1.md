# Nectar 0.3.1 - what changed

## Statement check

- **One entry, several bank rows.** One Nectar entry can now match up to 4 bank rows a couple of days apart, as long as the rows look like the entry. Example: 86,042 paid as 50,000 + 36,042. Matching works even when the bank glues words together ("REPAYMENTSREELEKHM"). A note on the entry such as "Paid as 50,000 and 36,042" settles it straight away. These show under *Paid in parts* and need nothing from you.
- **Investments, by month.** SIP autopays (Indian Clearing Corp), refunds (BSE Clearing) and fund houses no longer show up as dozens of rows. You get one card per month:
  - the total in Nectar;
  - what the bank paid and got back;
  - how far apart the two are.

  If the bank paid more, you can add the difference as one entry. Otherwise choose *Leave it*.
- **Money to your own accounts.** Nectar reads your name from the statement. A row paying someone with your name is a transfer, and the bank code in the row (AUBL = AU, IDFB = IDFC, SBIN = SBI...) says which of your accounts it went to. Tap *Yes, that's me* once so Nectar also remembers your name for statements that don't print it. Your name in a *remark* (like your dad's "TO BILAL") doesn't count.
- **CRED** payments are suggested as a card bill: you pick the card.
- **Already in Nectar on another account.** If a statement row matches an entry on a different account (e.g. HDFC RuPay instead of HDFC Bank), it shows under *On another account in Nectar* with **Move here**. That replaces adding it twice.
- **Is this the right account?** Nectar reads the account number on the statement:
  - If the account has no last 4 digits saved, it offers to save them.
  - If the statement belongs to a different account, it says so and offers to check that one instead.
- **Tidier page.** At the top, a summary of where the difference comes from. Below, rows all share the same layout:
  - date, then a short name with small tags (type, category, company), then the bank's text in small print;
  - the amount, then the buttons.

  The buttons are always in the same place: ✕ skip, ✎ change, then one main button.

## Lock

- On by default on the Mac too (Touch ID or your Mac password) as well as the phone.
- Settings → *Lock again after*: right away, 1, 5 (default), 15 or 60 minutes, or only when Nectar starts.
- On the phone, the app switcher shows a lock instead of your balances.

## Home

- Every number box is now the same size, with or without data.
- **Customise** (top right of Home, or Settings → Home): switch numbers and panels on or off and drag to reorder them. Saved per device.
- The claims box has a **PDF** button, so the export is one tap from Home. The full Claims page is still under More on the phone.

## Entries

- *Claim back* is now four chips (No · To Claim · Claimed · Received), so it no longer looks like a text box.
