#version 300 es
// float sdGyroid(vec3 p, float scale, float t) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-091-sdGyroid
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

// ---- shader-skills library: sdf3d ----
// Gyroid sheet with cell scale `scale` and half-thickness t. The infinite triply-periodic surface sin x cos y + sin y cos z + sin z cos x = 0. Intersect with a bounding shape.
float sdGyroid(vec3 p, float scale, float t) {
    p *= scale;
    float g = dot(sin(p), cos(p.yzx));
    return (abs(g) / scale - t) * 0.57735027;
}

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
// THE NIGHT NURSERY | lantern morels
// @render time=0.45
const float frequency=17.5;
const float wall=.031;
float phase;
float sizeAt(vec3 p){return p.x>.19?.66:(p.x< -1.06?.39:1.);}
vec3 localP(vec3 p,float s){
    p-=s>.9?vec3(-.394,-1.16,0):s>.6?vec3(.54,-1.04,.24):vec3(-1.29,-1.25,.06);
    p/=s;
    p.x+=p.y*(s>.9?.093:s>.6?-.18:.14)+.033*sin(p.y*3.+s);
    p.y-=1.41;
    return p;
}
float envelope(vec3 q){
    return length(q*vec3(1.,.62,1.))-.487+.084*q.y+.018*sin(q.y*9.+q.x*5.)*sin(q.z*10.+q.x*6.);
}
float pulse(vec3 q,float s){
    float v=.5+.5*cos(phase-3.9*q.y+6.*s+q.x);
    return v*v*v;
}
float bed(vec3 p){
    return p.y+1.14-.105*p.x+.28*p.z*p.z;
}
vec2 map(vec3 p){
    float s=sizeAt(p);
    vec3 q=localP(p,s);
    // Smooth intersection rolls the exposed lips of the sheet.
    float b=envelope(q)+.006*sin(q.x*42.)*sin(q.y*39.)*sin(q.z*42.);
    vec3 w=q+.048*sin(q.zxy*6.+s*8.)+.012*sin(q.yzx*16.);
    w.y*=.81;
    float sheet=sdGyroid(w+s,frequency,wall+.004*sin(q.z*17.+q.x*13.));
    float h=max(.0,.026-abs(sheet-b));
    float cap=max(sheet,b)+h*h/.104;
    vec2 a=q.xz+.004*sin(q.zx*87.+q.y*4.);
    float stem=max(length(a)-.139-.052*q.y*q.y-.014*sin(q.y*9.),q.y+.46);
    vec2 d=vec2(min(cap,stem)*s,stem<cap?2.:1.);
    d.x=min(d.x,.032+min(abs(p.x-.19),abs(p.x+1.06)));
    float y=bed(p);
    if(y<.48 && y>-.05){
        float soil=y-.15*valueNoise(p*vec3(3,2,4))-.062*valueNoise(p*vec3(17,6,17))-.037*valueNoise(p*vec3(68,12,68));
        if(soil<d.x)d=vec2(soil*.63,3.);
        vec2 cell=floor(p.xz*8.);
        vec3 r=hash33(vec3(cell,17));
        vec2 m=(fract(p.xz*8.)-.5)*.125;
        float top=.123+.285*r.x*r.x;
        // Keep each fruiting stalk inside its own patch, clear of the stipes.
        vec3 root=vec3((cell.x+.5)*.125,-.95,(cell.y+.5)*.125);
        float rs=sizeAt(root);
        if(r.z<.28 || length(localP(root,rs).xz)*rs<.27*rs+.04)top=.055;
        m+=.043*(r.yz-.5)+y*vec2(.048*sin(9.*r.z)+.018*sin(phase+4.*p.x),.038*cos(6.*r.y));
        float stalk=max(length(m)-.0035,abs(y-top*.5)-top*.5);
        float bud=length(vec3(m,(y-top)*.5))-.009*(.85+.44*r.z);
        float sprout=min(stalk,bud);
        // Bound the step into adjacent patches even when this one is empty.
        sprout=min(sprout,.006+.125*min(.5-abs(fract(p.x*8.)-.5),.5-abs(fract(p.z*8.)-.5)));
        if(sprout<d.x)d=vec2(sprout,bud<stalk?5.:4.);
    }
    if(y<=-.05)return vec2(y,3.);
    d.x=min(d.x,max(.025,(y-.43)*.55));
    return d;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00065,0);
    return normalize(vec3(map(p+e.xyy).x-map(p-e.xyy).x,map(p+e.yxy).x-map(p-e.yxy).x,map(p+e.yyx).x-map(p-e.yyx).x));
}
// Defocused cedar grove
vec3 grove(vec2 uv){
    vec2 a=uv+vec2(.19*uv.y,0);
    float haze=exp(-1.45*length(uv-vec2(-1.,.74)));
    float wood=valueNoise(a*vec2(4.,.46))*.72+.28*valueNoise(a*vec2(14.,2.));
    vec3 c=vec3(.004,.012,.02)+vec3(.26,.53,.59)*haze*wood*wood;
    for(int i=0;i<74;i++){
        vec3 h=hash33(vec3(i,14,31));
        vec2 pt=h.xy*vec2(4.,2.)-vec2(2.,.84);
        float d=length(uv-pt);
        float radius=.014+.12*h.z;
        c+=vec3(.77,.91,.65)*(1.-smoothstep(radius*.64,radius+.023,d))*haze*h.y*wood;
    }
    float mist=valueNoise(uv*3.+vec2(0.,.07*sin(phase)));
    return c*smoothstep(-1.1,.22,uv.y)+vec3(.014,.043,.038)*mist*exp(-5.*abs(uv.y+.48));
}
// Sparse spore clouds lofted from the two open crowns. Fade each cohort
// at both ends of its flight so the wrapped age has no visible seam.
vec3 spores(vec2 uv){
    vec3 c=vec3(0);
    for(int j=0;j<54;j++){
        vec3 seed=hash33(vec3(j,45,8));
        float age=fract(phase/6.2831853+seed.x);
        vec2 a=j<26?vec2(-.48,.72):vec2(.65,.26);
        a+=vec2((seed.y-.5)*.32+age*(.34+seed.z*.41),age*(.47+seed.y*.37));
        a.y+=.034*sin(phase+seed.y*13.);
        float d=length(uv-a);
        float r=.002+seed.z*seed.z*.009;
        float k=smoothstep(.0,.24,age)*(1.-smoothstep(.46,1.,age));
        c+=vec3(1.,.52,.145)*k*(.62*(1.-smoothstep(.0,r+.004,d))+.069*exp(-68.*d));
    }
    return c;
}
vec3 scene(vec2 uv,vec2 aperture,vec3 forest){
    vec3 ro=vec3(aperture,5.6),rd=normalize(vec3(uv.x,uv.y-.045,-4.42)-vec3(aperture*.84,0));
    float t=4.08;
    vec2 hit;
    // Integrate a thin scattering halo in front of the luminous walls.
    float halo=0.;
    for(int i=0;i<320;i++){
        vec3 pos=ro+rd*t;
        hit=map(pos);
        float scaleHere=sizeAt(pos);
        vec3 nearQ=localP(pos,scaleHere);
        float gap=max(0.,envelope(nearQ));
        float falloff=smoothstep(.0,.147,min(abs(pos.x-.19),abs(pos.x+1.06)));
        halo+=min(hit.x*.75,.19)*exp(-9.*gap)*(.048+pulse(nearQ,scaleHere))*falloff;
        if(hit.x<.00046||t>7.25)break;
        t+=hit.x*.75;
    }
    vec3 air=vec3(.155,.035,.004)*halo;
    if(hit.x>=.00046||t>7.25)return forest+air;
    vec3 p=ro+rd*t,n=normalAt(p);
    float s=sizeAt(p);
    vec3 q=localP(p,s);
    vec3 l=normalize(vec3(-.78,1.,-.49));
    float sh=1.,r=.009;
    for(int i=0;i<36;i++){
        float d=map(p+n*.003+l*r).x;
        sh=min(sh,7.*d/r);
        if(sh<.01||r>1.)break;
        r+=clamp(d,.003,.09);
    }
    sh=clamp(sh,0.,1.);
    float ao=clamp(.08+3.*map(p+n*.15).x+8.*map(p+n*.049).x+21.*map(p+n*.014).x,.08,1.);
    float grain=valueNoise(p*135.);
    float fleck=valueNoise(p*47.);
    float power=pulse(q,s);
    vec3 honey=vec3(1.,.215,.023);
    vec3 base=vec3(.55,.206,.048);
    vec3 lum=vec3(0);
    if(hit.y==1.){
        float depth=-envelope(q);
        base*=mix(vec3(1.22,1.6,2.),vec3(.45,.22,.13),smoothstep(-.01,.037,depth));
        lum=honey*(.3+4.1*power)*smoothstep(.0,.165,depth)*(.54+.7*fleck);
        lum+=vec3(.29,.043,.004)*power;
        float lip=exp(-105.*abs(depth-.014));
        lum+=vec3(.46,.118,.009)*lip*(power+.17)*(.5+grain);
        base*=.56+.89*fleck;
    }else if(hit.y==2.){
        float fiber=valueNoise(q*vec3(145,9,145));
        base=vec3(.85,.63,.36)*(.26+.96*fiber);
        lum=honey*(.16+.53*power)*exp(4.4*(q.y+.47));
    }else{
        base=mix(vec3(.033,.044,.009),vec3(.32,.42,.055),fleck*fleck);
        if(hit.y==5.)base=vec3(.52,.19,.036);
        float spill=0.;
        for(int j=0;j<3;j++){
            float sizeJ=j==0?1.:j==1?.66:.39;
            vec3 offset=localP(p,sizeJ);
            spill+=exp(-4.1*length(offset.xz))*(.24+pulse(vec3(offset.x,-.52,offset.z),sizeJ));
        }
        lum=vec3(1.,.33,.035)*.56*spill*(.24+ao)*(.4+grain);
    }
    vec3 key=vec3(4.,5.,5.3)*sh;
    vec3 lighting=vec3(.145,.206,.25)*(.65+.35*n.y)+key*max(0.,dot(n,l));
    float spec=pow(max(0.,dot(n,normalize(l-rd))),32.);
    vec3 c=base*(.45+.72*grain+.32*fleck)*ao*lighting+lum;
    c+=key*spec*.24*(grain+.1);
    c+=vec3(.19,.28,.36)*pow(clamp(1.+dot(n,rd),0.,1.),3.)*ao*max(0.,n.y+.3);
    vec3 edgeLight=normalize(vec3(1.,.32,-.48));
    float edge=max(0.,dot(n,edgeLight));
    c+=vec3(.15,.24,.29)*ao*edge*edge*(.35+grain)*smoothstep(.0,.52,1.+dot(n,rd));
    return mix(c,forest,smoothstep(5.9,7.25,t))+air;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=6.2831853*fract(iTime/3.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0),forest=grove(uv)+spores(uv);
    for(int i=0;i<9;i++){
        vec2 h=(vec2(i%3,i/3)-1.)*.667;
        c+=tonemapAgXPunchy(scene(uv+h/iResolution.y,vec2(-h.y,h.x)*.055,forest)*1.66);
    }
    fragColor=vec4(linearToSrgb(c/9.)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
