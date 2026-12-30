# ASCII GIF for Serpantinum

Turns any GIF or video into a GIF drawn with text characters or dots, and plays it as a widget on your desktop.

![Six widgets: a cat in outline characters, dots, braille in a rainbow, braille in a blend with glow, own characters and blocks](preview.png)

## Install

You need Serpantinum 2.8.0 or newer, `python3` and `ffmpeg`. The Serpantinum installer already sets up the last two.

```sh
serpantinum plugin install Yeppy-max/serpantinum-ascii-gif
```

To remove it, run `serpantinum plugin remove yeppy-max.ascii-gif`.

## Use

1. Right click the desktop, choose **Open redactor**, add **ASCII GIF** under **Media** and press **Done**.
2. Click the widget and choose a GIF or a video.
3. Later, a click on the widget stops the picture and lets it go on.

Move the mouse over the widget for its buttons: previous file in the folder, stop or play, next file, choose a file, save the result as a GIF in Pictures, and the look of the widget.

### Settings in the editor

Select the widget in the editor to change these.

| Setting | What it does |
| --- | --- |
| Columns | Characters per line, 20 to 160. More means more detail and smaller characters. |
| Characters | Classic, Detailed, Outline, Blocks, Dots, Braille, Binary, Letters or your own. |
| Colours | Those of the picture, one colour of the theme, a blend of two, a rainbow or your own. |
| Card | The background of the widget. Without it the characters lie on the wallpaper. |
| Invert | Swaps the full and the empty parts. |
| From, Length | Which second to start at and how much to take, at most 30 seconds. |

**Outline** chooses characters by their shape, so edges stay sharp: `_` where only the bottom is full, `]` along the left side of something. It suits drawings, anime, logos and letters. The other sets go by brightness and are better at soft shadows, as in films and photos.

### Look of the widget

The palette button opens a panel with the rest. Every widget has its own look, and it changes while you move the sliders.

| Setting | What it does |
| --- | --- |
| Fill the widget | The picture covers the whole widget, and what does not fit is cut off. |
| Round corners | From square to very round. |
| Glow | Light around the characters. It takes more of the graphics card. |
| Your own colour | Used when Colours is set to **Your own**. |
| Your own characters | Used when Characters is set to **Your own**. If it is empty, the ones from Settings → Plugins → ASCII GIF are used. Plain letters, digits and symbols work, emoji do not. |
| Plays | Always, only under the mouse, only while music plays, or never. |
| Speed | From a quarter to three times as fast. |
| Next file every | Goes through all GIFs and videos in the folder, like a slide show, and leaves out files that cannot be read. 0 stays with one file. |
| Writes itself in | A new picture appears line by line. |

## From a terminal

The converter also works without the shell:

```sh
git clone https://github.com/Yeppy-max/serpantinum-ascii-gif ~/ascii-gif
python3 ~/ascii-gif/ascii_gif.py clip.mp4 result.gif --columns 120 --set dots --speed 1.5
python3 ~/ascii-gif/ascii_gif.py logo.png logo.gif --set outline --characters '/\|_-'
python3 ~/ascii-gif/ascii_gif.py --help
```

## What it does on your computer

- `exec` runs `python3` with `ascii_gif.py`, which runs `ffprobe` and `ffmpeg`. Saving also asks `xdg-user-dir` where Pictures is.
- `media` tells the widget whether music is playing. It only matters when Plays is set to **While music plays**. Everything else works without it.
- It reads the file you choose. The next and previous buttons also read the names of the files next to it.
- Converted GIFs are kept in the cache folder of the plugin. Those of a removed widget go after 30 days.
- It does not use the internet.

## Licence

[MIT](LICENSE). The two fonts in `fonts/` are cut down from the X.Org misc-fixed fonts, which are in the public domain.
