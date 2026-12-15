#version 300 es
// Wood-fired stoneware jar shoulder with thick gravity-pooled vitreous
// olive-amber wood-ash glaze running down from the rim in 3D bulbous teardrops
// and rivulets over raw, dry, toasted iron-speckled clay with kiln-blush orange
// flashing and glassy meniscus halos around each bead.
// uOpen (0..1): extends glaze flow and teardrop reach further down the raw clay wall.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265;
const float TAU = 6.28318530;
const float FAR = 20.0;


float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x * x; }

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Wrap angle difference cleanly to [-PI, PI]
float angleDiff(float a, float b) {
    float d = a - b;
    return d - TAU * floor((d + PI) / TAU);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p) {
    uvec3 k = uvec3(ivec3(floor(p)));
    uint v = (k.x * 2246822519u) ^ (k.y * 3266489917u) ^ (k.z * 668265263u);
    v = (v ^ (v >> 13u)) * 2246822519u;
    return float(v >> 8u) / 16777216.0;
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.54;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.57) * p * 2.03 + vec2(11.3, -7.8);
        a *= 0.48;
    }
    return s;
}

// Fast 3x3 Voronoi returning (F1 distance, edge distance F2-F1, cell ID)
vec3 voronoiEdge(vec2 x) {
    vec2 n = floor(x);
    vec2 f = x - n;
    vec2 mg = vec2(0.0), mr = vec2(0.0);
    float md = 8.0;
    vec2 bestCell = vec2(0.0);
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = 0.14 + 0.72 * hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                mr = r;
                mg = g;
                bestCell = n + g;
            }
        }
    }
    float me = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = mg + vec2(float(i), float(j));
            vec2 o = 0.14 + 0.72 * hash22(n + g);
            vec2 r = g + o - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float e = 0.5 * (dot(r, r) - md) * inversesqrt(dr2);
                me = min(me, e);
            }
        }
    }
    return vec3(sqrt(max(md, 0.0)), me, hash12(bestCell));
}

// ---------------------------------------------------------------------------
// Quadratic blend adapted from Inigo Quilez. Filmic fit by Krzysztof Narkowicz.
// Provenance: credit.md#shader-ceramics-lib-10-ash-glaze-drip-over-raw-clay
float bell(float x){return exp(-x*x);}
float phase;
vec3 lightDir;

// Unwrapped signed run margin and pool depth. Feed widens uphill.
void run(inout vec2 f,float a,float y,float top,float center,float endY,float w){
    float dx=angleDiff(a,center)*.76;
    if(abs(dx)>.31)return;
    float bottom=endY-.197*sat(uOpen);
    float h=y-bottom;
    dx+=.008*sin(11.*y+center*13.)+.003*sin(24.*y-center*9.);
    float bulb=bell((h-w*.95)/(w*1.45));
    float neck=w*(.57+.39*bulb+.11*sin(21.*y+center*15.))+.036*bell((y-top)/.106);
    float d=length(vec2(dx,min(h-w,0.)))-neck;
    f.x=smin(f.x,d,.042);
    f.y=max(f.y,w*(.20+.38*bulb)*bell(dx/(neck*1.13))*smoothstep(-w,w,h)*(1.-smoothstep(top,top+.17,y)));
}
vec2 film(float a,float y){
    float top=.926+.052*sin(4.*a+.5)+.026*sin(9.*a-1.)+.012*sin(17.*a)+.007*cos(32.*a)-.12*sat(uOpen)+.003*sin(63.*a+.9*cos(16.*a))+.002*cos(88.*a);
    vec2 f=vec2(top-y,.0);
    run(f,a,y,top,-1.44,.57,.043);
    run(f,a,y,top,-1.02,.73,.033);
    run(f,a,y,top,-.81,.65,.045);
    run(f,a,y,top,-.52,.46,.037);
    run(f,a,y,top,-.418,.78,.017);
    run(f,a,y,top,-.119,.71,.073);
    run(f,a,y,top,.13,.395,.046);
    run(f,a,y,top,.225,.69,.019);
    run(f,a,y,top,.56,.83,.045);
    run(f,a,y,top,.74,.54,.044);
    run(f,a,y,top,1.19,.71,.039);
    run(f,a,y,top,1.55,.43,.031);
    float coat=.010+(.003*sin(11.*a+y*3.)+.002*sin(24.*a-y*4.)+.0015*cos(43.*a+sin(y*10.)))*(1.-smoothstep(1.03,1.34,y));
    f.y=smax(f.y,coat*smoothstep(top-.12,top+.05,y),.009)+.004*bell((f.x+.013)/.016);
    return f;
}
vec3 field(vec3 p){
    float r=length(p.xz),a=atan(p.x,p.z+1e-7);
    float y=p.y-.006*sin(3.*a+.7)*smoothstep(.1,1.35,p.y);
    float z=y+.008*sin(2.*a+y*5.);
    float ring=.0021*sin(43.*z+1.5*sin(16.*z))+.00076*sin(94.*z);
    float rr=r-(ring+.009*cos(2.*a)+.004*sin(5.*a+y*4.))*smoothstep(.07,.23,y);
    float body=(length(vec2(rr,(y-.637)*1.012))-.798);
    float wall=smin(body,rr-.366,.078);
    wall=smin(wall,length(vec2(rr-.37,y-1.393))-.05,.034);
    float clay=smax(wall,.127-y,.103);
    clay=smin(clay,smax(r-.444,abs(p.y-.093)-.093,.026),.026);
    float inside=smax(wall+.075,.207-y,.09);
    clay=max(clay,-inside);
    clay=smax(clay,y-1.443,.036);
    vec2 f=film(a,y);
    float glass=smax(clay-f.y,f.x,.02);
    return vec3(smin(clay,glass,.003),clay,f.x);
}
float map(vec3 p){return field(p).x;}
vec3 calcNormal(vec3 p) {
    const vec2 e = vec2(0.0012, 0.0);
    return safeNorm(vec3(
        map(p + e.xyy) - map(p - e.xyy),
        map(p + e.yxy) - map(p - e.yxy),
        map(p + e.yyx) - map(p - e.yyx)
    ));
}

