# Voican

A macOS menu bar app that transcribes speech locally. Press a global shortcut, speak, release. That's it. Your transcript is pasted into the active app or copied to the clipboard.

Packaged builds ship Cohere Transcribe 2.0 Nano (14 languages). Whisper Small and Whisper Large v3 Turbo (99 languages) can be downloaded in Settings, and live mode always streams through a Whisper model.

## Requirements

- macOS 14+
- Xcode 16+

## Build & Run

Open `Voican.xcodeproj` in Xcode, select the **Voican** scheme, and hit **Run** (Cmd+R).

For the test suite use **Cmd+U** in Xcode or `Product > Test`.

### Command line (optional)

A `Makefile` is available for terminal-driven workflows:

    make run         # build, stage, sign, and launch
    make test        # run the test suite
    make relaunch    # restart without rebuilding
    make kill        # stop running dev builds
    make help        # list all targets

The `run` target stages the app to `.run/Voican.app` and signs it with a stable designated requirement so TCC permissions survive rebuilds.

Debug builds use the bundle identifier `io.voican.Voican.dev` and keep their models in `~/Library/Application Support/Voican Dev`, so running or testing one leaves an installed release build and its data alone. A Debug build has no bundled model: download one in Settings.

## Website

    cd www
    bun dev    # http://localhost:3000

For local validation before opening a PR:

    cd www
    bun run check
