# Install Cadence

You need a Mac with Apple silicon (M1 or later) and macOS 15 or later.

## 1. Get the app

**Use one command.** Open Terminal, paste this and press Return:

```sh
curl -fsSL https://justgetcadence.com/install.sh | bash
```

[The script](../site/install.sh) downloads Cadence, checks that it is the published
file, puts it in Applications and opens it. Skip to step 3.

**Or download it.** Get the `.dmg` file from the
[releases page](https://github.com/koryei/Cadence/releases), open it and drag
Cadence into Applications. Open it from Applications, not from the disk image.

Homebrew will be added with the full release.

## 2. Allow it to open

The one-line command does not need this step.

Cadence is free and is not registered with Apple, which costs $99 a year. That is
why macOS blocks it the first time. Only continue if you got Cadence from the
releases page.

1. Open Cadence. macOS says it could not check the app. Choose **Done**.
2. Open **System Settings > Privacy & Security** and scroll down to Security.
3. Next to the message about Cadence, choose **Open Anyway** and confirm.

## 3. Follow the setup

Cadence asks for two permissions, offers a third and downloads one file:

| What | Why |
|---|---|
| Microphone | To hear you while you hold the dictation key |
| Accessibility | To notice the dictation key and put text at your cursor |
| Contacts, optional | To spell the names of people you know. Names are read on your Mac and never saved or sent |
| Speech model: 874 MB, or 148 MB for Ultra Fast mode | To turn speech into text on your Mac. After this, Cadence uses the internet only to look for new versions |

Then hold **Right Option**, speak, and let go. Tap the key twice to have your words typed
while you are still talking, and press Esc to cancel.

## Updates

Cadence looks for a new version shortly after it opens and then about once a day. It
installs it by itself while you are not using your Mac, so you never have to wait for
it. Your settings, history and permissions stay as they are.

Before installing anything, Cadence checks that the new version was signed by the same
maker as the one you have. It sends nothing about you. As with any download, the
servers can see your internet address.

In **Settings > General** you can switch this off. Cadence then uses the internet only
if you click **Check Now**. Version 1.0.2 and older cannot update themselves: run the
command above once more.

## Your data

Dictations are kept in History on your Mac for 30 days, readable only by your user
account. Recordings that could not be turned into text stay until you delete them.
Everything is in `~/Library/Application Support/Cadence`.

The speech model is in the `Models` folder there, twice: as it was downloaded (874 MB), and
as a second copy of about 1.15 GB, `ggml-large-v3-turbo-q8_0.prepared`, which lets Cadence
start faster and use much less memory. Cadence makes that copy itself and renews it after an
update. Before downloading, it checks that about 3 GB are free, so that 1 GB is left over.

If you come from version 1.0.5 or older, you already have a smaller model, `ggml-base.en`.
Cadence keeps using it while it downloads the new one in the background. The Cadence menu
shows how far it is. If **Update automatically** is off, the menu offers the download instead.

If you switch on **Clear text by voice**, what you clear by saying "start over" or "scratch
that" stays in History as well, with its recording.

If you correct a name within a few seconds of dictating it, Cadence remembers your
spelling. To do that it looks again at the text it just inserted, for 4 to 6 seconds,
and keeps only the corrected word. It never reads password fields. What it learned is
listed under Dictionary in Settings, where you can change or remove it. It stays on your
Mac.

## Try a test build

Every change to the app builds a **Cadence Test** app that is not a release. It is not signed
with our certificate, never updates itself, and can be installed next to Cadence. It shares
Cadence's settings, History and models.

1. Open the "Test app" check of the pull request on GitHub, signed in, and download
   **Cadence-Test** at the bottom of its Summary page. Unpack it until you see the app, and
   move that to Applications.
2. Quit Cadence, because only one of the two can run at a time.
3. Open Cadence Test and allow it to open, as in step 2 above. Allow the microphone and
   Accessibility when it asks: macOS treats it as a different app.
4. Keep dictating. Until the menu no longer shows a download, and for about a minute after that, you
   are still using the old model.

Every test build is a stranger to macOS, so a newer one has to be allowed again: remove the
old Cadence Test from the Accessibility list first. To go back, quit it and open Cadence.

## If something goes wrong

- **The key does nothing.** In System Settings > Privacy & Security >
  Accessibility, switch Cadence off and on again.
- **The text did not appear.** It is in History, in the Cadence menu.
- **It says "Microphone wasn't ready".** AirPods and other wireless headphones need a moment to
  switch on their microphone. Hold the key and start talking when "Getting ready" turns into
  moving bars. If it never does, the microphone may be muted.
- **It does not update.** Settings > General says why. Usually Cadence is not in the
  Applications folder, or your account may not change apps there.
- **Remove Cadence.** Quit it, delete it from Applications, and delete the folder
  above.
