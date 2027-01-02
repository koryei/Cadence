# Cadence

![Cadence: ultra fast bare-metal voice dictation on your Mac](site/brand/social.png)

Cadence is a free, open-source voice dictation app for Macs with Apple silicon.
Hold a key, speak in English, let go, and the text appears where your cursor is.

- **Private:** your speech is turned into text on your own Mac. After a one-time
  download of the speech model, Cadence uses the network only to look for new versions
  of itself, and you can switch that off.
- **Two modes:** Default makes fewer mistakes. Ultra Fast is quicker. In Ultra Fast
  mode, tests of version 1 on an M5 MacBook Air had the text ready 137 ms after letting
  go of the key, and within 255 ms in 95% of cases, not counting the microphone or the
  app you type into. Default mode is slower, and older Macs will be slower too.
- **Careful:** your words are saved before they are typed, so if something goes
  wrong they are waiting in History.
- **Yours:** teach it names and terms, and make short phrases expand into longer text.

**Status:** version 2.0.0 is being prepared and is not released yet. See
[what is new](CHANGELOG.md).

## Use it

You need a Mac with Apple silicon and macOS 15 or later. Paste this into Terminal:

```sh
curl -fsSL https://justgetcadence.com/install.sh | bash
```

Or see [the other ways to install Cadence](docs/INSTALL.md).

| To | Do this |
|---|---|
| Dictate | Hold Right Option, speak, let go |
| Type while you are still talking (Live Stream Mode) | Tap it twice; tap once to finish |
| Cancel | Press Esc |

### Transcribe a recording

Drag an `.m4a`, `.mp3` or `.wav` file from Finder onto the Cadence icon in the menu bar.
Cadence transcribes it on your Mac, tidies it like any dictation, saves the text to
History and copies it to the clipboard. A small banner tells you when it is ready.

- One file at a time, up to 4 hours long. A long one takes a while; the Cadence menu
  shows its name and lets you cancel.
- You can keep dictating meanwhile. Dictation goes first, and the file is then started
  over.
- Files dragged straight out of other apps, such as Voice Memos, have not been tried.
  If one is not accepted, export it to a folder first.

## Work on it

| Read | For |
|---|---|
| [PLAN.md](PLAN.md) | How it is built and why |
| [GOALS.md](GOALS.md) | What we measure and the latest results |
| [PRINCIPLES.md](PRINCIPLES.md) | How we settle tradeoffs |
| [engine/README.md](engine/README.md) | The speech engine and our changes to it |
| [site/brand/README.md](site/brand/README.md) | The logo, colours and typefaces |
| [CHANGELOG.md](CHANGELOG.md) | What changed in each version |
| [docs/RELEASING.md](docs/RELEASING.md) | How to make a release |

`swift test` runs the tests. On a Mac, `scripts/build_app.sh --help` explains how to
build the app.

If you have only Apple's command line tools for macOS 27, not Xcode, the tests fail
to build with "plugin for module 'SwiftUIMacros' not found". Use the older SDK that
comes with them:

```sh
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk swift test
```

## Licence

Cadence is available under the [MIT licence](LICENSE). It includes
[whisper.blood](https://github.com/Heman10x-NGU/whisper.blood) and uses OpenAI's
Whisper speech model in the format of
[whisper.cpp](https://github.com/ggml-org/whisper.cpp), all under the MIT licence.
