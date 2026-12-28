# GIF ASCII pentru Serpantinum

Transformă orice GIF sau video într-un GIF desenat din caractere și îl redă ca widget pe desktop.

[English below](#english)

## Instalare

Ai nevoie de Serpantinum 2.8.0 sau mai nou, `python3` și `ffmpeg`. Installerul Serpantinum le pune pe ultimele două.

```sh
serpantinum plugin install Yeppy-max/serpantinum-ascii-gif
```

Îl scoți cu `serpantinum plugin remove yeppy-max.ascii-gif`.

## Folosire

1. Click dreapta pe desktop → **Open redactor** → **Media** → **ASCII GIF**, apoi **Done**.
2. Dă click pe widget și alege un GIF sau un video.
3. Ține mouse-ul pe widget: primul buton alege alt fișier, al doilea salvează rezultatul ca GIF în folderul Imagini.

În editor, selectează widgetul ca să schimbi:

| Setare | Ce face |
| --- | --- |
| Columns | Câte caractere sunt pe rând, între 20 și 160. Mai multe înseamnă mai multe detalii și caractere mai mici. |
| Characters | Setul de caractere. **Your own** folosește caracterele scrise în Settings → Plugins → ASCII GIF. |
| Colours | Culorile din original sau o culoare a temei. |
| Card | Fundalul widgetului. Fără el, caracterele stau direct pe wallpaper. |
| Invert | Schimbă între ele părțile pline și cele goale. |
| From, Length | De la ce secundă începe și cât ține, cel mult 30 de secunde. |

Fiecare widget are setările lui.

## Din terminal

Convertorul merge și fără shell:

```sh
git clone https://github.com/Yeppy-max/serpantinum-ascii-gif ~/ascii-gif
python3 ~/ascii-gif/ascii_gif.py clip.mp4 rezultat.gif --columns 120 --set detailed
python3 ~/ascii-gif/ascii_gif.py --help
```

## English

Turns any GIF or video into a GIF drawn with text characters and plays it as a desktop widget.

It needs Serpantinum 2.8.0 or newer, `python3` and `ffmpeg`. Run `serpantinum plugin install Yeppy-max/serpantinum-ascii-gif`, right click the desktop, choose **Open redactor**, add **ASCII GIF** under **Media** and press **Done**. Click the widget to choose a file. Hover the widget to choose another file or to save the result as a GIF in Pictures.

## What it does on your computer

- It asks for the `exec` permission to run `python3` with `ascii_gif.py`, which runs `ffprobe` and `ffmpeg`. Saving also asks `xdg-user-dir` where Pictures is.
- It reads the file you choose and keeps the converted GIFs in the plugin's cache folder. Those of a removed widget go after 30 days.
- It does not use the internet.

The two fonts in `fonts/` are cut down from the X.Org misc-fixed fonts, which are in the public domain.
