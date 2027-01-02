# Make a release

Everything runs on a Mac with Apple silicon. Nothing is published automatically.

1. **Once only:** run `scripts/make_certificate.sh` and back up the folder it names,
   somewhere private. If that certificate is lost, everyone has to allow
   Accessibility again after the next update.
2. Build the engine: `engine/build.sh --blood /path/to/blood`
3. Build the release: `scripts/release.sh 2.0.0 build/engine/whisper_blood`
4. Install the app from the `.dmg` in `dist/2.0.0` and dictate with it.
5. There are no releases until 2.0, which ships everything at once. Do not publish a
   pre-release or tag in the meantime. When 2.0 is ready, publish the `.dmg` on GitHub,
   tagged `v2.0.0`, with the version's part of [CHANGELOG.md](../CHANGELOG.md) as its notes.
6. Wait for the Site workflow to pass. It installs the published app on a Mac at GitHub,
   then points the download page and the one-line command at it.
7. Open the release PR: copy `dist/2.0.0/latest.json` to `updates/latest.json` and
   `dist/2.0.0/cadence.rb` to `Casks/cadence.rb`. Merging it is what offers the new
   version to installed apps and to Homebrew, so do it last, and only if step 6 passed.

The app reads that file from the main branch, so updates do not depend on the website's
domain:

<https://raw.githubusercontent.com/koryei/Cadence/refs/heads/main/updates/latest.json>

After merging, open the address and check that it names the new version. GitHub may show
the old one for about five minutes.

The site keeps publishing its own copy of `latest.json`, now at
`https://justgetcadence.com/latest.json`. Versions 1.0.3 to 1.0.5 only look at
`https://cadence.aarav.wtf/latest.json`, which redirects there, so those copies are still
offered the new version at step 6. Keep the old domain and its redirect until they have
updated.

From then on, every copy of Cadence that updates automatically installs the new version
within about a day, without asking. So do step 4 with care: a release that does not
start cannot repair itself. A mistake is corrected by publishing a higher version
number, because Cadence never goes back to a lower one.

## What CI checks, and what still needs the certificate

Building, testing and checking the disk image happen on GitHub Actions, so no release
packaging is verified on the owner's Mac. `scripts/check_packaging.sh` does the work of
step 3 with two things swapped: a version nobody ships (99.9.9) and a certificate that
`scripts/make_certificate.sh` makes in a temporary folder and deletes afterwards. It
never reads the signing folder. So a disk image that does not open, a missing licence or
an app whose designated requirement no longer names its certificate fails on the pull
request, long before a release is near.

Signing with the real certificate has not moved to CI, and must not: whoever holds it
can publish an update that every copy of Cadence installs by itself, so it stays offline
and off build servers (see the Risks in [PLAN.md](../PLAN.md)). Step 3 on the owner's Mac
is still the only place a release is signed with it, and step 4 still needs a person with
a microphone.
