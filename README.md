# Ski Menu

iPhone app that finds the restaurant you're in, pulls up its menu with photos, and saves it for next time.

- `SkiMenu/Resources/MenuReader.js` turns web pages, PDFs and photographed menus into dishes. Test it with `node tests/run.mjs`.
- `SkiMenu/Reader` loads restaurant sites, recognizes text and downloads photos.
- Example photos come from Wikipedia and Wikimedia Commons and are always labeled in the app.

Every push to `main` builds an IPA (Releases page) and, once the four Apple secrets are set, uploads to TestFlight. Signing reuses the certificate in `signing/`, so builds never create a new one.
Bundle ID: `com.skistudio.menu`
