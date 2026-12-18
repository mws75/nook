# Setting up Nook with Claude Code

This file is written for Claude Code. A person has asked you to install Nook on their Mac. Follow the steps in order, explain what you are doing in plain words (they may not be a programmer), and stop to tell them if a requirement is missing instead of working around it.

Nook is a native Mac app. Nothing here needs `sudo`, an API key or an account.

## 1. Check the Mac

Run these and compare:

| Check | Command | Needed |
|---|---|---|
| Chip | `uname -m` | `arm64` (Apple Silicon) |
| macOS | `sw_vers -productVersion` | 26.0 or later |
| Xcode | `xcodebuild -version` | Xcode 26 or later |
| Swift | `swift --version` | 6.2 or later |

If Xcode is missing or older, ask the person to install Xcode from the App Store, open it once to accept the license, and then tell you to continue. Do not try to install Xcode yourself. If the chip or macOS does not match, say so and stop: Nook will not run.

## 2. Get the code

If you are not already inside the repository, clone it. Ask where they would like it, and default to `~/nook`:

```
git clone https://github.com/mws75/nook.git ~/nook
cd ~/nook
```

## 3. Build the app

```
scripts/build-app.sh
```

The first build takes a few minutes. It ends with `built build/Nook.app`. If it fails, show the person the first error and fix what is wrong with their setup; do not edit Nook's source to get past it.

## 4. Install and open

Ask before copying into Applications, then:

```
rm -rf /Applications/Nook.app && cp -R build/Nook.app /Applications/Nook.app
open /Applications/Nook.app
```

The app is signed for this Mac only, which is why it is built here and not downloaded.

## 5. Connect "Make from photos with Claude"

Nook can turn photos or a description of a real object into a 3D item for the room. It does this by running the person's own Claude Code in the background, signed in as they already are. Nook gives it no tools, so it can only answer with text. It counts against their normal Claude usage.

1. Find Claude Code: `command -v claude`. Nook looks in these places by itself: `~/.local/bin`, `~/.claude/local`, `/opt/homebrew/bin`, `/usr/local/bin`, `~/.nvm/versions/node/*/bin`, `~/.volta/bin`, `~/.bun/bin`, `~/.npm-global/bin`.
2. If `claude` is somewhere else, tell Nook where (quit Nook first):
   ```
   defaults write local.nook.app nook.claudePath "$(command -v claude)"
   ```
3. Check that it is signed in. You are running inside Claude Code, so it normally is. If the person uses an API key instead of a Claude subscription, tell them: Nook deliberately leaves API keys out when it starts Claude, so "Make from photos" needs a signed-in Claude plan (`claude` then `/login`).
4. Tell the person where the feature is: open a project, go to **Design**, and at the bottom of the catalog choose **Add your own**, then **Make from photos with Claude**. They can also drop a photo onto the catalog.

## 6. Optional: Blender for "Detailed" items

Without Blender, Nook offers Quick and Careful. With Blender it also offers **Detailed** (rounder, truer shapes) and **Edit in Blender**. Blender is free. Ask before installing it:

```
brew install --cask blender
```

or have them download it from blender.org and drag it into Applications. Nook finds `/Applications/Blender.app` by itself. If it is elsewhere, they can press **Find Blender…** in the "Make from photos" window. Nook runs Blender with no network access and no access to their files outside a temporary folder.

## 7. Check it and hand over

1. Confirm the app opened: `pgrep -x Nook`.
2. Tell the person, briefly:
   - On the first screen, **Explore a sample** opens a furnished home to play with.
   - **Floor plan** is where they draw or import their own rooms; **Design** is where they furnish; **Inspiration** makes a palette from pictures; **Generate** suggests layouts.
   - Their projects are kept in `~/Library/Application Support/Nook` and never leave the Mac. Photos they use in "Make from photos" are sent to Claude, the same as attaching them in a chat.
3. Tell them how to update later: in this folder, `git pull` and repeat steps 3 and 4.

## If something goes wrong

- **"Nook could not find Claude Code"** in the app: step 5.2.
- **The app will not open ("damaged" or "unidentified developer")**: it was copied from another Mac. Build it on this one (step 3).
- **Build errors about the SDK or `macOS 26`**: Xcode is too old, or the command line tools point at an old Xcode. `xcode-select -p` shows which; `sudo xcode-select -s /Applications/Xcode.app` fixes it, and the person has to run that themselves.
