# Nectar 0.4 - the Business side

## Getting started
1. **Settings → Business → Import tracker.** Pick your Business Project Tracker (.xlsx).
2. Nectar works out every figure the sheet does and shows how many match (your current tracker: all 349). It also lists anything worth a look, like CAX-008 having no company.
3. On the same screen, say which business accounts are in your personal ledger (Bilal - HDFC Savings is your HDFC Bank, and so on). Nectar suggests these.
4. Press **Import**. It syncs to the phone like everything else.

You only import once. After that you work in Nectar. Importing again replaces the business records (never your personal ledger).

## Switching
- **Mac:** the Personal | Business switch is at the top of the sidebar.
- **Phone:** the switch is at the top of Home. In Business, the tabs become Home · Projects · Money · Vendors · More.

## A project, start to finish
1. **New project** (Add → Project): ID, name, client, company, the client's GST % and TDS %.
2. **Estimate:** one line per item, with the vendor, their cost and your markup (or your own price).
3. **Client approved:** one tap. Every quoted line becomes approved, the project becomes Confirmed, and you can note the PO number. Set lines you won't do to Dropped first; they're hidden unless you ask.
4. **Invoice sent:** note the invoice number and amount. (Nectar keeps the number; you still make the invoice where you do now.)
5. **Money in:** type what reached the bank. Nectar works out the invoice, GST and TDS behind *Tax details*.
6. **Pay vendor:** type what left the bank. The vendor's GST and usual TDS fill in; the payment counts against their line.
7. **Mark done** once the client has paid and vendors are settled.

The strip at the top of each project shows the stage, and the green box says the one thing to do next.

## Typing it
On the business side, the quick-add box understands sentences like:
- "Paid Mahesh 10k for IBM from HDFC"
- "Received 1.5L for HCL into Antcep"
- "1180 hosting for PDS from HDFC" (a project expense)
- "Moved 20000 from Kotak to HDFC"

It opens the right form, filled in, for you to check and save.

## The numbers, in plain words
- **To collect from clients:** what clients still owe, after their TDS.
- **To pay vendors:** what you still owe vendors, with their GST.
- **Cash from projects:** money in from clients, less what you paid vendors and expenses. Real bank money, so it still contains the TDS and GST you owe.
- **What you'll keep after tax:** cash from projects, less the TDS you cut from vendors and the GST you owe, plus the TDS clients cut (which comes back to you).
- **Government owes you:** TDS clients cut from your payments. It comes back when you file.
- **You owe the government:** TDS you cut from vendors (deposit by the 7th of the next month) and GST collected less GST on vendor bills.

## Your personal ledger stays in step
- When a business payment goes through an account that's also in your ledger, *Also add to my ledger* is ticked by default. The entry gets added and linked.
- Editing the business payment later updates the linked ledger entry too.
- **Ledger links** shows business payments and ledger entries that match, are missing, or differ (e.g. Mahesh: ₹40,000 in the business sheet vs ₹15,000 in your ledger). You decide each one.

## Also in 0.4
- **Mac:** a **Lock** button at the bottom of the sidebar, and ⌘L.
- **Lock timing:** the Mac no longer locks again by itself while you use it. The phone waits 15 minutes away before asking again. Both can be changed in Settings.
- **Ledger:** one Add button instead of two.
- **Home:** "Others owe me" is now **After settling dues**: the net amount, with what's owed both ways underneath.
- **Typed and spoken entries:** you see one line (amount, category, account, company, date). Tap any part to change it, then Save. *More details* opens the full form.
