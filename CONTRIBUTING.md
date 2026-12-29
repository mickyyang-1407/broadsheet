# Contributing to Broadsheet

Contributions are welcome!

## Adding a Country or Direct Publisher RSS Feed

1. Open `Broadsheet/Models/NewsEdition.swift`.
2. Add or update entries in `NewsEdition.curatedEditions` using reliable, public `https://` RSS/Atom URLs.
3. Run `BroadsheetTests` to verify parsing and clustering.

## Code Quality Guidelines

- Keep Broadsheet 100% client-side with zero API keys, zero analytics, and zero ad tracking.
- Never hardcode device models; adapt purely to live window size and iOS 27.1+ `reservedRegions(kind: .division)`.
- Ensure every interactive element meets the 44x44pt minimum touch target and supports Dark Mode + Dynamic Type.
