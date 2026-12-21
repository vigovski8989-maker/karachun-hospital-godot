"""Turn motion_reel.gd clip folders into GIFs and contact sheets (needs Pillow).
   python harness/reel_gif.py <reels dir> [--sheet-every=3] [--scale=1.0]
Each <dir>/<kind>_<n>/f_###.png becomes <dir>/<kind>_<n>.gif (real-time speed: frames are kept every `every`
frames at 60 FPS, see note.txt) and <dir>/<kind>_<n>_sheet.png (every 3rd kept frame, left to right, top to bottom;
the frame of the moment from note.txt is framed red).
"""
import re
import sys
from pathlib import Path
from PIL import Image, ImageDraw

def main() -> None:
    root = Path(sys.argv[1])
    opts = dict(a[2:].split("=", 1) for a in sys.argv[2:] if a.startswith("--") and "=" in a)
    sheet_every = int(opts.get("sheet-every", "3"))
    scale = float(opts.get("scale", "1.0"))
    for clip in sorted(p for p in root.iterdir() if p.is_dir()):
        frames = sorted(clip.glob("f_*.png"))
        if not frames:
            continue
        every = 2
        moment = -1
        note = clip / "note.txt"
        if note.exists():
            text = note.read_text(encoding="utf-8")
            for part in text.split():
                if part.startswith("every="):
                    every = int(part[6:])
            m = re.search(r"moment \d+, \+(\d+)", text)
            if m:
                moment = int(m.group(1))
        ims = [Image.open(f).convert("RGB") for f in frames]
        if scale != 1.0:
            ims = [im.resize((int(im.width * scale), int(im.height * scale)), Image.LANCZOS) for im in ims]
        # browsers play GIF delays under 20 ms as 100 ms: one-frame reels run at 0.83x
        ms = max(20, int(round(1000.0 / 60.0 * every)))
        ims[0].save(root / f"{clip.name}.gif", save_all=True, append_images=ims[1:], duration=ms, loop=0, optimize=True)
        pick = ims[::sheet_every]
        cols = min(8, len(pick))
        rows = (len(pick) + cols - 1) // cols
        w, h = pick[0].size
        sheet = Image.new("RGB", (cols * w, rows * h), (255, 255, 255))
        mark = moment // every // sheet_every if moment >= 0 else -1
        draw = ImageDraw.Draw(sheet)
        for i, im in enumerate(pick):
            x, y = (i % cols) * w, (i // cols) * h
            sheet.paste(im, (x, y))
            if i == mark:   # the frame of the moment (the turn, the sit, ...) is framed red
                draw.rectangle([x, y, x + w - 1, y + h - 1], outline=(220, 30, 30), width=4)
        sheet.save(root / f"{clip.name}_sheet.png")
        print(clip.name, len(ims), "frames", f"{ms} ms/frame")

if __name__ == "__main__":
    main()
