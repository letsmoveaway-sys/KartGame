import math,sys,urllib.request,io
from PIL import Image
lat,lon,half_m,z,out=float(sys.argv[1]),float(sys.argv[2]),float(sys.argv[3]),int(sys.argv[4]),sys.argv[5]
def tile(lat,lon,z):
    n=2**z;x=(lon+180)/360*n;y=(1-math.asinh(math.tan(math.radians(lat)))/math.pi)/2*n;return x,y
x0,y0=tile(lat,lon,z)
mpt=156543.03*math.cos(math.radians(lat))/2**z*256  # metres per tile
r=half_m/mpt
xa,xb,ya,yb=int(math.floor(x0-r)),int(math.floor(x0+r)),int(math.floor(y0-r)),int(math.floor(y0+r))
im=Image.new("RGB",((xb-xa+1)*256,(yb-ya+1)*256))
for x in range(xa,xb+1):
    for y in range(ya,yb+1):
        u="https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/%d/%d/%d"%(z,y,x)
        b=urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"kartgame-track-import/1.0"}),timeout=30).read()
        im.paste(Image.open(io.BytesIO(b)),((x-xa)*256,(y-ya)*256))
im.save(out)
# georef: pixel of (lat,lon) centre and m/px
mpp=mpt/256
print(im.size,"m/px %.4f"%mpp,"origin tile",xa,ya,"centre px",((x0-xa)*256,(y0-ya)*256))
