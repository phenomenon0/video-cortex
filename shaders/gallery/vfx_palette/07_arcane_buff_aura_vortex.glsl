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
// UNIFIED ARCANE PALETTE (LOCKED)
// ============================================================================
const vec3 COL_OBSIDIAN   = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT     = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN       = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD       = vec3(1.00, 0.68, 0.18);
const vec3 COL_WHITE_GOLD = vec3(1.00, 0.96, 0.86);

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ============================================================================
// MATH & NOISE UTILITIES
// ============================================================================
mat2 rot2D(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2D(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float sdHexPrismY(vec3 p, float r, float h, float bevel) {
    const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
    vec2 q = abs(p.xz);
    q -= 2.0 * min(dot(k.xy, q), 0.0) * k.xy;
    vec2 d = vec2(
        length(q - vec2(clamp(q.x, -k.z * r, k.z * r), r)) * sign(q.y - r),
        abs(p.y) - h
    );
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - bevel;
}

vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Arcane buff aura vortex | vfx_palette/lib/07_arcane_buff_aura_vortex
// Original Seedream v4.5 look reference and provenance in credit.md.
// Hoskins hashes, Quilez hex prism and tetrahedral normals, Narkowicz
// filmic curve retained from the study. See THIRD_PARTY_NOTICES.md.
float T,px,op;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float line(float d,float w){return 1.-smoothstep(w-.55*px,w+.55*px,abs(d));}
vec2 unit(float a){return vec2(cos(a),sin(a));}
float angle(vec2 p){return atan(p.y,p.x+1e-7);}
const vec3 blue=vec3(.008,.105,1.),ice=vec3(.06,.86,1.),amber=vec3(1.,.44,.052);
float hex(vec3 p,float h,float r,float halfH,float b){
    return sdHexPrismY(p-vec3(0,h,0),r-b,halfH-b,b);
}
float altar(vec3 p){
    p.xz=rot2D(.32)*p.xz;
    float d=hex(p,.069,.805,.069,.025);
    d=min(d,hex(p,.18,.721,.045,.014));
    d=min(d,hex(p,.254,.616,.035,.012));
    d=min(d,hex(p,.486,.517+.11*abs(p.y-.54),.21,.014));
    d=min(d,hex(p,.712,.591,.04,.009));
    d=min(d,hex(p,.79,.664,.045,.015));
    d=min(d,hex(p,.911,.755,.082,.022));
    float r=length(p.xz);
    d=max(d,min(p.y-.958,.499-r));
    return d;
}
vec3 normal(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0012;
    return normalize(k.xyy*altar(p+k.xyy*e)+k.yyx*altar(p+k.yyx*e)+
                     k.yxy*altar(p+k.yxy*e)+k.xxx*altar(p+k.xxx*e));
}
vec3 stone(vec3 p,vec3 v){
    vec3 n=normal(p);
    float r=length(p.xz),h=p.y;
    vec2 q=rot2D(.32)*p.xz;
    float a=angle(q);
    float side=mod(a,PI/3.)-PI/6.;
    vec2 panel=vec2(r*sin(side),h-.488);
    vec2 uv=vec2(p.x+.68*p.z,h-.61*p.z);
    float clouds=fbm2D(uv*8.);
    float grain=noise2D(uv*168.);
    float vein=bell((clouds+.13*uv.y+.036*grain-.53)*48.);
    float trim=max(max(line(h-.25,.021),line(h-.71,.023)),line(h-.869,.007));
    float D=abs(panel.x)+.78*abs(panel.y);
    float inset=line(D-.128,.006)+line(D-.095,.0025);
    float gem=1.-smoothstep(.053,.06,D);
    float facet=.52+.29*sign(panel.x)+.21*sign(panel.y);
    if(h>.29 && h<.67) trim=max(trim,max(inset,line(abs(panel.x)-.254,.012)));
    if(h>.98) trim=max(line(r-.536,.013),max(line(r-.69,.006),line(r-.654,.002)));
    if(h>.989 && r>.555 && r<.646){
        float x=abs(mod(a*12./PI+.5,1.)-.5)*.155;
        float y=abs(r-.601);
        trim=max(trim,line(x+y*1.32-.056,.0035)+line(x+y-.012,.005));
    }
    float ao=clamp(.42+4.*altar(p+n*.14),.32,1.)*(.32+.68*smoothstep(.0,.1,h));
    vec3 l=normalize(uLightMode==2?vec3(1,.18,.2):uLightMode==3?vec3(.2,.6,-1):vec3(-.65,.9,.4));
    vec3 lc=uLightMode==2?vec3(1,.65,.32):vec3(.49,.67,1.);
    n=normalize(n+.075*(vec3(grain,noise2D(uv*123.),clouds)-.5));
    vec3 refl=reflect(-v,n);
    vec3 light=lc*(.09+.67*max(0.,dot(n,l)))+vec3(.045,.09,.18);
    light+=ice*(.54+.18*cos(a*2.-T))*max(0.,dot(n,normalize(vec3(.12*sin(T),1.53,.15)-p)))*1.21;
    vec3 env=lc*pow(max(0.,dot(refl,l)),26.)*2.+ice*bell((refl.y-.65)*6.)*.36;
    env+=vec3(.24,.36,.6)*bell((refl.x+.76)*7.);
    float occlusion=1.-.65*bell((h-.66)/.09)-.38*bell((h-.29)/.046);
    ao*=occlusion;
    vec3 rock=vec3(.102,.143,.202)*(.36+clouds+.28*grain+.44*vein);
    vec3 c=mix(rock*light+.23*env,amber*(light*.55+env*1.85+.13)*(.7+.5*grain),clamp(trim,0.,1.))*ao;
    c+=gem*(ice*facet+blue*.54)*(.8+.2*sin(T));
    if(h>.944 && r<.501){
        float phase=a-2.*T+12.*r;
        float glint=fbm2D(rot2D(T-6.*r)*q*11.);
        float waves=cos(r*42.-2.*T+2.*glint+.63*sin(phase*2.));
        float pool=.5+.5*waves;
        c=blue*(.23+.53*glint)+ice*(.09+sq(pool)*glint+.73*bell(r*5.));
        c+=COL_WHITE_GOLD*bell(r*9.)+.36*ice*line(r-.454,.007);
        c*=1.-.84*smoothstep(.47,.498,r);
        if(h>.959)c=vec3(.018,.062,.12)+ice*.17*grain;
    }
    return c;
}
// Flow coordinates across a tilted whirlpool. Sample a rotating Cartesian
// domain so neither the polar seam nor the time wrap cuts the filaments.
vec3 whirl(vec2 p){
    p=rot2D(.27)*p/(1.+.1*op);
    p.y*=1.24;
    float r=length(p),a=angle(p);
    vec2 flow=rot2D(T+4.6*log(.21+r))*p;
    float f=fbm2D(flow*4.+fbm2D(flow*3.+2.));
    float eddy=fbm2D(flow*6.+1.35*f)-.47;
    float b=a-T-4.6*log(.21+r)+.95*(f-.5)+.32*eddy;
    float trail=noise2D(vec2(4.*r+cos(T),9.*sin(b)+f*2.));
    float arm=sin(b);
    float heat=(.29+.71*trail)*(.91+1.6*eddy+.35*cos(b+r*9.));
    float mainBand=bell(arm*2.6)*heat;
    float thread=bell((arm+.19)*10.)+ .47*bell((arm-.38)*16.);
    float edge=smoothstep(.0,.12,r)*(1.-smoothstep(.46,1.16,r+.38*(.5-f)+.1*cos(b)));
    vec3 c=blue*(.26*bell(r)+edge*(mainBand*1.45+f*f));
    c+=edge*(ice*(mainBand*.78+heat*thread*.84)+COL_WHITE_GOLD*sq(mainBand)*.43);
    c+=ice*.53*bell(r*5.)+COL_WHITE_GOLD*bell(r*14.)*2.;
    return c;
}
vec3 stem(vec2 p){
    float h=p.y;
    float w=.12+.19*sq(h-.32)+.07*cos(5.*h-T);
    float x=(p.x+.17*sin(h*4.-.7)*h)/w;
    float f=fbm2D(vec2(x*3.+sin(T-h*6.),h*2.+cos(T)));
    float k=x+.4*sin(7.*h-T)+.65*(f-.45);
    float life=smoothstep(-.075,.075,h)*(1.-smoothstep(.87,1.56,h));
    return life*(blue*bell(.48*x)*(.35+f)+ice*(bell(k*1.7)*f+bell((k-.64)*8.)*.76+bell((k+.76)*4.)*.47));
}
vec3 orbit(vec2 p,float shift){
    p=rot2D(-.19)*p;
    p.y*=2.43;
    float a=angle(p);
    float s=a-T+shift;
    float r=length(p)-1.45-.09*op-.105*sin(2.*s);
    float v=r+.053*sin(5.*s+7.*r)+.027*cos(3.*s-4.*r);
    float f=fbm2D(vec2(2.*sin(s),2.*cos(s)+r*12.));
    float env=sq(.5+.5*cos(s+.4))+.46*sq(.5-.5*cos(s));
    return (.64-.36*sin(a))*env*(blue*(bell(v*3.)*.36+bell(v*7.)*f)+ice*f*(bell(v*18.)+.83*bell((v-.14)*53.)));
}
vec3 tablet(vec3 c,vec2 p,float i){
    float a=T+i*TAU/7.+.25;
    vec2 center=rot2D(.19)*(vec2(1.69+.10*op,.725)*unit(a));
    float s=1.-.16*sin(a);
    vec2 q=rot2D(.35*cos(a)+.12*sin(T+i))* (p-center)/s;
    q.x*=1.+.29*sq(cos(a));
    vec2 b=abs(q);
    float d=max(max(b.x-.112,b.y-.174),.707*(b.x+b.y-.258));
    if(d>.32)return c;
    float glow=length(max(b-vec2(.079,.141),0.))-.033;
    float mark=abs(b.x+.67*b.y-.063);
    if(mod(i,3.)<.5)mark=min(abs(length(q)-.048),max(abs(b.x-.53*b.y),b.y-.09));
    else if(mod(i,3.)<1.5)mark=min(mark,max(b.x,b.y-.112));
    else mark=min(abs(length(q)-.059),max(abs(b.x+b.y*.52-.051),.05-b.y));
    float ink=line(mark,.005)+line(d,.005)+.48*line(d+.014,.002)+line(length(vec2(q.x,b.y-.134))-.007,.004);
    float power=(.73-.32*sin(a))*(uLightMode==1?.29:1.);
    c=mix(c,vec3(.062,.021,.014)+amber*(.06+.2*bell(d*31.)),.94*(1.-smoothstep(-px,px,d)));
    return c+power*(amber*(ink*1.45+.23*bell(glow*20.)+.075*bell(glow*7.))+COL_WHITE_GOLD*.21*ink);
}
vec3 sampleAura(vec2 offset){
    T=TAU*fract(uTime/3.);
    op=clamp(uOpen,0.,1.);
    bool macro=uCamMode==1;
    px=(macro?1.66:4.32)/min(uResolution.x,uResolution.y);
    vec2 p=(gl_FragCoord.xy+offset-.5*uResolution)*px+vec2(0,macro?.81:1.67);
    vec3 v=normalize(vec3(0,macro?.61:.355,1.));
    vec3 ro=vec3(p.x,p.y*v.z,-p.y*v.y)+v*7.;
    float floorT=ro.y/v.y;
    vec2 g=(ro-floorT*v).xz;
    float r=length(g);
    vec2 uv=rot2D(.39)*g;
    float joint=max(abs(fract(uv.x)-.5),abs(fract(uv.y)-.5));
    float rough=fbm2D(uv*4.)+.24*noise2D(uv*77.);
    float shade=smoothstep(.85,1.37,r);
    float castLight=smoothstep(.71,1.04,length(g-vec2(.27,-.22)));
    vec3 c=COL_OBSIDIAN*(.17+.13*rough);
    c+=shade*(.32+.68*rough)*(1.-.78*smoothstep(.484,.5,joint))*
       (blue*.125*bell(r*.41)+ice*.13*bell(g.x*1.75)*bell((g.y-1.2)*.82));
    c+=amber*shade*(.35+.65*rough)*(.16*line(r-1.18,.009)+.055*line(r-1.25,.004));
    c*=.22+.78*castLight;
    float bounce=bell((abs(g.x)-.64+.15*(rough-.5))*7.);
    c+=shade*amber*.067*sq(rough)*bounce*bell((g.y-1.)*2.5);
    c=mix(c,COL_OBSIDIAN*(uLightMode==3?.81:.17),smoothstep(2.1,7.,r));
    bool solid=false;
    float t=5.;
    if(abs(p.x)<.96 && p.y<1.46){
        for(int i=0;i<90;i++){
            float d=altar(ro-v*t);
            if(t>=floorT || t>8.5)break;
            if(d<.00045){solid=true;break;}
            t+=.88*d;
        }
    }
    if(solid)c=stone(ro-v*t,v);
    vec2 q=p-vec2(-.055,2.35+.08*op+.055*sin(T));
    vec2 source=p-vec2(0,.96*v.z);
    vec3 fx=whirl(q)+orbit(q,0.)+stem(source);
    fx+=ice*.15*bell(length(source*vec2(1,2))/.43);
    if(solid && (ro-v*t).y<.95)fx*=.08;
    c+=fx*(uLightMode==1?.16:1.);
    for(int i=0;i<7;i++)c=tablet(c,q,float(i));
    for(int i=0;i<104;i++){
        float j=float(i),seed=hash11(j+23.);
        float a=TAU*hash11(j+19.)+T;
        vec2 z=rot2D(.19)*(unit(a)*vec2(1.13,.61)*(.52+1.29*seed));
        vec2 d=q-z;
        float size=max(.64*px,.003+.011*sq(hash11(j+1.)));
        float dist=length(d);
        float power=.56+.44*sin(j+3.*T);
        c+=(uLightMode==1?.21:1.)*power*amber*(1.9*bell(dist/size)+.17*bell(dist/(size*4.)));
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    return acesToneMap(c);
}

// Rotated four-sample pattern resolves the foreshortened gold inlay.
void main(){
    vec3 c=vec3(0);
    vec2 offset=vec2(.125,.375);
    for(int i=0;i<4;i++){
        c+=sampleAura(offset);
        offset=vec2(-offset.y,offset.x);
    }
    fragColor=vec4(pow(c*.25,vec3(1./2.2)),1);
}
