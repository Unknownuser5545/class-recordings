# Class Recordings

Phone-friendly player for class recordings (Usool, Tafseer, Hidayatun Nahv, Islahi).

- `index.html` is the whole site (no build step).
- `recordings.json` lists every session: date, length, and its Google Drive file id (`drive`).
- Audio files are not stored in this repo (about 8 GB). They play from Google Drive in Drive's own player, so each file must be shared with "Anyone with the link".
- To add a session, append it to its subject in `recordings.json` with its `drive` id.
- Optional: set `driveKey` (a Google API key) to use the site's own player controls instead, or remove the `drive` ids and set `audioBase` to host the files elsewhere.

## Arabic translator

`arabic-translator/index.html` is a live Arabic to English translator (Google Translate web endpoint, MyMemory as backup) with a best-guess dialect label. No build step.
