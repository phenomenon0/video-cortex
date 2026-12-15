#version 300 es
// uvec3 pcg3d(uvec3 v) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-014-pcg3d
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


// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}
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
// Map a uint to [0,1) using the top 24 bits, so the result can never round up to 1.0.
float uintToUnit(uint h) { return float(h >> 8u) * (1.0 / 16777216.0); }
vec2 uintToUnit(uvec2 h) { return vec2(h >> 8u) * (1.0 / 16777216.0); }
vec3 uintToUnit(uvec3 h) { return vec3(h >> 8u) * (1.0 / 16777216.0); }
vec4 uintToUnit(uvec4 h) { return vec4(h >> 8u) * (1.0 / 16777216.0); }
// Random float in [0,1) for an integer-valued 2D input.
float hash12(vec2 p) {
    uvec2 q = uvec2(ivec2(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y)));
}
// Random float in [0,1) for an integer-valued 3D input.
float hash13(vec3 p) {
    uvec3 q = uvec3(ivec3(floor(p)));
    return uintToUnit(pcgHash(q.x + pcgHash(q.y + pcgHash(q.z))));
}

// ---- shader-skills library: noise ----
// Quintic fade 6t^5 - 15t^4 + 10t^3: C2-continuous interpolation weights for lattice noise.
vec2 quinticFade(vec2 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
vec3 quinticFade(vec3 f) { return f * f * f * (f * (f * 6.0 - 15.0) + 10.0); }
// Derivative of quinticFade: 30 t^2 (t - 1)^2.
vec2 quinticFadeDeriv(vec2 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
vec3 quinticFadeDeriv(vec3 f) { return 30.0 * f * f * (f * (f - 2.0) + 1.0); }
// 2D value noise with analytic derivatives. Returns vec3(value, d/dx, d/dy).
vec3 valueNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    float k1 = b - a, k2 = c - a, k3 = a - b - c + d;
    return vec3(a + k1 * u.x + k2 * u.y + k3 * u.x * u.y,
                du * vec2(k1 + k3 * u.y, k2 + k3 * u.x));
}
// 2D value noise.
float valueNoise(vec2 p) { return valueNoiseD(p).x; }
// 3D value noise.
float valueNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(hash13(i + vec3(0, 0, 0)), hash13(i + vec3(1, 0, 0)), u.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), u.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), u.x), u.y), u.z);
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

// ---- shader ----
// Ocellus | structural colour in a flexing butterfly wing
// @render time=0.19
const float FIELD = 26.;
const float APERTURE = 4.;
const int SAMPLES = 20;
const float SETAE = .068;
const float TAU_W = 6.2831853;
float bell(float x){return exp(-x*x);}

