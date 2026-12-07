<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Parchi app icon">
</p>

<h1 align="center">Parchi</h1>

<p align="center">
  <strong>Scribble it. Forget it. Parchi remembers.</strong><br>
  Notes, to-dos and reminders you don't have to manage, in your Mac's menu bar.
</p>

<p align="center">
  macOS 26 or later · Apple Silicon · Works with Apple Reminders and Calendar
</p>

---

Dump anything into one box: a messy brain dump, a pasted phone number, a voice note, a photo of a parking ticket. Parchi works out what each thing is, puts reminders in Apple Reminders and events in Apple Calendar, and keeps everything else safe. If it can't make sense of something, it asks you later, briefly, so that next month you can type *"what's the plumber's number?"* and get the answer straight away.

*Parchi* (PAR-chee) is Hindi, Urdu and Punjabi for a small slip of paper.

<p align="center">
  <img src="docs/images/box.png" width="420" alt="The Parchi box: four items added from one line, an answer to a question, a quick question about an unknown number, the morning digest and the open items">
</p>

## What it does

### 📝 Capture anything, in one place
- **One box, everywhere.** Click the menu bar icon or press **⌃⌥Space** (Control + Option + Space) from any app.
- **Type, paste or talk.** Write a whole brain dump on one line, paste a number with no context, or speak. Speech is turned into text on your Mac.
- **Drop photos and screenshots.** A parking ticket becomes a "pay the fine" reminder with its deadline. A book cover becomes "buy this book" with an Amazon link.
- **Without opening anything.** "Add to Parchi" and "Ask Parchi" work from Spotlight, Siri and Shortcuts. Give the action a quick key such as `pa`, then press ⌘Space and type `pa` → "Buy beer" → Return.
- **Nothing is lost.** Each capture is saved before it's sorted. You see "Added 4 items ✓" and can Undo.

### 🗂️ Sorted for you
- One line becomes several items: tasks, reminders, events, shopping, contacts, ideas, things to read or watch, and notes.
- Dates and times are understood ("Friday 6pm", "on the 3rd"), as are people, places, numbers and amounts.
- Items with a date go to a **Parchi** list in Apple Reminders, so you're alerted on your Mac, iPhone and Watch. Events ("Movie on the 3rd at 5pm") go to a **Parchi** calendar. You choose what else goes to Reminders.
- Tick something off in Reminders and Parchi knows. Type "done milk" and it's ticked off in Reminders too.

### 💬 It asks later, without nagging
- Pasted a number with no name? Parchi asks "Whose number is this?" the next time you open the box, or in a notification you can answer right there.
- At most one question per visit, a few notifications a day at most, and never at night. A question you ignore is asked once more, then Parchi makes its best guess and stops.

### 🔎 Ask it anything you've saved
- "What's the plumber's number?" "When is the dentist?" Answers come from what you've saved, with the items they're based on.

### ✨ Does the small stuff
- **Drafts.** "Remind me to invite Brian to the birthday party" finds the party details you saved earlier and drafts the invite, ready to copy. Nothing is ever sent for you.
- **Look-ups.** "Buy this from Amazon" adds the product, a link and an approximate price.
- **Morning digest.** One notification a day with what's due and what's overdue, and nothing when there's nothing to say.
- **Tidy without effort.** Duplicates are recognised. Items left untouched for a couple of weeks get one "still want this?" check, then move quietly to the archive, where you can still find them.

### 📋 Copy in one click
Hover over any item to copy its number, email, link or title. Right-click for every part of it, including drafted messages, or to remove it.

## Install

Parchi isn't on the App Store, so you build it yourself with Xcode. It takes about five minutes, and a free Apple account is enough.

