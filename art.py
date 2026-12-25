import cairocffi as c, math, os
from PIL import Image, ImageDraw
O='mac/Resources'; os.makedirs(O,exist_ok=True)
W,H,S=120,160,3
TONES=[((.97,.82,.70),(.86,.66,.53)),((.85,.65,.47),(.71,.50,.34)),((.50,.32,.23),(.37,.22,.155)),((.36,.23,.16),(.26,.16,.11))]
INK=(.13,.11,.14); HOOD=(.96,.69,.16); HOOD2=(.85,.56,.08); JEAN=(.20,.27,.45); JEAN2=(.15,.21,.37)
def new():
    s=c.ImageSurface(c.FORMAT_ARGB32,W*S,H*S); x=c.Context(s); x.scale(S,S)
    x.set_line_cap(c.LINE_CAP_ROUND); x.set_line_join(c.LINE_JOIN_ROUND); return s,x
def save(s,n): s.write_to_png(f'{O}/{n}.png')
def rr(x,a,b,w,h,r):
    x.new_sub_path()
    for cx,cy,t in((a+w-r,b+r,-90),(a+w-r,b+h-r,0),(a+r,b+h-r,90),(a+r,b+r,180)): x.arc(cx,cy,r,math.radians(t),math.radians(t+90))
    x.close_path()
def fill(x,col,line=1.8):
    x.set_source_rgb(*col); x.fill_preserve()
    if line: x.set_source_rgb(*INK); x.set_line_width(line); x.stroke()
    else: x.new_path()
def ell(x,cx,cy,a,b,col,line=1.8,rot=0):
    x.save(); x.translate(cx,cy); x.rotate(rot); x.scale(a,b); x.new_sub_path(); x.arc(0,0,1,0,2*math.pi); x.close_path(); x.restore(); fill(x,col,line)
def limb(x,p,q,w,col):
    for ww,cc in((w+3.6,INK),(w,col)):
        x.set_source_rgb(*cc); x.set_line_width(ww); x.move_to(*p); x.line_to(*q); x.stroke()
def shoe(x,cx,y,lift=0):
    rr(x,cx-7,y-8,17,8,4); fill(x,(.97,.97,.97));
