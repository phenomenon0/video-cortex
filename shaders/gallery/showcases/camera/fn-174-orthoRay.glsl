#version 300 es
// void orthoRay(mat3 cam, vec2 uv, float size, inout vec3 ro, out vec3 rd) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/camera/fn-174-orthoRay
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
// ---- shader-skills library: common ----
const float TAU = 6.28318530717959;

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

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
}
// Orthographic ray: parallel rays from a plane of half-height `size` centered on ro.
void orthoRay(mat3 cam, vec2 uv, float size, inout vec3 ro, out vec3 rd) {
    ro += cam * vec3(uv * size, 0.0);
    rd = cam[2];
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
// ULTRAMARINE • a forest clearing
// @render time=0.25
const int SHADOW_SAMPLES=40;
const float HALF_HEIGHT=1.26;
const vec3 SUN=vec3(-.55,.68,1.);
float phase, flap;
float ramp(float x,float a,float b){return smoothstep(a,b,x);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float grain(vec2 p){return valueNoise(p)-.5;}

// Radius samples along the trailing edge, starting at the rear of each fan.
float outline(float u,bool front){
    const float f[12]=float[12](0.,.97,1.25,1.42,1.59,1.77,1.81,1.57,1.16,.76,.35,0.);
    const float h[12]=float[12](0.,.58,.83,.96,1.10,1.19,1.24,1.28,1.28,1.22,1.03,0.);
    float t=clamp(u*11.,0.,10.999);
    int i=int(t);
    ivec4 j=clamp(i+ivec4(-1,0,1,2),ivec4(0),ivec4(11));
    vec4 a=front?vec4(f[j.x],f[j.y],f[j.z],f[j.w]):vec4(h[j.x],h[j.y],h[j.z],h[j.w]);
    float s=fract(t);
    return a.y+.5*s*(a.z-a.x+s*(2.*a.x-5.*a.y+4.*a.z-a.w+s*(3.*(a.y-a.z)+a.w-a.x)));
}
// Returns range, radial distance, fan fraction and local radius.
vec4 wing(vec3 o,vec3 d,float side,bool front,out vec3 n){
    float a=flap+(front?.069+.029*sin(phase*2.):0.)+.018*side*sin(phase);
    n=vec3(-sin(a)*side,0,cos(a));
    o-=vec3(side*.027,front?.061:.046,front?.181:.158);
    // Solve z = -bend*x*x in the rotating hinge frame. Use the
    // increasing root for both eye rays and rays toward the solar disk.
    vec3 axis=vec3(side*cos(a),0,sin(a));
    float x0=dot(o,axis), dx=dot(d,axis);
    float bend=.028+.013*sin(phase-.6);
    float B=dot(d,n)+2.*bend*x0*dx;
    float C=dot(o,n)+bend*x0*x0;
    float det=B*B-4.*bend*dx*dx*C;
    if(det<=0.)return vec4(99.);
    float t=-2.*C/(B+sign(dot(d,n))*sqrt(det));
    vec2 p=vec2(x0+dx*t,o.y+d.y*t);
    n=normalize(n+axis*(2.*bend*p.x));
    if(p.x<=0.||t<=0.)return vec4(99.);
    float u=front?(atan(p.y,p.x)+.30)/1.43:(atan(p.y,p.x)+1.55)/1.84;
    float r=length(p), rad=outline(u,front)-(front?.007:.016)*cos(69.115*u+.5*sin(24.*u))-.005*grain(vec2(u*157.,side));
    if(r>rad||u<0.||u>1.)return vec4(99.);
    return vec4(t,r,u,rad);
}
// Curved longitudinal veins branch around a closed discal cell.
vec3 pigment(vec4 w,vec3 n,bool front){
    float u=w.z, r=w.y,x=r/w.w;
    vec2 st=vec2(r,u*r);
    // Tangential rows of overlapping scales. Stagger successive ranks.
    vec2 tile=vec2(r*114.,u*214.);
    tile.y+=.5*mod(floor(tile.x),2.);
    float dust=hash12(floor(tile))-.5+.23*(fract(tile.x)-.5);
    dust=mix(grain(st*105.),dust,ramp(r,.3,1.));
    float streak=grain(st*vec2(27.,177.));
    float chip=grain(st*39.)+.53*dust;
    float b=u+.055*sin(6.*u+1.)*(1.-x)+.012*sin(15.*u+4.*r);
    float v=b*11.+.21*sin(x*4.)+.016*chip;
    float cell=length(vec2((b-.467)*6.,(r-.18)/(front?.61:.42)));
    float vein=abs(fract(v+.5)-.5)*r*.14;
    vein=max(vein,(1.-cell)*.13);
    vein=min(vein,abs(cell-1.)*.36);
    float fold=cos(v*TAU);
    float edge=w.w-r+.017*chip;
    float border=(front?.135:.107)+.024*fold+.017*sin(v*3.)+.035*streak;
    border+=front?.23*bell((u-.53)*8.):0.;
    float field=ramp(edge-border,-.012,.015)*ramp(u,.04,.09)*(1.-ramp(u,.84,.94));
    float ir=dot(n,normalize(SUN))+.14*sin(u*6.+r*3.)+.058*fold+.049*streak;
    float flash=bell((ir-.959+.021*dust)*13.);
    float glancing=bell((ir-.67+.024*streak)*18.);
    vec3 blue=mix(vec3(.038,.009,.105),vec3(.009,.097,.61),ramp(ir,.28,.75));
    blue=mix(blue,vec3(.014,.66,.78),ramp(ir,.74,1.14));
    vec3 ink=vec3(.009,.006,.008)+vec3(.019,.011,.008)*ramp(edge,.01,.21);
    float lane=fract(v)-.5;
    float dotSize=front?.68*bell((u-.54)*7.):.18*bell((u-.29)*7.);
    float mark=length(vec2((edge-.58*border)*54.,lane*5.));
    float spot=1.-ramp(mark+chip*.64,.58+dotSize,1.03+dotSize);
    vec3 c=mix(ink,vec3(.88,.71,.46),spot*ramp(r,.58,.9)*(.23+dotSize));
    c=mix(c,(blue*(.24+.94*sq(ir))+vec3(.032,.22,.27)*flash+vec3(.034,.021,.14)*glancing),field*ramp(r,.055,.42));
    c*=.25+.75*ramp(vein,.001,.009);
    c+=vec3(.038,.061,.074)*bell((vein-.008)*300.)*field;
    c=mix(c,vec3(.22,.18,.12)*(.62+.35*fold),1.-ramp(edge,.004,.019));
    return c*exp(.84*dust+.34*streak+.28*chip)*(.39+.75*ir);
}
float oval(vec3 o,vec3 d,vec3 r,out vec3 n){
    vec3 a=o/r,b=d/r;
    float t=-dot(a,b)/dot(b,b);
    vec3 l=a+t*b;
    if(dot(l,l)>1.)return 99.;
    t-=sqrt((1.-dot(l,l))/dot(b,b));
    n=normalize((o+t*d)/(r*r));
    return t;
}
// Parallel secondary ribs arch away from a thick midrib.
vec3 leaf(vec2 p){
    vec2 q=mat2(.8,-.6,.6,.8)*p;
    float k=q.y+.59+.053*q.x*q.x;
    vec2 a=vec2(q.x-.62*abs(k)-.042*sq(k),k);
    float rib=a.x*2.4+.34*grain(a*1.6);
    float sub=abs(fract(rib+.5)-.5);
    float veins=bell(sub*28.);
    float mid=bell(k*23.);
    // Interlocking fine venation between ribs.
    vec2 z=q*18.+vec2(grain(q*13.),grain(q*9.));
    float first=8.,second=9.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(z)+vec2(i,j);
        vec2 delta=z-id-.17-.66*hash22(id);
        float ds=dot(delta,delta);
        second=min(second,max(ds,first));
        first=min(first,ds);
    }
    float wax=grain(a*56.)+.48*grain(a*116.);
    float L=.47*grain(a*2.)+.21*grain(a*9.)+.11*wax+.08*grain(a*vec2(160.,18.));
    vec3 c=mix(vec3(.006,.023,.023),vec3(.039,.086,.037),ramp(L,-.46,.61));
    c*=.85+.068*sin(rib*TAU)+.32*veins+.115*bell(10.*(second-first));
    c=mix(c,vec3(.081,.124,.046),mid*.61);
    float shine=bell((sub-.09)*9.)+.63*bell((k-.021)*66.);
    return c*exp(L)+vec3(.008,.012,.014)*shine*(.7+wax);
}
// Spherical-cap dew on a waxy substrate. Local refracted lookup and sky cards.
vec3 dew(vec2 p,vec3 d){
    vec2 id=floor(p*2.);
    vec2 center=(id+.25+.5*hash22(id+3.1))*.5;
    float radius=.013+.102*pow(hash12(id+.81),2.2);
    if(all(equal(id,vec2(-4,-1)))){center=vec2(-1.76,-.28);radius=.099;}
    if(all(equal(id,vec2(-4,-2)))){center=vec2(-1.62,-.613);radius=.046;}
    if(id.x>3.)return leaf(p);
    if(all(equal(id,vec2(3,2))))radius*=.46;
    vec2 m=(p-center)/radius;
    m*=.91+.18*hash22(id-1.7);
    m+=.073*m.yx*m.x;
    if((hash12(id-4.3)<.33&&id.x!=-4.)||length(m)>2.3||length(center)<.89)return leaf(p);
    float shadow=bell(length((m-.43*SUN.xy)*1.17));
    float focus=bell((length(m+.24*SUN.xy)-.49)*6.)*ramp(dot(m,-SUN.xy),.08,.47);
    if(length(m)>=1.)return leaf(p)*(1.-.66*shadow+.89*focus);
    vec3 n=vec3(m*.94,sqrt(1.-.8836*dot(m,m)));
    vec3 ray=refract(d,n,.752);
    vec3 sky=reflect(d,n);
    float glint=bell(4.8*length(sky-normalize(SUN)));
    float strip=bell((sky.x+.77)*7.)*ramp(sky.z,-.3,.48);
    float F=.024+.976*pow(clamp(1.+dot(d,n),0.,1.),5.);
    vec3 through=leaf(p+radius*ray.xy*(n.z-.34)/max(.24,-ray.z));
    return through*(.42+focus*5.6)*(1.-F)+vec3(.52,.76,1.)*
        (F*(.038+.37*ramp(sky.y,.36,.71))+.081*strip+4.8*glint);
}
// Closest point to a tapered limb projected along a parallel ray.
void limb(vec3 o,vec3 d,vec3 a,vec3 b,vec2 width,inout float t,inout vec3 c){
    vec3 v=b-a;
    vec3 u=v-d*dot(v,d);
    float k=clamp(dot(o-a,u)/max(dot(u,u),1e-8),0.,1.);
    vec3 q=a+k*v-o;
    float z=dot(q,d);
    float r=mix(width.x,width.y,k);
    float dist=length(q-d*z);
    if(dist<r&&z<t){
        t=z;
        c=vec3(.019,.012,.009)+vec3(.11,.081,.049)*bell((dist/r-.61)*4.);
    }
}
void anatomy(vec3 o,vec3 d,inout float t,inout vec3 c){
    vec3 n;
    vec3 base=o-d*((o.z-.17)/d.z);
    if(abs(base.x)>.44||abs(base.y)>.89)return;
    for(int j=0;j<2;j++){
        float s=j==0?1.:-1.;
        for(int i=0;i<3;i++){
            float a=float(i)-1.;
            vec3 hip=vec3(.031*s,.067+.053*a,.15);
            vec3 knee=vec3(s*(.116-.026*a),.073+.147*a,.107);
            vec3 foot=vec3(s*(.176-.051*a),.046+.267*a,.008);
            limb(o,d,hip,knee,vec2(.011,.008),t,c);
            limb(o,d,knee,foot,vec2(.007,.004),t,c);
            limb(o,d,foot,foot+vec3(.038*s,.055*a,0),vec2(.004,.002),t,c);
        }
        vec3 prev=vec3(.014*s,.22,.191);
        float sway=.042*sin(phase*2.+s)+.023*sin(phase*3.);
        for(int i=1;i<=12;i++){
            float u=float(i)/12.;
            vec3 tip=vec3(s*(.014+.137*u+(.156+sway)*u*u),.22+.54*u-.091*u*u,
                           .191+.14*u+.061*sin(3.14*u)+.031*u*sin(phase+s));
            limb(o,d,prev,tip,vec2(.0052,.0043)+.007*ramp(u,.84,1.),t,c);
            prev=tip;
        }
    }
    if(abs(base.x)>.109)return;
    for(int i=0;i<5;i++){
        vec3 ctr=vec3(0,i==0?-.151:i==1?.076:.207,.173);
        vec3 r=i==0?vec3(.048,.222,.047):i==1?vec3(.074,.12,.074):vec3(.056,.054,.052);
        if(i>=3){ctr+=vec3(i==3?.041:-.041,.013,.018);r=vec3(.024,.031,.027);}
        vec2 f=vec2(base.x*218.,(base.y+.35*abs(base.x))*59.);
        float tuft=grain(f)+.48*grain(f*1.9);
        float band=cos((base.y-2.*sq(base.x))*137.);
        if(i==0)r.x*=1.+.045*band;
        if(i<3)r+=.013*tuft;
        float hit=oval(o-ctr,d,r,n);
        if(hit<t){
            t=hit;
            float light=max(dot(n,normalize(SUN)),0.);
            float spec=length(n-normalize(normalize(SUN)-d));
            vec3 hair=mix(vec3(.014,.008,.007),vec3(.109,.071,.037),ramp(tuft,.03,.62));
            hair+=vec3(.013,.048,.084)*bell(n.x*2.)*(.61+tuft);
            if(i==0)hair*=.68+.35*band;
            c=hair*(.41+1.47*light)+vec3(.19,.26,.31)*bell(4.*spec)*(.55+tuft);
            if(i>=3)c=vec3(.004,.003,.006)+vec3(.071,.092,.11)*sq(light)+1.52*bell(9.*spec);
        }
    }
}
vec3 shade(vec2 uv){
    vec3 o=vec3(0,-1.55,5.54),d;
    mat3 cam=cameraMatrix(o,vec3(0,.048,.54),-.065);
    orthoRay(cam,uv,HALF_HEIGHT,o,d);
    float leafT=-o.z/d.z;
    float t=leafT;
    vec3 floorP=o+d*t, c=vec3(0),n;
    for(int i=0;i<4;i++){
        vec4 w=wing(o,d,i%2==0?1.:-1.,i<2,n);
        if(w.x<t){
            t=w.x;
            c=pigment(w,n,i<2);
            if(i>=2){
                // Forewing casts a soft-edged shadow onto the lower wing.
                vec3 at=o+d*t;
                float occ=0.;
                for(int j=0;j<9;j++){
                    float a=float(j)*2.4;
                    vec3 l=SUN+.067*sqrt(float(j))*vec3(cos(a),sin(a),0);
                    occ+=1.-step(50.,wing(at,l,i==2?1.:-1.,true,n).x);
                }
                c*=1.-.065*occ;
            }
        }
    }
    anatomy(o,d,t,c);
    if(t==leafT){
        float lit=0.;
        for(int j=0;j<SHADOW_SAMPLES;j++){
            float a=float(j)*2.4;
            vec3 l=SUN+vec3(cos(a),sin(a),0)*.205*sqrt(float(j)/float(SHADOW_SAMPLES));
            float h=99.;
            for(int i=0;i<4;i++)h=min(h,wing(floorP,l,i%2==0?1.:-1.,i<2,n).x);
            lit+=step(50.,h)/float(SHADOW_SAMPLES);
        }
        vec2 p=floorP.xy;
        float contact=bell(length(p*vec2(4.5,2.4)));
        float body=bell(length((p+.154*SUN.xy)*vec2(11.,3.9)));
        float pool=.58+.65*bell(length((p+vec2(.87,-.1))*vec2(.56,.86)));
        c=dew(p,d)*(.29+lit*(1.-.89*body))*(1.-.83*contact)*pool;
    }
    return c;
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    phase=TAU*fract(iTime/3.);
    flap=.105+.61*sq(.5-.5*cos(phase+.47*sin(phase)))+.047*sin(phase*2.);
    vec3 c=vec3(0.);
    for(int i=0;i<9;i++){
        vec2 uv=(2.*fragCoord+(vec2(i%3,i/3)-1.)*(2./3.)-iResolution.xy)/iResolution.y;
        c+=tonemapAgXPunchy(2.*shade(uv)*exp(-.19*dot(uv,uv)))/9.;
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