// Position within the curved surface -> follicle lattice.
vec2 wingSpace(vec2 uv,float t){
    vec2 p=mat2(.854,.52,.52,-.854)*uv*FIELD;
    p.y+=.42*cos(t)*(.6+.04*p.x);
    p.x+=.28*sin(t+.11*p.y)+.008*p.y*p.y;
    p+=vec2(.34*sin(.45*p.y+.09*p.x),.42*sin(.36*p.x+.08*p.y));
    p.x*=1.34;
    return p;
}
vec3 wing(vec2 p,float angle,float px){
    vec3 light=vec3(.007,.004,.003);
    // Draw deeper rows first so the free end overlaps the next root.
    for(int j=1;j>=-2;j--){
        float row=floor(p.y)+float(j);
        float shift=.5*mod(row,2.)+.17*sin(row*2.1);
        float col=floor(p.x-shift)+shift+.5;
        for(int i=-1;i<=1;i++){
            vec2 id=vec2(col+float(i),row);
            uvec2 site=uvec2(ivec2(floor(id)+256.));
            vec3 r=vec3(pcg3d(uvec3(site,0u))>>8u)/16777216.;
            vec3 s=vec3(pcg3d(uvec3(site,1u))>>8u)/16777216.;
            vec2 q=p-id-.38*(r.xy-.5);
            q.x+=(r.z-.5)*.41*q.y+.047*sin(3.5*q.y+6.*s.y);
            float w=.57+.118*s.x-.105*(q.y-.92)*(q.y-.92);
            float x=q.x/max(.2,w);
            float teeth=(2.5+floor(3.*s.z))*3.14159*x+s.x;
            float endY=1.34+.49*(s.y-.5)-.235*x*x+.067*cos(teeth)+.025*sin(teeth*2.+r.x*6.);
            // Uneven wear and split distal lobes.
            float chip=bell((x-.98*r.x+.48)*9.);
            endY-=.34*chip*smoothstep(.78,.94,s.z);
            float edge=max(max(abs(q.x)-w,q.y-endY),-.42-q.y);
            // Sparse tapered bristles extend beyond worn scales. Their shadows
            // separate from the shaft as it lifts clear of the row below.
            vec3 hair=vec3(pcg3d(uvec3(site,2u))>>8u)/16777216.;
            if(hair.x<SETAE){
                float h=(p.y-id.y-.63)/(1.12+hair.y);
                if(h>0. && h<1.){
                    float dx=p.x-id.x-.55*(s.x-.5)-h*(r.z-.5)-.32*h*h*(hair.z-.5);
                    float width=.043*(1.-h);
                    float cov=min(1.,2.*width/px);
                    float penumbra=bell((dx-.05-.13*h)/(.05+.09*h));
                    light*=1.-.62*penumbra*(1.-h);
                    float mask=1.-smoothstep(max(0.,width-.52*px),width+.52*px,abs(dx));
                    float shine=bell(5.*(angle+.048*p.x+hair.z-1.+h));
                    vec3 tint=vec3(.105,.053,.019)+vec3(1.,.74,.46)*shine;
                    light=mix(light,tint,cov*mask*smoothstep(0.,.13,h));
                }
            }
            if(edge>.43)continue;
            // Soft shadow offset away from the high left strip light.
            float occ=max(abs(q.x-.075)-w,q.y-endY-.105);
            occ=max(occ,-.48-q.y);
            light*=1.-.91*exp(-max(occ,0.)*9.)*(1.-smoothstep(.22,.43,edge));
            if(edge>px)continue;
            vec2 delta=(id-vec2(5.,2.))*vec2(.64,1.06);
            float radius=length(delta)+1.2*(s.z-.5)+.33*sin(.8*id.y);
            // A curved lamina and a bent tip give two distinct reflection lobes.
            float u=p.x/1.34;
            float fold=sin(.41*p.y+.12*u);
            float slope=angle+.065*u+.036*p.y+.25*fold
                         +.49*(r.z-.5)+.31*x+.14*q.y+.21*bell((endY-q.y)*6.);
            float sheen=bell(2.75*slope);
            float glint=bell(12.*(slope-.09));
            float hue=.5+.5*sin(3.9*slope+1.65*s.y+.21*p.y+.6*fold);
            vec3 metal=mix(vec3(.038,.058,.85),vec3(.004,1.18,.84),hue);
            vec3 c=vec3(.004,.012,.037)+metal*(.046+2.1*sheen);
            float gold=bell((radius-7.35)*.88);
            vec3 amber=mix(vec3(.34,.043,.002),vec3(1.9,.73,.065),s.x);
            vec3 velvet=vec3(.011,.005,.009)+metal*.021*sheen;
            if(radius<10.1+.42*r.z){
                c=velvet+amber*gold*(.54+.68*sheen+.34*fold);
                // Broken sliver of blue within the melanin field.
                float moon=bell((length(delta-vec2(.35,-.55))-5.)*1.26);
                c+=metal*moon*smoothstep(1.,4.,delta.y)*(.08+.85*sheen)*r.y;
            }
            float pearl=length((delta+vec2(1.8,1.6))*vec2(.8,1.33));
            c+=vec3(1.92,1.65,1.21)*(1.-smoothstep(.9,2.23,pearl-.45*r.z))*(.52+.86*s.z);
            // Longitudinal ribs fan out from the root. Filter near Nyquist.
            float rib=TAU_W*((q.x-.105*x*(q.y-.6))*(6.+s.z*2.8)+r.x);
            float bands=cos(rib)*(1.-smoothstep(.028,.085,px));
            float relief=.74+.32*bands;
            float curl=bell((edge+.029)*31.);
            float fleck=valueNoise(vec2(x*8.,q.y*15.)+id*19.);
            c*=relief*(.55+.78*r.x)*(.62+.46*q.y)*(.62+.78*fleck);
            c+=vec3(.62,.85,1.)*(.016*sheen+1.26*glint)*(.6+.4*bands)*s.y*s.y*fleck;
            c+=vec3(.58,.82,1.)*curl*(.008+.34*sheen)*(.54-.46*x)*fleck;
            light=mix(light,c,1.-smoothstep(-.48*px,.48*px,edge));
        }
    }
    return light;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 uv=(fragCoord-.5*iResolution.xy)/iResolution.y;
    float t=TAU_W*fract(iTime/3.);
    float px=FIELD/iResolution.y;
    float defocus=dot(uv,vec2(.61,1.))+.08*cos(t);
    float blur=.57+APERTURE*defocus*defocus*iResolution.y/540.;
    vec3 c=vec3(0.);
    for(int k=0;k<SAMPLES;k++){
        float a=2.399963*float(k);
        vec2 off=vec2(cos(a),sin(a))*sqrt((float(k)+.5)/float(SAMPLES));
        vec2 p=wingSpace(uv+off*blur/iResolution.y,t);
        c+=wing(p,.78*sin(t)-.22,px);
    }
    c*=2.06*exp(-2.15*dot(uv,uv))/float(SAMPLES);
    fragColor=vec4(linearToSrgb(tonemapAgX(c)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
