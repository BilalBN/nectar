# Nectar app

Flutter app for Mac (now) and Android (M2), built on `packages/nectar_core`.

| Folder | What |
| --- | --- |
| `lib/state` | `AppState` (every change goes through it and is saved at once) and `BookStore` (JSON file on this Mac, with 30 daily copies) |
| `lib/ui` | Shell, quick add, the confirm card (`entry_editor.dart`) and one file per page |
| `test` | Widget tests on made-up data |

## Run on the Mac

```bash
cd apps/nectar
flutter pub get
flutter run -d macos
```

Your data is kept in `~/Library/Containers/com.crypt4bits.nectar/Data/Library/Application Support/com.crypt4bits.nectar/data/book.json`; Settings shows the exact path.

## Test

```bash
flutter test
```
