# Setting up Nectar M2: Mac, phone and sync

About 30 minutes, in this order. Paste any error into the chat.

## 1. Put the code on GitHub (Mac)

1. On GitHub, create an empty repo **BilalBN/nectar**. Make it **public**, like Comb: it holds no data or secrets, and the droplet can then download it without a key. (If you want it private, tell me and I'll add a deploy key step.)
2. Put `nectar-m2.bundle` in Downloads, then:
   ```bash
   cd "/Users/bilalbinnazar/Hard Drive/GITHUB/C4B"
   git clone -b main ~/Downloads/nectar-m2.bundle nectar
   cd nectar
   git branch m2/android-sync origin/m2/android-sync
   git remote set-url origin https://github.com/BilalBN/nectar.git
   git push -u origin main
   git push -u origin m2/android-sync
   ```
3. Open a pull request **m2/android-sync → main**. Don't merge yet. It includes M1.

## 2. Phone signing key (once)

Keep `nectar-release.jks` and its password in your password manager. Every future phone build must be signed with it, or the update won't install over the old app.

In the repo on GitHub: **Settings → Secrets and variables → Actions → New repository secret**, three times:

| Name | Value |
| --- | --- |
| `NECTAR_KEYSTORE_BASE64` | run `base64 -i ~/Downloads/nectar-release.jks \| pbcopy`, then paste |
| `NECTAR_STOREPASSWORD` | the password from `password.txt` |
| `NECTAR_KEYPASSWORD` | the same password |

## 3. Subdomain (Cloudflare DNS)

gridnovatech.in's DNS is on **Cloudflare** (BigRock only registers the name). In Cloudflare → gridnovatech.in → **DNS → Records → Add record**: type **A**, name **nectar**, IPv4 = the droplet's IP (the same as comb), **Proxy status: DNS only (grey cloud)**. Check with `dig +short nectar.gridnovatech.in`: it must print the droplet's IP, not Cloudflare addresses (104.x / 172.67.x).

## 4. Sync server on the droplet

```bash
ssh root@<droplet-ip>
git clone -b m2/android-sync https://github.com/BilalBN/nectar.git ~/nectar
bash ~/nectar/deploy/droplet/setup.sh nectar.gridnovatech.in
```

It builds the Nectar container, adds `nectar.gridnovatech.in` to Comb's Caddy (keeping the old Caddyfile as `Caddyfile.before-nectar`), sets a nightly backup at 02:45, waits for HTTPS, and prints a **setup code**. Comb keeps running throughout.

Open https://nectar.gridnovatech.in/v1/health: it should say `"status":"ok"`.

## 5. Mac

1. In the pull request: **Checks → Mac app build → Summary → Artifacts → Nectar-macOS**. Open the download to get **Nectar.dmg**, double-click it, and drag **Nectar** onto **Applications**. Then once:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Nectar.app
   ```
2. Open Nectar → **Import Personal Finance (.xlsx)** (Google Sheets → File → Download → .xlsx). Home should show ₹3,66,764 held.
3. **Settings → Sync → Set up sync (first device)**: server `https://nectar.gridnovatech.in`, the setup code → **Connect**.
4. **Save the recovery key** it shows in your password manager. Without it, a lost set of devices means lost synced data.

## 6. Phone (Nothing Phone 2a)

1. Copy **Nectar-0.2.0.apk** to the phone (Google Drive, or the build from **Checks → Android app build → Artifacts → Nectar-android**), open it and allow installing from that app.
2. Open Nectar → **Join from my Mac**.
3. On the Mac: **Settings → Sync → Add a device**. On the phone: **Scan the QR code**, allow the camera. Your book appears.
4. Voice: Android **Settings → Google → Search, Assistant & Voice → Voice → Offline speech recognition** → download **English (India)** (and Malayalam/Hindi if you want them). Nectar asks the phone to recognise offline; with the pack downloaded your words stay on the phone.
5. Widget: long-press the home screen → **Widgets → Nectar**.

## 7. Check it works

- Phone: tap the mic, say "chai 40 on Octane", save. Mac: within a minute (or Settings → Sync → **Sync now**) it's in the ledger.
- Mac: edit an amount. Phone: pull to the Ledger tab after a few seconds.
- Turn on airplane mode, add an entry, turn it off: it syncs by itself.

## 8. Merge

When all is well: merge the PR (Squash and merge), then

```bash
# Mac
git switch main && git pull && git branch -D m2/android-sync
# droplet
cd ~/nectar && git checkout main && git pull && bash deploy/droplet/update.sh
```

## If something goes wrong

| Problem | What to do |
| --- | --- |
| setup.sh: "No running Caddy container" | Comb isn't running: `cd ~/comb/deploy/droplet && docker compose up -d`, then run setup.sh again |
| setup.sh: "isn't answering yet" | DNS not there yet; wait a few minutes and run it again |
| A Comb update complains about the Caddyfile | Run `bash ~/nectar/deploy/droplet/setup.sh nectar.gridnovatech.in` again after the update |
| Phone: "This server already has a synced book" | Use **Join from my Mac**, not Set up sync |
| Lost every device | On the droplet `bash ~/nectar/deploy/droplet/new-setup-code.sh`; on a new device Set up sync, tick "I lost all my devices", enter the recovery key |
