# Contributing to Petunia

> [!NOTE]
> Fixes for bugs of any kind and anything that makes Petunia more stable are welcome. Please do not send radical changes
> to the interface.

Thank you for wanting to help. This page says what is welcome, what should stay as it is, and how to send a change.

## What is welcome

- Fixes for bugs, small or large.
- Better stability: crashes, freezes, memory, speed.
- Repairs for what stops working when YouTube Music changes its page.

## What should stay as it is

- **The interface.** Petunia keeps the way it looks and moves. If something on the screen is broken, fixing it is welcome.
- **Ads.** Petunia does not bypass them and does not hide them. A change that does will not be accepted.
- **Privacy.** Petunia does not collect anything about the people who use it, and it does not save music.

## Before you start

For a bug, go ahead. For anything bigger, or for an idea about the interface, please
[start a discussion](https://github.com/TuguiDragos/Petunia/discussions/new?category=general) first and wait for my
answer, so that you do not work for nothing.

## Build and test

You need macOS Tahoe 26 or later and Xcode 26 or later.

```bash
./build.sh
swift test
```

The app will be at `build/Petunia.app`.

## The weekly check

Petunia reads YouTube Music, and YouTube Music changes. So every Monday a check opens it as a guest, tries every part that
Petunia needs, and opens an issue if something has changed. It also makes sure that people can get the latest release. The
first badge of the README says if Petunia works, and when that was checked. You can run it yourself:

```bash
PETUNIA_WATCH=catalog swift test --filter youTubeMusicStillFits
```

Use `play` in place of `catalog` to play a song and its video too, without sound. It also watches the ads, changes the
quality, shuffles Up Next and goes to the next song. Only a Mac at home can do this part, because YouTube asks the
computers of GitHub to sign in first.

When a change is fine and Petunia can read it, or when Petunia reads something new, use `learn`. It looks six times and
writes down in `youtube.json` what is there now, and the check goes by that.

## Send your change

1. Keep one pull request to one change.
2. Say what was wrong and how you fixed it. If it can be seen on the screen, add a picture or a short video from before
   and after.
3. Make sure that all the tests pass. GitHub runs them too, for every pull request. If a test could have caught the bug,
   add one.
4. Keep the code simple. Leave out code that is not used, and write a comment only where it is really needed.

I read every pull request myself and decide what goes in.

## License

When you send a change, you agree to share it under the same license as Petunia, the
[GNU General Public License, version 3](LICENSE).
