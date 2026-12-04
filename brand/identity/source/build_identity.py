from pathlib import Path
import json, base64, shutil, math
from xml.sax.saxutils import escape
from reportlab.pdfgen import canvas
from reportlab.lib.colors import HexColor
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from PIL import Image
R=Path(__file__).resolve().parents[1]
KIT=R.parent/'pezvo-vendor-kit-2026-10-31'
T='#044F60'; A='#29B6C4'; G='#D4A35B'; I='#F7F5EF'; W='#FFFFFF'; M='#617B80'; P='#E2F1EF'
for fn,name in [('Rubik-Regular.ttf','Regular'),('Rubik-Bold.ttf','Bold'),('DejaVuSerif-Italic.ttf','Serif')]:pdfmetrics.registerFont(TTFont(name,str(R/'assets/fonts'/fn)))
traces=json.loads((R/'assets/logo-trace.json').read_text())
for name in ['pezvo-primary-full.svg','pezvo-primary-wordmark.svg','pezvo-reverse-full.svg','pezvo-white-wordmark.svg','pezvo-water-symbol.svg']:
 if not (R/'assets'/name).exists():shutil.copy2(KIT/'01-logo'/name,R/'assets'/name)
for name in ['24-uniform-placement-proof-a3','25-packaging-placement-proof-a3','05-visiting-card-front-90x50','01-exterior-fascia-3000x900']:
 if not (R/'assets'/(name+'.png')).exists():shutil.copy2(KIT/'04-previews'/(name+'.png'),R/'assets'/(name+'.png'))
