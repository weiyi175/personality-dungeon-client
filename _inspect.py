from PIL import Image, ImageDraw
import os

D = "assets/hero/parts/"
parts = ["Head","Torso","Hand_L","Hand_R","skirt",
         "Thigh_L","Calf_L","Thigh_R","Calf_R"]

cell = 240
cols = 5
rows = (len(parts)+cols-1)//cols
sheet = Image.new("RGBA",(cols*cell, rows*cell),(40,42,54,255))
dr = ImageDraw.Draw(sheet)

print(f"{'part':10} {'canvas':>12} {'alpha bbox (x,y,w,h)':>26}")
for i,p in enumerate(parts):
    fn = D+p+".png"
    if not os.path.exists(fn):
        print(f"{p:10} MISSING"); continue
    im = Image.open(fn).convert("RGBA")
    bb = im.getbbox()
    if bb:
        bw,bh = bb[2]-bb[0], bb[3]-bb[1]
    else:
        bw=bh=0
    print(f"{p:10} {str(im.size):>12}  ({bb[0]},{bb[1]},{bw},{bh})" if bb else f"{p:10} {str(im.size):>12} EMPTY")
    # crop to content, fit into cell
    c = im.crop(bb) if bb else im
    c.thumbnail((cell-30,cell-40))
    cx = (i%cols)*cell + (cell-c.width)//2
    cy = (i//cols)*cell + 24 + (cell-40-c.height)//2
    sheet.alpha_composite(c,(cx,cy))
    dr.text(((i%cols)*cell+6,(i//cols)*cell+4), f"{p} {im.size}", fill=(230,230,235,255))
sheet.convert("RGB").save("_parts_sheet.png")
print("saved _parts_sheet.png")
