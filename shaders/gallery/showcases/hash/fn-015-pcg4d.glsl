#version 300 es
// uvec4 pcg4d(uvec4 v) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-015-pcg4d
precision highp float;
precision highp int;
precision mediump sampler3D;
uniform vec3 iResolution;
uniform float iTime;
uniform float iTimeDelta;
uniform float iFrameRate;
uniform int iFrame;
uniform vec4 iMouse;
uniform vec4 iDate;
uniform float iChannelTime[4];
uniform vec3 iChannelResolution[4];
uniform highp sampler2D iChannel0;
uniform highp sampler2D iChannel1;
uniform highp sampler2D iChannel2;
uniform highp sampler2D iChannel3;
out vec4 st_FragColor;
// Ocellus | first rain
// @render time=1.2
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// 3D integer hash, three decorrelated outputs.
uvec3 pcg3d(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}
// 4D integer hash, four decorrelated outputs (0 BigCrush failures in the JCGT study).
uvec4 pcg4d(uvec4 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    v ^= v >> 16u;
    v.x += v.y * v.w;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v.w += v.y * v.z;
    return v;
}
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX: log encoding plus a sigmoid inside an inset/outset gamut. Mid-grey 0.18 maps to about 0.5 display. Minimal implementation after Troy Sobotka's AgX and Benjamin Wrensch's polynomial fit (both MIT).
vec3 tonemapAgX(vec3 c) {
    const mat3 inset = mat3(0.842479062253094, 0.0423282422610123, 0.0423756549057051,
                            0.0784335999999992, 0.878468636469772, 0.0784336,
                            0.0792237451477643, 0.0791661274605434, 0.879142973793104);
    const mat3 outset = mat3(1.19687900512017, -0.0528968517574562, -0.0529716355144438,
                             -0.0980208811401368, 1.15190312990417, -0.0980434501171241,
                             -0.0990297440797205, -0.0989611768448433, 1.15107367264116);
    const float minEv = -12.47393, maxEv = 4.026069;
    c = inset * max(c, 0.0);
    c = clamp((log2(max(c, 1e-10)) - minEv) / (maxEv - minEv), 0.0, 1.0);
    vec3 x2 = c * c, x4 = x2 * x2;
    c = 15.5 * x4 * x2 - 40.14 * x4 * c + 31.96 * x4 - 6.868 * x2 * c + 0.4298 * x2 + 0.1191 * c - 0.00232;
    c = outset * c;
    return pow(max(c, 0.0), vec3(2.2));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
const float cycle = 6.2831853;
const float density = 64.0;
const float exposure = 1.65;
vec4 seed4(int strand, int twig, int side, int layer){
    return uintToUnit(pcg4d(uvec4(strand+4096,twig+4096,side,layer)));
}
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
vec3 pigment(vec2 p,float shift,float tilt){
    float x=p.x+.035*sin(p.y*5.);
    float r=length(vec2(x*(1.15+.26*p.y),p.y))+shift;
    float notch=.15*bell((x+.025)*15.)*(1.-smoothstep(-.15,.0,p.y));
    float core=length(vec2(x*1.03,p.y+.025+.058*bell(x*7.)))+shift+notch;
    vec3 c=mix(vec3(.006,.048,.62),vec3(.002,.55,.74),smoothstep(.26,.43,r+tilt*.1));
    c=mix(vec3(.002,.001,.014)+vec3(.004,.003,.05)*bell((core-.23)*19.),c,smoothstep(.247,.276,core));
    c=mix(c,vec3(.002,.16,.15),smoothstep(.416,.449,r));
    c=mix(c,vec3(.018,.027,.007),smoothstep(.446,.471,r));
    c=mix(c,mix(vec3(.37,.092,.016),vec3(.76,.39,.045),sat(.4+tilt)),smoothstep(.48,.55,r));
    c=mix(c,vec3(.12,.31,.026),smoothstep(.60,.71,r));
    c=mix(c,vec3(.002,.22,.11),smoothstep(.70,.8,r));
    c=mix(c,vec3(.39,.22,.035),smoothstep(.82,.88,r));
    return mix(c,vec3(.008,.118,.07),smoothstep(.89,1.02,r));
}
vec3 garden(vec2 p,float t){
    vec3 c=vec3(.002,.008,.011)+vec3(.07,.14,.11)*bell(length(p-vec2(-1.25,.72)));
    for(int i=0;i<32;i++){
        vec4 b=seed4(i,0,2,6);
        vec2 q=p-(b.xy-.5)*vec2(4.,2.4)+.04*sin(t+b.yx*6.);
        float d=length(q)/(.045+.27*b.z);
        c+=mix(vec3(.01,.06,.05),vec3(.45,.27,.085),b.w*b.w)*
           (.35*bell(d)+.38*(1.-smoothstep(.77,1.2,d))+.12*bell((d-.9)*5.));
    }
    return c;
}
// Inverse coordinates of a family of curves growing from the rachis.
vec3 feather(vec2 p,float t,vec3 bg){
    float x=abs(p.x);
    int side=p.x>0.?1:0;
    float z=p.y+.51;
    float fan=length(vec2(x,z))-z+.49*x+.26*x*max(0.,p.y)*max(0.,p.y);
    float row=fan*density;
    float outer=smoothstep(.47,1.44,fan);
    row+=outer*(1.5*sin(row*.14+p.y*4.+.5*sin(t))+.6*sin(row*.35-p.y*6.));
    float arc=(p.y+fan*.5+.51)+x*.36;

    float tilt=.58*sin(5.*p.x+1.8*p.y+1.2*sin(t))+.34*cos(p.y*7.-t);
    float shine=bell((p.x+.17-.24*sin(t+p.y*2.)+.18*p.y)*3.6);
    // Defocused underside visible through the gaps between adjacent barbs.
    float cover=(1.-smoothstep(1.03,1.53,arc))*(1.-smoothstep(.88,2.5,fan));
    vec3 col=mix(bg,pigment(p,.02,tilt)*(.035+.08*shine),cover);
    col*=1.-.66*smoothstep(.75,1.6,fan);
    for(int j=-1;j<=1;j++){
        int id=int(floor(row))+j;
        vec4 s=seed4(id,0,side,0);
        float reach=1.51+.23*s.x+.095*sin(float(id)*.23)-.24*outer+.14*bell(fan*4.);
        float tip=smoothstep(reach-.35,reach,arc);
        float loose=max(outer,tip);
        float h=row-float(id)-.5+.08*sin(arc*10.+s.z*6.28)+loose*(s.y-.5)*1.05*sin(arc*6.+t+s.w*4.);
        float width=(.55-.19*outer)*(1.-.8*tip)*(.91+.16*s.w);
        float twig=arc*87.-abs(h)*2.3;
        vec4 b=seed4(id,int(floor(twig)),side,1);
        float edge=width*(.87+.21*b.x);
        float mask=(1.-smoothstep(edge-.115,edge+.115,abs(h)))*(1.-smoothstep(reach-.05,reach,arc));
        float shift=.025*(s.y-.5)+.012*(b.y-.5)+.012*sin(arc*15.+s.x*3.);
        vec3 base=pigment(p,shift,tilt+.3*s.y);
        float ridge=bell((h+.025)*10.);
        float facet=tilt+.9*(s.w-.5)+.6*(b.z-.5)+h*.95;
        float flash=bell(facet*3.8);
        vec3 c=base*(.16+.66*shine+1.35*flash)*(.5+.9*s.z)*(.55+.75*b.w);
        c*=.45+.55*bell(h*2.6);
        c*=.65+.35*bell((fract(twig)-.45)*3.);
        c=mix(c,base*(.12+flash*.48)+vec3(.006,.005,.004),ridge);
        c+=sqrt(base)*(.09+.78*shine)*bell((h+.065)*24.)*(.11+flash);
        col*=1.-.42*bell((h-.34)*2.)*mask;
        col=mix(col,c,mask);
    }
    float stem=.037*sat((-p.y-.32)*.75);
    float u=p.x/max(.001,stem);
    float fade=1.-smoothstep(-.48,-.34,p.y);
    col*=1.-.72*bell((u-.64)*.86)*fade;
    vec3 horn=mix(vec3(.081,.035,.01),vec3(.68,.42,.15),bell((u+.36)*1.27));
    horn+=vec3(.69,.56,.33)*bell((u+.54)*9.);
    return mix(col,horn*(.78+.18*cos(42.*u+p.y*3.)),fade*(1.-smoothstep(stem-.002,stem+.002,x)));
}
// Water caps in material coordinates. A local magnifier, a contact shadow,
// and a narrow transmitted crescent opposite the window.
vec3 dew(vec2 p,float t,vec3 bg){
    vec3 caps[7]=vec3[7](
        vec3(.467,-.235,.096),vec3(.356,-.315,.026),
        vec3(.522,-.11,.017),vec3(.604,-.224,.032),
        vec3(-.37,.045,.042),vec3(-.429,.119,.014),vec3(.056,-.81,.022));
    float shear=.136*cos(t+1.7*p.y)+.12*p.y;
    float shade=1.;
    float caustic=0.;
    vec2 q=vec2(4.);
    float d=4., radius=.01;
    for(int i=0;i<7;i++){
        vec3 cap=caps[i];
        vec2 a=(p-cap.xy)/cap.z;
        a.x-=shear*a.y;
        float r=length(a);
        shade*=1.-.8*bell(length((a-vec2(.22,-.25))*.9));
        shade*=1.-.56*bell((r-.98)*8.);
        caustic+=.54*bell((r-1.09)*9.)*bell(length(a-vec2(.67,-.84))*1.8);
        if(r<d){d=r;q=a;radius=cap.z;}
    }
    vec3 c=feather(p,t,bg)*shade;
    c+=vec3(.44,.78,.65)*caustic;
    if(d<1.){
        float z=sqrt(max(0.,1.-d*d));
        vec3 n=vec3(q,z);
        vec3 refl=reflect(vec3(0.,0.,-1.),n);
        float f=.022+.978*pow(1.-z,5.);
        vec3 inside=feather(p-.48*radius*vec2(q.x+shear*q.y,q.y)*(1.+.48*d*d),t,bg);
        float sun=bell(length(q-vec2(.49,-.58))*3.);
        inside*=.28+2.9*sun+.33*z;
        inside+=vec3(.4,.63,.48)*sun*bell((d-.76)*10.);
        float sky=smoothstep(-.1,.45,refl.y-.24*refl.x);
        vec3 env=mix(vec3(.022,.055,.04),vec3(2.4,4.2,5.),sky);
        vec2 w=q-vec2(-.32+.06*sin(t),.42);
        env+=vec3(240.,219.,173.)*bell(length(w*vec2(7.,15.)));
        env+=vec3(85.)*bell(length((w+vec2(.19,.11))*20.));
        env+=vec3(12.,19.,23.)*bell((d-.86)*23.)*sky;
        c=mix(inside,env,f);
    }
    return c;
}
vec3 scene(vec2 uv,float t){
    vec2 p=mat2(.715,-.699,.699,.715)*(uv-vec2(-.19,.028))*1.23;
    p.x+=.08*sin(t+1.7*p.y)+.06*p.y*p.y;
    p.y+=.025*cos(t);
    return dew(p,t,garden(uv,t))*exp(-.37*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    for(int i=0;i<25;i++){
        vec2 uv=(2.0*(fragCoord+(vec2(i%5,i/5)-2.)/5.)-iResolution.xy)/iResolution.y;
        vec4 lens=uintToUnit(pcg4d(uvec4(uvec2(fragCoord),0u,uint(i))));
        float blur=smoothstep(.52,1.76,length(uv-vec2(-.19,.028)));
        // Stratify the pupil and permute strata independently of the pixel grid.
        vec2 pupil=(vec2((i*7)%5,(i*7%25)/5)+.5+.36*(lens.xy+lens.zw-1.))/5.-.5;
        uv+=.015*blur*pupil;
        c+=tonemapAgX(scene(uv,cycle*fract(iTime/3.0))*exposure);
    }
    fragColor=vec4(linearToSrgb(c/25.)+ditherTPDF(fragCoord,0),1.0);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
