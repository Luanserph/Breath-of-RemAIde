# Draws port/src/qol/timed_art.png (python3, cairocffi, numpy, Pillow; Almendra Bold, SIL OFL, from Fontsource).
import cairocffi as c, math, numpy as np, glob
from PIL import Image, ImageFont, ImageDraw, ImageFilter, ImageChops
W,H=2176,712; T=224
S=c.ImageSurface(c.FORMAT_ARGB32,W,H); g=c.Context(S)
def lin(x0,y0,x1,y1,st):
    p=c.LinearGradient(x0,y0,x1,y1)
    for k,(r,gg,b) in st: p.add_color_stop_rgb(k,r/255,gg/255,b/255)
    return p
OURO=[(0,(255,240,186)),(.35,(226,176,92)),(.6,(150,98,44)),(.8,(214,160,80)),(1,(110,66,30))]
def rr(x,y,w,h,r):
    g.new_sub_path(); g.arc(x+w-r,y+r,r,-math.pi/2,0); g.arc(x+w-r,y+h-r,r,0,math.pi/2); g.arc(x+r,y+h-r,r,math.pi/2,math.pi); g.arc(x+r,y+r,r,math.pi,1.5*math.pi); g.close_path()
def caixa(x0,y0,qual):
    g.save(); g.translate(x0,y0)
    # sombra
    for i in range(10): rr(18-i,22-i,188+2*i,188+2*i,16+i); g.set_source_rgba(.05,.02,.02,.05); g.fill()
    rr(18,18,188,188,14); g.set_source_rgb(.10,.05,.04); g.fill()
    rr(21,21,182,182,12); g.set_source(lin(21,21,203,203,OURO)); g.fill()
    rr(31,31,162,162,8); g.set_source_rgb(.16,.08,.05); g.fill()
    rr(34,34,156,156,6); g.set_source(lin(34,34,60,190,[(0,(214,190,140)),(.5,(190,160,108)),(1,(148,116,72))])); g.fill()
    # pergaminho manchado
    rng=np.random.default_rng(3)
    g.save(); rr(34,34,156,156,6); g.clip()
    for _ in range(420):
        x,y,r=rng.uniform(34,190),rng.uniform(34,190),rng.uniform(2,15); g.arc(x,y,r,0,7); g.set_source_rgba(*((.42,.28,.14) if rng.random()<.6 else (.95,.86,.66)),.035); g.fill()
    q=c.RadialGradient(112,112,50,112,112,118); q.add_color_stop_rgba(0,.2,.09,.03,0); q.add_color_stop_rgba(1,.2,.09,.03,.62); g.set_source(q); g.paint(); g.restore()
    rr(40,40,144,144,4); g.set_source_rgba(.32,.18,.09,.75); g.set_line_width(2); g.stroke()
    # rebites em losango no meio de cada lado
    for a in range(4):
        g.save(); g.translate(112,112); g.rotate(a*math.pi/2); g.translate(0,-86)
        g.move_to(0,-13); g.line_to(15,0); g.line_to(0,13); g.line_to(-15,0); g.close_path(); g.set_source_rgb(.10,.05,.04); g.fill()
        g.move_to(0,-9); g.line_to(11,0); g.line_to(0,9); g.line_to(-11,0); g.close_path(); g.set_source(lin(-8,-8,8,8,[(0,(255,236,180)),(.5,(206,60,34)),(1,(96,20,16))])); g.fill(); g.restore()
    g.translate(112,112)
    (espada if qual=='espada' else escudo)()
    g.restore()
def contorno(cor,l=7):
    g.set_source_rgb(.13,.06,.05); g.set_line_width(l); g.set_line_join(c.LINE_JOIN_ROUND); g.stroke_preserve(); g.set_source(cor); g.fill()
def espada():
    g.rotate(math.pi/4)
    g.move_to(0,-74); g.line_to(11,-58); g.line_to(9,24); g.line_to(-9,24); g.line_to(-11,-58); g.close_path(); contorno(lin(-11,0,11,0,[(0,(250,252,255)),(.48,(196,208,222)),(.52,(120,134,158)),(1,(172,186,206))]))
    g.rectangle(-5,32,10,26); contorno(lin(0,32,0,58,[(0,(150,44,30)),(1,(84,20,20))]))
    g.move_to(-32,20); g.curve_to(-22,30,-12,24,0,24); g.curve_to(12,24,22,30,32,20); g.curve_to(30,38,12,36,0,36); g.curve_to(-12,36,-30,38,-32,20); g.close_path(); contorno(lin(-30,20,30,38,OURO))
    g.arc(0,64,8,0,7); contorno(lin(-8,56,8,72,OURO))
