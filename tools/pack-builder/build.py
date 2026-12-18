"""Build data-only Majlis packs and a signed catalog."""
import hashlib,io,json,os,pathlib,zipfile,base64,math
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from PIL import Image,ImageDraw
def b64(b):
    return base64.urlsafe_b64encode(b).decode().rstrip('=')
def key(k):
    return Ed25519PrivateKey.from_private_bytes(hashlib.sha256(os.environ[k].encode()).digest())
out=pathlib.Path('dist')
out.mkdir(exist_ok=True)
cdn=os.environ.get('CDN_URL','http://10.0.2.2:9000/packs')
sign=key('PACK_SEED')
items=[]
for game,en,ar,rule,arabic in [
 ('uno','Colour Rush','ألوان','Match colour or rank','طابق اللون أو الرقم'),
 ('bluff','Bluff','كذاب','Challenge a false claim','اكشف الادعاء الكاذب'),
 ('baloot','Baloot','بلوت','Win the race to 152','اجمع ١٥٢ نقطة'),
 ('tarneeb','Tarneeb','طرنيب','Bid seven to thirteen tricks','زايد من سبع إلى ثلاث عشرة أكلة'),
 ('rummy','Rummy','رومي','Build sets and runs','كوّن مجموعات ومتتاليات'),
 ('donkey','Donkey','حمار','Follow suit and empty your hand','اتبع النوع وتخلص من أوراقك'),
 ('jackaroo','Jackaroo','جاكارو','Bring both teams of partner marbles home','أوصل كراتك وكرات شريكك إلى البيت'),
 ('ludo','Ludo','لودو','Roll six to leave base','ارم ستة للخروج'),
 ('snakes_ladders','Snakes & Ladders','السلم والثعبان','Reach square 100','صل إلى المربع ١٠٠'),
 ('sequence','Sequence','سيكوينس','Connect five chips','صل خمس قطع'),
 ('trivia_g5','Grade 5','الصف الخامس','Answer within fifteen seconds','أجب خلال خمس عشرة ثانية')]:
    item=dict(gameId=game,version='1.0.0',minAppVersion='1.0.0',isCoreBundled=game in ('uno','bluff','trivia_g5'),sizeBytes=0,sha256='',cdnUrl='')
    if game not in ('uno','bluff'):
        name=game+'.mpak'
        files={}
        for scale in (2,3):
            n=256*scale
            img=Image.new('RGB',(n,n),'#0f2d24')
            draw=ImageDraw.Draw(img)
            for j in range(18):
                r=n*(.47-j*.019)
                for k in range(8):
                    angle=(k+j/18)*math.pi/4
                    draw.polygon([(n/2+r*math.cos(angle+i*math.pi/2),n/2+r*math.sin(angle+i*math.pi/2)) for i in range(4)],outline=('#184536','#14362b','#265040')[j%3],width=scale)
            buf=io.BytesIO()
            img.save(buf,'WEBP',lossless=True)
            files[f'textures/felt@{scale}x.webp']=buf.getvalue()
        if game=='trivia_g5':
            files['data/area.json']=json.dumps([dict(en=f'Area of a square of side {i}?',ar=f'ما مساحة مربع طول ضلعه {i}؟',answer=i*i) for i in range(2,32)]).encode()
        files['meta.json']=json.dumps(dict(gameId=game,title=[en,ar],rules=[rule,arabic],assets=list(files)),ensure_ascii=False).encode()
        with zipfile.ZipFile(out/name,'w') as z:
            for path,data in files.items():
                z.writestr(zipfile.ZipInfo(path),data,compress_type=zipfile.ZIP_DEFLATED)
        data=(out/name).read_bytes()
        item.update(sizeBytes=len(data),sha256=hashlib.sha256(data).hexdigest(),cdnUrl=cdn+'/'+name,signature=b64(sign.sign(data)))
    items.append(item)
(out/'manifest.json').write_text(json.dumps(items,indent=2))
for k in ['HOST_SEED','PACK_SEED']:
    print(k.replace('SEED','PUBLIC')+'='+b64(key(k).public_key().public_bytes_raw()))
