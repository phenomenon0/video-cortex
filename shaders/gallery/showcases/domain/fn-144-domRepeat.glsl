#version 300 es
// vec3 domRepeat(vec3 p, vec3 s) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/domain/fn-144-domRepeat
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
// Random vec2 in [0,1)^2 for an integer-valued 2D input.
vec2 hash22(vec2 p) {
    ivec2 q = ivec2(floor(p));
    return uintToUnit(pcg3d(uvec3(q.x, q.y, 0x2545u))).xy;
}
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }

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

// ---- shader-skills library: domain ----
// Cell index for repetition with period s (integer-valued; use with hash functions).
float domRepeatId(float p, float s) { return floor(p / s + 0.5); }
vec2 domRepeatId(vec2 p, vec2 s) { return floor(p / s + 0.5); }
vec3 domRepeatId(vec3 p, vec3 s) { return floor(p / s + 0.5); }
// Infinite repetition with period s. Returns the local coordinate centered in its cell. Exact only while each instance stays inside its own cell. For instances that vary per cell or overhang, evaluate the 2 or 3 neighboring cells too (see references/sdf-library-guide.md).
float domRepeat(float p, float s) { return p - s * floor(p / s + 0.5); }
vec2 domRepeat(vec2 p, vec2 s) { return p - s * floor(p / s + 0.5); }
vec3 domRepeat(vec3 p, vec3 s) { return p - s * floor(p / s + 0.5); }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader-skills library: tonemap ----
// AgX with the "punchy" look (more contrast and saturation) for stylized art.
vec3 tonemapAgXPunchy(vec3 c) {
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
    c = pow(max(c, 0.0), vec3(1.35));
    float luma = dot(c, vec3(0.2126, 0.7152, 0.0722));
    c = luma + 1.4 * (c - luma);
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
// Plum rain | a lantern procession
// @render time=1.2
const vec3 pitch=vec3(2.75,2.95,2.55);
const float swing=.092;
const float aperture=.19;
float phase;
mat2 twist(float a){return mat2(cos(a),-sin(a),sin(a),cos(a));}
float boxR(vec2 p,vec2 b,float r){
    vec2 d=abs(p)-b+r;
    return length(max(d,0.0))+min(max(d.x,d.y),0.0)-r;
}
float wave(vec3 id){return phase+id.x*.83-id.z*1.4+id.y*.6;}
vec3 lamp(vec3 p,out vec3 id){
    vec3 q=domRepeat(p,pitch);
    id=domRepeatId(p,pitch);
    q.y-=.985;
    q.xy=twist(swing*sin(wave(id)))*q.xy;
    q.y+=.985;
    return q;
}
float hoops(vec3 q){return q.y*120.+.29*sin(9.*q.x+q.z*4.+q.y*5.)+.15*sin(13.*q.y);}
vec2 field(vec3 p){
    vec3 id;
    vec3 q=lamp(p,id);
    // Leave a single pendant in front of the processional rows.
    if(dot(id,id)>.5)return vec2(min(.29,length(vec2(length(p.xz),max(.98-p.y,0.)))-.008),2.);
    float r=length(q.xz),y=abs(q.y);
    float skin=length(vec2(r,max(y-.215,0.)))-.59+.003*cos(hoops(q));
    float cap=boxR(vec2(r,y-.752),vec2(.322,.068),.013);
    cap=min(cap,boxR(vec2(r,y-.805),vec2(.339,.017),.007));
    cap=min(cap,boxR(vec2(r,y-.693),vec2(.344,.014),.005));
    cap=min(cap,boxR(vec2(r,y-.83),vec2(.239,.013),.009));
    cap=min(cap,boxR(vec2(r,y-.853),vec2(.062,.024),.009));
    float ring=length(vec2(length(vec2(q.x,y-.922))-.064,q.z))-.009;
    float wire=length(vec2(length(p.xz),max(.981-p.y,0.)))-.008;
    wire=min(wire,boxR(vec2(length(p.xz),p.y-1.01),vec2(.016,.027),.004));
    float brass=min(ring,min(length(vec2(r-.324,y-.774))-.006,length(vec2(r-.34,y-.695))-.008));
    float d=min(min(skin,cap),min(wire,brass));
    return vec2(d,d==skin?1.:(d==brass?3.:2.));
}
// Sumi strokes taper from a to b.
float ink(vec2 p,vec2 a,vec2 b,float w){
    vec2 v=b-a;
    float t=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    return length(p-a-t*v)-w*(1.-.56*t);
}
vec3 blossom(vec3 c,vec2 p,float s,float turn){
    p=twist(turn)*p;
    p.y*=1.+.21*cos(turn);
    float a=atan(p.y,p.x+.00001),r=length(p)/s;
    float petal=cos(5.*a);
    float d=r-.82-.19*petal+.09*smoothstep(.86,1.,petal);
    vec3 silk=mix(vec3(.18,.004,.002),vec3(.98,.105,.058),r*.87+.13*cos(15.*a));
    silk*=.85+.15*cos(25.*a+turn);
    silk=mix(silk,vec3(.98,.64,.19),1.-smoothstep(.045,.115,length(vec2(r-.38,.37*sin(a*4.)))));
    return mix(c,silk,1.-smoothstep(-.003,.003,d*s));
}
vec3 painting(vec2 p,float fiber){
    p+=.004*(vec2(valueNoise(p*62.),fiber)-.5);
    float d=ink(p,vec2(-1.,-.51),vec2(-.39,-.19),.084);
    d=min(d,ink(p,vec2(-.41,-.2),vec2(-.17,-.14),.045));
    d=min(d,ink(p,vec2(-.18,-.14),vec2(.055,.104),.031));
    d=min(d,ink(p,vec2(.042,.094),vec2(.36,.203),.015));
    d=min(d,ink(p,vec2(.35,.20),vec2(.62,.41),.008));
    d=min(d,ink(p,vec2(-.37,-.18),vec2(-.31,.097),.021));
    d=min(d,ink(p,vec2(-.31,.09),vec2(-.41,.32),.01));
    d=min(d,ink(p,vec2(-.31,.086),vec2(-.15,.285),.009));
    d=min(d,ink(p,vec2(-.1,-.057),vec2(.23,-.13),.014));
    d=min(d,ink(p,vec2(.216,-.128),vec2(.46,-.073),.007));
    d=min(d,ink(p,vec2(.077,.111),vec2(.19,.38),.01));
    d=min(d,ink(p,vec2(.23,.159),vec2(.48,.09),.006));
    vec3 c=mix(vec3(.014,.006,.006)*(.3+fiber),vec3(1.),smoothstep(-.003,.003,d));
    c=blossom(c,p-vec2(-.32,.055),.095,1.);
    c=blossom(c,p-vec2(-.406,.244),.057,3.);
    c=blossom(c,p-vec2(-.164,.26),.041,2.);
    c=blossom(c,p-vec2(-.24,-.142),.061,6.);
    c=blossom(c,p-vec2(-.125,-.19),.093,4.);
    c=blossom(c,p-vec2(.027,.062),.097,2.);
    c=blossom(c,p-vec2(.145,.146),.06,5.);
    c=blossom(c,p-vec2(.18,.335),.046,3.);
    c=blossom(c,p-vec2(.224,-.115),.058,1.);
    c=blossom(c,p-vec2(.39,.21),.082,6.);
    c=blossom(c,p-vec2(.5,.295),.05,1.);
    c=blossom(c,p-vec2(.47,-.07),.029,3.);
    c=blossom(c,p-vec2(.45,.102),.037,1.);
    // Vermilion maker's chop with a carved negative-space mark.
    vec2 seal=twist(.075)*(p-vec2(.306,-.326));
    float frame=boxR(seal,vec2(.048,.062),.007);
    float cut=min(abs(abs(seal.x)-.023),abs(seal.y-.024));
    cut=min(cut,min(abs(seal.x)+max(seal.y-.01,0.),abs(seal.y+.022)));
    if(frame<0. && (frame>-.009 || frame<-.015 && cut<.005))
        c=vec3(.48,.018,.003)*(.36+.82*fiber);
    return c;
}
vec3 shade(vec3 p,vec3 rd,float m){
    vec3 id;
    vec3 q=lamp(p,id);
    float y=abs(q.y);
    vec2 h=vec2(.0006,0.);
    vec3 n=normalize(vec3(field(p+h.xyy).x-field(p-h.xyy).x,field(p+h.yxy).x-field(p-h.yxy).x,field(p+h.yyx).x-field(p-h.yyx).x));
    float nv=clamp(-dot(n,rd),0.,1.);
    float rim=pow(1.-nv,3.);
    vec3 refl=reflect(rd,n);
    float a=atan(q.x,-q.z+.00001)+.43+.05*sin(phase-.8);
    vec2 st=vec2(.59*a,q.y);
    float fiber=valueNoise(st*vec2(107.,330.));
    float pulp=.6*valueNoise(st*38.)+.4*valueNoise(st*91.);
    if(m<1.5){
        float rib=.5+.5*cos(hoops(q));
        float density=.8+.57*(fiber-.5)+.51*(pulp-.5)+.24*valueNoise(st*9.);
        vec3 dye=painting(st,fiber);
        float bands=abs(y-.522);
        dye*=.032+.968*smoothstep(.011,.014,bands);
        dye*=.12+.88*smoothstep(.002,.005,abs(bands-.026));
        float heat=exp(-6.6*pow(abs(q.y+.06+.024*sin(phase)),2.)-3.5*pow(abs(st.x-.145),2.));

        vec3 light=mix(vec3(.112,.017,.005),vec3(5.9,2.48,.57),heat)*(.94+.06*sin(3.*phase));
        light*=.27+.73*smoothstep(.0,.13,.69-y);
        vec3 col=dye*light*density*(1.-.58*pow(rib,5.))*(.32+.68*nv);
        col+=vec3(.09,.17,.24)*(.22+rim)*max(.0,-n.x)*density;
        return col;
    }
    float fine=valueNoise(vec2(a*32.,q.y*185.));
    vec3 env=vec3(.008,.006,.005);
    env+=vec3(.55,.85,1.)*pow(max(0.,dot(refl,normalize(vec3(-1.,.55,-.2)))),14.);
    env+=vec3(1.,.29,.055)*pow(max(0.,dot(refl,normalize(vec3(.94,-.3,.2)))),9.);
    env+=vec3(1.,.5,.15)*exp(-60.*abs(refl.y-.04));
    env+=vec3(.5,.21,.05)*exp(-20.*abs(y-.68));
    if(m>2.5)return (env*4.+.15)*vec3(1.,.53,.13)*(.45+fine);
    return env*(.19+rim)*(.8+.4*fine)+vec3(.004,.002,.002);
}
// Distant rows, projected through a finite aperture. Stagger each course.
vec3 festival(vec3 ro,vec3 rd){
    vec3 sky=vec3(.004,.023,.043)*(.8+.6*rd.y);
    vec3 c=sky;
    for(int i=10;i>=1;i--){
        float z=float(i)*pitch.z;
        // Enter the front half of each slab. Local z gives the
        // distance left to its center plane, independent of slab index.
        vec3 p=ro+rd*((z-.48-ro.z)/rd.z);
        p.xy-=rd.xy*domRepeat(p,pitch).z/rd.z;
        p.xy+=vec2(.5,1.12)*float(i);
        vec3 id;
        vec3 q=lamp(p,id);
        vec3 seed=hash33(id+17.);
        vec2 margin=.5*pitch.xy-abs(p.xy-id.xy*pitch.xy);
        float fade=smoothstep(0.,.24,min(margin.x,margin.y));
        vec3 behind=c;
        float blur=min(.56,aperture*z*.33);
        vec2 silhouette=vec2(q.x,max(abs(q.y)-.21,0.));
        // Closest approach to a vertical capsule along the oblique ray.
        silhouette.x*=max(.70,rd.z/length(rd.xz));
        float d=length(silhouette)-.57;
        float radius=.59+blur;
        float alpha=1.-smoothstep(-blur,blur,d);
        float hot=exp(-dot(q.xy,q.xy)*3./(radius*radius));
        float power=(.08+1.3*pow(seed.y,3.))*(.9+.1*sin(3.*phase+seed.z*6.))*(.2+hot);
        vec3 dye=mix(vec3(.88,.025,.003),vec3(1.,.38,.062),step(.77,seed.x));
        vec3 glow=dye*power;
        c=mix(c,mix(sky,glow,exp(-.155*z)),alpha);
        c+=glow*.055*exp(-.17*z);
        // Small strings of warm lights, defocused to the entrance pupil.
        vec2 pt=q.xy-vec2((seed.z-.5)*1.7,.87);
        pt.x*=max(.69,rd.z);
        float disc=length(pt)/max(.08,blur*.86);
        c+=vec3(1.,.48,.14)*(.06+1.7*pow(seed.x,4.))*exp(-.095*z)*
           (1.-smoothstep(.71,1.,disc))*(.55+.5*disc);
        c+=vec3(.5,.14,.025)*exp(-disc*disc*.42-.11*z)*.27;
        c=mix(behind,c,fade);
    }
    return c;
}
vec3 scene(vec2 uv){
    vec3 ro=vec3(-1.65+.065*sin(phase),-.46,-3.65);
    vec3 f=normalize(vec3(.565,0,0)-ro),rt=normalize(cross(vec3(0,1,0),f));
    vec3 rd=normalize(f*3.22+rt*uv.x+cross(f,rt)*uv.y);
    float t=(-.66-ro.z)/rd.z;
    for(int i=0;i<88;i++){
        vec3 p=ro+t*rd;
        if(p.z>.65)break;
        vec2 hit=field(p);
        if(hit.x<.00045)return shade(p,rd,hit.y);
        t+=hit.x*.87;
    }
    vec3 center=vec3(-.985*sin(swing*sin(phase)),0.,0.);
    float halo=length(cross(center-ro,rd));
    return festival(ro,rd)+vec3(.105,.028,.005)*exp(-3.3*halo*halo);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec3 col=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(float(i%2),float(i/2))*.5-.25;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        col+=.25*tonemapAgXPunchy(scene(uv)*exp(-.27*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
