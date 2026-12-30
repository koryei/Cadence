# Install Cadence

You need a Mac with Apple silicon (M1 or later) and macOS 15 or later.

## 1. Get the app

**Download it.** Get the `.dmg` file from the
[releases page](https://github.com/koryei/Cadence/releases), open it and drag
Cadence into Applications. Open it from Applications, not from the disk image.

**Or use Homebrew**, if you are comfortable with Terminal:

```sh
brew tap koryei/cadence https://github.com/koryei/Cadence
brew install --cask koryei/cadence/cadence
```

## 2. Allow it to open

Cadence is free and is not registered with Apple, which costs $99 a year. That is
why macOS blocks it the first time. Only continue if you got Cadence from the
releases page or the Homebrew command above.

1. Open Cadence. macOS says it could not check the app. Choose **Done**.
2. Open **System Settings > Privacy & Security** and scroll down to Security.
3. Next to the message about Cadence, choose **Open Anyway** and confirm.

## 3. Follow the setup

Cadence asks for two permissions and downloads one file:

| What | Why |
|---|---|
| Microphone | To hear you while you hold the dictation key |
| Accessibility | To notice the dictation key and put text at your cursor |
| Speech model, 148 MB | To turn speech into text on your Mac. This is the only time Cadence uses the internet |

Then hold **Right Option**, speak, and let go. Tap the key twice to talk without
holding it, and press Esc to cancel.

## Your data

Dictations are kept in History on your Mac for 30 days, readable only by your user
account. Recordings that could not be turned into text stay until you delete them.
Everything is in `~/Library/Application Support/Cadence`.

## If something goes wrong

- **The key does nothing.** In System Settings > Privacy & Security >
  Accessibility, switch Cadence off and on again.
- **The text did not appear.** It is in History, in the Cadence menu.
- **Remove Cadence.** Quit it, delete it from Applications, and delete the folder
  above. With Homebrew: `brew uninstall --zap --cask cadence`.
