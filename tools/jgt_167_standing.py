from PIL import Image, ImageDraw, ImageFont
from pathlib import Path
import json
root=Path.cwd()
out=root/'docs/img/jgt-167'
colors={'edge':'#151823','hair':'#20232d','hair_mid':'#303543','hair_light':'#454c5b','skin_edge':'#a96851','skin_shadow':'#c8896a','skin':'#e5a780','skin_light':'#f3bf96','shirt_edge':'#171a23','shirt_shadow':'#242832','shirt':'#303541','shirt_light':'#424956','pants_edge':'#1c202b','pants_shadow':'#303744','pants':'#3c4553','pants_light':'#525d6b','boot_edge':'#171c25','boot_shadow':'#28313b','boot':'#35434f','boot_light':'#4b5965','eye':'#161924'}

def sprite(direction):
 im=Image.new('RGBA',(64,64)); d=ImageDraw.Draw(im)
 def poly(points,c): d.polygon(points,fill=colors[c])
 def line(points,c,w=1): d.line(points,fill=colors[c],width=w)
 def rect(box,c): d.rectangle(box,fill=colors[c])
 if direction in ('south','north'):
  if direction=='south':
   poly([(25,35),(39,35),(40,42),(39,48),(39,53),(34,53),(32,40),(30,53),(25,53),(24,46),(24,40)],'pants_edge')
   poly([(26,37),(32,37),(31,47),(30,52),(26,52),(25,44)],'pants')
   poly([(33,37),(38,37),(39,45),(38,52),(34,52),(32,40)],'pants_shadow')
   line([(26,43),(29,43)],'pants_light'); line([(35,45),(38,45)],'pants')
   poly([(25,51),(30,51),(30,56),(29,59),(22,59),(22,57),(25,55)],'boot_edge')
   poly([(34,51),(39,51),(39,55),(42,57),(42,59),(34,59),(33,57)],'boot_edge')
   poly([(26,52),(29,52),(29,56),(27,57),(23,57),(25,55)],'boot')
   poly([(35,52),(38,52),(38,56),(40,57),(35,57)],'boot_shadow')
   line([(25,52),(28,52)],'boot_light')
   poly([(24,25),(21,26),(19,29),(19,35),(21,36),(22,40),(24,40),(25,37),(25,31)],'shirt_edge')
   poly([(39,25),(42,27),(44,29),(44,35),(42,36),(42,39),(40,40),(38,37),(38,31)],'shirt_edge')
   poly([(20,34),(23,34),(24,38),(23,40),(21,39),(20,37)],'skin_shadow')
   poly([(20,35),(22,35),(22,38),(21,38)],'skin_light')
   poly([(40,34),(43,34),(42,38),(41,40),(39,38)],'skin_shadow')
   rect((40,35,41,38),'skin')
   poly([(25,24),(29,23),(35,23),(39,25),(41,28),(40,33),(38,36),(38,38),(25,38),(25,36),(23,32),(23,28)],'shirt_edge')
   poly([(26,25),(29,24),(34,24),(38,25),(39,28),(38,33),(37,36),(26,36),(25,32),(24,28)],'shirt')
   poly([(26,25),(29,24),(29,26),(27,27),(26,33),(25,32),(24,28)],'shirt_light')
   line([(27,35),(36,35)],'shirt_shadow');line([(21,29),(22,28),(23,29)],'shirt')
  else:
   poly([(25,36),(38,36),(39,41),(40,47),(38,53),(34,53),(32,42),(31,40),(30,53),(25,53),(24,46),(24,41)],'pants_edge')
   poly([(26,38),(31,38),(31,43),(29,52),(26,52),(25,46)],'pants_shadow')
   poly([(33,38),(37,38),(38,44),(38,51),(35,52),(33,44)],'pants')
   line([(26,45),(29,46)],'pants'); line([(35,43),(38,44)],'pants_light')
   poly([(25,51),(30,51),(30,56),(29,59),(23,59),(22,58),(23,56),(25,55)],'boot_edge')
   poly([(34,51),(39,51),(39,55),(41,57),(41,59),(34,59),(33,57)],'boot_edge')
   poly([(26,52),(29,52),(29,56),(28,57),(24,57),(25,55)],'boot_shadow')
   poly([(35,52),(38,52),(38,56),(40,57),(35,57)],'boot')
   line([(35,52),(38,52)],'boot_light')
   poly([(24,25),(21,26),(19,29),(19,34),(20,36),(21,39),(23,40),(25,38),(25,31)],'shirt_edge')
   poly([(39,25),(42,26),(44,29),(44,34),(43,36),(42,39),(40,40),(38,38),(38,31)],'shirt_edge')
   poly([(20,34),(23,34),(23,37),(24,39),(22,40),(20,38)],'skin_shadow')
   poly([(20,35),(22,35),(22,37),(21,38),(20,37)],'skin_light')
   poly([(40,34),(43,34),(43,37),(41,40),(40,39),(39,36)],'skin_shadow')
   rect((40,35,41,37),'skin')
   poly([(25,24),(29,23),(35,23),(39,25),(41,28),(40,32),(39,35),(38,38),(26,38),(25,35),(23,32),(23,28)],'shirt_edge')
   poly([(26,25),(29,24),(35,24),(38,25),(39,28),(38,33),(37,36),(26,36),(25,32),(24,28)],'shirt_shadow')
   poly([(26,26),(29,25),(35,25),(38,26),(38,31),(37,35),(27,35),(25,31),(25,28)],'shirt')
   line([(25,27),(28,25),(30,25)],'shirt_light')
   line([(27,34),(30,35)],'shirt_light'); line([(34,35),(37,34)],'shirt_shadow')
   line([(40,28),(42,29),(43,31)],'shirt')
  poly([(29,21),(35,21),(35,25),(33,26),(30,25),(29,24)],'skin_shadow')
  if direction=='south':
   poly([(26,12),(37,12),(39,16),(39,20),(37,22),(36,23),(28,23),(26,22),(24,20),(24,16)],'skin_edge')
   poly([(26,13),(36,13),(38,16),(38,20),(36,22),(28,22),(25,20),(25,16)],'skin')
   poly([(26,15),(29,14),(30,20),(28,21),(26,20)],'skin_light')
   line([(29,21),(35,21)],'skin_shadow')
   line([(27,17),(29,17)],'eye');line([(34,17),(36,17)],'eye')
   rect((28,18,29,18),'eye');rect((35,18,36,18),'eye')
   line([(31,20),(32,20)],'skin_shadow')
   line([(30,22),(34,22)],'skin_edge')
  else:
   poly([(25,13),(38,13),(39,18),(38,21),(36,23),(28,23),(25,21)],'hair')
   line([(28,21),(31,22),(35,21)],'hair_mid')
  poly([(24,20),(22,19),(23,16),(21,15),(24,14),(22,11),(26,12),(25,8),(29,10),(30,6),(33,10),(37,7),(37,11),(41,10),(39,13),(43,13),(40,16),(41,19),(38,20),(37,17),(35,15),(34,13),(32,16),(30,14),(28,16),(26,15),(25,19)],'edge')
  poly([(24,16),(26,14),(25,12),(29,13),(27,10),(30,12),(31,9),(33,12),(36,10),(35,13),(39,12),(37,15),(40,14),(38,17),(37,16),(35,14),(33,15),(31,13),(29,15),(27,14),(25,17)],'hair')
  line([(26,12),(30,14),(32,13)],'hair_mid');line([(34,13),(37,11)],'hair_light')
  if direction=='north':
   poly([(24,16),(27,14),(29,16),(31,14),(34,16),(37,14),(39,17),(38,22),(35,24),(29,23),(25,21)],'hair')
   line([(26,16),(29,18),(31,17)],'hair_mid');line([(33,16),(36,19)],'hair_mid')
 else:
  east=direction=='east'
  if east:
   poly([(27,35),(36,35),(37,44),(36,51),(35,54),(30,54),(29,45),(27,41)],'pants_edge')
   poly([(29,37),(35,37),(36,44),(34,52),(31,52),(30,44)],'pants')
   line([(30,44),(34,45)],'pants_light')
   poly([(30,51),(35,51),(35,55),(39,57),(39,59),(29,59),(28,57)],'boot_edge')
   poly([(30,52),(34,52),(34,56),(37,57),(30,57)],'boot')
   poly([(27,24),(34,24),(38,27),(38,35),(36,38),(28,38),(26,34),(25,28)],'shirt_edge')
   poly([(28,25),(33,25),(36,27),(37,34),(35,36),(28,36),(27,33),(26,28)],'shirt')
   poly([(27,26),(30,25),(31,27),(29,31),(27,31)],'shirt_light')
   poly([(27,28),(31,28),(32,34),(33,38),(32,40),(30,40),(28,37),(27,34)],'skin_edge')
   poly([(28,30),(30,30),(31,35),(32,38),(31,39),(29,37),(28,34)],'skin')
   line([(28,30),(28,33)],'skin_light')
   poly([(30,21),(35,21),(35,25),(33,26),(30,25)],'skin_shadow')
   poly([(26,12),(35,12),(38,15),(38,17),(40,18),(39,20),(37,20),(36,22),(32,23),(28,22),(26,20)],'skin_edge')
   poly([(27,13),(35,13),(37,16),(37,18),(39,18),(38,19),(36,20),(35,22),(31,22),(28,21),(27,19)],'skin')
   line([(34,17),(37,17)],'eye');rect((36,18,36,19),'eye');line([(36,21),(34,21)],'skin_shadow')
   poly([(26,21),(24,19),(23,16),(21,15),(24,14),(22,11),(26,12),(25,8),(29,10),(30,6),(33,10),(37,7),(37,11),(40,10),(39,13),(42,13),(39,15),(37,16),(36,14),(34,15),(32,13),(30,16),(28,15),(28,20)],'edge')
   poly([(25,16),(26,14),(25,12),(29,13),(27,10),(30,12),(31,9),(33,12),(36,10),(35,13),(39,12),(37,14),(35,14),(33,13),(31,14),(29,13),(27,16)],'hair')
   line([(26,12),(30,14),(32,13)],'hair_mid');line([(33,12),(36,10)],'hair_light')
   rect((27,18,28,19),'skin_shadow')
  else:
   poly([(27,35),(36,35),(37,41),(35,46),(35,53),(30,54),(28,48),(27,43)],'pants_edge')
   poly([(29,37),(35,37),(35,43),(33,45),(34,52),(31,52),(29,46)],'pants')
   line([(29,44),(33,44)],'pants_light')
   poly([(30,51),(35,51),(36,57),(35,59),(25,59),(25,57),(29,55)],'boot_edge')
   poly([(30,52),(34,52),(35,57),(27,57),(30,55)],'boot')
   poly([(28,24),(35,24),(38,28),(37,34),(36,38),(28,38),(26,35),(26,27)],'shirt_edge')
   poly([(29,25),(34,25),(37,28),(36,34),(35,36),(28,36),(27,34),(27,28)],'shirt')
   poly([(28,26),(31,25),(32,27),(30,31),(27,31)],'shirt_light')
   poly([(32,28),(36,29),(36,34),(35,38),(34,40),(32,40),(31,37),(32,33)],'skin_edge')
   poly([(33,30),(35,30),(35,34),(34,38),(33,39),(32,37),(33,34)],'skin')
   line([(33,30),(33,33)],'skin_light')
   poly([(29,21),(34,21),(34,25),(32,26),(29,25)],'skin_shadow')
   poly([(28,12),(37,12),(38,20),(36,22),(32,23),(28,22),(27,20),(25,20),(24,18),(26,17),(26,15)],'skin_edge')
   poly([(29,13),(36,13),(37,19),(35,21),(32,22),(29,22),(28,20),(26,19),(25,18),(27,18),(27,15)],'skin')
   line([(26,17),(29,17)],'eye');rect((27,18,27,19),'eye');line([(28,21),(30,21)],'skin_shadow')
   poly([(38,21),(40,19),(40,16),(42,15),(39,14),(41,11),(37,12),(38,8),(34,10),(33,6),(30,10),(27,7),(27,11),(24,10),(25,13),(22,13),(25,15),(27,16),(28,14),(30,15),(32,13),(34,16),(36,15),(36,20)],'edge')
   poly([(39,16),(37,14),(38,12),(34,13),(36,10),(33,12),(32,9),(30,12),(28,10),(29,13),(25,12),(27,14),(29,14),(31,13),(33,14),(35,13),(37,16)],'hair')
   line([(26,12),(29,13),(31,12)],'hair_light');line([(33,13),(36,14),(38,12)],'hair_mid')
   rect((35,18,36,19),'skin_shadow')
 return im

