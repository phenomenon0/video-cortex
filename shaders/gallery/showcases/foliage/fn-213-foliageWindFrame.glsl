#version 300 es
// mat3 foliageWindFrame(vec3 axis, vec3 bendDir) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/foliage/fn-213-foliageWindFrame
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
// Orthonormal bending frame whose Z column points along axis and Y column aligns with the transverse part of bendDir. Falls back cleanly when bendDir is zero or parallel to axis.
mat3 foliageWindFrame(vec3 axis, vec3 bendDir) {
    float axisLen = length(axis);
    vec3 z = axisLen > 1e-6 ? axis / axisLen : vec3(0.0, 0.0, 1.0);
    vec3 y = bendDir - z * dot(bendDir, z);
    float bendLen2 = dot(bendDir, bendDir);
    if (dot(y, y) <= 1e-10 * max(bendLen2, 1e-10)) {
        vec3 ref = abs(z.y) < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
        y = ref - z * dot(ref, z);
    }
    y = normalize(y);
    return mat3(cross(y, z), y, z);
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
// Last drop | a cushion of moss at sunrise
// @render time=0.38
const float WIND=.096;
const float EXPOSURE=1.32;
float px,phase;
float bell(float x){return exp(-x*x);}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
vec2 perp(vec2 d){return vec2(-d.y,d.x);}
vec2 turn(vec2 d,float a){return cos(a)*d+sin(a)*perp(d);}
vec3 forest(vec2 p){
    vec2 q=p+vec2(.53,-.91);
    float light=exp(-dot(q,q)*4.5);
    float shade=valueNoise(p*4.1)+.4*valueNoise(p*9.);
    vec3 c=vec3(.001,.014,.021)*(.3+shade*shade*2.);
    c+=light*vec3(.47,.39,.126)*(.19+shade);
    for(int i=0;i<72;i++){
        vec2 h=hash22(vec2(i,14));
        vec2 r=p-(h*vec2(2,1.2)-vec2(1,.1));
        float k=hash12(vec2(i,3));
        float d=length(r)-(.015+.098*k);
        float aperture=.008+.026*hash12(vec2(i,7));
        c+=mix(vec3(.15,.63,.64),vec3(1,.89,.49),h.y)*(.026+light*.57)*k*k*
           (cover(d,aperture)+.19*bell(d/aperture));
    }
    return c;
}
// Defocused setae. Integrate the two edges independently for thin shapes.
void distant(inout vec3 c,vec2 p,float i){
    vec2 k=hash22(vec2(i,8));
    float h=.14+.52*k.y;
    float t=clamp(p.y/h,0.,1.);
    float x=2.*k.x-1.+h*t*(.36*sin(i)+WIND*t*sin(phase-3.*k.x));
    vec2 q=p-vec2(x,h);
    float f=.021+.026*k.x;
    float stalk=bell(q.x/f)*cover(q.y,f);
    vec2 d=vec2(cos(i),.65);
    float bulb=length(q-d*clamp(dot(d,q)/dot(d,d),0.,.114));
    c=mix(c,vec3(.11,.072,.018),.19*stalk);
    c=mix(c,vec3(.22,.124,.028)*(.35+k.y),.55*cover(bulb-.019,f));
}
// Local patch of overlapping, concave lanceolate leaves per depth layer.
void cushion(inout vec3 c,vec2 p,float row,float focus){
    float cell=.051+.006*row;
    float ix=floor(p.x/cell);
    for(int j=-3;j<=3;j++){
        vec2 id=vec2(ix+float(j),row+16.);
        float base=.149-.025*row+.035*sin(id.x*cell*5.+.3*row);
        vec2 k=hash22(id);
        vec2 q=p-vec2((id.x+k.x)*cell,base-.084);
        float a=(k.y-.5)*1.98+.045*sin(phase+id.x);
        vec2 dir=vec2(sin(a),cos(a));
        float len=.079+.116*hash12(id+17.);
        float u=clamp(dot(q,dir)/len,0.,1.);
        float x=dot(q,perp(dir))+.016*u*u*sin(id.x);
        float w=.001+(.01+.014*k.x)*sin(3.14159*u)*(.99-.55*u);
        float dist=length(vec2(x,dot(q,dir)-u*len))-w;
        float n=x/(w+focus);
        float ridge=bell(n*6.);
        float shine=bell((n-.46)*4.);
        vec3 leaf=mix(vec3(.004,.028,.018),vec3(.32,.47,.04),k.y*k.y);
        leaf*=.41+.36*n*n+.45*ridge+.14*sin(19.*n+u*3.)*px/focus;
        leaf+=vec3(.56,.74,.21)*(shine*.23+bell((abs(n)-.93)*13.)*.52);
        leaf*=(.06+u*u)*(.5+k.x)*(.35+1.4*bell((p.x+.5)*2.));
        c=mix(c,leaf,cover(dist,focus)*min(1.,1.8*w/focus));
    }
}
// Closest point on projected quadratic, refined with Newton steps.
vec3 stalkHit(vec2 p,vec2 a,vec2 b,vec2 c){
    vec2 v=2.*(b-a),w=a-2.*b+c;
    float u=clamp(dot(p-a,c-a)/dot(c-a,c-a),0.,1.);
    for(int i=0;i<4;i++){
        vec2 d=v+2.*w*u;
        u=clamp(u-dot(a+u*(v+w*u)-p,d)/max(.001,dot(d,d)+2.*dot(a+u*(v+w*u)-p,w)),0.,1.);
    }
    vec2 r=p-a-u*(v+w*u);
    return vec3(length(r),dot(r,perp(normalize(v+2.*u*w))),u);
}
float radiusAt(float t){
    float swell=smoothstep(-.04,.45,t);
    float lip=bell((t-.795)*54.);
    return .009+.078*swell*(1.-.3*smoothstep(.45,.81,t))+.008*lip
           -.008*bell((t-.76)*80.)-.004*bell((t-.82)*80.)
           -.067*smoothstep(.807,1.055,t);
}
void capsule(inout vec3 col,vec2 q,vec2 dir,float seed,float blur){
    float t=clamp(q.x/.48,0.,1.);
    float y=q.y-.026*sin(t*3.14159);
    float radius=radiusAt(t);
    float x=clamp(y/radius,-1.,1.);
    float theta=asin(x);
    vec2 uv=vec2(t,theta);
    float cells=valueNoise(uv*vec2(133.,40.)+seed);
    float stain=valueNoise(uv*vec2(13.,5.)+seed);
    float rib=theta*19.+t*2.5+.43*stain;
    float body=smoothstep(.035,.29,t)*cover(t-.767,.024);
    radius+=.0017*(stain-.5)+.001*sin(t*97.)*body;
    float dist=length(vec2(q.x-.48*t,y))-radius;
    if(dist>blur)return;
    float slope=(radiusAt(t+.002)-radiusAt(t-.002))/.00192;
    if(seed>1.)cells=.5;
    float phi=theta+.28*body*sin(rib)+.09*(cells-.5);
    vec3 n=normalize(vec3(-slope-.17*cos(3.14159*t)*x,sin(phi),cos(phi)));
    float ridge=.5+.5*cos(rib);
    float fiber=valueNoise(uv*vec2(29.,72.)+seed);
    if(seed>1.)fiber=.5;
    float dry=smoothstep(.78,.84,t);
    vec3 skin=mix(vec3(.46,.047,.004),vec3(.97,.32,.021),stain);
    skin=mix(skin,vec3(.39,.55,.032),smoothstep(.21,.68,t)*(.42+.36*stain));
    skin=mix(skin,vec3(.37,.078,.012),dry);
    if(seed>1.)skin=mix(skin,seed>3.?vec3(.22,.45,.032):vec3(.54,.071,.008),.72);
    skin*=.52+.45*cells+.36*fiber;
    skin*=1.-.59*body*pow(1.-ridge,3.);
    skin*=1.-.85*bell((t-.815)*94.);
    skin+=vec3(.77,.36,.042)*bell((t-.789)*81.);
    n.xy=n.x*dir+n.y*perp(dir);
    vec3 l=normalize(vec3(-.65,.78,-.5));
    float ndl=dot(n,l);
    float transmit=pow(max(.0,.5+.5*x),2.)*(.65+.47*stain);
    vec3 c=skin*(.068+.48*max(ndl,0.)+2.5*transmit);
    c+=vec3(.025,.047,.056)*max(0.,-n.y)*(.3+.7*ridge);
    float shine=max(0.,dot(n,normalize(vec3(-.24,.68,.69))));
    c+=vec3(1,.92,.68)*pow(shine,38.)*(.15+.35*fiber);
    c+=vec3(2.,1.08,.27)*bell((x-.952)*18.)*(.41+cells)*(.2+.8*stain);
    if(seed==1.) c*=1.-.61*bell((t-.61)*15.)*bell((x+.86)*4.);
    if(seed>1.) c=mix(c,skin*(.15+1.25*transmit),.57);
    col=mix(col,c,cover(dist,blur));
}
void dew(inout vec3 c,vec2 p,float r,float blur,vec2 dir){
    vec2 q=p/r;
    q.x*=1.+.29*smoothstep(.2,1.1,q.y);
    q.y-=.14*smoothstep(.5,1.1,q.y);
    float d=length(q);
    if(d>1.+blur/r)return;
    vec3 n=vec3(q,sqrt(max(0.,1.-d*d)));
    vec3 v=reflect(vec3(0,0,-1),n);
    float f=.024+.976*pow(1.-n.z,4.);
    vec2 env=-q*(.55+.43*d*d);
    float crown=valueNoise(vec2(env.x*10.,1.))*.19+.065*valueNoise(env*39.);
    vec3 fluid=mix(vec3(.002,.015,.011),vec3(.18,.34,.26),smoothstep(-.02,.064,env.y+.18-crown));
    fluid+=vec3(1.3,1.12,.47)*bell(length(env-vec2(-.37,.41))*5.);
    // Inverted canopy, reflected overhanging capsule and dark internal ring.
    fluid*=.5+.63*valueNoise(env*7.);
    float wall=dot(q,perp(dir))+.19*q.x*q.x;
    fluid=mix(fluid,vec3(.29,.094,.012)*(.48+.24*cos(36.*wall)),smoothstep(.42,.52,wall));
    fluid*=1.-.88*smoothstep(.66,.88,d);
    fluid+=vec3(1.5,1.23,.49)*bell((d-.76)*22.)*bell((q.x-.41)*3.)*step(q.y,0.);
    fluid+=vec3(.65,.91,.89)*bell((q.y-.14+.28*q.x*q.x)*26.)*bell((q.x+.5)*3.);
    vec3 reflection=mix(vec3(.014,.055,.042),vec3(.7,.9,1.),smoothstep(.1,.76,v.y));
    vec3 color=mix(fluid,reflection,f);
    color+=vec3(11,9,5)*bell(length(q-vec2(-.46,.55))*16.)+vec3(2.2)*bell(length(q-vec2(-.29,.61))*30.);
    color+=vec3(2,1.8,1)*bell((d-.91)*28.)*smoothstep(.25,.89,-q.y);
    c=mix(c,color,cover((d-1.)*r,blur));
}
void shoot(inout vec3 col,vec2 p,float root,float tilt,float height,float size,float angle,float id,float blur){
    float t=phase-root*2.2+.32*id;
    mat3 frame=foliageWindFrame(vec3(tilt,1,.08),vec3(1,.17,.38));
    float wind=WIND*(sin(t)+.27*sin(2.*t-.9));
    vec2 a=vec2(root,-.05);
    vec2 v=frame[2].xy*(height+.05);
    vec2 b=a+.5*v;
    vec2 c=a+v+frame[1].xy*wind*height;
    vec2 dir=turn(normalize(c-b),-angle+.041*sin(2.*t-.72));
    vec2 e=c+normalize(c-b)*size*.30;
    vec2 g=e+dir*size*.159;
    vec3 hit=stalkHit(p,a,b,c);
    vec3 hook=stalkHit(p,c,e,g);
    float u=hit.z*.66;
    if(hook.x<hit.x){hit=hook;u=.66+.34*hook.z;}
    float w=size*(.011-.004*u+.001*sin(7.*u));
    if(hit.x<w+blur){
        float x=hit.y/w;
        float fiber=valueNoise(vec2(x*6.,u*40.));
        if(id>1.)fiber=.5;
        vec3 stem=vec3(.32,.032,.006)*(.29+.29*fiber+.14*sin(31.*u));
        stem+=vec3(1.54,.37,.032)*bell((x-.71)*3.)*(.49+fiber);
        stem+=vec3(.24,.15,.087)*bell((x-.29)*9.)*fiber;
        col=mix(col,stem*smoothstep(.02,.31,u),cover(hit.x-w,blur));
    }
    vec2 q=p-g;
    capsule(col,vec2(dot(q,dir),dot(q,perp(dir)))/size,dir,id,blur/size);
    vec2 anchor=g+size*(.281*dir-.049*perp(dir));
    if(id==1.) dew(col,(p-anchor)/size-vec2(.005*sin(t-.55),-.062),.061,blur/size,dir);
}
vec3 sampleMoss(vec2 fragCoord){
    vec2 p=(fragCoord-vec2(.5*iResolution.x,0))/iResolution.y;
    phase=6.2831853*fract(iTime/3.);
    px=.52/iResolution.y;
    vec3 c=forest(p);
    for(int i=0;i<16;i++)distant(c,p,float(i));
    c=mix(vec3(.004,.014,.006),c,smoothstep(.045,.24,p.y));
    if(p.y<.44)for(int i=0;i<4;i++)cushion(c,p,float(i),.014-.003*float(i));
    shoot(c,p,-.72,-.13,.354,.39,1.34,4.,.005);
    shoot(c,p,.56,-.36,.268,.52,1.64,2.,.003);
    shoot(c,p,-.395,.12,.586,1.08,1.88,1.,px);
    if(p.y<.32)for(int i=4;i<11;i++)cushion(c,p,float(i),px+.0027*abs(float(i)-5.));
    c*=1.-.41*dot(p-vec2(0,.54),p-vec2(0,.54));
    return tonemapAgX(max(vec3(0),c)*EXPOSURE);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 color=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 shift=vec2(float(i%2),float(i/2))*.5-.25;
        color+=.25*sampleMoss(fragCoord+shift);
    }
    fragColor=vec4(linearToSrgb(color)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
