#version 300 es
// float calcAO(vec3 p, vec3 n, float scale) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/raymarch/fn-162-calcAO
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
// Nocturne — player piano
// @render time=1.2
#define DEBUG_MODE 0

// Library code below is bundled from shader-skills (MIT): https://github.com/gokayfem/shader-skills
// ---- shader-skills library: hash ----
// PCG-style 1D integer hash.
uint pcgHash(uint v) {
    uint state = v * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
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

// ---- shader-skills library: sdf3d ----
// Box with rounded edges. The outer size stays b; r is the edge radius (r <= min(b)).
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

// ---- shader-skills library: raymarch ----
#define ZERO (min(iFrame, 0))
vec2 map(vec3 p);
const int RAYMARCH_MAX_STEPS = 256;
// Sphere-trace from ro along unit rd between tmin and tmax. Returns vec3(t, materialId, stepCount). t is -1 on a miss. The hit threshold grows with t (about one pixel's footprint), so distant surfaces don't burn steps. stepScale is 1 for exact or bound fields. Use < 1 (e.g. 0.6) when map() has Lipschitz > 1 (displacement, warps, twist).
vec3 raymarch(vec3 ro, vec3 rd, float tmin, float tmax, float stepScale) {
    float t = tmin;
    for (int i = ZERO; i < RAYMARCH_MAX_STEPS; i++) {
        vec2 h = map(ro + rd * t);
        if (abs(h.x) < max(0.0002 * t, 1e-5)) return vec3(t, h.y, float(i));
        t += h.x * stepScale;
        if (t > tmax) break;
    }
    return vec3(-1.0, -1.0, float(RAYMARCH_MAX_STEPS));
}
// Surface normal from 4 tetrahedral samples (cheaper than 6 central differences, and still centered). eps should scale with distance, e.g. 0.0005 * t: that filters distant detail and avoids sparkling.
vec3 calcNormal(vec3 p, float eps) {
    vec3 n = vec3(0.0);
    for (int i = ZERO; i < 4; i++) {
        vec3 e = 0.5773 * (2.0 * vec3((((i + 3) >> 1) & 1), ((i >> 1) & 1), (i & 1)) - 1.0);
        n += e * map(p + e * eps).x;
    }
    return normalize(n);
}
// Ambient occlusion from 5 distance samples along the normal. Compares the expected distance with the actual one. scale is the sampling reach in scene units (about 0.12 for a unit-sized object). Returns 0 (occluded) .. 1 (open).
float calcAO(vec3 p, vec3 n, float scale) {
    float occ = 0.0;
    float weight = 1.0;
    for (int i = ZERO; i < 5; i++) {
        float h = 0.01 + scale * float(i) / 4.0;
        float d = map(p + h * n).x;
        occ += (h - d) * weight;
        weight *= 0.95;
    }
    return clamp(1.0 - 3.0 * occ / max(scale / 0.12, 1e-3), 0.0, 1.0);
}

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Primary ray direction for screen point uv. focal is about 1.5-2.5 for natural framing (see fovToFocal).
vec3 cameraRay(mat3 cam, vec2 uv, float focal) {
    return normalize(cam * vec3(uv, focal));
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
const int samples=20;
const float aperture=.028;
const float reach=.22;
const float pitch=.32;
float phase;

float stroke(float start){
    float t=fract((phase-start)/3.)*3.;
    return smoothstep(0.,.105,t)*(1.-smoothstep(.31,.52,t));
}
float play(float k){
    if(k==-2.)return stroke(.0)+stroke(1.5);
    if(k==-1.)return stroke(.375)+stroke(2.625);
    if(k==0.)return stroke(.75)+stroke(2.25);
    if(k==2.)return stroke(1.125);
    if(k==1.)return stroke(1.875);
    return 0.;
}
bool sharpKey(float k){
    float s=mod(k+3.,7.);
    return s!=2. && s!=6.;
}
vec2 nearer(vec2 a,float d,float m){
    return d<a.x?vec2(d,m):a;
}
// Pivot behind the nameboard. Inverse rotation into each moving lever.
vec3 lever(vec3 p,float angle){
    p.z+=1.7;
    p.yz=mat2(cos(angle),-sin(angle),sin(angle),cos(angle))*p.yz;
    p.z-=1.7;
    return p;
}
float accidental(float k){
    return k==.5?stroke(1.46):k==-1.5?stroke(.04):k==1.5?stroke(2.24):0.;
}
vec2 map(vec3 p){
    vec2 h=vec2(p.y+.56,0.);
    h=nearer(h,sdRoundBox(p-vec3(0,.72,-1.22),vec3(16,.68,.22),.026),3.);
    h=nearer(h,sdRoundBox(p-vec3(0,.072,-.99),vec3(16,.042,.010),.01),4.);
    h=nearer(h,sdRoundBox(p-vec3(0,.169,-1.),vec3(16,.013,.011),.01),5.);
    h=nearer(h,sdRoundBox(p-vec3(0,-.51,1.29),vec3(16,.20,.19),.029),3.);
    h=nearer(h,sdRoundBox(p-vec3(0,-.316,1.21),vec3(16,.01,.011),.008),5.);
    float id=floor(p.x/pitch+.5);
    for(int j=-1;j<=1;j++){
        float k=id+float(j);
        vec3 q=lever(p,.05*play(k));
        q.x-=k*pitch;
        float left=sharpKey(k-1.)?.094:0.;
        float right=sharpKey(k)?.094:0.;
        float front=sdRoundBox(q-vec3(0,-.021,.716),vec3(.155,.021,.359),.009);
        float body=sdRoundBox(q-vec3(0,-.206,.702),vec3(.153,.166,.345),.008);
        float back=sdRoundBox(q-vec3(.5*(left-right),-.187,-.359),
                    vec3(.155-.5*(left+right),.187,.74),.006);
        h=nearer(h,min(body,min(front,back)),1.);
        if(sharpKey(k)){
            vec3 b=lever(p,.054*accidental(k+.5))-vec3((k+.5)*pitch,-.071,-.308);
            b.x*=1.+.60*max(b.y-.08,-.14);
            b.z+=.105*max(b.y-.085,0.);
            h=nearer(h,sdRoundBox(b,vec3(.085,.261,.640),.018),2.);
        }
    }
    return h;
}
float lobe(vec3 a,vec3 b,float gloss){
    return pow(max(0.,dot(a,b)),gloss);
}
// A tall divided studio window at the far end of the keyboard
vec3 room(vec3 p,vec3 r,float blur){
    vec2 w=p.yz+(3.8-p.x)*r.yz/max(.06,r.x);
    vec2 edge=abs(w-vec2(2.4,-4.2))-vec2(1.72,2.42);
    float frame=max(edge.x,edge.y);
    frame=max(frame,.065-abs(w.x-2.9));
    frame=max(frame,.045-abs(w.y+2.64));
    frame=max(frame,.045-abs(w.y+4.64));
    float glass=1.-smoothstep(-blur,blur,frame);
    return vec3(.09,.07,.05)+vec3(3.,4.7,6.8)*glass*smoothstep(.05,.4,r.x)
        +vec3(5.,2.7,1.)*lobe(r,normalize(vec3(-.68,.31,.74)),15.);
}
float wood(vec2 st){
    st.y+=.017*sin(4.*st.x+1.4*sin(st.x*2.))+.023*valueNoise(st*vec2(5.,12.));
    float rings=st.y*91.+6.*valueNoise(st*vec2(1.2,9.));
    float grain=.25+.36*sin(rings)+.27*sin(2.08*rings);
    return .38+.35*grain+.46*valueNoise(st*vec2(9.,190.))+.24*valueNoise(st*vec2(50.,410.));
}
// Fine gold stem and paired leaves let into the fallboard
float vine(vec2 p){
    p.x=abs(p.x);
    p.y-=.337+.031*sin(p.x*6.);
    float d=abs(p.y)-.003;
    float u=mod(p.x,.221)-.11;
    float bud=length(vec2(u-.065,abs(p.y)-.021))-.008;
    d=min(d,bud);
    vec2 q=vec2(u,abs(p.y)-.034);
    q=mat2(.84,-.543,.543,.84)*q;
    float leaf=abs(q.y)-.018*(1.-pow(abs(q.x)/.071,1.4));
    d=min(d,max(leaf,.002-abs(q.y)));
    d=min(d,abs(abs(p.y)-.086)-.0018);
    return 1.-smoothstep(-.001,.003,max(d,p.x-1.326));
}
// Distance to the edge of the area light cone, with short steps
// near the tapered key shoulders.
float penumbra(vec3 p,vec3 l,float width,float limit){
    float t=.004, visibility=1.;
    for(int i=ZERO;i<54;i++){
        float d=map(p+l*t).x;
        visibility=min(visibility,d/(width*t));
        if(d<.0001 || t>limit)break;
        t+=clamp(.78*d,.003,.23);
    }
    return smoothstep(.0,1.,visibility);
}
vec3 photo(vec2 uv,vec2 lens){
    vec3 ro=vec3(-2.55,1.87,3.25);
    mat3 cam=cameraMatrix(ro,vec3(-.11,.031,.16),0.);
    vec3 rd=cameraRay(cam,uv,3.85);
    vec3 offset=cam*vec3(lens,0.);
    rd=normalize(rd*4.21-offset);
    ro+=offset;
    vec3 hit=raymarch(ro,rd,.3,16.,.80);
    if(hit.x<0.)return vec3(.006);
    vec3 p=ro+rd*hit.x;
    p+=rd*map(p).x;
    vec3 n=calcNormal(p,.0012);
    float ao=calcAO(p,n,reach);
    if(DEBUG_MODE==5)return vec3(ao);
    float m=hit.y;
    float k=floor(p.x/pitch+.5);
    vec3 q=lever(p,.05*play(k));
    vec2 st=vec2(p.x,q.z-.42*q.y);
    float gold=float(m==5.);
    vec3 base=vec3(.007,.003,.002);
    float gloss=.016, blur=.58;
    vec3 ns=n;
    if(m==1. || m==2.){
        bool dark=m==2.;
        if(dark){
            k=floor(p.x/pitch)+.5;
            q=lever(p,.054*accidental(k));
            st=vec2(p.x,q.z-.64*q.y);
        }
        float age=hash12(vec2(k*2.,13.));
        st.x+=.005*sin(13.*st.y+4.*k)+.009*valueNoise(st*9.);
        vec3 fiber=valueNoiseD(st*vec2(166.,11.));
        vec3 pores=valueNoiseD(st*vec2(230.,185.));
        float wear=smoothstep(.24,.85,valueNoise(st*vec2(12.,6.)));
        float scuff=smoothstep(.81,.99,valueNoise(vec2(st.x+st.y*.24,st.y)*vec2(222.,16.)));
        float line=1.-smoothstep(.0004,.0026,abs(q.z-.41));
        // Cap edges retain amber varnish outside the polished finger path.
        float edge=abs(p.x-k*pitch);
        float rim=smoothstep(.122,.156,edge+.012*(fiber.x-.5));
        float checks=smoothstep(.84,.99,valueNoise(vec2(st.x*270.,st.y*6.)));
        float stain=.28*rim+.18*checks+age*.38+.32*fiber.x+.14*wear+.11*pores.x;
        base=mix(vec3(.91,.802,.60),vec3(.53,.321,.118),stain);
        base*=1.-.34*line-.18*scuff-.21*checks;
        if(dark)base=vec3(.018,.013,.009)*(.5+fiber.x+wear+.55*pores.x+scuff);
        ns=normalize(n+vec3(fiber.y,0.,.24*fiber.z)*.009+
            vec3(pores.y,0.,pores.z)*(.004+.008*wear));
        gloss=dark?.057:.035;
        blur=(dark?.13:.32)+.32*wear+.14*scuff;
    }
    if(m==3.){
        vec2 board=vec2(p.x,p.y+p.z);
        base=vec3(.098,.021,.009)*pow(max(.04,wood(board)),2.);
        if(p.z<-.95)gold=vine(p.xy);
        gloss=.05;
        blur=.14;
    }
    if(m==4.){
        base=vec3(.57,.007,.014)*(.35+valueNoise(p.xy*305.));
        gloss=.001;
    }
    vec3 l=normalize(vec3(.98,.57,.25));
    float sh=penumbra(p+.002*n,l,.245,2.4);
    vec3 r=reflect(rd,ns);
    vec3 key=vec3(4.6,3.07,1.53)*sh;
    float pool=.08+.92*exp(-3.15*pow(abs(p.x-.66*p.z+.17),2.));
    key*=pool;
    float glint=lobe(r,l,84.);
    vec3 fill=vec3(.24,.34,.54)*(.57+.43*n.y)+vec3(.14,.065,.029)*max(0.,n.z);
    vec3 col=base*(fill*ao*ao+key*max(0.,dot(ns,l)));
    float fresnel=gloss+.38*pow(1.-clamp(dot(n,-rd),0.,1.),5.);
    vec3 env=room(p,r,blur);
    float visibility=penumbra(p+n*.003,r,.118,1.55);
    env=mix(vec3(.042,.034,.028),env,visibility);
    col+=fresnel*(env*ao+key*glint*31.);
    return mix(col,vec3(.94,.52,.135)*(env*.54+key*(.2+6.*glint)+.24)*ao,gold);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=mod(iTime,3.);
    vec3 col=vec3(0);

    for(int i=0;i<samples;i++){
        float a=2.399963*float(i);
        vec2 lens=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/float(samples));
        vec2 uv=(2.*(fragCoord+fract(float(i)*vec2(.55,.35))-.475)-iResolution.xy)/iResolution.y;
        vec3 c=photo(uv,aperture*lens);
        if(DEBUG_MODE==5) col+=c;
        else col+=tonemapAgX(c*1.32/(1.+.22*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(col/float(samples)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