float trace(vec3 ro, vec3 rd, float maxT) {
    float prev=0.,t = 0.004;
    for (int i = 0; i < 210; i++) {
        float d = map(ro + rd * t);
        if(d<0.){float lo=prev;for(int j=0;j<5;j++){float m=.5*(lo+t);if(map(ro+rd*m)<0.)t=m;else lo=m;}return t;} if(d<.00023)return t; prev=t;
        t += d * .51;
        if (t > maxT) break;
    }
    return -1.0;
}

float calcShadow(vec3 p, vec3 l) {
    float t = 0.015;
    float vis = 1.0;
    for (int i = 0; i < 38; i++) {
        float d = map(p + l * t);
        vis = min(vis, clamp(5.0 * d / max(t, 1e-4), 0.04, 1.0));
        if (vis < 0.05) break;
        t += clamp(d * 0.85, 0.012, 0.20);
        if (t > 2.6) break;
    }
    return vis;
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float s = 0.025 * float(i * i);
        float d = map(p + n * s);
        ao -= max(0.0, s - d) / s * (0.20 / float(i));
    }
    return sat(ao);
}

// ---------------------------------------------------------------------------
// Studio Environment: Softboxes, Negative-Fill Flags & Ground Bench
// ---------------------------------------------------------------------------
float panel(vec3 r,vec3 l,vec2 size,float fuzz){
    vec3 side=normalize(cross(l,vec3(0,1,0)));
    vec2 q=vec2(dot(r,side),dot(r,cross(side,l)))/max(.01,dot(r,l));
    vec2 b=abs(q)-size;
    return (1.-smoothstep(-fuzz,fuzz,max(b.x,b.y)))*smoothstep(.1,.4,dot(r,l));
}
vec3 shade(vec3 p,vec3 rd,float px){
    vec3 n=calcNormal(p),f=field(p);
    float a=atan(p.x,p.z+1e-7);
    vec2 uv=vec2(a*.735,p.y);
    float gl=1.-smoothstep(-px,px,f.z);
    float lip=smoothstep(1.25,1.41,p.y);
    uv.y+=lip*(length(p.xz)-.36)*.65;
    vec2 warp=uv+vec2(.017,.01)*(fbm2(uv*13.)-.5);
    warp.x+=.011*sin(8.*p.y+4.*a)+.009*sin(11.*p.y-7.*a);
    float ash=fbm2(warp*vec2(29.,5.));
    float cloud=fbm2(uv*5.+ash*.45);
    float sand=.54*vnoise(uv*360.)+.46*vnoise(uv*612.);
    float grit=fbm2(uv*78.);
    float turn=vnoise(vec2(a*3.,(p.y+.006*sin(a*3.+p.y*7.)+.003*grit)*180.));
    vec3 seeds=voronoiEdge(uv*32.+.17*grit);
    float iron=(1.-smoothstep(.035,.18,seeds.x))*smoothstep(.55,.89,seeds.z);
    float fire=smoothstep(.24,.77,cloud+.18*sin(3.*a+4.*p.y)+.22*exp(-abs(f.z)*10.));
    vec3 raw=mix(vec3(.348,.204,.118),vec3(.26,.083,.039),fire);
    raw*=max(.12,1.+.38*(grit-.5)+.82*(sand-.5)+.26*(turn-.5)-.87*iron);
    raw*=1.-.55*exp(-abs(f.z)*60.);
    float thread=fbm2(vec2(warp.x*109.+1.7*ash,uv.y*12.));
    float deposit=smoothstep(.3,.74,.45*ash+.27*cloud+.28*thread+.21*(grit-.5));
    deposit=mix(deposit,.35+.37*grit,lip*.88);
    float depth=max(.0,f.y)*(.48+1.31*deposit);
    vec3 tr=exp(-vec3(209,103,152)*depth);
    vec3 glass=mix(vec3(.019,.054,.039),vec3(.165,.25,.152),deposit*deposit);
    glass=mix(glass,vec3(.34,.145,.031),tr)*(.68+.62*grit-.51*iron);
    vec3 craze=voronoiEdge(warp*22.+.28*ash);
    glass*=1.-.17*(1.-smoothstep(.0,.035+px*12.,craze.y))*smoothstep(.005,.022,depth);
    vec3 pores=voronoiEdge(uv*73.+.09*ash);
    float pit=(1.-smoothstep(.036,.14,pores.x))*smoothstep(.85,.96,pores.z);
    glass*=1.-pit*.66;
    raw*=1.-.52*pit;
    vec3 tangent=vec3(cos(a),0,-sin(a));
    vec2 micro=vec2(vnoise(uv*136.),vnoise(uv*142.+3.))-.5;
    micro+=vec2(sand-.5,vnoise(uv*280.+45.)-.5);
    micro*=mix(.151,.048,gl);
    micro.y+=.14*pit;
    vec3 m=safeNorm(n+tangent*micro.x+vec3(0,micro.y,0));
    float ao=calcAO(p,n);
    float sh=calcShadow(p+n*.005,lightDir);
    vec3 fill=normalize(vec3(.9,.6,-.65));
    ao*=.52+.48*smoothstep(.0,.205,p.y);
    float inner=(1.-smoothstep(.29,.37,length(p.xz)))*smoothstep(1.31,1.42,p.y);
    ao*=1.-.67*inner;
    vec3 illum=vec3(.112,.115,.132)*(.9+.45*m.y)+vec3(1.46,1.29,1.08)*sh*sat(dot(m,lightDir))+
      vec3(.36,.44,.53)*sat(dot(m,fill));
    vec3 col=mix(raw,glass,gl)*illum;
    vec3 refl=reflect(rd,m);
    float fr=.043+.957*pow(max(0.,1.-sat(-dot(rd,m))),5.);
    vec3 env=vec3(.04,.055,.07)*(.7+refl.y*.6);
    env+=vec3(7.4,7.1,6.8)*panel(refl,lightDir,vec2(.165,.39),.09)*sh;
    env+=vec3(1.6,1.52,1.42)*panel(refl,normalize(lightDir+vec3(.45,-.18,.23)),vec2(.046,.31),.065)*sh;
    env+=vec3(2.,2.6,3.)*panel(refl,fill,vec2(.12,.73),.075);
    env+=vec3(.38,.4,.45)*smoothstep(.42,.93,refl.y);
    return ao*(col+gl*fr*env+.015*sat(m.y)*sh);
}
vec3 sampleScene(vec2 off){
    bool close=uCamMode==1;
    vec3 at=close?vec3(.064,.678,.753):vec3(0,.69,0);
    vec3 eye=close?vec3(.36,.875,2.34):vec3(.15,2.12,4.4);
    vec3 fw=normalize(at-eye),rt=normalize(cross(fw,vec3(0,1,0))),up=cross(rt,fw);
    float scale=min(uResolution.y,uResolution.x*.75);
    vec2 uv=(gl_FragCoord.xy+off-.5*uResolution)/scale;
    float lens=close?2.32:2.36;
    vec3 rd=normalize(lens*fw+rt*uv.x+up*uv.y);
    float floorT=-eye.y/min(-.00001,rd.y);
    float t=trace(eye,rd,min(6.,floorT));
    if(t>0.)return shade(eye+t*rd,rd,t/(scale*lens));
    vec3 p=eye+floorT*rd;
    float dist=length(p.xz);
    float pool=exp(-.48*length(p.xz+vec2(.75,.25)));
    vec2 shift=-lightDir.xz/max(.35,lightDir.y);
    float shadow=smoothstep(.48,1.18,length(p.xz-shift*clamp(dot(p.xz,shift)/dot(shift,shift),.12,.78)));
    float contact=smoothstep(.435,.84,dist);
    float grain=fbm2(p.xz*22.);
    return vec3(.063,.076,.08)*(.18+pool)*(.85+.3*grain)*(.12+.88*contact)*(.28+.72*shadow)+.004;
}
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
void main(){
    phase=TAU*fract(uTime/3.);
    float az=-.69+.65*sin(phase+1.),elev=.82+.21*cos(phase+1.);
    if(uLightMode==2){az=-1.32+.26*sin(phase);elev=.24+.13*cos(phase);}
    if(uLightMode==3){az=2.94+.6*sin(phase);elev=.46+.25*cos(phase);}
    lightDir=vec3(sin(az)*cos(elev),sin(elev),cos(az)*cos(elev));
    vec3 c=.5*(sampleScene(vec2(.24,.16))+sampleScene(vec2(-.24,-.16)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(acesToneMap(c),vec3(1./2.2)),1);
}
