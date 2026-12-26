<p align="center">
  <img src="readme-assets/petunia-icon.png" width="128" alt="Petunia app icon: a record with the petals of a petunia">
</p>

<h1 align="center">Petunia</h1>

<p align="center">
  <strong>A YouTube Music app for your Mac.</strong><br>
  Unofficial, free and open source. Your songs, your playlists and your recommendations, in the colors of whatever is playing.
</p>

<p align="center">
  <a href="https://github.com/TuguiDragos/Petunia/releases/latest"><img src="https://img.shields.io/badge/Download-201F1D?style=flat&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPGcgZmlsbD0ibm9uZSIgc3Ryb2tlPSIjRjJDODc5IiBzdHJva2Utd2lkdGg9IjEuOSIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIiBzdHJva2UtbGluZWpvaW49InJvdW5kIj48cGF0aCBkPSJNMTIgNHYxMU03LjUgMTAuNSAxMiAxNWw0LjUtNC41TTUgMTkuNWgxNCIvPjwvZz48L3N2Zz4%3D" height="30" alt="Download the latest release"></a>
  <a href="#install"><img src="https://img.shields.io/badge/Signed%20and%20notarized-201F1D?style=flat&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPGcgZmlsbD0ibm9uZSIgc3Ryb2tlPSIjRjJDODc5IiBzdHJva2Utd2lkdGg9IjEuOSIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIiBzdHJva2UtbGluZWpvaW49InJvdW5kIj48Y2lyY2xlIGN4PSIxMiIgY3k9IjEyIiByPSI4LjgiLz48cGF0aCBkPSJtOCAxMi40IDIuOCAyLjggNS40LTYiLz48L2c%2BPC9zdmc%2B" height="30" alt="Signed with a Developer ID and notarized by Apple"></a>
  <a href="#install"><img src="https://img.shields.io/badge/macOS%2026%20or%20later-201F1D?style=flat&logo=apple&logoColor=F2C879" height="30" alt="Requires macOS 26 or later"></a>
  <a href="#build-it-yourself"><img src="https://img.shields.io/badge/Written%20in%20SwiftUI-201F1D?style=flat&logo=swift&logoColor=F2C879" height="30" alt="Written in SwiftUI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/GPL%203.0-201F1D?style=flat&logo=data%3Aimage%2Fsvg%2Bxml%3Bbase64%2CPHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHZpZXdCb3g9IjAgMCAyNCAyNCI%2BPGcgZmlsbD0ibm9uZSIgc3Ryb2tlPSIjRjJDODc5IiBzdHJva2Utd2lkdGg9IjEuNyIgc3Ryb2tlLWxpbmVjYXA9InJvdW5kIiBzdHJva2UtbGluZWpvaW49InJvdW5kIj48cGF0aCBkPSJNMTIgMy41djE2LjVNOCAyMGg4TTQuNSA3aDE1Ii8%2BPHBhdGggZD0iTTQuNSA3IDIgMTMuNWg1eiIvPjxwYXRoIGQ9Ik0xOS41IDcgMTcgMTMuNWg1eiIvPjwvZz48L3N2Zz4%3D" height="30" alt="License: GNU GPL 3.0"></a>
</p>

<p align="center">
  <img src="readme-assets/petunia-up-next.webp" width="900" alt="Petunia playing a song. The cover is on the left of a window that has turned violet like the picture, the player is below it, and Up Next, the list of songs, is open on the right">
</p>

