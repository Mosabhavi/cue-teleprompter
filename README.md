<p align="center">
  <img src="docs/icon.png" width="160" alt="Cue icon">
</p>

<h1 align="center">Cue</h1>
<p align="center"><b>A small teleprompter that lives in your Mac's notch.</b><br>
Your notes sit right under the camera, so you look at the people you're talking to, not at a script in another window.</p>

<p align="center">
  <a href="https://github.com/Mosabhavi/cue-teleprompter/releases/latest/download/Cue.dmg"><b>⬇︎ Download Cue for Mac</b></a>
</p>

---

## What it does

- **Follows your words.** Cue listens while you read and keeps your place, word by word. When you stop talking, it waits. When you skip a line, it catches up.
- **Sits in the notch,** right next to the camera, so your eyes stay on the lens.
- **Hidden from screen sharing,** so the people on the call don't see your notes. Check this in your own call app first (see [Good to know](#good-to-know)).
- **Hover to pause.** Move the mouse over it and it holds still.
- **Easy speed control.** Use the 🐢 / 🐇 buttons, or press ⌃⌥. and ⌃⌥, from any app.
- **Resize it.** Drag the edges to make it wider or taller.
- **Pull it out.** Drag it down out of the notch and put it anywhere. Drag it back to the top and it snaps home.
- **Scripts live in the sidebar.** Click **+** and start typing, or import `.txt` / `.md` files.
- **Shortcuts that work in Zoom, Meet, Teams and Keynote,** even when Cue isn't the app in front.
- **Menu bar icon** to start any script without opening the main window.

---

## How to install (step by step)

You need a Mac with **macOS 14 (Sonoma) or newer**. Any Mac works, but a Mac with a notch looks best.

### 1. Download

Click here: **[Download Cue.dmg](https://github.com/Mosabhavi/cue-teleprompter/releases/latest/download/Cue.dmg)**

The file goes to your **Downloads** folder.

### 2. Put Cue in Applications

1. Open your **Downloads** folder and double-click **Cue.dmg**.
2. A window opens showing the Cue icon and an **Applications** folder.
3. **Drag the Cue icon onto the Applications folder.**
4. In Finder's sidebar, click the ⏏︎ eject button next to **Cue** to close it.

### 3. Open it the first time

Cue is free and isn't sold through the App Store, so the first time you open it your Mac asks you to confirm. **You only do this once.**

1. Open your **Applications** folder and double-click **Cue**.
2. A message says *"Cue" Not Opened* (or *Apple could not verify…*). Click **Done**. Don't click *Move to Trash*.
3. Open **System Settings** (click the  Apple menu at the top left, then **System Settings**).
4. Click **Privacy & Security** in the sidebar.
5. Scroll down until you see *"Cue" was blocked to protect your Mac*. Click **Open Anyway**.
6. Type your Mac password (or use Touch ID), then click **Open Anyway** again.

Cue opens. From now on it opens normally, like any other app.

> **Older macOS (Sonoma 14)?** You can instead right-click **Cue** in Applications, choose **Open**, then click **Open** again.

### 4. Allow the microphone

The first time you press **Start**, your Mac asks two questions. Click **Allow** on both:

- **Microphone**, so Cue can hear you.
- **Speech Recognition**, so Cue can follow your words.

That's it! 🎉

---

## How to use it

1. Pick a script in the sidebar, or click **+** to write a new one.
2. Click **▶ Start** (or press **⌘P**). Your script appears in the notch.
3. Start reading out loud. The text follows you.

| To do this | Do this |
|---|---|
| Pause | Move the mouse over the prompter, or press **⌃⌥Space** |
| Go faster / slower | Click 🐇 / 🐢, or press **⌃⌥.** / **⌃⌥,** |
| Skip ahead / go back | Scroll over the prompter, or press **⌃⌥]** / **⌃⌥[** |
| Back to the top | **⌃⌥R** |
| Show / hide | **⌃⌥P** (works from any app) |
| Change how it scrolls | **⌃⌥M**, or the menu at the top of the editor |
| Make it bigger | Drag its edges |
| Move it out of the notch | Drag it down. Drag it back to the top to put it home. |

**⌃ is the Control key, ⌥ is the Option key.**

### Three ways it can scroll

- **Follows my words** (recommended): listens to what you say and keeps your place. Choose your language in ⚙︎ Settings.
- **Moves when I talk:** scrolls while you're talking and stops when you're quiet. Set the speed with 🐢 / 🐇.
- **Steady speed:** always scrolls at the same speed.

---

## If something doesn't work

**The text doesn't follow me**
- Open ⚙︎ **Settings** (bottom left of the window) and press **Start**. The **Level** bar should move when you talk. If it doesn't, check that the right microphone is selected in **System Settings → Sound → Input**.
- Check that **Language you speak** matches the language of your script.
- Make sure Cue is allowed in **System Settings → Privacy & Security → Microphone** and **→ Speech Recognition**.
- Turn on **Dictation** in **System Settings → Keyboard**. Some Macs need it for speech recognition.
- Still stuck? Switch to **Moves when I talk** and slide **Sensitivity** up.

**"Cue is damaged and can't be opened"**
Open **Terminal** (search for it with ⌘Space), paste this line, press Return, then open Cue again:

```bash
xattr -cr /Applications/Cue.app
```

**I updated Cue and it stopped hearing me**
Each new version needs the microphone permission again. Open **System Settings → Privacy & Security → Microphone**, remove Cue with the **–** button, then open Cue and click **Allow**.

---

## Good to know

- **Screen sharing:** Cue tells macOS to keep the prompter out of screen shares and recordings. Most apps respect this, but some newer ones may not. Share your screen with a friend once to check.
- **Privacy:** your scripts stay on your Mac. Speech recognition runs on your Mac when your language supports it. Otherwise Apple's speech service handles the audio, as with Dictation.
- **Macs without a notch:** Cue sits at the top center of the screen instead.

---

## For developers

Build from source (needs Xcode, or just the Command Line Tools):

```bash
git clone https://github.com/Mosabhavi/cue-teleprompter.git
cd cue-teleprompter
./build.sh && open build/Cue.app
```

- `./build.sh universal` builds for both Apple silicon and Intel (needs Xcode).
- `./scripts/package.sh` makes `build/Cue.dmg`.
- Every push to `main` builds Cue and publishes a release for the version in the `VERSION` file. Change `VERSION` (for example to `1.0.1`) to make a new release.
- `python3 scripts/make_icon.py` redraws the icon.

| File | What's in it |
|---|---|
| `Sources/Cue/CueApp.swift` | App, menus, menu bar icon, global shortcuts |
| `Sources/Cue/ContentView.swift` | Sidebar, editor, speed control, settings |
| `Sources/Cue/PrompterController.swift` | Notch window, scrolling, following your words |
| `Sources/Cue/PrompterView.swift` | How the prompter looks, hover controls |
| `Sources/Cue/ScriptText.swift` | Text layout and the word-matching logic |
| `Sources/Cue/VoiceListener.swift` | Microphone and speech recognition |
| `Sources/Cue/HotKeys.swift` | Shortcuts that work in any app |
| `Sources/Cue/ScriptStore.swift` | Saving scripts |
