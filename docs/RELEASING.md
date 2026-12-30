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

The site needs no work. Publishing the release installs it on a Mac at GitHub and then
points the download page and the one-line command at it. If that test fails, the site
keeps offering the version before.

From then on, every copy of Cadence that updates automatically installs the new version
within about a day, without asking. So do step 4 with care: a release that does not
start cannot repair itself. A mistake is corrected by publishing a higher version
number, because Cadence never goes back to a lower one.
