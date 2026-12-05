"""Generate Pivot Workout V3 fixture with original, synthetic illustrations.

Usage: python -m pip install Pillow reportlab
       python Docs/WorkoutV3/generate_example.py
"""
from base64 import b64encode
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from textwrap import wrap
import json

from PIL import Image, ImageDraw
from reportlab.lib.pagesizes import A4
from reportlab.pdfgen.canvas import Canvas

HERE = Path(__file__).resolve().parent


def image(pose):
    picture = Image.new("RGB", (192, 144), (246, 247, 252))
    draw = ImageDraw.Draw(picture)
    draw.line((22, 126, 171, 126), fill=(191, 195, 207), width=2)
    if pose == "standing":
        shoulder, hip, knee = (99, 58), (97, 88), (98, 107)
    else:
        shoulder, hip, knee = (106, 69), (83, 96), (117, 102)
    draw.ellipse((shoulder[0] - 10, shoulder[1] - 29, shoulder[0] + 9, shoulder[1] - 10), fill=(36, 44, 71))
    draw.line((shoulder, hip, knee, (104, 124), (121, 124)), fill=(36, 44, 71), width=5, joint="curve")
    draw.line((shoulder, (123, shoulder[1]), (138, shoulder[1] + 3)), fill=(65, 110, 228), width=4)
    return picture


def asset(kind, payload):
    return {"id": sha256(payload).hexdigest(), "kind": kind, "bytes": b64encode(payload).decode("ascii")}


standing, bottom = image("standing"), image("bottom")
png, gif = BytesIO(), BytesIO()
standing.save(png, format="PNG", optimize=True)
standing.save(gif, format="GIF", save_all=True, append_images=[bottom], duration=[700, 700], loop=0)
assets = [asset("png", png.getvalue()), asset("gif", gif.getvalue())]
program = json.loads((HERE.parent / "WorkoutV2" / "minimal.json").read_text())
exercise = program["weeks"][0]["days"][0]["exercises"][0]
program["name"] = "Example: squat guide"
fixture = {"formatVersion": 3, "program": program, "guideChanges": {
    "guides": [{
        "key": {"exerciseID": exercise["exerciseID"]},
        "objective": "Ripetere lo squat con un movimento controllato.",
        "startingPosition": "Piedi stabili a terra prima di iniziare.",
        "steps": ["Scendi in modo controllato.", "Risalendo tieni l'appoggio stabile."],
        "media": [dict(assetID=assets[0]["id"], caption="Schema: posizione di partenza"),
                  dict(assetID=assets[1]["id"], caption="Schema animato: inizio e fine discesa")]
    }],
    "assets": assets,
}}
(HERE / "example.json").write_text(json.dumps(fixture, indent=2, ensure_ascii=False) + "\n")
wire = b64encode(json.dumps(fixture, ensure_ascii=False, separators=(",", ":"), sort_keys=True).encode()).decode("ascii")
block = ["PIVOT-WORKOUT-V3", *wrap(wire, 100), "END-PIVOT-WORKOUT"]
(HERE / "example-payload.txt").write_text("\n".join(block) + "\n")
page = Canvas(str(HERE / "example.pdf"), pagesize=A4, invariant=True, pageCompression=1)
page.setTitle("Pivot Workout V3 - example")
page.setFont("Helvetica-Bold", 18)
page.drawString(40, 790, "Pivot Workout V3: squat example")
page.setFont("Helvetica", 11)
page.drawString(40, 760, "Synthetic fixture: one exercise, one guide, one PNG and one animated GIF.")
page.drawString(40, 742, "The exercise media is embedded in the text payload, not in this page.")
page.showPage()
for i, line in enumerate(block):
    if i % 90 == 0:
        pen = page.beginText(40, 800)
        pen.setFont("Courier", 7)
        pen.setLeading(8)
    pen.textLine(line)
    if i % 90 == 89 or i == len(block) - 1:
        page.drawText(pen)
        page.showPage()
page.save()
