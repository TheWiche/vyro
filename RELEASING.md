# Releasing VYRO

Each platform ships and updates independently. The app only looks at the
releases of its own platform, so a Windows fix never prompts Android users.

| Platform | Tag             | Assets                                        |
|----------|-----------------|-----------------------------------------------|
| Android  | `android-vX.Y.Z`| `vyro_vX.Y.Z_{arm64,armeabi-v7a,x86_64,universal}.apk` |
| Android TV | `tv-vX.Y.Z`   | `vyro_tv_vX.Y.Z_{arm64,armeabi-v7a,universal}.apk` |
| Windows  | `windows-vX.Y.Z`| `vyro_vX.Y.Z_windows_x64_setup.exe`           |
| Rolling links | `android-latest`, `tv-latest`, `windows-latest` | same files with fixed names (see below) |
| Combined (legacy) | `vX.Y.Z` | everything above; serves every platform |

The app picks the newest release whose tag matches its platform (or a legacy
`vX.Y.Z` release that has a package for it), shows the notes of every version
it skipped, verifies the downloaded file (size + SHA-256) and installs it.

## Shipping one platform

1. Bump `version:` in `pubspec.yaml` (and the fallback strings: `native_platform_service.dart`,
   `settings_tab.dart`, `windows/installer/vyro_setup.iss`).
2. Write `release_notes/<platform>-<version>.md` (see below).
3. Commit and push to `main`.
4. `scripts\build_all_releases.ps1 -Platform windows` (or `android`, `tv`).
5. `scripts\publish_release.ps1 -Platform windows`

`publish_release.ps1` does three things (use `-SkipSite` to do only the first):

1. Creates the versioned release (`windows-vX.Y.Z`, ...).
2. Refreshes the rolling release `<platform>-latest` (marked pre-release, so
   the updater ignores it) with **stable file names**:
   `vyro_android_{arm64,armeabi-v7a,x86_64,universal}.apk`,
   `vyro_tv_{arm64,armeabi-v7a,universal}.apk`, `vyro_windows_x64_setup.exe`.
   Permanent links, e.g. for Downloader on a TV:
   `https://github.com/TheWiche/vyro/releases/download/tv-latest/vyro_tv_arm64.apk`
3. Regenerates `site/latest.json` (`node scripts/build_site_manifest.mjs`),
   commits and pushes it. `.github/workflows/pages.yml` then redeploys the
   project site (`site/`, https://thewiche.github.io/vyro/), which reads that
   file to show the newest version of each platform and recommend one for the
   visitor's device.

## Where the app looks for updates

1. `https://thewiche.github.io/vyro/latest.json`: one small request with the
   newest build per platform, its SHA-256 and the older versions' notes.
2. Fallback: the GitHub Releases API (100 per page, up to 3 pages).

Either way the app jumps straight to the newest version of its platform and
shows the notes of every version it skipped in one dialog. Releases whose tag
has no version (`*-latest`) are never offered.

## Windows SmartScreen

Without a paid code-signing certificate, a browser-downloaded installer can
show "Windows protegió su PC" the first time. The installer carries a complete
publisher/version block (`windows/installer/vyro_setup.iss`), the site explains
"Más información → Ejecutar de todas formas" and publishes the SHA-256, and
updates done from inside the app are downloaded without the web mark, so they
never trigger it. Only a code-signing certificate (or accumulated reputation)
removes the first-download warning completely.

Per-platform releases are published with `--latest=false`. Only the combined
release is GitHub's "Latest": builds older than the per-platform scheme read
`/releases/latest`.

## Notes format

Plain Markdown. The updater turns it into a readable list:

```
One sentence summary (optional).

## Novedades
- Something new
## Mejoras
- Something better
## Correcciones
- Something fixed
```

- One bullet per change, written for users, not developers.
- Headings are matched by meaning (Novedades/New, Mejoras/Improved, Correcciones/Fixes).
- Bullets with no headings are grouped by `feat:` / `fix:` / `perf:` prefixes.
- Download tables, "Full Changelog" links and a "Descargas" section are ignored.