def escudo():
    def f(k):
        g.move_to(0,-62*k); g.curve_to(18*k,-50*k,36*k,-48*k,52*k,-48*k); g.curve_to(54*k,4*k,36*k,44*k,0,66*k); g.curve_to(-36*k,44*k,-54*k,4*k,-52*k,-48*k); g.curve_to(-36*k,-48*k,-18*k,-50*k,0,-62*k); g.close_path()
    f(1); contorno(lin(-50,-60,50,60,OURO)); f(.80); g.set_source_rgb(.13,.06,.05); g.fill()
    f(.75); g.set_source(lin(-40,-40,40,50,[(0,(120,150,178)),(.5,(64,88,120)),(1,(30,40,66))])); g.fill()
    # brasa
    g.move_to(2,-34); g.curve_to(6,-16,26,-6,20,16); g.curve_to(16,34,-14,36,-20,16); g.curve_to(-24,2,-12,-4,-10,-16); g.curve_to(-4,-8,-2,-4,0,-6); g.curve_to(4,-14,-2,-24,2,-34); g.close_path(); contorno(lin(0,-34,0,30,[(0,(255,238,170)),(.5,(246,160,60)),(1,(206,64,30))]),5)
caixa(0,0,'espada'); caixa(T,0,'escudo')
# canto (o de cima, a esquerda), ponta em 456,8
def canto(x,y,L=92,e=17):
    g.save(); g.translate(x,y)
    def f():
        g.move_to(0,0); g.line_to(L,0); g.line_to(L-e,e); g.line_to(e+12,e); g.curve_to(e+4,e,e,e+4,e,e+12); g.line_to(e,L-e); g.line_to(0,L); g.close_path()
    f(); g.set_source_rgb(.10,.05,.04); g.set_line_width(7); g.set_line_join(c.LINE_JOIN_ROUND); g.stroke_preserve()
    # em claro: a cor vem do jogo
    g.set_source(lin(0,0,46,46,[(0,(255,255,255)),(.5,(214,206,196)),(1,(150,138,126))])); g.fill()
    g.arc(e+15,e+15,8,0,7); g.set_source_rgb(.10,.05,.04); g.set_line_width(5); g.stroke_preserve(); g.set_source_rgb(1,1,1); g.fill()
    g.restore()
canto(456,8)
# brilho e raio
q=c.RadialGradient(640,64,0,640,64,63)
for i in range(17): k=i/16; a=1-k; q.add_color_stop_rgba(k,1,1,1,a*a*(3-2*a))
g.set_source(q); g.rectangle(576,0,128,128); g.fill()
for y in range(128):
    k=1-y/127; w=2+22*(1-k)*k*2+3; q=c.LinearGradient(736-w,0,736+w,0); a=(1-y/127)**1.5
    q.add_color_stop_rgba(0,1,1,1,0); q.add_color_stop_rgba(.5,1,1,1,a); q.add_color_stop_rgba(1,1,1,1,0); g.set_source(q); g.rectangle(704,y,64,1.0); g.fill()
b=np.frombuffer(S.get_data(),'u1').reshape(H,W,4).astype(np.float32)[...,[2,1,0,3]].copy(); a=b[...,3:]; b[...,:3]=np.where(a>0,b[...,:3]*255/np.maximum(a,1),255)
A=Image.fromarray(b.clip(0,255).astype(np.uint8),'RGBA')
F=glob.glob('fonts/**/almendra*latin-700-normal.*tf',recursive=True)[0]; Z=112; f=ImageFont.truetype(F,Z)
L='PerfitocBmGdEuMs!'; CW,CH,B=128,156,112; adv=[]
MET=[[(0,(255,250,214)),(.42,(255,206,92)),(.5,(236,140,40)),(.62,(255,196,84)),(1,(190,70,24))],[(0,(255,255,255)),(.42,(206,224,240)),(.5,(136,164,196)),(.62,(220,234,246)),(1,(96,120,160))],[(0,(206,190,184)),(.45,(150,122,118)),(.55,(112,78,78)),(1,(66,40,46))]]
for r,m in enumerate(MET):
    pal=np.array([[np.interp(y/ (B+4-30),[k for k,_ in m],[v[i] for _,v in m]) for i in range(3)] for y in np.arange(CH)-30])
    for i,ch in enumerate(L):
        M=Image.new('L',(CW,CH),0); ImageDraw.Draw(M).text((14,B),ch,255,f,anchor='ls')
        if r==0: adv.append(f.getlength(ch))
        out=M.filter(ImageFilter.MaxFilter(9)).filter(ImageFilter.GaussianBlur(1.1)); sh=ImageChops.offset(out,3,5).filter(ImageFilter.GaussianBlur(2.5))
        m_=np.asarray(M,np.float32)/255; o_=np.asarray(out,np.float32)/255; s_=np.asarray(sh,np.float32)/255*.6
        # chanfro: luz de cima
        d=np.asarray(M.filter(ImageFilter.GaussianBlur(2)),np.float32)/255; e=np.clip((np.roll(d,-2,0)-np.roll(d,2,0))*.9,-.5,.5)
        cor=np.clip(np.repeat(pal[:,None,:],CW,1)+e[...,None]*150,0,255); ink=np.array([44,18,16]) if r!=1 else np.array([22,26,48])
        al=np.maximum(o_,s_); rgb=ink[None,None]*(1-m_[...,None])+cor*m_[...,None]
        A.paste(Image.fromarray(np.dstack([rgb,al*255]).clip(0,255).astype(np.uint8),'RGBA'),(i*CW,232+r*158))
A.save('port/src/qol/timed_art.png'); print('L',L,[round(x,1) for x in adv],F)
