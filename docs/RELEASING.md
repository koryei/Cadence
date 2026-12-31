# Make a release

Everything runs on a Mac with Apple silicon. Nothing is published automatically.

1. **Once only:** run `scripts/make_certificate.sh` and back up the folder it names,
   somewhere private. If that certificate is lost, everyone has to allow
   Accessibility again after the next update.
2. Build the engine: `engine/build.sh --blood /path/to/blood`
3. Build the release: `scripts/release.sh 1.0.0 build/engine/whisper_blood`
4. Install the app from the `.dmg` in `dist/1.0.0` and dictate with it.
5. Publish the `.dmg` as a **pre-release** on GitHub. Every 1.x release is one. 2.0 is
   the first verified release: only that one drops `--prerelease`, gets announced, and
   is the version the site and the download page call current. The site already follows
   pre-releases, so nothing else changes until then.
6. Copy `dist/1.0.0/cadence.rb` to `Casks/cadence.rb` and merge that, so that
   Homebrew offers the new version. Do this last, because it needs the published
   file.

The site and the updates need no work. Publishing the release installs it on a Mac at
GitHub and then points the download page, the one-line command and the two copies of
`latest.json` at it. If that test fails, they keep offering the version before.

The app reads `latest.json` from GitHub, so updates do not depend on the website's domain:

<https://raw.githubusercontent.com/koryei/Cadence/refs/heads/updates/latest.json>

After publishing, open that address and check that it names the new version. GitHub may
show the old one for about five minutes. The site workflow creates and writes the
`updates` branch, so never delete or edit it by hand.

The site keeps publishing its own copy at `https://cadence.aarav.wtf/latest.json`,
because versions 1.0.3 to 1.0.5 only look there. Keep the domain until those copies have
updated: once one has installed a release that reads from GitHub, it stops asking the domain.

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
