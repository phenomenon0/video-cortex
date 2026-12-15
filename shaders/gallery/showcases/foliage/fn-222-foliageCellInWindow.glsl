#version 300 es
// bool foliageCellInWindow(ivec2 worldCell, ivec2 originCell, ivec2 dim) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-222-foliageCellInWindow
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

// ---- shader-skills library: foliage ----
// Wrap an arbitrary signed world cell index into toroidal texture coordinates [0, dim - 1]. Avoids undefined negative integer modulo in GLSL ES 3.00.
ivec2 foliageToroidalTexel(ivec2 cell, ivec2 dim) {
    ivec2 safeDim = max(dim, ivec2(1));
    ivec2 q = ivec2(floor(vec2(cell) / vec2(safeDim)));
    ivec2 r = cell - q * safeDim;
    if (r.x < 0) r.x += safeDim.x;
    if (r.x >= safeDim.x) r.x -= safeDim.x;
    if (r.y < 0) r.y += safeDim.y;
    if (r.y >= safeDim.y) r.y -= safeDim.y;
    return r;
}
// Test whether worldCell lies inside the active grid window [originCell, originCell + dim). Returns false for newly exposed rows/cols after scroll or all cells after a teleport.
bool foliageCellInWindow(ivec2 worldCell, ivec2 originCell, ivec2 dim) {
    return all(greaterThanEqual(worldCell, originCell))
        && all(lessThan(worldCell, originCell + dim));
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
// Correspondence — a five-column destination register
// @render time=0.18
float rectD(vec2 p,vec2 b,float r){
    vec2 q=abs(p)-b+r;
    return length(max(q,0.0))+min(max(q.x,q.y),0.0)-r;
}
float strokeD(vec2 p,vec2 a,vec2 b){
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0));
}
// Condensed grotesque, coordinates in column pitches.
float letter(vec2 p,int k){
    float x=p.x,y=p.y;
    float stem=rectD(p+vec2(.232,0),vec2(.083,.52),.008);
    float bowl=max(-.232-x,abs(rectD(vec2(max(x,0.),y-.24),vec2(.228,.20),.168))-.08);
    if(k==0 || k==2){
        float d=min(stem,bowl);
        if(k==2)d=min(d,strokeD(p,vec2(.016,.027),vec2(.244,-.51))-.088);
        return d;
    }
    if(k==1)return min(abs(abs(x)-.138+.242*y)-.085,rectD(p+vec2(0,.185),vec2(.18,.079),0.));
    if(k==3)return min(abs(x)-.09,rectD(vec2(x,abs(y)-.448),vec2(.222,.072),0.));
    if(k==4){
        vec2 a=y>0.?p:-p;
        float turn=abs(rectD(a-vec2(0,.258),vec2(.224,.185),.177))-.082;
        return min(max(turn,min(.262-a.y,.80*a.x-.6*a.y+.182)),strokeD(p,vec2(-.149,.105),vec2(.149,-.105))-.085);
    }
    if(k==5)return min(abs(x)-.088,rectD(p-vec2(0,.438),vec2(.336,.082),0.));
    if(k==7)return min(stem,min(strokeD(p,vec2(-.19,-.084),vec2(.26,.53))-.088,strokeD(p,vec2(-.041,.111),vec2(.26,-.54))-.091));
    if(k==8)return min(strokeD(vec2(abs(x),y),vec2(.271,.544),vec2(0.,-.04))-.091,max(abs(x)-.09,y));
    return abs(rectD(p,vec2(.238,.44),.219))-.084;
}
// A column's one-row display scrolls between two records. Both alias
// the same toroidal address. Check ownership before reading its type.
int record(int x,int row){
    ivec2 origin=ivec2(-2,row), dim=ivec2(5,1);
    for(int y=0;y<2;y++){
        ivec2 cell=ivec2(x,y);
        if(foliageCellInWindow(cell,origin,dim)){
            int slot=foliageToroidalTexel(cell-origin,dim).x;
            return y==0 ? slot : (slot==4?6:slot+5);
        }
    }
    return -1;
}
float bell(float x){return exp(-x*x);}
float edge(float d){return 1.-smoothstep(-.002,.002,d);}
float patina(vec2 p){
    return .5*valueNoise(p*12.)+.3*valueNoise(p*42.)+.2*valueNoise(p*130.);
}
vec3 brass(float n,vec2 p){
    float g=valueNoise(p*vec2(24,162))-.5;
    n+=.045*g;
    return vec3(.85,.41,.102)*(.045+.23*max(n,0.)+2.9*bell((n-.54)*8.)+.74*bell((n+.77)*12.))*(.72+.59*g)
        +vec3(.46,.59,.7)*bell((n+.32)*18.)*.46;
}
vec3 screw(vec2 p,float id){
    float r=length(p);
    float a=8.*id;
    vec2 q=mat2(cos(a),sin(a),-sin(a),cos(a))*p;
    float d=rectD(q,vec2(.084,.011),.004);
    float n=dot(p,vec2(-.54,.84))*(6.+8.*smoothstep(.066,.085,r));
    vec3 c=brass(n+.32,p+id)*(.64+.55*patina(p+id));
    c+=.55*bell((d-.003)*330.)*step(q.y,0.);
    c=mix(c,vec3(.014,.007,.003),edge(d));
    return mix(vec3(.006),c,edge(r-.085));
}
vec3 housing(vec2 p){
    float d=rectD(p,vec2(2.555,.812),.087);
    vec2 k=abs(p)-vec2(2.468,.725);
    vec2 normal=sign(p)*normalize(max(k,0.)+1e-6);
    float nl=dot(normal,vec2(-.46,.88));
    float m=patina(p);
    float grain=valueNoise(p*152.);
    float scratch=smoothstep(.72,.92,valueNoise(vec2(p.x*5.,p.y*242.+p.x*34.)))*smoothstep(.45,.78,m);
    float wear=smoothstep(.56,.79,m+.16*grain)*bell((d-.152)*65.);
    float light=.33+1.34*bell((p.x+1.45+.95*p.y)*.6);
    float rail=abs(p.y)-1.254;
    float roll=smoothstep(-.174,.012,rail);
    float spec=bell((p.y-.38*p.x-1.74+.021*grain)*5.);
    vec3 c=mix(vec3(.014,.081,.102),vec3(.14,.082,.031),wear+scratch*.4);
    c*=light*(.63+.62*m+.16*grain)*(1.+roll*sign(p.y)*.65);
    c+=vec3(.95,.88,.71)*(.31*spec+.26*bell((roll-.48)*9.)*step(0.,p.y))*light*(.64+.55*grain);
    // Rolled edge, inset brass strip and a shadowed walnut surround.
    if(rail>0.){
        float grainLine=p.y*73.+3.8*valueNoise(p*vec2(.9,4.))+.42*m;
        grainLine+=2.4*bell(length((p-vec2(.82,-1.57))*vec2(1.52,8.)));
        float pores=valueNoise(vec2(p.x*6.,grainLine*3.));
        c=vec3(.098,.038,.016)*(.48+.12*sin(grainLine)+.09*sin(grainLine*2.8)+.27*m+.59*pores);
        c*=light*(.14+.86*smoothstep(.11,.37,rail));
        if(rail<.144)c=vec3(.004,.005,.005)+.023*bell((rail-.108)*85.);
        if(rail<.09)c=brass(sign(p.y)*(rail-.04)*21.,p)*light*.74;
        if(rail<.014)c*=.13;
    }
    c*=.29+.71*smoothstep(.127,.18+.071*max(-nl,0.),d);
    if(d<.14){
        float n=nl*clamp((d-.086)*21.,-1.,1.)+.106*sin(2.8*p.x+1.4*p.y)+.1*(m-.5);
        c=brass(n+.17,p)*light*(.46+.84*m);
        c*=1.-.84*bell((d-.049)*232.);
        c+=vec3(.92,.73,.45)*light*(.31+.57*m)*bell((d-.058)*244.);
        if(d<.038)c=vec3(.036,.027,.019)*(.6-nl*.56);
    }
    vec2 bolt=abs(p)-vec2(2.82,.69);
    c*=1.-.78*bell(length(bolt-vec2(.022,-.038)*sign(p))/.109);
    if(length(bolt)<.099)c=screw(bolt*sign(p),dot(sign(p),vec2(1.,2.)));
    return c;
}
float plate(vec2 p){
    return rectD(vec2(p.x,abs(p.y)-.36),vec2(.463,.35),.034);
}
vec3 printFace(vec2 p,int key,float tilt,float shadow,float col){
    float d=plate(p);
    vec2 s=p+vec2(col,2.3*float(key));
    float m=patina(s);
    float g=valueNoise(s*148.);
    float scuff=smoothstep(.80,.975,valueNoise(vec2(s.x*135.+s.y*46.,s.y*7.)))*smoothstep(.48,.76,m);
    float ink=edge(max(letter(p,key),abs(p.y)-.52)+.005*(g-.5));
    vec3 paper=vec3(.93,.78,.507)*(.83+.26*m+.08*g-scuff*.55);
    vec3 resin=vec3(.019,.025,.032)*(.54+.68*m+.21*g)+scuff*.047;
    float keyLight=.48+.68*bell((col+p.x+1.15+.69*p.y)*.56);
    float diffuse=max(0.,cos(tilt+.77));
    float spec=bell((tilt+.395+.08*p.y+.051*col+.05*(g-.5))*6.);
    vec3 c=mix(resin,paper,ink);
    c*=vec3(.11,.148,.211)+vec3(1.32,1.13,.91)*diffuse*keyLight*shadow;
    c+=vec3(.84,.95,1.)*(.24*spec+.025*bell((col+p.x+1.78+p.y*.56)*1.5))*shadow*(.44+.98*g);
    c+=vec3(.4,.47,.54)*bell((d+.006)*235.)*(.12+.46*m)*(.6+.41*sign(p.y-.36*sign(p.y)));
    return c*(1.-.67*bell(p.y*18.));
}
float angleAt(float time,float col){
    float u=clamp((time-.21-.116*(col+2.))/.46,0.,1.);
    return 3.14159265*smoothstep(0.,1.,u)-.103*bell((u-.93)*28.)*smoothstep(0.,.05,1.-u);
}
vec3 board(vec2 p,vec2 v,float t,int row){
    float x=floor(p.x+.5);
    vec2 q=p-vec2(x,0.);
    vec3 c=vec3(.002,.0024,.003);
    int old=record(int(x),row), fresh=record(int(x),1-row);
    if(old>=0){
        float a=angleAt(t,x);
        float shadowSpan=cos(a)-.96*sin(a);
        float h=q.y/(abs(shadowSpan)+.0001)*sign(shadowSpan);
        float blur=.006+.19*sin(a)*abs(h);
        float sh=smoothstep(-blur,blur,max(abs(q.x-.54*h*sin(a))-.46,max(-h,h-.71)));
        sh=mix(1.,sh,smoothstep(.0,.025,sin(a)));
        // The previous column can throw its shadow into this slot.
        if(x>-2.){
            float b=angleAt(t,x-1.);
            float span=cos(b)-.96*sin(b);
            float y=q.y*sign(span)/(.0001+abs(span));
            float pen=.006+.19*sin(b)*abs(y);
            sh*=mix(1.,smoothstep(-pen,pen,max(abs(q.x+1.-.54*y*sin(b))-.46,max(-y,y-.71))),smoothstep(.0,.025,sin(b)));
        }

        // Suppress duplicate edge coverage when the two planes coincide.
        float lift=smoothstep(.0,.026,sin(a));
        float visible=q.y*cos(a)>0. ? lift : 1.;
        c=mix(c,printFace(q,q.y>0.?fresh:old,0.,sh,x),edge(plate(q))*visible);
    }
    // Solve the viewing ray against each moving half. Adjacent columns
    // can project over the gaps as the free ends swing toward the lens.
    float nearest=-1.;
    for(int i=-2;i<=2;i++){
        float col=float(i);
        if(abs(p.x-col)>.82)continue;
        float a=angleAt(t,col);
        float proj=cos(a)-v.y*sin(a);

        // The thin end remains visible even when the broad face turns edge-on.
        vec2 tip=vec2(p.x-col+.71*v.x*sin(a),p.y-.71*proj);
        float lip=rectD(tip,vec2(.432,.013*abs(sin(a))),.002);
        c=mix(c,vec3(.041,.05,.065)*(.72+.52*valueNoise(tip*104.)),edge(lip)*smoothstep(.01,.23,sin(a)));
        if(abs(proj)<.00001)continue;
        float h=p.y/proj;
        if(h<0. || h>.73 || h*sin(a)<nearest)continue;
        vec2 f=vec2(p.x-col+v.x*h*sin(a),h*sign(proj));
        float d=plate(f);
        if(d>.005)continue;
        nearest=h*sin(a);
        bool back=proj<0.;
        float tilt=back?a-3.14159265:a;
        int key=record(i,back?1-row:row);
        c=mix(c,printFace(f,key,tilt,1.,col),edge(d));
    }
    // Stops and their shadow on the stack of leaves.
    float end=abs(q.y);
    c*=.40+.6*smoothstep(.006,.085,.71-end);
    if(abs(x)<2.5 && end>.71 && end<.78 && abs(q.x)<.429){
        float ridge=fract((end-.71)*64.);
        c=vec3(.031,.036,.044)*(.26+.76*bell((ridge-.26)*6.));
    }
    vec2 stopP=vec2(abs(q.x)-.33,end-.752);
    if(abs(x)<2.5 && abs(stopP.x)<.046 && abs(stopP.y)<.055){
        float r=stopP.y*15.;
        c=brass(r,p)*.47*(.35+.65*step(abs(stopP.x),.035));
    }
    vec2 pin=vec2(abs(q.x)-.5,p.y);
    c*=1.-.82*bell(length((pin-vec2(0.,-.023))*vec2(10.,15.)));
    if(abs(pin.x)<.072 && abs(pin.y)<.054 && abs(p.x)<2.573){
        float r=pin.y/.054;
        c=brass(r,p)*(.65+.35*step(.018,abs(pin.x)))*(1.-.86*bell((abs(pin.x)-.046)*305.));
    }
    vec2 rimP=p+v*.118;
    float d=rectD(rimP,vec2(2.555,.812),.087);
    c*=.17+.83*smoothstep(.0,.135,-d);
    if(d>-.003)c=mix(c,housing(rimP),edge(-d));
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float phase=fract(iTime/3.);
    float t=phase*3.;
    vec3 sum=vec3(0.);
    for(int j=0;j<4;j++){
        vec2 off=vec2(float(j%2),float(j/2))*.5-.25;
        vec2 uv=(fragCoord+off-.5*iResolution.xy)*6.42/iResolution.x;
        vec2 p=mat2(.997,.078,-.078,.997)*uv+vec2(.062+.047*cos(6.2831853*phase),.026*sin(6.2831853*phase));
        p/=1.+.014*p.x-.012*p.y;
        vec2 v=vec2(-.155,.165)-p/13.;
        vec3 c=board(p,v,mod(t,1.5),int(floor(t/1.5)));
        sum+=tonemapAgXPunchy(c*1.58*exp(-.037*dot(uv,uv)));
    }
    fragColor=vec4(linearToSrgb(sum*.25)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