checks=[]
class Page:
 def __init__(self,c,name,w=1200,h=800,bg=I):
  self.c=c;self.name=name;self.w=w;self.h=h;self.parts=[];self.logo_count=0
  self.rect(0,0,w,h,bg)
 def rect(self,x,y,w,h,col,stroke=None,sw=1):
  self.parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{col or "none"}" stroke="{stroke or "none"}" stroke-width="{sw}"/>')
  if col:self.c.setFillColor(HexColor(col))
  if stroke:self.c.setStrokeColor(HexColor(stroke));self.c.setLineWidth(sw)
  self.c.rect(x,self.h-y-h,w,h,fill=bool(col),stroke=bool(stroke))
 def line(self,x,y,xx,yy,col=G,sw=1):self.path(['M',x,y,'L',xx,yy],None,col,sw)
 def path(self,commands,col=None,stroke=None,sw=1):
  ds=' '.join(f'{v:.3f}' if isinstance(v,float) else str(v) for v in commands)
  self.parts.append(f'<path d="{ds}" fill="{col or "none"}" stroke="{stroke or "none"}" stroke-width="{sw}" fill-rule="evenodd" stroke-linejoin="round" stroke-linecap="round"/>')
  p=self.c.beginPath();i=0
  while i<len(commands):
   cmd=commands[i];i+=1;n={'M':2,'L':2,'C':6,'Z':0}[cmd];v=commands[i:i+n];i+=n
   if cmd=='M':p.moveTo(v[0],self.h-v[1])
   elif cmd=='L':p.lineTo(v[0],self.h-v[1])
   elif cmd=='C':p.curveTo(v[0],self.h-v[1],v[2],self.h-v[3],v[4],self.h-v[5])
   else:p.close()
  if col:self.c.setFillColor(HexColor(col))
  if stroke:self.c.setStrokeColor(HexColor(stroke));self.c.setLineWidth(sw);self.c.setLineJoin(1);self.c.setLineCap(1)
  self.c.drawPath(p,fill=bool(col),stroke=bool(stroke),fillMode=0)
 def txt(self,s,x,y,size=20,col=T,font='Regular',anchor='start'):
  width=pdfmetrics.stringWidth(s,font,size);left=x-width/2 if anchor=='middle' else x-width if anchor=='end' else x
  if left<0 or left+width>self.w+.1 or y>self.h:checks.append(self.name+': text outside page: '+s)
  fam='DejaVu Serif' if font=='Serif' else 'Rubik'
  self.parts.append(f'<text x="{x}" y="{y}" font-family="{fam}" font-size="{size}" font-weight="{"700" if font=="Bold" else "400"}" font-style="{"italic" if font=="Serif" else "normal"}" text-anchor="{anchor}" fill="{col}">{escape(s)}</text>')
  self.c.setFillColor(HexColor(col));self.c.setFont(font,size)
  self.c.drawString(left,self.h-y,s)
 def para(self,s,x,y,width,size=20,leading=29,col=T,font='Regular',bottom=718):
  words=s.split();cur='';lines=[]
  for word in words:
   candidate=(cur+' '+word).strip()
   if cur and pdfmetrics.stringWidth(candidate,font,size)>width:lines.append(cur);cur=word
   else:cur=candidate
  if cur:lines.append(cur)
  end=y+(len(lines)-1)*leading
  if end>bottom:checks.append(self.name+': paragraph exceeds area: '+s[:60])
  for i,line in enumerate(lines):self.txt(line,x,y+i*leading,size,col,font)
  return end+leading
 def img(self,path,x,y,w,h):
  path=Path(path);im=Image.open(path);iw,ih=im.size;scale=min(w/iw,h/ih);ww=iw*scale;hh=ih*scale;xx=x+(w-ww)/2;yy=y+(h-hh)/2
  self.c.drawImage(ImageReader(im),xx,self.h-yy-hh,ww,hh,mask='auto')
  data=base64.b64encode(path.read_bytes()).decode()
  self.parts.append(f'<image x="{xx}" y="{yy}" width="{ww}" height="{hh}" href="data:image/png;base64,{data}"/>')
 def logo(self,x,y,w,var='primary',part='full'):
  bx,by,bw,bh={'full':(149,52,1763,658),'compact':(149,52,1763,465),'symbol':(1750,52,162,127)}[part];scale=w/bw
  for k,loops in traces.items():
   col={'teal':T,'aqua':A,'gold':G}[k]
   if var=='reverse' and k=='teal':col=W
   if var=='white':col=W
   cmds=[]
   for pts in loops:
    if part=='compact' and min(p[1] for p in pts)>517:continue
    if part=='symbol' and (min(p[0] for p in pts)<1740 or min(p[1] for p in pts)>185):continue
    cmds+=['M',x+(pts[0][0]-bx)*scale,y+(pts[0][1]-by)*scale]
    for px,py in pts[1:]:cmds+=['L',x+(px-bx)*scale,y+(py-by)*scale]
    cmds+=['Z']
   self.path(cmds,col)
 def wave(self,x,y,w,h,col=A):
  self.path(['M',x,y+h*.35,'C',x+w*.3,y-h*.35,x+w*.55,y+h*1.1,x+w,y+h*.15,'L',x+w,y+h*.48,'C',x+w*.57,y+h*1.35,x+w*.25,y-h*.08,x,y+h*.67,'Z'],col)
  self.path(['M',x,y+h*.76,'C',x+w*.3,y+h*.05,x+w*.55,y+h*1.52,x+w,y+h*.57],None,G,1.7)
 def header(self,num,title,sub):
  self.txt('PEZVO / BRAND IDENTITY',52,40,12,M,'Bold');self.txt(f'{num:02}',1148,40,12,M,anchor='end')
  self.txt(title,52,110,44,T,'Bold');self.txt(sub,52,145,17,M)
  self.line(52,751,1148,751,P);self.txt('01 NOVEMBER 2026 / IDENTITY GUIDELINES',52,776,10,M)
 def end(self):
  (R/'editable'/(self.name+'.svg')).write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" viewBox="0 0 {self.w} {self.h}"><title>PEZVO - {escape(self.name)}</title><desc>Editable identity presentation. Install bundled fonts. Original logo images are embedded raster references; production traces are vector paths.</desc>'+''.join(self.parts)+'</svg>')
  self.c.showPage()

def make(c,n,title,sub):
 p=Page(c,f'{n:02}-{title.lower().replace(" ","-").replace("&","and").replace(".","")}');p.header(n,title,sub);return p
