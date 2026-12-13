"""Generates wwwroot/img/waei/phishing/opening-scene.svg: an original, static illustration (no scripts, no external
references): Riyadh skyline at blue hour seen from a modern office, with a Saudi employee (shemagh + agal + thobe) in an
over-the-shoulder view on the right. The monitor area on the left is left empty on purpose: the interactive email
client is real HTML positioned over it. Run: python3 opening_scene.py <out.svg>"""
import random, sys
rnd = random.Random(2026)
W, H = 1600, 1000
o = []
add = o.append
add(f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" preserveAspectRatio="xMidYMid slice" role="img" aria-hidden="true">')
add('''<defs>
<linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#06122a"/><stop offset=".45" stop-color="#112a55"/><stop offset=".72" stop-color="#2a4d7e"/><stop offset=".86" stop-color="#c98a5e"/><stop offset="1" stop-color="#f0b47a"/></linearGradient>
<linearGradient id="haze" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f3b27a" stop-opacity="0"/><stop offset="1" stop-color="#f3b27a" stop-opacity=".35"/></linearGradient>
<linearGradient id="tower" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#0d1c36"/><stop offset="1" stop-color="#132a4b"/></linearGradient>
<linearGradient id="towerFar" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1a3358"/><stop offset="1" stop-color="#264670"/></linearGradient>
<linearGradient id="room" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#050b18" stop-opacity="0"/><stop offset=".55" stop-color="#050b18" stop-opacity=".15"/><stop offset="1" stop-color="#040915" stop-opacity=".92"/></linearGradient>
<linearGradient id="desk" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b2433"/><stop offset=".08" stop-color="#2c3646"/><stop offset="1" stop-color="#0d121b"/></linearGradient>
<radialGradient id="glow" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#5fd0ff" stop-opacity=".55"/><stop offset="1" stop-color="#5fd0ff" stop-opacity="0"/></radialGradient>
<radialGradient id="lamp" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="#ffd8a0" stop-opacity=".9"/><stop offset="1" stop-color="#ffd8a0" stop-opacity="0"/></radialGradient>
<linearGradient id="thobe" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#f4f6fa"/><stop offset=".6" stop-color="#d9dee8"/><stop offset="1" stop-color="#aab3c3"/></linearGradient>
<linearGradient id="clothShade" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#000" stop-opacity=".35"/><stop offset=".45" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".25"/></linearGradient>
<linearGradient id="clothLight" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".18"/><stop offset=".5" stop-color="#fff" stop-opacity=".04"/><stop offset="1" stop-color="#0b1426" stop-opacity=".45"/></linearGradient>
<radialGradient id="vig" cx=".45" cy=".45" r=".75"><stop offset=".55" stop-color="#020611" stop-opacity="0"/><stop offset="1" stop-color="#020611" stop-opacity=".75"/></radialGradient>
<linearGradient id="rim" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#7fdcff" stop-opacity=".75"/><stop offset=".25" stop-color="#7fdcff" stop-opacity="0"/></linearGradient>
<pattern id="shemagh" width="28" height="28" patternUnits="userSpaceOnUse" patternTransform="rotate(-6)">
  <rect width="28" height="28" fill="#efe9e3"/>
  <rect x="0" y="0" width="14" height="14" fill="#a8323a"/><rect x="14" y="14" width="14" height="14" fill="#a8323a"/>
  <rect x="5" y="5" width="4" height="4" fill="#f4efe9"/><rect x="19" y="19" width="4" height="4" fill="#f4efe9"/>
  <path d="M14 0 L28 14 M0 14 L14 28" stroke="#b3202c" stroke-width="2" opacity=".55"/>
</pattern>
<filter id="blur6"><feGaussianBlur stdDeviation="6"/></filter>
<filter id="blur2"><feGaussianBlur stdDeviation="2"/></filter>
<filter id="blur14"><feGaussianBlur stdDeviation="14"/></filter>
</defs>''')
add(f'<rect width="{W}" height="{H}" fill="url(#sky)"/>')
# stars
for _ in range(70):
    add(f'<circle cx="{rnd.uniform(0,W):.0f}" cy="{rnd.uniform(0,300):.0f}" r="{rnd.uniform(.4,1.3):.1f}" fill="#fff" opacity="{rnd.uniform(.15,.6):.2f}"/>')
horizon = 720
# far towers
x = -20
while x < W:
    w = rnd.randint(40, 90); h = rnd.randint(60, 190)
    add(f'<rect x="{x}" y="{horizon-h}" width="{w}" height="{h+40}" fill="url(#towerFar)" opacity=".75"/>')
    x += w + rnd.randint(-10, 18)
add(f'<rect y="{horizon-120}" width="{W}" height="160" fill="url(#haze)"/>')
def windows(x, y, w, h, density=.45, col='#ffd79a'):
    out = []
    for yy in range(int(y)+10, int(y+h)-6, 13):
        for xx in range(int(x)+6, int(x+w)-6, 11):
            if rnd.random() < density:
                c = col if rnd.random() < .8 else '#bfe6ff'
                out.append(f'<rect x="{xx}" y="{yy}" width="5" height="6" fill="{c}" opacity="{rnd.uniform(.35,.95):.2f}"/>')
    return ''.join(out)
# Kingdom Centre (stylised, original drawing): tapered tower with parabolic opening and sky bridge
kx, kw, ktop = 980, 150, 170
kp = f'M{kx} {horizon+40} L{kx+18} {ktop} Q{kx+kw/2} {ktop+40} {kx+kw-18} {ktop} L{kx+kw} {horizon+40} Z'
add(f'<path d="{kp}" fill="url(#tower)"/>')
add(f'<path d="M{kx+34} {ktop+40} Q{kx+kw/2} {ktop+330} {kx+kw-34} {ktop+40} Q{kx+kw/2} {ktop+70} {kx+34} {ktop+40} Z" fill="#2a4d7e" opacity=".9"/>')
add(f'<rect x="{kx+44}" y="{ktop+150}" width="{kw-88}" height="10" rx="3" fill="#7fdcff" opacity=".9"/>')
add(f'<g opacity=".8">{windows(kx+20, ktop+360, kw-40, horizon-ktop-330, .5)}</g>')
add(f'<path d="{kp}" fill="none" stroke="#7fdcff" stroke-opacity=".35" stroke-width="2"/>')
# Al Faisaliah (stylised): tapered pyramid tower with golden sphere
fx, fw, ftop = 640, 120, 250
add(f'<path d="M{fx} {horizon+40} L{fx+fw/2} {ftop} L{fx+fw} {horizon+40} Z" fill="url(#tower)"/>')
add(f'<circle cx="{fx+fw/2}" cy="{ftop+120}" r="17" fill="#f2c46b"/><circle cx="{fx+fw/2}" cy="{ftop+120}" r="34" fill="url(#lamp)" opacity=".6"/>')
add(f'<path d="M{fx+fw/2} {ftop} L{fx+fw/2} {ftop-40}" stroke="#93a9c9" stroke-width="2"/>')
add(f'<g opacity=".7">{windows(fx+24, ftop+180, fw-48, horizon-ftop-160, .4)}</g>')
# generic mid towers
for (tx, tw, th) in [(80,110,330),(220,90,250),(330,140,290),(500,100,210),(800,120,260),(1170,110,300),(1300,150,380),(1470,120,240)]:
    add(f'<rect x="{tx}" y="{horizon-th}" width="{tw}" height="{th+40}" fill="url(#tower)"/>')
    add(f'<g>{windows(tx, horizon-th, tw, th, .38)}</g>')
    add(f'<rect x="{tx}" y="{horizon-th}" width="{tw}" height="3" fill="#7fdcff" opacity=".35"/>')
# city glow + road lights
add(f'<rect y="{horizon}" width="{W}" height="{H-horizon}" fill="#0a1426"/>')
for _ in range(220):
    add(f'<circle cx="{rnd.uniform(0,W):.0f}" cy="{rnd.uniform(horizon+8,horizon+90):.0f}" r="{rnd.uniform(.8,2.4):.1f}" fill="{rnd.choice(["#ffd79a","#ffb86b","#bfe6ff"])}" opacity="{rnd.uniform(.3,.9):.2f}"/>')
# window frame: mullions + slight reflection
for mx in [0, 400, 800, 1200, 1600]:
    add(f'<rect x="{mx-7}" y="0" width="14" height="{H}" fill="#0a111d"/><rect x="{mx-7}" y="0" width="2" height="{H}" fill="#3c5272" opacity=".6"/>')
add(f'<rect y="0" width="{W}" height="26" fill="#0a111d"/>')
add('<polygon points="420,0 560,0 300,1000 160,1000" fill="#fff" opacity=".035"/><polygon points="1180,0 1240,0 980,1000 920,1000" fill="#fff" opacity=".03"/>')
# interior darkening toward the floor
add(f'<rect width="{W}" height="{H}" fill="url(#room)"/>')
# desk
add(f'<path d="M0 860 L{W} 820 L{W} {H} L0 {H} Z" fill="url(#desk)"/>')
add(f'<path d="M0 860 L{W} 820" stroke="#5f7391" stroke-opacity=".55" stroke-width="2"/>')
# monitor glow pool on the desk (monitor itself is real HTML over the left area)
add('<ellipse cx="560" cy="860" rx="420" ry="60" fill="url(#glow)" opacity=".7" filter="url(#blur6)"/>')
add('<ellipse cx="560" cy="470" rx="560" ry="360" fill="url(#glow)" opacity=".22" filter="url(#blur14)"/>')
# desk props: coffee cup (finjan-style dallah cup) + plant at far left
add('<g transform="translate(90 790)"><ellipse cx="60" cy="74" rx="70" ry="10" fill="#000" opacity=".4"/><path d="M10 0 Q60 -14 110 0 L96 70 Q60 80 24 70 Z" fill="#20372c"/>'
    + ''.join(f'<path d="M60 0 Q{60+dx} {-60-abs(dx)} {60+dx*1.8} {-110-abs(dx)*0.6}" stroke="#2f6b4b" stroke-width="{rnd.randint(7,12)}" fill="none" stroke-linecap="round"/>' for dx in (-40,-22,-6,10,26,44))
    + '</g>')
add('<g transform="translate(1000 830)"><ellipse cx="22" cy="26" rx="34" ry="7" fill="#000" opacity=".45"/><path d="M0 0 L44 0 L38 26 Q22 32 6 26 Z" fill="#f2efe8"/><path d="M4 6 L40 6" stroke="#c8963e" stroke-width="3"/>'
    + '<path d="M14 -10 q4 -10 0 -18 M24 -10 q4 -10 0 -18" stroke="#fff" stroke-opacity=".25" stroke-width="2" fill="none"/></g>')
# ---------------- employee, over-the-shoulder (right side) ----------------
add('<g transform="translate(1010 360)">')
# thobe: broad shoulders and upper back
add('<path d="M-120 660 C-120 520 -60 440 70 405 C150 385 330 385 410 405 C540 440 600 520 600 660 Z" fill="url(#thobe)"/>')
add('<path d="M-120 660 C-120 520 -60 440 70 405 C150 385 330 385 410 405 C540 440 600 520 600 660 Z" fill="url(#clothShade)"/>')
# shoulder seam highlight
add('<path d="M-60 470 C0 430 60 412 120 405" stroke="#ffffff" stroke-opacity=".5" stroke-width="3" fill="none"/>')
# shemagh: falls from the head over the shoulders and to a point down the back
add('<path d="M120 170 C80 260 40 330 -20 420 C40 470 120 470 150 455 L240 650 L330 455 C360 470 440 470 500 420 C440 330 400 260 360 170 Z" fill="url(#shemagh)"/>')
# volume: soft side shading and fold lines
add('<path d="M120 170 C80 260 40 330 -20 420 C40 470 120 470 150 455 L240 650 L330 455 C360 470 440 470 500 420 C440 330 400 260 360 170 Z" fill="url(#clothShade)"/>')
add('<path d="M120 170 C80 260 40 330 -20 420 C40 470 120 470 150 455 L240 650 L330 455 C360 470 440 470 500 420 C440 330 400 260 360 170 Z" fill="url(#clothLight)"/>')
add('<g fill="none" stroke="#2a0509" stroke-opacity=".38" stroke-width="14" stroke-linecap="round">'
    '<path d="M170 300 C185 380 210 470 236 600"/><path d="M310 300 C295 380 270 470 244 600"/>'
    '<path d="M110 330 C80 380 40 410 10 425"/><path d="M370 330 C400 380 440 410 470 425"/></g>')
add('<g fill="none" stroke="#ffffff" stroke-opacity=".18" stroke-width="6" stroke-linecap="round">'
    '<path d="M200 320 C212 400 226 480 240 590"/><path d="M90 360 C70 390 45 410 20 420"/></g>')
# folded edge (lighter hem) along the drape
add('<path d="M-20 420 C40 470 120 470 150 455 L240 650 L330 455 C360 470 440 470 500 420" fill="none" stroke="#fbf7f2" stroke-width="7" stroke-opacity=".85"/>')
# head under the shemagh (rounded, slightly wider at the temples)
add('<path d="M118 205 C98 95 160 22 240 22 C320 22 382 95 362 205 C350 250 300 262 240 262 C180 262 130 250 118 205 Z" fill="url(#shemagh)"/>')
add('<path d="M118 205 C98 95 160 22 240 22 C320 22 382 95 362 205 C350 250 300 262 240 262 C180 262 130 250 118 205 Z" fill="url(#clothShade)"/>')
add('<path d="M150 70 C190 40 290 40 330 70" stroke="#ffffff" stroke-opacity=".22" stroke-width="10" fill="none" stroke-linecap="round"/>')
# agal: two black cords crowning the head
add('<ellipse cx="240" cy="86" rx="118" ry="27" fill="none" stroke="#0d0d12" stroke-width="13"/>')
add('<ellipse cx="240" cy="107" rx="124" ry="28" fill="none" stroke="#16161c" stroke-width="13"/>')
add('<path d="M128 92 C170 66 310 66 352 92" stroke="#7e8fae" stroke-width="2.5" fill="none" stroke-opacity=".7"/>')
# rim light from the monitor (left edge)
add('<path d="M118 205 C98 95 160 22 240 22 C196 50 150 110 148 205 Z" fill="url(#rim)"/>')
add('<path d="M-120 660 C-120 520 -60 440 70 405 C20 460 -10 560 -20 660 Z" fill="url(#rim)" opacity=".8"/>')
add('<path d="M120 170 C80 260 40 330 -20 420 C30 380 70 300 110 220 Z" fill="url(#rim)" opacity=".9"/>')
add('</g>')
# vignette
add(f'<rect width="{W}" height="{H}" fill="url(#vig)"/>')
add('</svg>')
open(sys.argv[1], 'w').write('\n'.join(o))
