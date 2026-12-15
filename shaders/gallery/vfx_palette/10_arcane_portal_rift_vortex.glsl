#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-palette-lib-10-arcane-portal-rift-vortex
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 10_arcane_portal_rift_vortex.glsl
// Vertical standing elliptical arcane space-time portal hovering above a dark
// wet tiled obsidian arena floor: incandescent white-gold event-horizon ring,
// orbiting arcane runes & golden stardust, deep swirling cyan-cobalt vortex
// into a starry void core, and luminous golden-cyan mirror floor reflection.
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Unified Arcane Palette (Locked)
const vec3 COL_OBSIDIAN   = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT     = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN       = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD       = vec3(1.00, 0.68, 0.18);
const vec3 COL_WHITE_GOLD = vec3(1.00, 0.96, 0.86);


// ----------------------------------------------------------------------------
// Hash & Procedural Noise
// ----------------------------------------------------------------------------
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm4(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// ----------------------------------------------------------------------------
// 2D SDF Primitives for Arcane Runes
// ----------------------------------------------------------------------------
float sdSeg(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdRune(vec2 p, int id) {
    float d = 1e5;
    if (id == 0) {
        // Hourglass / Gemini sigil (signature rune from reference)
        vec2 q = abs(p);
        float curveX = 0.24 - 0.12 * cos(clamp(p.y * 3.4, -PI, PI));
        d = min(d, abs(q.x - curveX) + max(q.y - 0.44, 0.0));
        d = min(d, sdSeg(p, vec2(-0.30,  0.42), vec2(0.30,  0.42)));
        d = min(d, sdSeg(p, vec2(-0.30, -0.42), vec2(0.30, -0.42)));
        d = min(d, sdSeg(p, vec2(-0.14,  0.00), vec2(0.14,  0.00)));
    } else if (id == 1) {
        // Concave 4-point arcane diamond + inner cross
        vec2 q = abs(p);
        float dia = (q.x + q.y) * 0.7071 - 0.34;
        float pinch = -0.10 * exp(-length(q - vec2(0.22)) * 5.0);
        d = min(d, abs(dia + pinch));
        d = min(d, sdSeg(p, vec2(0.0, -0.24), vec2(0.0, 0.24)));
        d = min(d, sdSeg(p, vec2(-0.24, 0.0), vec2(0.24, 0.0)));
    } else if (id == 2) {
        // Arcane ring-crescent glyph
        d = min(d, abs(length(p) - 0.30));
        d = min(d, sdSeg(p, vec2(-0.24, -0.34), vec2(0.24, 0.34)));
        d = min(d, sdSeg(p, vec2(-0.28,  0.14), vec2(0.28, 0.14)));
        d = min(d, abs(length(p - vec2(0.0, -0.08)) - 0.11));
    } else {
        // Double-chevron / rune pillar
        vec2 q = abs(p);
        d = min(d, sdSeg(vec2(q.x, p.y), vec2(0.26,  0.42), vec2(0.08,  0.0)));
        d = min(d, sdSeg(vec2(q.x, p.y), vec2(0.08,  0.0),  vec2(0.26, -0.42)));
        d = min(d, sdSeg(p, vec2(-0.24,  0.34), vec2(0.24,  0.34)));
        d = min(d, sdSeg(p, vec2(-0.24, -0.34), vec2(0.24, -0.34)));
        d = min(d, length(p) - 0.055);
    }
    return d;
}

// ----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
// Hash family adapted from David Hoskins. ACES fit by Krzysztof Narkowicz.
// Original arcane rune designs retained from vfx_palette/10.
float t,px,o;
vec2 axes;
const vec3 amber=vec3(1.,.34,.045), sun=vec3(1.,.71,.28);
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
vec2 dir(float a){return vec2(cos(a),sin(a));}

vec3 throat(vec2 q,vec2 slope){
    vec3 light=vec3(.002,.004,.014);
    float trans=1.;
    for(int j=0;j<3;j++){
        float k=float(j);
        vec2 v=q+.105*k*slope*(1.-dot(q,q));
        float r=max(length(v),.001);
        float z=log(r+.08);
        // Differential winding and entrainment along the walls of the funnel.
        vec2 w=rot2(t+2.38*z+.4*k+.24*sin(t+4.*r+k))*v/r;
        vec2 p=w*(1.64+3.1*r)+vec2(11.*k,4.*r);
        float curl=fbm4(p*.78+dir(t+k)*.42)-.48;
        vec2 f=rot2(.52*curl)*w*(2.+3.25*r+curl*1.6)+k*23.;
        float cloud=fbm4(f*1.12);
        float d=cloud+.26*curl+.095*(fbm4(f*3.)-.5);
        float veil=smoothstep(.13,.45,r)*(1.-smoothstep(.83,1.05,r));
        float rho=veil*smoothstep(.23,.78,d);
        float filament=bell((d-.63)*17.)+.42*bell((d-.48)*19.);
        vec3 plasma=mix(vec3(.007,.035,.51),vec3(.018,.69,1.17),smoothstep(.44,.73,d));
        light+=trans*rho*(plasma*(.14+1.21*rho)+vec3(.39,.95,1.)*filament*.93)*(.78-.17*k);
        trans*=exp(-2.4*rho);
    }
    vec2 st=q*22.;
    vec2 h=hash22(floor(st));
    vec2 b=fract(st)-.5-(h-.5)*.64;
    light+=vec3(.55,.8,1.)*step(.79,h.y)*bell(length(b)/.062)*trans*(.64+.36*sin(2.*t+h.x*TAU));
    return light;
}

vec3 inscription(vec2 p){
    vec2 path=axes+.191;
    vec2 q=p/path;
    float a=atan(q.y,q.x+1.e-7);
    float u=(a-.25*t)*16./TAU;
    float id=floor(u+.5);
    float angle=id*TAU/16.+.25*t;
    vec2 axis=dir(angle);
    vec2 offset=p-axis*path;
    vec2 g=rot2(angle-PI*.5)*offset/.128;
    float d=sdRune(g,int(mod(id,4.)));
    float power=.63+.36*sin(3.*angle-t);
    float fade=smoothstep(.04,.23,axes.y+.158+axis.y*path.y);
    float ink=bell(max(0.,d)/max(.025,px*6.));
    float dots=bell(length(abs(g)-vec2(.59,0.))/.036);
    return fade*power*(sun*(ink*2.+dots)+amber*.55*exp(-9.*max(d,0.)));
}

vec3 embers(vec2 q,float a){
    vec3 sum=vec3(0.);
    for(int j=0;j<5;j++){
        float k=float(j),n=54.+k*7.;
        float u=(a-.32*sin(t+k))*n/TAU;
        for(int i=-1;i<=1;i++){
            float id=floor(u)+float(i);
            vec2 h=hash22(vec2(mod(id,n)+71.,k+7.));
            float age=fract(t/TAU+h.x);
            float dist=age*(.12+.68*h.y*h.y);
            vec2 e=dir((id+h.y)*TAU/n+.32*sin(t+k));
            vec2 delta=(q-e)*axes-e*dist;
            vec2 b=vec2(dot(delta,e),dot(delta,vec2(-e.y,e.x)));
            float rad=max(.0022+.0036*h.x,px*.72);
            float heat=sq(sin(age*PI))*(1.-smoothstep(.30,.62,dist))*(.3+.7*h.x);
            sum+=heat*(sun*bell(length(b/vec2(rad*1.7,rad))/1.)*1.7+amber*.28*exp(-length(b)*79.));
        }
    }
    return sum;
}
vec3 gate(vec2 pos,vec2 slope,vec3 bg){
    vec2 p=pos-vec2(0.,axes.y+.158);
    vec2 q=p/axes;
    float r=length(q);
    float a=atan(q.y,q.x+1.e-7);
    vec2 e=dir(a);
    float d=(r-1.)/length(e/axes);
    vec3 c=bg;
    if(r<1.) c=.5*(throat(q-px*.26/axes,slope/axes)+throat(q+px*.26/axes,slope/axes))*(.78+.21*o);
    float energy=.64+.36*sin(3.*a-t+.75*sin(5.*a+t));
    float fog=fbm4(p*3.+dir(t)*.25);
    c+=amber*(.12+.72*energy)*exp(-abs(d)*(d<0.?16.:5.))*fog*smoothstep(0.,.105,pos.y);
    if(abs(d)<.32){
        float stream=fbm4(rot2(t)*e*5.+dir(t)*.35)-.47;
        float arc=d+.026*stream;
        float hot=.67+energy*.65;
        c+=hot*(vec3(1.,.83,.46)*3.2*bell(arc/.008)+amber*.91*exp(-abs(arc)*38.));
        for(int j=0;j<5;j++){
            float k=float(j);
            float wav=fbm4(e*(3.4+k)+dir(t+k)*.75+17.*k);
            float x=d+.015*(k-2.)+.097*(wav-.48)+.018*sin(4.*a+t+k);
            float width=max(px*.84,.0025);
            c+=sun*bell(x/width)*(.05+2.05*wav*wav)+amber*.12*exp(-abs(x)*96.);
        }
        c+=vec3(.006,.38,.84)*bell((d+.072+stream*.08)/.024)*hot;
        if(d>.065)c+=inscription(p)*smoothstep(.0,.07,pos.y);
    }
    if(d>-.05 && d<.92)c+=embers(q,a)*smoothstep(.005,.12,pos.y);
    return c;
}

// Receding bays of the arena seen through blue airborne dust.
vec3 hall(vec3 ro,vec3 rd){
    vec3 c=vec3(.007,.017,.047);
    for(int i=3;i>=0;i--){
        float k=float(i);
        vec2 p=ro.xy-rd.xy*(ro.z+3.+k*2.7)/rd.z;
        float x=abs(p.x-2.12-.80*k)-2.68-.49*k;
        float m=abs(x)-.245-.12*(1.-smoothstep(.26,.46,p.y))-.044*bell((p.y-.49)/.042);
        float facet=floor(atan(x,sqrt(max(.001,.0625-x*x)))*6.);
        float shaft=exp(-abs(x+.64)*2.6);
        c+=vec3(.005,.018,.038)*shaft;
        if(m<0. && p.y>0.)c=mix(c,vec3(.003,.007,.018)*(.68+.42*k+.27*cos(facet*.6)+.65*fbm4(p*6.))
                +vec3(.014,.034,.07)*exp(-abs(m)*38.)*step(x,0.),smoothstep(0.,.74,p.y));
    }
    vec2 b=rd.xy*5.;
    float mist=fbm4(b*2.+dir(t)*.065);
    c=mix(c,vec3(.008,.018,.04),.73*(1.-smoothstep(-.19,.08,rd.y)));
    c+=vec3(.012,.038,.085)*mist*exp(-abs(rd.y+.19)*6.);
    if(uLightMode==3)c+=vec3(.018,.14,.32)*mist*bell(rd.x*2.-.4);
    if(uLightMode==2)c+=vec3(.19,.064,.018)*mist*bell(rd.x*4.-2.);
    return c;
}
vec3 paving(vec3 ro,vec3 rd,vec3 sky){
    float ray=-ro.y/rd.y;
    vec3 p=ro+ray*rd;
    vec2 f=p.xz;
    vec2 grid=rot2(.39)*f/vec2(.98,.69)+vec2(.52,.4);
    float id=hash21(floor(grid));
    vec2 edge=(.5-abs(fract(grid)-.5))*vec2(.98,.69);
    float rock=fbm4(f*12.+id);
    float gap=min(edge.x,edge.y)+.015*(rock-.56);
    float face=smoothstep(.002,.012,gap);
    float wet=smoothstep(.27,.62,fbm4(f*1.84)+.17*rock);
    float bevel=bell((gap-.013)/.005);
    float grain=vnoise(f*145.);
    float pool=1./(.11+dot(f,f));
    vec3 c=vec3(.006,.013,.034)*(.32+.74*rock+.37*id);
    c+=(amber*.014*pool+vec3(.003,.035,.088)/(1.+dot(f,f)))*(.37+rock+bevel*grain*3.);
    c*=.21+.79*face;
    if(p.z>0.){
        vec2 ripple=vec2(fbm4(f*vec2(17.,46.)),fbm4(f*vec2(28.,68.)+13.))-.47;
        vec3 R=rd;
        R.y=-R.y;
        R.xy+=ripple*(.35-.28*wet+.29*bevel);
        vec2 hit=p.xy-R.xy*p.z/R.z;
        c+=smoothstep(0.,.09,p.z)*gate(hit,R.xy/-R.z,vec3(.009,.019,.06))*face*(.08+.36*wet)*(.6+.66*grain);
    }
    // Two sigils inlaid in the foreground slabs, with motes following the engraving.
    vec2 local=rot2(.39)*f;
    vec2 mark=local-vec2(.86,.69);
    vec2 left=local-vec2(-.82,.68);
    if(length(mark)<.22 || length(left)<.22){
        float d=min(sdRune(mark/.218,2),sdRune(left/.18,0));
        c+=face*(sun*.43*bell(d/.034)+amber*.19*exp(-abs(d)*9.))*(.78+.22*sin(2.*t+local.x));
    }
    vec2 dust=f*31.;
    vec2 seed=hash22(floor(dust));
    float band=bell((length(f-vec2(.13,.04))-.74)/.18);
    c+=sun*band*step(.71,seed.x)*bell(length(fract(dust)-.5-(seed-.5)*.6)/.115)*(.6+.4*cos(t*2.+seed.y*TAU));
    return mix(c,sky,smoothstep(5.,10.,ray));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    t=TAU*fract(uTime/3.);
    o=smoothstep(0.,1.,uOpen);
    axes=vec2(.68,.99)+o*vec2(.19,.12);
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(-.69,1.,1.74):vec3(-1.26,1.29,4.1);
    vec3 target=macro?vec3(.46,1.27,0.):vec3(0.,1.02+.12*o,0.);
    vec3 z=normalize(target-ro),x=normalize(cross(z,vec3(0.,1.,0.)));
    float focal=macro?1.9:1.39-.11*o;
    vec3 rd=normalize(z*focal+x*uv.x+cross(x,z)*uv.y);
    px=length(target-ro)/(focal*uResolution.y);
    vec3 c=hall(ro,rd);
    if(rd.y<-.085)c=paving(ro,rd,c);
    vec2 hit=ro.xy-rd.xy*ro.z/rd.z;
    if(hit.y>0.)c=gate(hit,rd.xy/-rd.z,c);
    if(uLightMode==1)c=vec3(.019+.42*dot(c,vec3(.26,.63,.11)));
    c*=1.-.48*dot(uv,uv);
    fragColor=vec4(pow(acesToneMap(max(c,vec3(.002))),vec3(1./2.2)),1.);
}