c=canvas.Canvas(str(R/'output/pdf/PEZVO-Brand-Identity.pdf'),pagesize=(1200,800),pageCompression=1)
c.setTitle('PEZVO Brand Identity');c.setAuthor('PEZVO')
# 1
p=Page(c,'01-cover');p.rect(0,0,1200,18,T);p.txt('THE PEZVO IDENTITY',62,70,15,M,'Bold');p.img(R/'assets/pezvo-approved-original.png',40,99,820,316)
p.txt('Professional care.',65,502,48,T,'Serif');p.txt('Everyday ease.',65,563,48,T,'Serif');p.line(65,610,330,610,G,3)
p.rect(900,18,300,782,T);p.logo(1020,140,72,'primary','symbol');p.txt('Considered.',940,390,26,W,'Bold');p.txt('Fresh.',940,435,26,W,'Bold');p.txt('Approachable.',940,480,26,W,'Bold')
p.para('Premium laundry and garment care, expressed with clarity and attention.',940,550,210,18,27,W)
p.txt('STRATEGY / VISUAL IDENTITY / BRAND VOICE',65,707,14,M,'Bold');p.txt('01 NOVEMBER 2026',65,747,12,M);p.end()
#2
p=make(c,2,'The brand foundation','The approved promise is the starting point for every touchpoint.')
p.txt('WHAT PEZVO STANDS FOR',52,216,13,M,'Bold');p.para('Pezvo is a modern, premium laundry and garment-care brand dedicated to making everyday fabric care simple, convenient and reliable.',52,266,625,29,42)
p.line(52,466,677,466,G,2);p.txt('Professional Care.',52,524,29,T,'Bold');p.txt('Premium Quality.',52,571,29,T,'Bold');p.txt('Everyday Convenience.',52,618,29,T,'Bold')
p.rect(750,199,398,491,T);p.txt('OUR VISION',784,247,13,G,'Bold');p.para("To build one of India's most trusted and recognizable premium laundry and dry-cleaning brands.",784,300,327,27,39,W)
p.para('An ambition to work towards. Keep it distinct from claims about current market leadership.',784,580,327,16,25,W);p.end()
#3
p=make(c,3,'Positioning & audience','Working audience focus, proposed from the business brief.')
p.txt('Premium care that fits everyday life.',52,220,38,T,'Serif')
for i,(head,body,lead) in enumerate([('Busy working adults','People balancing work and daily routines.','Lead with convenient scheduling and doorstep pickup and delivery.'),('Everyday households','People managing regular laundry and fabric care.','Lead with straightforward service choices and professional care.'),('Thoughtful garment owners','People with delicate and premium pieces.','Lead with careful garment handling and specialized care.')]):
 x=52+i*374;p.line(x,274,x+335,274,G,2);p.txt('0'+str(i+1),x,323,16,G,'Bold');p.para(head,x,367,330,28,35,font='Bold');p.para(body,x,466,330,20,30);p.para(lead,x,577,330,20,30)
p.txt('Audience hypotheses, not validated research segments.',52,713,14,M);p.end()
#4
p=make(c,4,'Personality, in practice','The brand should feel capable, calm and attentive.')
rows=[('CONSIDERED','Give garments and information space.','Use quiet layouts, careful alignment and deliberate details.'),('CAPABLE','Be specific about the service.','Name the care option, explain the next step and answer clearly.'),('FRESH','Express movement and lightness.','Use aqua flow, clean surfaces and uncluttered compositions.'),('APPROACHABLE','Make everyday care easy to understand.','Write like a helpful team member: warm, direct and concise.')]
for i,(a,b,d) in enumerate(rows):
 y=230+i*120;p.txt(a,52,y,17,G,'Bold');p.txt(b,330,y,27,T,'Bold');p.para(d,330,y+40,810,20,29);p.line(52,y+84,1148,y+84,P)
p.end()
#5
p=make(c,5,'The approved logo','The water drop and ripple are the signature accent.')
p.img(R/'assets/pezvo-approved-original.png',100,181,1000,385)
for x,title,copy in [(52,'Flow','The wave-like E suggests movement and the flow of fabric.'),(426,'Freshness','The aqua drop connects the wordmark with water and freshness.'),(800,'Care','The gold drop and ripple create a distinctive premium detail.')]:
 p.txt(title,x,615,26,T,'Bold');p.para(copy,x,658,325,19,28)
