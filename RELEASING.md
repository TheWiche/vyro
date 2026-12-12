# Releasing VYRO

Each platform ships and updates independently. The app only looks at the
releases of its own platform, so a Windows fix never prompts Android users.

| Platform | Tag             | Assets                                        |
|----------|-----------------|-----------------------------------------------|
| Android  | `android-vX.Y.Z`| `vyro_vX.Y.Z_{arm64,armeabi-v7a,x86_64,universal}.apk` |
| Android TV | `tv-vX.Y.Z`   | `vyro_tv_vX.Y.Z_{arm64,armeabi-v7a,universal}.apk` |
| Windows  | `windows-vX.Y.Z`| `vyro_vX.Y.Z_windows_x64_setup.exe`           |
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
