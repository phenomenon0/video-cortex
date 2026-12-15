#version 300 es
// vec3 saturation(vec3 c, float s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/color/fn-232-saturation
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
// Random vec3 in [0,1)^3 for an integer-valued 2D input.
vec3 hash32(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x9E37u)));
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
// Relative luminance of linear Rec.709 / sRGB color.
float luminance(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
// Scale saturation around luminance: 0 = grey, 1 = unchanged, > 1 = more saturated.
vec3 saturation(vec3 c, float s) { return mix(vec3(luminance(c)), c, s); }

// ---- shader ----
// Pavonine | a train feather in raking light
// @render time=1.35
const float CHROMA=1.09;
const float FLEX=.022;
float bell(float x){return exp(-x*x);}


// Defocused train, with distant glints seen through the pupil.
vec3 behind(vec2 p,float t){
    vec2 b=p+vec2(.016*cos(t),.012*sin(t));
    float fog=valueNoise(b*2.);
    vec3 c=mix(vec3(.001,.003,.008),vec3(.019,.092,.077),fog*fog);
    for(int i=0;i<3;i++){
        float k=float(i);
        float a=b.x+.32*b.y-1.43*k+1.35+.29*sin(2.*b.y+k);
        float v=a+.43*b.y*b.y;
        float f=valueNoise(vec2(v*13.,k*4.));
        c+=bell(a*2.)*vec3(.018,.039,.025)*f*f*f;
        c+=bell((a-.37)*10.)*vec3(.08,.05,.018)*fog;
    }
    for(int i=0;i<32;i++){
        vec3 h=hash32(vec2(float(i),18.));
        float r=length(b-(h.xy-.5)*vec2(4.,2.4));
        c+=mix(vec3(.033,.109,.111),vec3(.27,.17,.061),h.x)*h.z*h.z*
           (1.-smoothstep(.035+.06*h.z,.087+.06*h.z,r));
    }
    return c;
}

// Material coordinates. Each barb leaves the taper, bows out and curls back.
vec3 vane(vec2 p,float t,vec3 bg,float px){
    float y=p.y;
    float side=sign(p.x);
    float x=abs(p.x);
    float base=max(-y-.29,0.);
    float flow=x*(1.+.42*y*y+.18*y+.08*x*x)+.66*base*base;
    flow+=x*(.042*sin(5.*y+side*4.*x)+.011*sin(13.*x+9.*y));
    float grid=flow*43.+.32*side;
    grid+=.55*valueNoise(vec2(grid*.31,y*2.+side*9.))+.13*sin(grid*.62+y*8.);
    // Longer free ends separate in uneven locks as the feather flexes.
    float freeEnd=smoothstep(.45,1.04,flow+.63*max(y,0.));
    grid+=freeEnd*(1.08*sin(.32*grid+5.*y+.21*sin(t+y))+
          .73*sin(.17*grid-9.*y)+.22*sin(.66*grid+13.*y));
    float id=floor(grid);
    vec3 h=hash32(vec2(id,side));
    float u=fract(grid)-.5;
    float tip=1.03+.33*h.z-.26*id/43.+.12*sin(id*1.7);
    float taper=1.-smoothstep(tip-.32,tip,y);
    float density=1.-smoothstep(.64,1.37,flow);
    float reach=taper*(.14+.86*density)*(.96+.11*h.y)*(1.-freeEnd*.58*h.x);
    float w=max(.02,reach);
    float v=u/w;
    float aa=px*43.*(1.+.42*y*y+1.3*base);
    float along=y*91.+h.x*78.+id*.71;
    float teeth=along-1.03*abs(u)+.14*sin(1.51*along);
    float fringe=.5+.5*cos(6.2831853*teeth);
    float rib=bell((v+.036)*12.);
    float edge=abs(u)-.49*reach-.038*fringe*reach;
    float halfWidth=min(.49,.5*aa);
    float mask=(1.-smoothstep(-halfWidth,halfWidth,edge))*smoothstep(0.,.09,reach);
    mask*=min(1.,reach/max(.01,aa));
    float fleck=valueNoise(vec2(id*17.,along*1.59));
    float glint=valueNoise(vec2(id*8.,along*.105));
    float angle=.43*sin(t-.94)+.29*cos(4.*y+2.*p.x)+.24*side;
    float radial=length(vec2(p.x*1.24,y*(1.-.18*y)));
    float r=radial+.048*(h.x-.5)+.027*(glint-.5)+.008*sin(y*22.+9.*p.x);
    vec3 dye=mix(vec3(.014,.078,.045),vec3(.071,.32,.175),h.y);
    dye=mix(dye,vec3(.42,.51,.086),bell((r-.77)*12.));
    dye=mix(dye,vec3(.48,.18,.044),1.-smoothstep(.63,.68,r));
    dye=mix(dye,vec3(1.,.56,.082),bell((r-.545)*26.));
    dye=mix(dye,vec3(.022,.10,.052),bell((r-.49)*38.));
    dye=mix(dye,mix(vec3(.013,.17,.65),vec3(.016,.76,.58),smoothstep(.28,.47,r+.06*angle)),1.-smoothstep(.455,.483,r));
    float eye=length(vec2(p.x*1.19,y+.052+.128*bell(p.x*8.)))+.012*(glint+h.x-1.);
    dye=mix(dye,vec3(.003,.005,.035)+vec3(.002,.022,.14)*smoothstep(.18,.29,eye),1.-smoothstep(.265,.302,eye));

    float sweep=.94*sin(t-.74);
    float s=CHROMA*smoothstep(-.62,.31,sweep+p.x+.25*y);
    float lobe=bell((p.x-.29*angle+.31*y-.12+.15*(h.y-.5))*2.9);
    float flash=bell((angle-.45*p.x+.44*(h.x-.5)+.34*(glint-.5))*5.);
    float light=.14+1.22*lobe+1.99*flash;
    float band=bell((r-.57)*12.);
    light+=band*(.44+2.15*bell((y+.32*sin(t))*5.));
    float facets=(.55+.92*fleck)*(.42+.98*fringe)*(.53+.96*glint);
    float relief=.46+.67*bell(v*2.4)-.74*bell((v-.073)*12.);
    vec3 color=max(vec3(0.),saturation(dye,s))*light*facets*relief;
    // Narrow, broken highlights on the lit shoulder of each keratin ridge.
    color+=vec3(.97,.92,.69)*bell((v+.14)*15.)*bell((angle+.45*(h.z-.5)-.14)*9.)
           *(.06+fleck)*(.16+band+.46*freeEnd);
    color+=rib*(.011+.092*flash+.35*band*glint)*vec3(1.,.77,.48);
    color+=vec3(.87,.98,1.)*flash*pow(fleck,5.)*fringe*.48*smoothstep(.17,.39,r);
    vec3 result=mix(bg*(1.-.87*density*taper),color,mask);

    float shaft=.024*max(0.,-y-.18);
    float d=x-shaft;
    float a=p.x/max(.0001,shaft);
    float grain=valueNoise(vec2(p.x*490.,y*6.));
    vec3 quill=vec3(.7,.44,.16)*(.18+.61*bell((a+.38)*1.8))*(.57+.58*grain);
    quill+=vec3(.57,.41,.24)*bell((a+.51)*12.)*(.3+grain);
    result*=1.-.78*bell((d-.002)*98.)*smoothstep(.0,.009,shaft);
    return mix(result,quill,(1.-smoothstep(-px,px,d))*smoothstep(0.,.004,shaft));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*fract(iTime/3.);
    float px=2./iResolution.y;
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 bg=behind(uv,t);
    vec3 sum=vec3(0.);
    // Tilted focal plane through the ocellus. Fixed aperture samples avoid temporal grain.
    float blur=smoothstep(.49,1.69,length((uv-vec2(.21,.055))*vec2(.89,1.22)));
    for(int i=0;i<16;i++){
        float a=float(i)*2.399963;
        vec2 disk=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/16.);
        vec2 q=uv+disk*(.62*px+.008*blur*blur);
        vec2 p=mat2(.565,.82509,-.82509,.565)*(q-vec2(.21,.055))*.94;
        p.x+=.058*p.y*p.y+FLEX*sin(t-1.3*p.y)*(1.+.45*p.y);
        vec3 c=vane(p,t,bg,px*.27+.0016*blur*blur)*(max(.1,1.27-.21*dot(q,q)));
        sum+=c/(1.+c);
    }
    fragColor=vec4(linearToSrgb(sum/16.),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
