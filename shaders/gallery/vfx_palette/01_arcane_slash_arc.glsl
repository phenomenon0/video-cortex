#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 01_arcane_slash_arc.glsl
// Sweeping 3D crescent arcane sword-slash ribbon above a dark wet tiled
// obsidian arena floor.
// Unified Arcane Palette:
//   Obsidian floor : vec3(0.03, 0.05, 0.12)
//   Deep cobalt    : vec3(0.08, 0.32, 0.98)
//   Luminous cyan  : vec3(0.10, 0.85, 1.00)
//   Warm gold      : vec3(1.00, 0.68, 0.18)
//   White-gold core: vec3(1.00, 0.96, 0.86)
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const vec3 COL_OBSIDIAN = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT   = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN     = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD     = vec3(1.00, 0.68, 0.18);
const vec3 COL_CORE     = vec3(1.00, 0.96, 0.86);

// Smooth 3-second loop phase in [0, 1)
float loopPhase() {
    return fract(uTime / 3.0);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.8, 0.6, -0.6, 0.8);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}
vec3 acesToneMap(vec3 x) {
    // Controlled soft-shoulder rolloff before ACES to prevent >1% clipping
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
// Hoskins hash and Narkowicz filmic fit retained from the original study.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx_palette-lib-01-arcane-slash-arc
const vec3 gold=vec3(1.,.39,.052), ice=vec3(.08,.78,1.8), blue=vec3(.018,.122,1.);
const vec3 normal=vec3(.235,1.,.11);
const float height=.73;
float opacity=0.;
float phase, start, expansion, span;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float line(float x,float w,float px){
    return bell(x/max(w,px))*min(1.,w/px);
}
float angle(vec2 p){return atan(p.y,p.x+1e-7);}
float radius(float a){return 1.39-.051*a-.13*bell(a/.28);}

// Distance along the sweep, signed transverse distance.
// The polar cut is in the empty sector ahead of the point.
vec2 local(vec2 p){
    float a=mod(angle(p)-start+.72,TAU)-.72;
    return vec2(a,length(p)-radius(a));
}

vec3 slash(vec2 p,float px,bool mirror){
    vec2 q=local(p);
    float a=q.x, d=q.y, t=a/span;
    if(a<-.48 || a>span+.15 || abs(d)>.84) return vec3(0);
    float fade=1.-smoothstep(.52,1.,t);
    float wake=smoothstep(.55,2.8,a);
    float lead=smoothstep(0.,.105,a);
    float width=(.001+.118*smoothstep(-.04,.62,a))*(1.-.68*wake)*expansion;
    float bend=.068*bell((a-.38)/.29);
    d+=bend;
    float y=d/width;
    float edge=abs(y);
    float hot=1.-smoothstep(.59,.78,a);
    vec3 pigment=mix(mix(ice,blue,smoothstep(.72,2.7,a)),gold,hot);
    float flux=fade*lead;
    float aura=bell(d/(.15+.17*wake))*.23+bell(d/.49)*.039;
    vec3 c=pigment*aura*smoothstep(-.19,.39,a)*fade;
    // Shear the plasma in the direction of travel. The two flow maps
    // hand off at zero weight, keeping the curl continuous at reset.
    float s=fract(phase/TAU), b=fract(s+.5);
    vec2 uv=vec2(a*2.9,d*12.);
    float w=sq(sin(PI*s));
    vec2 u=uv-vec2(6.*s,0.),v=uv+vec2(17.-6.*b,3.);
    float f=mix(fbm2(v),fbm2(u),w)-.47;
    float g=mix(fbm2(v*vec2(1.1,3.)+f*3.),fbm2(u*vec2(1.1,3.)+f*3.),w);
    float smoke=smoothstep(.25,.77,g)*bell((d+f*.4)/(.10+.25*wake));
    c+=pigment*smoke*flux*(.145+.91*wake)*smoothstep(.07,.58,a);
    float contour=d+f*wake*.23;
    float mass=1.-smoothstep(width-px,width+px,abs(contour));
    float face=.064+.37*min(edge,1.)+.15*g;
    float body=mass*flux*(1.-smoothstep(.95,2.65,a));
    c+=pigment*body*face;
    c+=mix(ice,COL_CORE,hot)*body*(.048+.57*bell((y-.68)*5.));
    c+=mix(ice,COL_CORE,hot)*flux*(line(contour-width,.010,px)*2.8+
        line(contour+width,.004,px)*1.8+line(contour+.19*width,.005,px)*.9);
    // Split the tail into independently curling, tapering threads.
    for(int i=0;i<15;i++){
        float j=float(i), seed=hash11(j+7.);
        float h=sin(a*(2.+seed*3.)-phase*2.+j*4.);
        float off=(seed-.5)*(.37+.39*wake)+(.026+.093*wake)*h;
        float dist=d-off*smoothstep(.0,.96,a)+f*(.016+.19*wake);
        float strength=sq(.5+.5*cos(a*(3.+seed*5.)-phase*3.+j))*flux;
        float strand=line(dist,.002+seed*.004,px)+.18*bell(dist/.024);
        c+=mix(pigment,ice,.28*(1.-hot))*strand*strength*(.31+.68*wake)*smoothstep(.03,.29,a);
    }
    // Gilded seal, paired swept wings and inset lozenge.
    vec2 k=vec2((a-.68)*1.35,d);
    float R=abs(k.y);
    float wing=abs(k.x-.30*k.y+1.25*k.y*R)+.22*R-.065;
    float gem=abs(k.x)+.66*R;
    float relief=min(wing,gem-.099);
    float shiny=.041+2.32*bell((relief+.008)/.006)+.7*bell((k.x+.032)/.02);
    vec3 metal=gold*shiny*(.58+.42*sin(82.*k.y+phase))+COL_CORE*.42*line(relief,.003,px);
    metal=mix(metal,blue*.17+ice*(.073+2.8*bell(gem/.021)+.48*step(.0,k.x)*step(.0,k.y)),1.-smoothstep(.046-px,.046+px,gem));
    float seal=1.-smoothstep(-px,px,relief);
    float rim=line(gem-.060,.003,px);
    metal+=gold*rim*(.44+.36*sin(phase+44.*k.y));
    metal*=1.-.77*line(gem-.052,.004,px);
    metal+=COL_CORE*.56*line(wing+.014,.0018,px)*smoothstep(.105,.16,R);
    c=mix(c,metal,seal);
    if(!mirror) opacity=max(seal,body*.81);
    c+=gold*.094*bell(length(k)/.17);
    c*=1.-smoothstep(.54,.83,abs(q.y));
    if(uLightMode==1) return vec3(.17*seal+.24*body+.15*flux*bell(contour/.08)+.09*min(c.g,2.));
    if(mirror) return c/(1.+.39*c);
    // Seal fragments, carried out of the wake in staggered cohorts.
    for(int i=0;i<9;i++){
        float j=float(i), z=fract(phase/TAU+j*.618);
        float age=.31+z*3.1;
        vec2 m=vec2((a-age)*1.28,(q.y-(.27+.16*z)*((i%2==0)?1.:-1.)));
        m=rot2(.35*sin(phase+j))*m;
        float diamond=abs(m.x)+abs(m.y)*.64;
        float stroke=abs(diamond-.035);
        if(i%3==1) stroke=min(abs(length(m)-.029),max(abs(m.x),abs(m.y)-.061));
        else stroke=min(stroke,max(abs(m.y),abs(m.x)-.054));
        float rune=line(stroke,.0036,px)+.18*bell(length(m)/.047);
        c+=(gold+COL_CORE*.31)*rune*(1.-seal)*sq(sin(PI*z))*1.6;
    }
    for(int i=0;i<104;i++){
        float j=float(i);
        float z=fract(phase/TAU*2.+hash11(j+1.));
        float h=hash11(j+147.);
        float age=.08+hash11(j+1024.)*2.51+z*.88;
        vec2 m=vec2(a-age,q.y-(h-.5)*(.18+1.02*z));
        float r=.002+.006*hash11(j+371.);
        float spark=line(m.y,r,px)*bell(m.x/(.005+.013*h))+.061*bell(length(m)/.022);
        c+=mix(gold,ice,step(1.7,age)*step(.4,h))*spark*(1.-seal)*sq(sin(PI*z))*expansion*2.3;
    }
    return c;
}

vec3 stage(vec3 ro,vec3 ray,float px){
    float dist=-ro.y/min(-.001,ray.y);
    vec3 floorP=ro+ray*dist;
    vec2 p=floorP.xz;
    vec2 tile=rot2(.54)*p/.93;
    vec2 seam=abs(fract(tile+.5)-.5);
    float e=min(seam.x,seam.y);
    float grit=fbm2(p*58.);
    float puddle=smoothstep(.37,.58,fbm2(p*2.)+.23*(grit-.5));
    float aa=clamp(dist*dist/(uResolution.y*ro.y*2.),.002,.036);
    float lip=1.-min(1.,.008/aa)*bell(e/max(.008,aa));
    float rough=(1.-puddle*.86);
    vec2 ripple=vec2(grit-.47,fbm2(p*48.+8.)-.47)*rough;
    vec3 refl=reflect(ray,normalize(vec3(.24*ripple.x,1.,.24*ripple.y)));
    float hit=(height-dot(normal,floorP))/max(.015,dot(normal,refl));
    vec3 mirror=hit>0.?slash(p+hit*refl.xz,px+.018*rough,true):vec3(0);
    vec2 k=local(p);
    float spill=bell(k.y/.52)*smoothstep(-.37,.4,k.x)*(1.-smoothstep(1.4,span,k.x));
    vec3 key=mix(gold,blue,smoothstep(.36,1.26,k.x));
    float bevel=line(e-.014,.005,aa);
    float glint=bevel*(.07+grit*grit*2.);
    float fill=.139+.12*hash21(floor(tile))+.24*grit;
    if(uLightMode==2) fill+=.55*bell((p.x-2.)/1.3);
    if(uLightMode==3) fill+=.94*bell(p.x/1.5)*smoothstep(-.8,2.,-p.y);
    vec3 c=COL_OBSIDIAN*fill+key*spill*(.021+.067*grit);
    c+=mirror*(.035+.132*puddle)*(.5+grit);
    c*=.29+.71*lip+glint;
    return mix(COL_OBSIDIAN*.24,c,exp(-.019*dot(p,p)));
}
void main(){
    phase=TAU*(loopPhase()-.4);
    start=-.22-phase-.42*sin(phase);
    span=4.06+.54*cos(phase-.55);
    expansion=1.+.32*clamp(uOpen,0.,1.);
    vec3 ro=vec3(0,3.3,4.6), target=vec3(0,.51,0);
    float lens=1.60;
    if(uCamMode==1){
        vec2 m=radius(.68)*vec2(cos(start+.68),sin(start+.68));
        target=vec3(m.x,height-dot(normal.xz,m),m.y);
        lens=1.74; ro=target+vec3(.25,1.38,1.63);
    }
    vec3 front=normalize(target-ro),right=normalize(cross(front,vec3(0,1,0)));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 ray=normalize(lens*front+uv.x*right+uv.y*cross(right,front));
    float hit=(height-dot(normal,ro))/min(-.001,dot(normal,ray));
    vec3 pos=ro+ray*hit;
    float px=hit/(lens*uResolution.y);
    vec3 arc=slash(pos.xz,px,false);
    vec3 floorColor=stage(ro,ray,px);
    vec3 c=floorColor*(1.-opacity)*exp(-1.8*max(arc.b,arc.r))+arc;
    c=acesToneMap(c*(1.-.46*dot(uv,uv)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(max(c,vec3(0)),vec3(1./2.2)),1.);
}