### You'll need
- A Mac with Apple Silicon running **macOS 26** or later
- **Xcode 26** or later, free from the Mac App Store
- An **OpenAI API key** from [platform.openai.com](https://platform.openai.com/api-keys). Without one, Parchi uses Apple's on-device model, which needs Apple Intelligence turned on.

### 1. Get the code
```sh
git clone https://github.com/HardeepAsrani/parchi.git
cd parchi
open Parchi.xcodeproj
```

### 2. Sign it with your Apple account
Apple requires every Mac app to be signed, even one you only use yourself.

1. In Xcode, click **Parchi** at the top of the left sidebar, then the **ParchiMac** target, then **Signing & Capabilities**.
2. Under **Team**, choose your name (Personal Team). If it isn't there, choose **Add an Account…** and sign in with your Apple ID.
3. If Xcode says the bundle identifier isn't available, change **Bundle Identifier** to something unique, such as `com.yourname.parchi`.

### 3. Build and install
In Terminal, from the `parchi` folder:

```sh
xcodebuild -project Parchi.xcodeproj -scheme ParchiMac -configuration Release \
  -derivedDataPath build -allowProvisioningUpdates build
cp -R build/Build/Products/Release/Parchi.app /Applications/
rm -rf build   # so Spotlight shows only the installed copy
open /Applications/Parchi.app
```

Or in Xcode: **Product → Archive**, then **Distribute App → Custom → Copy App**, and move the exported `Parchi.app` to Applications.

Because you built it on your own Mac, it opens without any security warning. To update later, run `git pull`, then the commands above again (quit Parchi first).

### 4. Set it up
1. Parchi has no Dock icon. Look for the slip-of-paper icon in the menu bar.
2. Right-click it and choose **Settings…**. In **AI**, paste your OpenAI API key. It's stored in the macOS Keychain.
3. In **Reminders & Calendar**, allow access so Parchi can add reminders and events.
4. In **General**, turn on **Open at login**.
5. Optional: in Spotlight's settings, give the **Add to Parchi** action a quick key such as `pa`.

## Privacy

- **Everything Parchi stores stays on your Mac**, in `~/Library/Application Support/Parchi/`. There are no accounts, no servers and no analytics.
- What you capture (text, and photos you drop on the box) is sent to OpenAI's API to be understood, with storage turned off (`store: false`). Look-ups use OpenAI's web search.
- Voice is turned into text on your Mac, and text in photos is read on your Mac.
- When there's no API key, no internet, or OpenAI is down, Apple's on-device model is used instead, and nothing leaves your Mac.
- **Settings → General → Clear…** removes everything Parchi saved, and the reminders and events it created. Anything you added to its lists yourself is kept.

## Choosing a model

Set the model in **Settings → AI**. `gpt-6-luna` is the cheapest and fine for everyday use. `gpt-6.2-sol` and `gpt-6.2-astra` understand messy input better and find prices in look-ups more reliably.

## Demo mode

**Settings → Demo** has a button for every feature: sample content, a question notification, the morning digest, a photo capture, a drafted invite and more. Useful for showing Parchi to someone without waiting for the right moment.

## For developers

```
ParchiCore/   Shared logic as a Swift package: the OpenAI client and prompts, date
              handling, the question rules, the digest, search and cleanup. Unit-tested.
ParchiMac/    The menu bar app (SwiftUI and AppKit), Reminders and Calendar sync,
              voice, notifications, App Intents.
design/       The app icon and the script that draws it.
```

Run the app from Xcode with the **ParchiMac** scheme and **⌘R**. While developing, the API key can also come from an `OPENAI_API_KEY` environment variable in the scheme (Product → Scheme → Edit Scheme → Run).

```sh
cd ParchiCore
swift test                                  # unit tests, no network

export OPENAI_API_KEY=...                   # never commit it
swift run ParchiDev interpret "call mom about sunday, buy milk"
swift run ParchiDev demo                    # capture, ask later, answer, complete, digest
```

`ParchiDev` uses `gpt-6-luna` by default. Set `PARCHI_MODEL=gpt-6.2-sol` to try a stronger model.