TEE=(.96,.94,.87); TEE2=(.86,.83,.74); PANT=(.55,.46,.39); PANT2=(.45,.37,.31); HAIR=(.09,.07,.08); HAIR2=(.21,.17,.17)
def body(x,t,pose):
    sk,sh=TONES[t]
    d={'walk1':(8,-8),'walk2':(-8,8),'cheer':(-5,5)}.get(pose,(0,0)); up2=pose in('wave1','wave2','cheer')
    if pose=='sit':
        for hip,fx,col in((68,84,PANT2),(52,36,PANT)):
            limb(x,(hip,129),(fx,135),11.5,col); rr(x,fx-7,125,13,17,4.5); fill(x,(.97,.97,.97))
    else:
        for hip,k,col in((67,d[1],PANT2),(53,d[0],PANT)):
            up=4 if k<0 else 0
            limb(x,(hip,128),(hip+k,147-up),11.5,col); shoe(x,hip+k-1,158-up)
    if up2:
        hx,hy={'wave1':(112,74),'wave2':(103,70),'cheer':(109,70)}[pose]
        limb(x,(78,102),(99,92),7.5,sk); limb(x,(99,92),(hx,hy),7.5,sk); limb(x,(77,101),(90,96),11,TEE2)
        ell(x,hx,hy-3,5.4,5.4,sk)
        x.set_source_rgb(.93,.95,.98); x.set_line_width(2.4); x.move_to(hx-6,hy+7); x.line_to(hx+2,hy+9); x.stroke()
    else:
        hx=88-d[0]*.7
        limb(x,(78,103),(hx,122),7.5,sk); limb(x,(76,100),(78+(hx-78)*.5,111),11,TEE2)
        ell(x,hx,125,4.8,4.8,sk)
        x.set_source_rgb(.93,.95,.98); x.set_line_width(2.4); x.move_to(hx-4.2,119.5); x.line_to(hx+3.4,117.6); x.stroke()
    limb(x,(60,82),(60,96),13,sh)
    # tee: soft shoulders, straight hem
    x.move_to(48,92); x.curve_to(41,93,38,98,38,105); x.line_to(39.5,131); x.curve_to(50,135,70,135,80.5,131); x.line_to(82,105); x.curve_to(82,98,79,93,72,92)
    x.curve_to(68,98,52,98,48,92); x.close_path(); fill(x,TEE)
    x.set_source_rgb(*TEE2); x.set_line_width(1.8); x.move_to(46.5,95); x.curve_to(52,101.5,68,101.5,73.5,95); x.stroke()
    x.move_to(43,129); x.curve_to(52,132,68,132,77,129); x.stroke()
    x.set_line_width(1.6); x.move_to(70,120); x.curve_to(73,119,75,117,76,114); x.stroke()
    # near arm bent across, holding the phone
    ex,ey=35+d[0]*.35,118; px,py=58+d[0]*.35,113
    if pose=='cheer': ex,ey=21,92; px,py=15,70
    limb(x,(42,103),(ex,ey),7.5,sk)
    limb(x,(ex,ey),((px-5,py+2) if pose!='cheer' else (px-1,py+6)),7.5,sk)
    limb(x,(43,100),(42+(ex-42)*.55,110),11,TEE)
    x.save(); x.translate(px,py); x.rotate(.12)
    rr(x,-5.5,-11,12,21,3); fill(x,(.97,.97,.98),1.5)
    rr(x,-3.8,-9.3,6,6,1.6); fill(x,(.12,.12,.15),0)
    for q,r in((-2.2,-7.7),(.5,-7.7),(-2.2,-5)): ell(x,q,r,.9,.9,(.45,.5,.6),0)
    x.restore()
    ell(x,px-4.5,py+3,4.6,4.6,sk)
    for k in(0,3.6): limb(x,(px-3,py+1.5+k),(px+3.5,py+1+k),2.2,sk)
