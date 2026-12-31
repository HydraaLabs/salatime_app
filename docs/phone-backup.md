# Reading history and settings backup

SalaTime has no account and stores nothing on a server of its own.

- **Phone:** settings and reading history live in the app's preferences. The
  history is one document, `reading_progress_v2`. Each reading carries the time of
  its last edit, and an unchecked reading keeps its row with a zero count, so two
  copies can always be merged: the latest edit wins.
- **Android:** Google's automatic backup carries the preferences to a new phone. The
  Drive API is not used: Google does not allow backups in app data without its
  written agreement.
- **iPhone:** `PhoneCloudBackup` keeps `readings_v1` and `settings_v1` (gzipped JSON)
  in iCloud key-value storage. Apple allows 1 MB, so above 700 KB the oldest days stay
  on the phone only. Settings are merged three ways from the last common state.
  A new iPhone never sends its defaults over an existing copy.

What leaves the phone is limited by `PreferenceSchema`: no precise location, no
personal sound file, no system permission.

## Former accounts

Version 1.0.40 and earlier kept one document per account
(`reading_progress_v1_*`). The first launch merges the guest document and that of
the account still signed in. When nobody is signed in, every document found on the
phone is merged. The old documents are left untouched. Readings that were only on
the server, never synchronized to this phone, are not recovered.
