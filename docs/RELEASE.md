# Releasing ShareOS

1. Everything for the release is merged into `main` (CI green). Models with
   the status `devtest` (see [DEVICES.md](DEVICES.md#devtest-image-the-first-image-for-a-new-model))
   stay out of the release on their own (artifact `devtest-dns320l` /
   `devtest-octeon`); set them to `release` once they are tested. The
   release takes the artifacts `shareos-dns320l` and `shareos-octeon`; the
   DNS-1200-05's files for a console test are in `console-octeon`, never in
   the release.
2. **Docs are up to date in the same merge:**
   - `CHANGELOG.md`: section `## <version>` with the changes (it is attached to the GitHub release automatically).
     An entry is one or two sentences – what changes for someone who uses the
     box – with the pull request in brackets; the reasons, the details and the
     tests are in the pull request. When a new series begins (0.5.0), the
     sections of the one before move to `docs/changelog/<series>.md`, with a
     line in `website/assets/wiki.js`.
   - `README.md`: status and feature list
   - `docs/TESTEN.md` / `docs/TESTING.md`: test steps for new functions
   - `docs/ENTWICKLUNG.md` / `docs/DEVELOPMENT.md`: screenshots when the interface changed. Their timeline covers the first month only (16 Oct – 16 Nov 2026) and is not continued – later changes are in the CHANGELOG. The pictures of the website and the README come from `node tools/screenshots.js <version> [catalog.json]`; take them again when the interface looks different
3. On GitHub: *Releases → Draft a new release*, tag `v<version>` (new) on `main`,
   tick **pre-release** for test versions, publish. A short text is enough –
   the CHANGELOG section is appended by the build.
4. GitHub Actions builds the firmware and tests it in the emulator (about
   75 minutes); the job `release` then signs the `.sysupgrade.tar` and `.bin`
   files and attaches them with their `.sig` and checksums – those of the
   DNS-323 (`…-DNS-323-Lite.*`) and, once it is no devtest any more, the
   DNS-327L (`…-DNS-327L-rev-Ax.*`), both built in the DNS-320L job from its system,
   among them; a build without them publishes nothing. Boxes see the
   release on their next check (every 6 hours) or with *Check now*.
   The job `release` runs only when every other job passed (static analysis,
   backend tests, both firmware builds with their tests). If one fails, the
   release stays without images: fix the cause, or *Re-run failed jobs* once
   if it was not the release's fault – then `release` runs.

## Signing

Boxes install a release from GitHub only when its `.sysupgrade.tar.sig` fits
the public key in the firmware (`src/shareos-core/etc/shareos/release.pub`).

- The private key is the secret `RELEASE_SIGNING_KEY` of the environment
  `release` (*Settings → Environments*), which is limited to tags `v*`. Only
  the job `release` uses that environment; builds of pull requests never see
  the key. Keep a copy of the key offline – it is not in the repository.
- If the secret is empty or does not fit the public key, the job fails and
  nothing is published. Fix the secret, then *Re-run failed jobs*.
- Check a download by hand:
  `openssl dgst -sha256 -verify release.pub -signature <file>.sig <file>`
- **Reserve key:** the firmware also knows `release-reserve.pub`. Its private
  part is kept offline only (not on GitHub). If the release key is lost or
  exposed: put the reserve private key into the secret `RELEASE_SIGNING_KEY`
  – boxes from 0.3.0-beta.11 on accept releases signed with it at once. Then
  create a new pair, replace the lost key's `.pub` in the repository with it
  (it becomes the new reserve) and release.
- **New key without a reserve** (both lost, or boxes before 0.3.0-beta.11): create it, put the public key into
  `release.pub`, and publish that firmware **signed with the old key** – boxes
  only take the new public key from a release they accept. With the old key
  lost, boxes need the file upload (*Install firmware file*, confirmed as
  unsigned). Then replace the secret.

      openssl ecparam -name prime256v1 -genkey -noout -out shareos-release.key
      openssl ec -in shareos-release.key -pubout -out shareos-release.pub

### App catalog

The store reads `index.json` from the release `catalog` of
[ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps). It lists the
checksum of every package, so it is signed too: the apps workflow writes
`index.json.sig` with its own key (secret `CATALOG_SIGNING_KEY` of the
environment `catalog` in the apps repository; offline copy with Jan). Boxes
check it against `src/shareos-core/etc/shareos/catalog.pub` or, in an
emergency, the release reserve key.

- From 0.3.0-beta.16 a box refuses the official catalog without a valid
  signature (the store shows the error at the source). Other sources a user
  adds still work; their apps are marked *not signed by the ShareOS project*
  and install as not checked, after a confirmation.
- Catalog key lost or exposed: sign with the release reserve key (boxes accept
  it at once), then put a new `catalog.pub` into the firmware and release it.

      openssl ecparam -name prime256v1 -genkey -noout -out shareos-catalog.key
      openssl ec -in shareos-catalog.key -pubout -out shareos-catalog.pub

The website ([uniquedroid.github.io/ShareOS](https://uniquedroid.github.io/ShareOS/),
built from `website/` and the docs) rebuilds itself when the release build has finished;
nothing to do by hand.

Apps are released from [ShareOS-Apps](https://github.com/UniqueDroid/ShareOS-Apps)
by raising `version` in `apps/<id>/app.json` (see its README).
