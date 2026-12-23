/**
 * Nectar: saves bank and credit card statements from your Gmail into
 * Google Drive, in My Drive/Nectar/Statements. Nectar on your Mac checks
 * that folder and offers each new one to compare with your entries.
 *
 * It runs in your own Google account, once a day. Nothing goes to Nectar's
 * server or anywhere else. Each email it saves from gets the label
 * "nectar-saved", so it is saved once.
 *
 * Setup: paste this into a new project at script.google.com, run "setUp"
 * once and allow it. That's all.
 */

// The folder in My Drive. If Nectar's Drive folder (Settings → Bills and
// files) is a folder inside My Drive, put that folder's name first, e.g.
// 'Finance/Nectar/Statements'.
const FOLDER = 'Nectar/Statements';

// Your banks: the part after the @ in the address their statements come
// from. Add a line for a new bank or card. Only emails from these, with a
// PDF attached, are saved.
const BANKS = [
  'idfcfirstbank.com', // IDFC FIRST credit card
  'sbicard.com', // SBI Card
  'indusind.com', // IndusInd credit card
  'hdfcbank.net', // HDFC Bank (statements)
  'hdfcbank.com', // HDFC Bank
];

// Also save any email with "statement" in the subject and a PDF, from any
// sender (a bank not in the list above). Set to true to turn it on.
const ANY_STATEMENT = false;

function search() {
  const from = BANKS.map((b) => `from:${b}`).join(' OR ');
  const any = ANY_STATEMENT
    ? ' OR subject:statement OR subject:"e-statement" OR subject:estatement'
    : '';
  return `has:attachment filename:pdf (${from}${any}) newer_than:60d -label:${LABEL}`;
}

const LABEL = 'nectar-saved';

/** Run once: saves what's there now, then every day at about 8 am. */
function setUp() {
  for (const t of ScriptApp.getProjectTriggers()) {
    if (t.getHandlerFunction() === 'saveStatements') ScriptApp.deleteTrigger(t);
  }
  ScriptApp.newTrigger('saveStatements').timeBased().everyDays(1).atHour(8).create();
  saveStatements();
}

/** Saves the statement PDFs from new matching emails. */
function saveStatements() {
  const folder = folderAt(FOLDER);
  const label = GmailApp.getUserLabelByName(LABEL) || GmailApp.createLabel(LABEL);
  const threads = GmailApp.search(search(), 0, 50);
  let saved = 0;
  for (const thread of threads) {
    for (const msg of thread.getMessages()) {
      const day = Utilities.formatDate(msg.getDate(), Session.getScriptTimeZone(), 'yyyy-MM-dd');
      const from = senderName(msg.getFrom());
      for (const att of msg.getAttachments()) {
        if (!/\.pdf$/i.test(att.getName()) && att.getContentType() !== 'application/pdf') continue;
        const name = `${day} ${from} ${att.getName()}`.replace(/[\/\\:]/g, '-');
        if (folder.getFilesByName(name).hasNext()) continue;
        folder.createFile(att.copyBlob().setName(name));
        saved++;
      }
    }
    thread.addLabel(label);
  }
  console.log(`Saved ${saved} statement${saved === 1 ? '' : 's'} to ${FOLDER}.`);
}

/** "IDFC FIRST Bank <statements@bank.com>" → "IDFC FIRST Bank". */
function senderName(from) {
  const m = from.match(/^\s*"?([^"<]+?)"?\s*</);
  const name = m ? m[1] : from.replace(/@.*/, '');
  return name.trim().slice(0, 40);
}

/** The folder at a path in My Drive, made if it isn't there. */
function folderAt(path) {
  let folder = DriveApp.getRootFolder();
  for (const part of path.split('/').filter(Boolean)) {
    const found = folder.getFoldersByName(part);
    folder = found.hasNext() ? found.next() : folder.createFolder(part);
  }
  return folder;
}
