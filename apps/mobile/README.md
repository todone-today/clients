# todone for Android (Flutter)

A native app, built from scratch (not a wrapper of the web app). It signs in with email and password and opens your
lists on the phone, end-to-end encrypted exactly as on the web (`lib/crypto.dart` mirrors `sdk/src/crypto.ts`;
`test/crypto_test.dart` proves it on data the web made).

What's in: Today (due and late, from every list), Lists and Brainstorm, a board per list (tap to open, swipe right
to finish, left to delete with undo, hold to reorder), a task editor (when, priority, how long, repeat, steps, note),
quick add, Night/Day. Changes save as you make them; if the web saved first, the change is re-applied to the newer
copy so neither is lost.

Not yet: sign-up and Google/GitHub/Discord sign-in (done on the web for now), offline edits, teams, calendar, goals,
Ask todone, reminders, widgets, an app icon.

## Run

    flutter run                                          # against todone.today
    flutter run --dart-define=API=http://10.0.2.2:4000   # against a local server (npm run local in server/)

The emulator `todone_pixel` (Android 16, 2 GB) is set up on this Mac: `emulator -avd todone_pixel`.

    flutter analyze && flutter test
