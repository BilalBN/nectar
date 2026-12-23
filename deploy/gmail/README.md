# Statements from Gmail

`save-statements.gs` runs in your own Google account (Google Apps Script). Once
a day it saves statement PDFs from Gmail into `My Drive/Nectar/Statements`.
Nectar on the Mac checks that folder and shows new ones on Home.

Why a script in your account and not a Google sign-in inside Nectar: reading
Gmail is a "restricted" permission. For an app that isn't reviewed by Google
(a paid security review), the sign-in stops working every 7 days. A script you
own has no such limit, and your email never passes through Nectar's server.

## Set up (once, about 5 minutes)

1. Open https://script.google.com signed in with the Gmail account the
   statements come to, and click **New project**.
2. Delete what's in the editor, paste all of `save-statements.gs`, and name
   the project "Nectar statements".
3. Check `BANKS` at the top: it has the domains your IDFC, SBI Card,
   IndusInd and HDFC statements come from. If one of your statement emails
   comes from another address, add the part after the @.
4. If Nectar's Drive folder (Settings → Bills and files) is not "My Drive"
   itself, change `FOLDER` at the top to match.
5. Pick **setUp** in the function list at the top and click **Run**.
6. Google asks to allow it: choose your account, then **Advanced** →
   **Go to Nectar statements (unsafe)** → **Allow**. ("Unsafe" only means
   Google hasn't reviewed a script you wrote for yourself.)
7. The log shows how many statements it saved. From now on it runs every
   morning.

To stop it: script.google.com → the project → Triggers (clock icon) → delete.