**It is much faster than the browser.** Albums and playlists open about twice as fast as in a YouTube Music browser tab,
and a long list like Liked Music opens about four times as fast. [See what I measured](#questions).

**Your account stays strictly on your Mac.** You sign in with Google, and only your Mac remembers it. I cannot see your
email address, what you watch or how you use the app.

## Install

> [!CAUTION]
> Petunia does not bypass ads and does not hide them. They play in full, just as they do on YouTube Music. For a
> pleasant and complete experience, I recommend that you keep a YouTube Premium or YouTube Music Premium subscription.

You need a Mac with Apple silicon and macOS Tahoe 26 or later.

1. Download Petunia from the [latest release](https://github.com/TuguiDragos/Petunia/releases/latest).
2. Open the file you downloaded and drag Petunia into your Applications folder.
3. Open Petunia and sign in to YouTube Music. You can also listen without an account.

If you use [Homebrew](https://brew.sh), one command is enough:

```bash
brew install --cask tuguidragos/tap/petunia
```

To remove Petunia together with everything it keeps on your Mac, use `brew uninstall --cask --zap petunia`.

If you only move Petunia to the Trash, its settings and your account stay on your Mac. Sign out first, and your account
goes too.

I sign every release, and Apple scans it for malicious software before it gets to you. That is what notarized means.

When there is a new version, Petunia tells you, and installs it only if you want it.

## What you can do with it

Petunia takes YouTube Music out of the browser tab and gives it an app of its own. You can control it from the menu bar,
with the media keys and from Now Playing, and the music keeps playing after you close the window. When you minimize the
window, the Dock shows the cover of the song.

When you just want to listen, leave the mouse still. After two seconds the buttons step aside and only the song stays
on the screen. Move the mouse and they come back.

<table>
  <tr valign="top">
    <td colspan="2"><img src="readme-assets/petunia-video.webp" alt="The video of a song in the middle of the window, with its blue and gray spreading softly around it and the player below"><br><strong>Video</strong><br>Watch the video while its colors spread softly around it. Choose the quality you like, up to 4K when the video has it, or let it fill the whole screen.</td>
  </tr>
  <tr valign="top">
    <td width="50%"><img src="readme-assets/petunia-lyrics.webp" alt="Lyrics beside the cover, with the line that is being sung lit up word by word"><br><strong>Synced lyrics</strong><br>The words light up as they are sung. Click a line to jump to it.</td>
    <td width="50%"><img src="readme-assets/petunia-video-up-next.webp" alt="A music video with Up Next, the list of songs, open beside it"><br><strong>Up Next</strong><br>See what comes next, and click any song to play it now.</td>
  </tr>
  <tr valign="top">
    <td><img src="readme-assets/petunia-discover.webp" alt="Discover, with album covers fanned out like cards"><br><strong>Discover</strong><br>Go through your recommendations like a deck of cards.</td>
    <td><img src="readme-assets/petunia-search.webp" alt="Search results for an artist, with the best match first"><br><strong>Search</strong><br>Find songs, albums, artists, videos, playlists and podcasts.</td>
  </tr>
  <tr valign="top">
    <td><img src="readme-assets/petunia-moods-and-genres.webp" alt="Moods and genres as colored cards with covers"><br><strong>Moods and genres</strong><br>Not sure what to play? Start from how you feel.</td>
    <td><img src="readme-assets/petunia-album.webp" alt="The page of an album, with its cover and its songs"><br><strong>Albums</strong><br>Albums, artists and playlists each have a page of their own.</td>
  </tr>
</table>

A few small things that are good to know:

- Point at the heart to save the song to a playlist or to share it.
- Point at the speaker to change the volume, or click it to mute.
- You can make new playlists and delete the ones you made. Petunia always asks before it deletes one.
- Songs, videos and covers come straight from YouTube Music. Lyrics come only from YouTube and
  [LRCLIB](https://lrclib.net), a free lyrics database. When a song has no video or no lyrics there, Petunia has none
  either.
- In a video, the song often starts a little later. Petunia moves the lyrics so that they still match.
- Videos play in 720p unless you choose something else, and go lower by themselves when your connection is slow.
- You can turn off lyrics or video in Settings. Without video, Petunia uses much less of your internet connection, and
  the music sounds the same.

## Your account and your privacy

- You sign in on the real Google page, and Petunia shows you its address. It never reads or keeps your password.
- What keeps you signed in stays on your Mac. Sign Out deletes it.
- YouTube Music still knows what you play, just as it does in a browser. I do not.
- To find lyrics, Petunia sends the title, the artist and the length of the song to [LRCLIB](https://lrclib.net), a free
  lyrics database. If you turn off lyrics in Settings, nothing is sent.
- Covers are kept on your Mac, up to 200 MB, so that they open faster. Sign Out deletes them. The covers of moods and
  genres are kept separately, are not tied to your account, and are renewed when they are more than a week old.
- What Discover showed last time is also kept on your Mac, so that Petunia opens with it at once. Sign Out deletes it.
- Once a day, Petunia asks GitHub if there is a new version. It says nothing about you or your Mac, and you can turn this
  off in Settings.
- Petunia has no analytics. Apart from these, it does not send anything anywhere.

## Shortcuts

<details>
<summary><strong>Show all the shortcuts</strong></summary>

<br>

| Keys | What they do |
|---|---|
| Space, ⌘P | Play or pause |
| ⌘. | Stop |
| ⌘← ⌘→ | Previous or next song |
| ⌘↑ ⌘↓ | Louder or quieter |
| ⌥⌘↓ | Mute |
| ← → | Go 5 seconds back or forward, while you look at the song |
| ↑ ↓ | Louder or quieter, while you look at the song |
| ⇧⌘S | Shuffle |
| ⌘T | Repeat |
| ⌘R | Reload, when something is stuck. The song goes on from the same second |
| ⌘L | Like the song |
| ⌘S | Save the song to a playlist |
| ⇧⌘L | Show or hide the lyrics |
| ⌘U | Show or hide Up Next |
| ⌘F | Search |
| ⌘[ | Go back |
| ⌘1 to ⌘5 | Move between screens |
| ⌘N | New playlist |
| Esc | Leave full screen |
| ⌘0 | Show the window |
| ⌘, | Settings |
| ⌘? | Help |

</details>

## Questions

<details>
<summary><strong>What is Petunia?</strong></summary>

<br>

Petunia is a free, unofficial YouTube Music app for Mac, made by Țugui Dragoș. In short, it is an interface over YouTube
Music: WebKit, the engine that Safari uses, opens the YouTube Music page out of sight and plays your music, and Petunia
draws its own screens on top. It does not hide ads and does not bypass them, and it is not affiliated with Google or
YouTube.

</details>

<details>
<summary><strong>Is there a YouTube Music app for Mac?</strong></summary>

<br>

Not an official one. On a computer, Google offers YouTube Music as a website, which
[Chrome can install as a web app](https://support.google.com/youtubemusic/answer/9231765). Petunia is an unofficial app:
you control it from the menu bar, with the media keys and from Now Playing, and the music keeps playing after you close
the window.

</details>

<details>
<summary><strong>Is Petunia safe?</strong></summary>

<br>

I sign every release, and Apple scans it for malicious software before it gets to you. You sign in on the real Google
page, and Petunia never reads or keeps your password. The source code is public.

</details>

<details>
<summary><strong>Do I need a YouTube Premium subscription?</strong></summary>

<br>

No, Petunia works without one. You will hear and see ads, just as you do on YouTube Music, and YouTube gives only the
version you picked, the song or the video. I still recommend a subscription, because it is much nicer to listen without
interruptions.

</details>

<details>
<summary><strong>Is Petunia really faster than the browser?</strong></summary>

<br>

Yes. This is how long it took from the click until the songs were on the screen:

| What I opened | YouTube Music browser tab | Petunia |
|---|---|---|
| An album | 0.6 s | 0.3 s |
| A short playlist | 0.6 s | 0.3 s |
| Liked Music, a long list | 4.5 s | 1.1 s |
| The library | 0.7 s | 0.6 s |

Both wait for the same answer from YouTube Music, so the times depend on your connection. Petunia then has much less to
draw: once the answer is here, an album or a playlist of 100 songs shows up in about 0.04 s. Going back to a page you
have already seen is instant in both.

</details>

<details>
<summary><strong>Why does Petunia need macOS 26 or later?</strong></summary>

<br>

Petunia uses parts of macOS that Apple added only in version 26: the web engine for SwiftUI apps, which plays your music,
and the glass that the buttons are made of. Older versions of macOS do not have them, so Petunia cannot open there. I
tried to build it for macOS 15 and macOS 14 too, and it is not possible.

</details>

<details>
<summary><strong>How much memory does Petunia use?</strong></summary>

<br>

About as much as YouTube Music in a browser tab, plus around 200 MB for the app itself. YouTube Music is a heavy page,
and Petunia keeps it open out of sight, because that is where your music comes from.

| What I measured | Memory | Processor, out of one core |
|---|---|---|
| The YouTube Music page alone, playing a song | 505 MB | 8% |
| Petunia, just opened, playing the same song | 708 MB | 11% |
| Petunia after 5 hours and 44 minutes of video, on the whole screen | 1.1 GB | 34% |

For the last row, I left a playlist running as video for a whole morning, one song after another. The memory went up and
down as the videos changed, and it did not keep growing: at the end, the page of YouTube Music was only about 50 MB
larger than in a Petunia I had just opened.

If you want it to use less, choose a lower quality for the video, or turn off Video in Settings when you only want to
listen.

I measured both the memory and the speed on a MacBook Air with an M3 chip and 16 GB of memory, in December 2026, with the
same account. The page alone was opened in the same engine that Safari uses.

</details>

<details>
<summary><strong>How does Petunia update itself?</strong></summary>

<br>

It looks for a new version once a day, or when you choose Petunia > Check for Updates… You see what is new, and nothing
is installed until you say so. Petunia accepts only updates that I signed. Once a version is published here, nobody can
change its files, not even me.

</details>

<details>
<summary><strong>Can I download music with Petunia?</strong></summary>

<br>

No. Petunia plays your music from YouTube Music and does not save it.

</details>

<details>
<summary><strong>Why does a song have no lyrics?</strong></summary>

<br>

Lyrics come only from YouTube and LRCLIB, a free lyrics database, and some songs are missing from both. Sometimes only
the words are known, without their timing. Petunia then shows them as plain text. When only the time of each line is
known, Petunia estimates when each word is sung.

</details>

<details>
<summary><strong>Why does a song have no Video button?</strong></summary>

<br>

It can be one of these:

- The song has no video, or its video is only a still picture.
- Video is off in Settings.
- You do not have Premium. YouTube then gives only the version you picked, the song or the video.

</details>

<details>
<summary><strong>Could Petunia stop working one day?</strong></summary>

<br>

Something could stop working for a while. YouTube Music has no official way for other apps to connect to it, so Petunia
depends on how its page is built. When that page changes, I may have to fix something here. Every Monday, an automatic
check looks at YouTube Music and tells me if something has changed. If you notice a problem before I do,
[please tell me](#contributing).

</details>

## Build it yourself

<details>
<summary><strong>How do I build Petunia?</strong></summary>

<br>

You need macOS Tahoe 26 or later and Xcode 26 or later. Then run these in Terminal:

```bash
git clone https://github.com/TuguiDragos/Petunia.git
cd Petunia
./build.sh
```

You will find the app at `build/Petunia.app`. It is signed only for your own Mac and is not notarized, unlike the one you
download from here. To run the tests:

```bash
swift test
```

</details>

<details>
<summary><strong>How does it work?</strong></summary>

<br>

Petunia opens the page of YouTube Music out of sight, with your account, and draws its own screens with SwiftUI. The
moving parts, like the covers in Discover and the disc, use Core Animation.

- The page plays the music and the video, and Petunia controls it through the media features that every browser has.
- Petunia asks for your recommendations, albums and playlists over the connection of the page, then draws them itself.
- What plays next and what you liked are read from the page. The code for this is in `Bridge.swift`, and it is the part
  most likely to need a fix when YouTube Music changes.

Petunia is a Swift package. It uses only one other package, the one that installs its updates.

</details>

## Contributing

Did something go wrong? In Petunia, choose Help > Report an Issue… and your versions will already be filled in, or
[report it here](https://github.com/TuguiDragos/Petunia/issues/new?template=bug_report.yml). A picture or a short video helps a lot.

Do you have a question or an idea? [Start a discussion](https://github.com/TuguiDragos/Petunia/discussions/new?category=general). I would love to hear it.

Do you want to fix something yourself? Fixes for bugs of any kind and for stability are welcome.
[CONTRIBUTING.md](CONTRIBUTING.md) says how to send one.

## The person behind Petunia

I am Țugui Dragoș, a small independent developer. I am entirely self-taught: I have no computer science degree, only
time and a refusal to stay where I started. I came from automation, and now I am learning quantum computing in public.
I also make [Peel](https://peel.tuguidragos.com/), a free and open source uninstaller and cleaner for the Mac.

[More about me](https://tuguidragos.com/about/) · [Buy me a coffee](https://buymeacoffee.com/tuguidragos)

<details>
<summary><h2>License</h2></summary>

Copyright (C) 2026 [Țugui Dragoș-Constantin](https://tuguidragos.com)

Petunia is free software under the [GNU General Public License, version 3](LICENSE). You may use, study, change, and
share it. If you share a changed version, you have to share its code too, under the same license. As the GPL states,
Petunia comes with no warranty, to the extent the law allows.

</details>

---

Petunia is an unofficial project and is not affiliated with Google or YouTube. YouTube and YouTube Music are trademarks
of Google LLC. When you use the service, the [YouTube Terms of Service](https://www.youtube.com/t/terms) still apply, and
they limit access by means other than the ones YouTube provides. The songs, covers and videos in the pictures belong
to their owners.