for direction in ['north','south','east','west']:
 sprite(direction).save(out/'standing'/f'{direction}.png')

font=ImageFont.load_default(size=14)
small=ImageFont.load_default(size=11)
big=ImageFont.load_default(size=18)
background=(38,41,49,255)
directions=['north','south','east','west']
landmarks=[('crown',13,12),('chin',28,23),('waist',42,36),('crotch',50,40),('soles',60,60)]
proof=Image.new('RGBA',(2490,716),background)
d=ImageDraw.Draw(proof)
d.text((20,12),'Standing proportions: shipped / staged',font=big,fill='white')
d.text((20,39),'Landmarks are estimates through hair and clothing. Coordinates are 64 px cell boundaries; hair spikes excluded from head.',font=font,fill='#c7cfda')
for i,direction in enumerate(directions):
 x=20+i*615
 d.text((x,69),direction.upper(),font=big,fill='white')
 for j in range(2):
  im=Image.open(root/('assets/characters/player_design/standing' if j==0 else 'docs/img/jgt-167/standing')/f'{direction}.png').convert('RGBA')
  px=x+j*300
  d.text((px,96),'SHIPPED' if j==0 else 'STAGED',font=small,fill='#d4dce6')
  proof.alpha_composite(im.resize((256,256),Image.Resampling.NEAREST),(px,120))
  for label,old,new in landmarks:
   yy=120+4*(old if j==0 else new)
   d.line((px+5,yy,px+30,yy),fill='#f0c269',width=1)
   d.text((px+5,yy-11),label,font=small,fill='#f0c269')
  d.line((px+128,120+4*60,px+134,120+4*60),fill='#ff7882',width=2)
 d.text((x,399),'64 px cell, shown at 4x',font=small,fill='#c7cfda')
