# Make a release

Everything runs on a Mac with Apple silicon. Nothing is published automatically.

1. **Once only:** run `scripts/make_certificate.sh` and back up the folder it names,
   somewhere private. If that certificate is lost, everyone has to allow
   Accessibility again after the next update.
2. Build the engine: `engine/build.sh --blood /path/to/blood`
3. Build the release: `scripts/release.sh 1.0.0 build/engine/whisper_blood`
4. Install the app from the `.dmg` in `dist/1.0.0` and dictate with it.
5. Publish the `.dmg` as release `v1.0.0` on GitHub.
6. Copy `dist/1.0.0/cadence.rb` to `Casks/cadence.rb` and merge that, so that
   Homebrew offers the new version. Do this last, because it needs the published
   file.
7. Put the new version and checksum at the top of `site/install.sh`,
   and the version in the download link in `site/index.html`. CI then
   installs the published file on a Mac, so this also has to come after step 5.
