# Nook

A native Mac app for designing a real apartment in 3D. Trace your floor plan, furnish it the way you would in The Sims, and let Nook suggest layouts. Everything is to scale and stays on your Mac.

![Nook showing the sample apartment in 3D](docs/screenshot.jpg)

Needs an Apple Silicon Mac with macOS 26 and Xcode 26.

## Set it up with Claude Code

Open Claude Code and paste:

```
Please set up Nook, a free Mac app for designing my home in 3D. Clone https://github.com/mws75/nook into ~/nook, then read SETUP.md in that folder and follow it step by step. Check the requirements first and tell me in plain words if anything is missing. When it is installed, open the app and show me how to use "Make from photos with Claude".
```

[SETUP.md](SETUP.md) has the same steps for doing it by hand.

## Build and open

```
scripts/build-app.sh
open build/Nook.app
```

Drag `build/Nook.app` to Applications to keep it.

## How to use it

1. **Floor plan:** import a picture or PDF, set the scale from one known length, then trace the walls or check the suggested ones. Add doors and windows.
2. **Inspiration:** drop in photos or saved Pinterest pictures to get a palette and a style.
3. **Design:** pick furniture from the catalog, click to place it, then drag, rotate and recolor.
4. **Generate:** get layouts for one room, or three designs for the whole home.

Save any piece, palette, plan or furnished room to My Library to use it in other projects. The version menu at the top keeps several designs for the same home.

In Design, the keyboard button at the bottom right lists every shortcut.

## Make your own furniture from photos

In Design, choose **Add your own**, then **Make from photos with Claude**. Add photos or a description of something you own, give its size, and Nook asks your own Claude Code to model it. It needs [Claude Code](https://claude.com/claude-code) installed and signed in. With the free app [Blender](https://www.blender.org) installed you also get a Detailed mode and **Edit in Blender** for changing a piece by hand.

## Where things are kept

Projects and the library live in `~/Library/Application Support/Nook`. Each project is one `.nook` file that contains its own pictures, so it can be copied to another Mac.

## Good to know

- Automatic wall detection has only been tested on computer-drawn plans. Slanted or curved walls and photos taken at an angle are not supported, so trace those by hand.
- Pinterest boards cannot be linked. Save or drag the pictures instead.
- Clearance advice is for comfort. It is not building code.
- One photo cannot show an item's real size, so Nook asks for it.

## For developers

[Product spec](docs/01-product-spec.md), [architecture](docs/02-architecture.md), [plan and tickets](docs/03-implementation-plan.md), [status](docs/STATUS.md), [research](docs/research/).

`swift test -c release -Xswiftc -enable-testing` runs every test. `NOOK_DRIVER=1` builds a test version that can be operated by a script; see `Sources/NookApp/Driver.swift`.

## License

MIT. See [LICENSE](LICENSE).