d.text((20,438),'SHIPPED: crown 13, chin 28, waist 42, crotch 50, soles 60  |  47 / 15 = 3.13 heads',font=font,fill='white')
d.text((20,462),'STAGED: crown 12, chin 23, waist 36, crotch 40, soles 60  |  48 / 11 = 4.36 heads',font=font,fill='white')
d.text((20,486),'Head 15 -> 11 px (-26.7%); chin to waist 14 -> 13 px (-7.1%); chin to crotch 22 -> 17 px (-22.7%).',font=font,fill='#c7cfda')
d.text((20,510),'Legs 10 -> 20 px; leg share 10/47 = 21.3% -> 20/48 = 41.7% (+95.8% relative).',font=font,fill='#c7cfda')
d.text((20,545),'Targets: head -10 to -15%, torso +10%, relative legs +15 to +20%. All depart from target;',font=font,fill='#f0c269')
d.text((20,569),'the approved 4-4.5-head ratio and unchanged ground anchor take priority. See the notes for measurement limits.',font=font,fill='#f0c269')
proof.convert('RGB').save(out/'proportions.png')

metadata=json.loads((root/'assets/characters/player_design/locomotion/frames.json').read_text())
sword=Image.open(root/metadata['weapon']).convert('RGBA')
grip=Image.open(root/metadata['grip_mask']).convert('RGBA')
pivot=metadata['weapon_pivot']
review=Image.new('RGBA',(1100,700),background)
r=ImageDraw.Draw(review)
r.text((20,12),'Standing review: native and 3x; unchanged idle sword and grip',font=big,fill='white')
r.text((20,40),'Top: body only. Bottom: frozen sword composite. Red cross = ground anchor (32,60).',font=font,fill='#c7cfda')
for i,direction in enumerate(directions):
 x=20+i*270
 r.text((x,72),direction.upper(),font=big,fill='white')
 body=Image.open(out/'standing'/f'{direction}.png').convert('RGBA')
 pose=metadata['directions'][direction]['idle']['frames'][0]
 offset=tuple(pose['grip'][k]-pivot[k] for k in (0,1))
 composite=Image.new('RGBA',(64,64))
 for layer in pose['order']:
  if layer=='body': composite.alpha_composite(body)
  if layer=='sword': composite.alpha_composite(sword,offset)
  if layer=='grip': composite.alpha_composite(grip,offset)
 for j,im in enumerate([body,composite]):
  y=104+j*280
  review.alpha_composite(im.resize((192,192),Image.Resampling.NEAREST),(x,y))
  review.alpha_composite(im,(x+196,y+64))
  r.line((x+94,y+180,x+98,y+180),fill='#ff7882')
  r.line((x+96,y+178,x+96,y+182),fill='#ff7882')
  r.text((x,y+198),'3x / native' if j==0 else '3x / native with sword',font=small,fill='#c7cfda')
r.text((20,680),'East and west sockets miss the new profile hands; see notes before integration.',font=font,fill='#f0c269')
review.convert('RGB').save(out/'comparison.png')

palette=Image.new('RGB',(720,360),background[:3]); p=ImageDraw.Draw(palette)
p.text((20,14),'Standing body palette',font=big,fill='white')
groups=[('Hair',['edge','hair','hair_mid','hair_light']),('Skin',['skin_edge','skin_shadow','skin','skin_light']),('Shirt',['shirt_edge','shirt_shadow','shirt','shirt_light']),('Pants',['pants_edge','pants_shadow','pants','pants_light']),('Boots',['boot_edge','boot_shadow','boot','boot_light'])]
for row,(label,keys) in enumerate(groups):
 y=50+row*60;p.text((20,y+12),label,font=font,fill='white')
 for i,key in enumerate(keys):
  x=120+i*140;p.rectangle((x,y,x+40,y+35),fill=colors[key]);p.text((x+47,y+11),colors[key],font=small,fill='white')
palette.save(out/'palette.png')