def head(x,t,m):
    sk,sh=TONES[t]; cx,cy=60,51
    x.translate(60,88); x.scale(.945,.945); x.translate(-60,-88)
    for e in(-1,1): ell(x,cx+e*33.5,cy+4,5.5,8,sk)
    x.set_source_rgb(*sh); x.set_line_width(1.6)
    x.move_to(cx+33,cy+1); x.curve_to(cx+37,cy,cx+37,cy+6,cx+34,cy+7); x.stroke()
    def face():
        x.new_path(); x.move_to(27,44); x.curve_to(27,8,93,8,93,44); x.curve_to(94,66,82,87.5,60,87.5); x.curve_to(38,87.5,26,66,27,44); x.close_path()
    face(); fill(x,sk)
    # faded sides: hair thins out towards the ear
    x.save(); face(); x.clip()
    for e in(-1,1):
        g=c.LinearGradient(0,26,0,54); g.add_color_stop_rgba(0,*HAIR,1); g.add_color_stop_rgba(.35,*HAIR,.85); g.add_color_stop_rgba(1,*HAIR,0)
        x.set_source(g); x.move_to(cx+e*36,18); x.line_to(cx+e*24,24); x.line_to(cx+e*26,36); x.line_to(cx+e*29,54); x.line_to(cx+e*36,54); x.close_path(); x.fill()
    # goatee along the chin, joined to a thin moustache
    x.set_source_rgba(*HAIR,.92); x.move_to(41,74); x.curve_to(46,81,53,82.3,60,82.3); x.curve_to(67,82.3,74,81,79,74); x.curve_to(80,90,68,92,60,92); x.curve_to(52,92,40,90,41,74); x.close_path(); x.fill()
    x.restore()
    face(); x.set_source_rgb(*INK); x.set_line_width(1.8); x.stroke()
    # curls: outlined bumps, then the filled mass, then little highlights
    B=[(28,29,7),(29,20,8),(35,12.5,8),(44,8.5,8),(53,7,8),(62,6.5,8),(71,8,8),(80,11.5,8),(87,18.5,8),(91,28,7)]
    F=[(36,27,5.5),(43,25,5.5),(51,24,5.5),(60,24,5.5),(69,24,5.5),(77,25,5.5),(84,27,5.5)]
    x.set_source_rgb(*INK)
    for a,b,r in B: x.new_sub_path(); x.arc(a,b,r+.9,0,2*math.pi); x.fill()
    x.set_source_rgb(*HAIR)
    for a,b,r in B+F: x.new_sub_path(); x.arc(a,b,r,0,2*math.pi); x.fill()
    x.move_to(28,28); x.line_to(38,10); x.line_to(82,10); x.line_to(92,28); x.close_path(); x.fill()
    x.set_source_rgb(*HAIR2); x.set_line_width(1.5)
    for a,b in((34,18),(43,12),(53,10.5),(64,10),(75,12.5),(85,19),(39,22),(49,18),(59,17.5),(69,18),(79,22)):
        x.new_sub_path(); x.arc(a,b,2.7,math.radians(170),math.radians(350)); x.stroke()
    # AirPod
    limb(x,(25.5,57),(27,63.5),2.6,(.98,.98,.98)); ell(x,26,56,3.1,2.9,(.98,.98,.98),1.3)
    ey=51; x.set_source_rgb(*INK)
    if m=='blink':
        x.set_line_width(2.6)
        for e in(-1,1): x.move_to(cx+e*14-5,ey); x.curve_to(cx+e*14-2,ey+3,cx+e*14+2,ey+3,cx+e*14+5,ey)
        x.stroke()
    else:
        a,b={'happy':(6.6,6.6),'worried':(6.5,7),'panic':(8.2,9)}[m]
        for e in(-1,1):
            ell(x,cx+e*14,ey,a,b,(1,1,1),1.4); r=2.4 if m=='panic' else 4
            ell(x,cx+e*14+(0 if m=='panic' else 1),ey+.3,r,r,(.16,.09,.07),0)
            if m!='panic': ell(x,cx+e*14+2.4,ey-1.3,1.3,1.3,(1,1,1),0)
    lift={'happy':0,'blink':0,'worried':3,'panic':4}[m]
    x.set_source_rgb(*HAIR); x.set_line_width(3.4)
    for e in(-1,1):
        x.move_to(cx+e*22,41-lift*.1+(1 if lift else 0)); x.curve_to(cx+e*17,38-lift*.3,cx+e*12,38-lift,cx+e*8,40-lift)
    x.stroke()
    x.set_source_rgb(*sh); x.set_line_width(2.4); x.move_to(55,61); x.curve_to(55,64.5,58.5,63,60,64.2); x.curve_to(61.5,63,65,64.5,65,61); x.stroke()
    # moustache
    x.set_source_rgba(*HAIR,.9); x.set_line_width(2.2); x.move_to(48.5,70); x.curve_to(51,67.3,56,66.6,59.2,67.4); x.move_to(60.8,67.4); x.curve_to(64,66.6,69,67.3,71.5,70); x.stroke()
    if m in('happy','blink'):
        def mouth(): x.move_to(50,70.5); x.curve_to(53,79.5,67,79.5,70,70.5); x.close_path()
        mouth(); fill(x,(.45,.10,.13),1.7)
        x.save(); mouth(); x.clip(); x.rectangle(49,70,22,3.6); x.set_source_rgb(1,1,1); x.fill(); x.restore()
    elif m=='worried':
        x.set_source_rgb(*INK); x.set_line_width(2.6); x.move_to(51,75); x.curve_to(54,71,57,77,60,74); x.curve_to(63,71,66,77,69,73.5); x.stroke()
    else: ell(x,60,75,6.5,5,(.45,.10,.13))