p.end()
#6
p=make(c,6,'A logo for every setting','Use the supplied variants and keep their proportions intact.')
p.logo(66,211,500);p.rect(650,192,498,230,T);p.logo(678,223,438,'reverse')
p.txt('PRIMARY / LIGHT SURFACES',66,455,15,M,'Bold');p.txt('REVERSE / DEEP TEAL SURFACES',678,455,15,M,'Bold')
p.logo(71,529,360,part='compact');p.line(52,510,450,510,M);p.line(52,510,52,643,M);p.line(450,510,450,643,M);p.line(52,643,450,643,M)
p.para('Reserve 1/4 of the main letter height around the complete mark. Compact mark for small spaces.',66,683,490,17,24)
p.para('Suggested minimums: full logo 90 mm / 400 px; compact wordmark 30 mm / 160 px. For very small icons, use the water symbol with a visible Pezvo name nearby.',678,526,460,20,29)
p.para('Flat variants are production traces of the approved PNG. Original shading remains in the PNG.',678,666,460,16,24);p.end()
#7
p=make(c,7,'Colour with a purpose','A premium balance of deep teal, warm neutrals and selective accents.')
colors=[('DEEP TEAL',T,'Primary identity and text'),('FRESH AQUA',A,'Flow and freshness'),('CHAMPAGNE GOLD',G,'Signature details'),('WARM IVORY',I,'Light background'),('WHITE',W,'Clean surface / reverse'),('SLATE TEAL',M,'Supporting captions')]
for i,(name,col,role) in enumerate(colors):
 x=52+(i%3)*374;y=196+(i//3)*221;p.rect(x,y,338,116,col,stroke=P if col in (I,W) else None)
 p.txt(name,x,y+145,14,T,'Bold');p.txt(col,x,y+173,22,T,'Bold');p.txt(role,x,y+201,16,M)
p.para('Let teal and ivory/white dominate. Use gold and aqua as accents. Print colour depends on material and output profile; proof before production. Gold here is a colour simulation.',52,683,1096,18,26);p.end()
#8
p=make(c,8,'Typography that feels human','One practical sans serif. One restrained editorial accent.')
p.txt('Rubik',52,254,66,T,'Bold');p.txt('Aa Bb Cc 0123456789',52,323,35,T);p.para('Regular for body copy and service information. Bold for clear headlines, labels and calls to action.',52,385,490,22,32)
p.line(52,500,550,500,G,2);p.txt('Care for what',52,563,47,T,'Bold');p.txt('you wear.',52,618,47,T,'Bold')
p.txt('DejaVu Serif Italic',668,244,34,T,'Serif');p.txt('Care, carried home.',668,321,34,T,'Serif');p.para('Use for short, thoughtful accents on thank-you cards and selected campaigns. Keep operational information in Rubik.',668,385,480,22,32)
p.para('Sentence case for headlines. Left-aligned body text. One clear reading order. Never retype the logo in either font.',668,553,480,20,30);p.txt('Font files and licences are included.',52,708,15,M);p.end()
#9
p=make(c,9,'A visual language of flow','Use a few repeatable elements, with room for each to breathe.')
p.rect(52,199,655,275,T);p.wave(28,306,704,121);p.txt('FLOW / AQUA RIBBON',77,243,14,W,'Bold')
p.rect(749,199,399,275,W);p.logo(902,243,91,part='symbol');p.txt('SIGNATURE / WATER & RIPPLE',785,433,14,T,'Bold')
p.line(52,540,292,540,G,3);p.txt('DETAIL / THIN GOLD RULE',52,577,14,M,'Bold')
p.para('Keep the wave at an edge or in a dedicated panel. Leave the central message clear.',52,626,655,22,32)
p.para('Use the symbol sparingly. It is a supporting brand detail, not a replacement for the name in unfamiliar contexts.',749,541,399,21,31)
p.para('For service icons, choose a consistent outline style and pair each unfamiliar icon with a label.',749,667,399,17,25);p.end()
#10
p=make(c,10,'The Pezvo voice','Calm, clear, confident and considerate.')
p.rect(52,201,527,205,T);p.txt('THE PRIMARY LINE',79,245,13,G,'Bold');p.txt('Freshness,',79,307,44,W,'Bold');p.txt('Delivered.',79,361,44,W,'Bold')
p.txt('SUPPORTING LINE',631,237,13,M,'Bold');p.txt('Care for what you wear.',631,286,32,T,'Serif');p.para('Use the supporting line in campaign copy. Keep the primary tagline attached to the brand identity.',631,337,517,21,31)
examples=[('BOOKING','Tell us which service you need and your preferred pickup time.'),('GARMENT CARE','Is there a stain, delicate trim or care instruction you would like us to note?'),('NEXT STEP','Schedule a pickup. Explore our services. Speak to our team.')]
for i,(a,b) in enumerate(examples):
 y=470+i*82;p.txt(a,52,y,13,M,'Bold');p.para(b,260,y,880,22,30)
p.end()
#11
p=make(c,11,'Words ready to use','A consistent starting point for your website, profile and customer messages.')
p.txt('SHORT DESCRIPTION',52,218,13,M,'Bold');p.para('Premium laundry and garment care, with doorstep pickup and delivery. Freshness, Delivered.',52,262,490,29,42)
p.txt('THANK YOU',52,485,13,M,'Bold');p.txt('Thank you for choosing Pezvo.',52,532,27,T,'Serif')
p.txt('SERVICE UPDATE TEMPLATE',52,613,13,M,'Bold');p.para('Your order is ready. Delivery is scheduled for [confirmed date and time].',52,651,490,20,29)
p.rect(627,200,521,501,W);p.txt('ABOUT PEZVO',657,243,13,M,'Bold')
p.para('Pezvo is a modern, premium laundry and garment-care brand dedicated to making everyday fabric care simple, convenient and reliable.',657,285,460,22,33)
p.para('We offer professional laundry, dry cleaning, steam ironing, shoe and bag cleaning, carpet and curtain cleaning, and specialized care for delicate and premium garments.',657,446,460,21,31)
p.para('Customers can schedule services through our website, mobile application or WhatsApp.',657,620,460,20,30)
p.end()
#12
p=make(c,12,'Images should show care','Art direction for future photography; no new photos are supplied here.')
shots=[('01 / TEXTURE','The finished garment','Soft daylight, fabric detail and a neatly presented finish.'),('02 / HANDLING','The act of care','Hands checking, folding or preparing garments, photographed clearly.'),('03 / CONVENIENCE','The everyday handover','Pickup or delivery in a believable, uncluttered setting.')]
for i,(label,title,copy) in enumerate(shots):
 x=52+i*374;p.rect(x,201,338,214,W);p.txt(label,x+22,241,13,M,'Bold')
 if i==0:
  for dy in [0,36,72]:p.wave(x+25,280+dy,280,28,P)
 elif i==1:
  p.rect(x+82,280,175,85,P);p.line(x+100,307,x+234,307,T,2);p.line(x+100,337,x+217,337,G,2)
 else:
  p.rect(x+103,269,132,112,None,T,2);p.path(['M',x+139,269,'C',x+139,228,x+198,228,x+198,269],None,T,2);p.logo(x+129,302,81,part='compact')
 p.para(title,x,473,338,27,35,font='Bold');p.para(copy,x,570,338,21,31)
p.para('Show real garments, staff and facilities when available. Keep fabric colours accurate. Avoid excessive foam, dramatic splashes and unsupported environmental cues.',52,686,1096,18,26);p.end()
#13
p=make(c,13,'Consistency across touchpoints','Examples from the existing Pezvo vendor kit.')
p.img(R/'assets/01-exterior-fascia-3000x900.png',52,187,1096,332)
p.img(R/'assets/05-visiting-card-front-90x50.png',52,555,247,145)
p.img(R/'assets/24-uniform-placement-proof-a3.png',327,535,410,187)
p.img(R/'assets/25-packaging-placement-proof-a3.png',773,535,375,187)
p.txt('SIGNAGE / CARDS / UNIFORMS / PACKAGING',52,736,12,M,'Bold');p.end()
#14
p=make(c,14,'Keep the identity consistent','A practical check before releasing a new design or message.')
checks_copy=[('NAME & MARK','Use Pezvo in prose and the supplied PEZVO logo in artwork. Keep the water accent.'),('MESSAGE','Lead with one idea and one next step. Preserve the primary tagline and promise.'),('DESIGN','Use the colour roles, supplied fonts, clear space and restrained flow motif.'),('CLAIMS','Confirm prices, timing, offers and service status before publishing. Do not infer environmental claims from the water symbol.'),('PRODUCTION','Use the original for reference and scalable logo adaptations for large output. Confirm vendor profiles, materials and final proof.')]
for i,(title,body) in enumerate(checks_copy):
 y=223+i*88;p.txt(title,52,y,14,G,'Bold');p.para(body,274,y,874,21,30)
p.para('This identity guide complements the detailed vendor kit. Editable SVG pages, brand copy, design tokens and font licences are included in this identity package.',52,685,1096,18,27);p.end();c.save()
# Standalone visual identity board: exact approved logo as the main image.
bc=canvas.Canvas(str(R/'output/pdf/PEZVO-Visual-Identity-Board.pdf'),pagesize=(1200,1000),pageCompression=1);bc.setTitle('PEZVO Visual Identity Board');bc.setAuthor('PEZVO')
p=Page(bc,'PEZVO-Visual-Identity-Board',1200,1000)
p.txt('PEZVO / VISUAL IDENTITY',48,43,14,M,'Bold');p.txt('01 NOVEMBER 2026',1152,43,12,M,anchor='end')
p.img(R/'assets/pezvo-approved-original.png',25,68,795,305)
p.rect(867,76,285,294,T);p.logo(977,112,64,part='symbol');p.txt('Professional care.',891,245,23,W,'Bold');p.txt('Everyday ease.',891,282,23,W,'Bold');p.txt('BRAND ESSENCE',891,335,12,G,'Bold')
colors=[('DEEP TEAL',T),('FRESH AQUA',A),('CHAMPAGNE GOLD',G),('WARM IVORY',I),('WHITE',W),('SLATE TEAL',M)]
for i,(name,col) in enumerate(colors):
 x=48+i*187;p.rect(x,413,169,78,col,stroke=P if col in (I,W) else None);p.txt(name,x,516,11,T,'Bold');p.txt(col,x,540,17,T,'Bold')
p.line(48,577,1152,577,P)
p.txt('TYPE / RUBIK',48,615,12,M,'Bold');p.txt('Care for what',48,671,42,T,'Bold');p.txt('you wear.',48,718,42,T,'Bold');p.txt('Aa Bb Cc 0123456789',48,760,22,T)
p.txt('ACCENT / DEJAVU SERIF ITALIC',48,812,12,M,'Bold');p.txt('Care, carried home.',48,854,30,T,'Serif')
p.rect(594,602,558,281,T);p.txt('FLOW / AQUIA + GOLD'.replace('AQUIA','AQUA'),622,644,12,W,'Bold');p.wave(571,721,605,122)
p.line(48,925,1152,925,G,1.2);p.txt('PROFESSIONAL CARE.  PREMIUM QUALITY.  EVERYDAY CONVENIENCE.',48,960,15,T,'Bold')
p.end();bc.save()
tokens={'name':'Pezvo','wordmark':'PEZVO','tagline':'Freshness, Delivered.','descriptor':'Premium Laundry & Dry Cleaning','promise':'Professional Care. Premium Quality. Everyday Convenience.','essence':'Professional care. Everyday ease.','version':'2026-11-01','colors':{'deep_teal':{'hex':T,'role':'anchor, primary text, dark ground'},'fresh_aqua':{'hex':A,'role':'flow and freshness accents'},'champagne_gold':{'hex':G,'role':'signature and fine details'},'warm_ivory':{'hex':I,'role':'main light background'},'white':{'hex':W,'role':'surface and reverse'},'slate_teal':{'hex':M,'role':'secondary labels'}},'typography':{'primary':'Rubik','weights':['Regular','Bold'],'accent':'DejaVu Serif Italic'},'logo_minimum_suggested':{'full_print_mm':90,'full_screen_px':400,'compact_print_mm':30,'compact_screen_px':160},'clear_space':'1/4 of main letter height around complete mark','voice':['calm','clear','confident','considerate'],'status':'Guidance proposed from supplied brief; original logo and tagline retained.'}
(R/'editable/brand-tokens.json').write_text(json.dumps(tokens,indent=2)+'\n')
(R/'editable/brand-tokens.css').write_text(':root {\n  --pezvo-teal: '+T+';\n  --pezvo-aqua: '+A+';\n  --pezvo-gold: '+G+';\n  --pezvo-ivory: '+I+';\n  --pezvo-white: '+W+';\n  --pezvo-slate: '+M+';\n  --pezvo-font: "Rubik", sans-serif;\n  --pezvo-font-accent: "DejaVu Serif", serif;\n}\n')
(R/'source/layout-checks.json').write_text(json.dumps({'warnings':checks,'identity_pages':14,'board_pages':1},indent=2))
print('Created 14-page identity guide, one-page board, editable SVG pages, copy and tokens.')
for issue in checks:print(issue)