for t in range(4):
    for p in('stand','walk1','walk2','wave1','wave2','cheer','sit'): s,x=new(); body(x,t,p); save(s,f'body_{t}_{p}')
    for m in('happy','blink','worried','panic'): s,x=new(); head(x,t,m); save(s,f'head_{t}_{m}')
def drop(x,a,b,k):
    x.save(); x.translate(a,b); x.scale(k,k); x.move_to(0,-9); x.curve_to(6,-1,6,7,0,7); x.curve_to(-6,7,-6,-1,0,-9); x.close_path(); x.restore(); fill(x,(.42,.76,.98),1.4)
s,x=new(); drop(x,99,24,1); save(s,'sweat')
s,x=new(); drop(x,101,30,1); drop(x,17,32,.85); drop(x,108,50,.7)
x.set_source_rgb(.90,.18,.16); x.set_line_width(3.6)
for a,b,p,q in((44,9,40,2),(60,7,60,1.8),(76,9,80,2)): x.move_to(a,b); x.line_to(p,q)
x.stroke(); save(s,'alarm')
def note(x,a,b,k):
    x.save(); x.translate(a,b); x.scale(k,k)
    for w,cc in((5,INK),(2.4,(1,.85,.25))):
        x.set_source_rgb(*cc); x.set_line_width(w); x.move_to(3.5,0); x.line_to(3.5,-13); x.curve_to(5,-10,9,-10,9,-6); x.stroke()
        x.new_sub_path(); x.arc(0,1,3+w*.35,0,2*math.pi); x.fill()
    x.restore()
def zed(x,a,b,k):
    for w,cc in((5.5,INK),(2.6,(1,1,1))):
        x.set_source_rgb(*cc); x.set_line_width(w); x.move_to(a,b); x.line_to(a+8*k,b); x.line_to(a,b+9*k); x.line_to(a+8*k,b+9*k); x.stroke()
s,x=new(); note(x,8,40,1); note(x,106,22,.85); save(s,'notes1')
s,x=new(); note(x,6,24,.85); note(x,107,40,1); save(s,'notes2')
s,x=new(); zed(x,96,34,.7); save(s,'zzz1')
s,x=new(); zed(x,96,34,.7); zed(x,104,14,1.05); save(s,'zzz2')
def comp(t,p,m,o=None):
    i=Image.open(f'{O}/body_{t}_{p}.png').convert('RGBA'); i.alpha_composite(Image.open(f'{O}/head_{t}_{m}.png').convert('RGBA'))
    if o: i.alpha_composite(Image.open(f'{O}/{o}.png').convert('RGBA'))
    return i
L=[(2,'walk2','happy'),(2,'wave1','happy'),(2,'cheer','blink','notes1'),(2,'cheer','happy'),(2,'sit','happy'),(2,'sit','blink','zzz2')]
sheet=Image.new('RGBA',(240*len(L),340),(120,160,190,255))
for k,a in enumerate(L):
    im=comp(*a).resize((240,320),Image.LANCZOS)
    if k==3: im=im.rotate(-25,resample=Image.BICUBIC)
    sheet.alpha_composite(im.crop((0,0,240,320-(36 if a[1]=='sit' else 0))),(k*240,10+(36 if a[1]=='sit' else 0)))
sheet.convert('RGB').save('docs/preview.png')
ic=Image.new('RGBA',(1024,1024),(0,0,0,0)); d=ImageDraw.Draw(ic); d.rounded_rectangle([100,100,924,924],185,fill=(58,110,165))
h=comp(2,'stand','happy').resize((900,1200),Image.LANCZOS).crop((0,0,900,790)); m=Image.new('L',(1024,1024),0); ImageDraw.Draw(m).rounded_rectangle([100,100,924,924],185,fill=255)
l=Image.new('RGBA',(1024,1024),(0,0,0,0)); l.paste(h,(62,140),h); ic.paste(l,(0,0),Image.composite(l.split()[3],Image.new('L',(1024,1024),0),m)); ic.save(f'{O}/AppIcon.icns')
