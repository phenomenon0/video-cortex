#version 300 es
// float sdCutSphere(vec3 p, float r, float h) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/sdf3d/fn-092-sdCutSphere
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
// After rain • macro study of sessile drops
// @render time=0.35
#define DEBUG_MODE 0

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
// Random float in [0,1) for an integer-valued input.
float hash11(float p) { return uintToUnit(pcgHash(uint(int(floor(p))))); }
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

// ---- shader-skills library: sdf3d ----
// Sphere of radius r cut by the plane y = h, keeping the cap ABOVE the plane. h = 0 gives a dome on the ground; negative h keeps more than half. Needs |h| < r.
float sdCutSphere(vec3 p, float r, float h) {
    float w = sqrt(max(r * r - h * h, 0.0));
    vec2 q = vec2(length(p.xz), p.y);
    float s = max((h - r) * q.x * q.x + w * w * (h + r - 2.0 * q.y), h * q.x - w * q.y);
    return (s < 0.0) ? length(q) - r : (q.x < w) ? h - q.y : length(q - vec2(w, h));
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
const int samples=12; // fixed aperture samples per pixel
const float aperture=.008;
const float swing=.066; // excursion of h/r, keep below .128
const float TAU_DROP=6.2831853;
float phase;
vec4 drops[4]; // x,z,r,h
vec4 bead(vec2 xz,float size,float k){
    // V = pi r^3 (1-k)^2 (2+k) / 3, k=h/r. Hold V fixed.
    float r=size*pow(3.45/((1.-k)*(1.-k)*(2.+k)),1./3.);
    return vec4(xz,r,r*k);
}
vec2 map(vec3 p){
    vec2 hit=vec2(100.,-1.);
    for(int i=0;i<4;i++){
        vec4 b=drops[i];
        vec3 q=p-vec3(b.x,-b.w,b.y);
        float d=sdCutSphere(q,b.z,b.w);
        if(d<hit.x)hit=vec2(d,float(i));
    }
    return hit;
}
float bell(float x){return exp(-x*x);}
// Two staggered whorls. Each petal gets its own bend, length and pleating.
vec3 bloom(vec3 c,vec2 p){
    float r=length(p);
    float a=atan(p.y,p.x+.000001);
    c=mix(c,vec3(.24,.002,.022),1.-smoothstep(.49,.69,r));
    for(int j=0;j<2;j++){
        float count=19.-float(j)*4.;
        float u=(a+.15*r)*count/TAU_DROP+float(j)*.31;
        float id=mod(floor(u+.5),count);
        vec2 seed=hash22(vec2(id,j));
        float x=fract(u+.5)-.5+.12*(seed.x-.5)*r;
        float y=(r-.16)/(.78+.16*seed.y-.05*float(j));
        float ridge=cos(33.*x+3.*sin(3.*y)+seed.y*7.);
        float edge=length(vec2(1.87*x,(y-.46)*1.88))+.026*ridge*y;
        float vein=.76+.15*cos(x*11.+y*2.)+.126*ridge+.081*cos(78.*x+y*5.);
        vec3 tint=mix(vec3(.19,.001,.025),vec3(2.65,.082,.31),smoothstep(.16,.87,r));
        tint=mix(tint,vec3(5.,1.65,1.12),smoothstep(.72,1.12,y+.04*ridge));
        tint*=vein*(.44+.71*seed.x)*(.6+.4*float(j))*(1.-.42*p.x);
        c=mix(c,tint,1.-smoothstep(.935,1.015,edge));
    }
    // Raised cluster of individual florets.
    vec2 g=p*34.;
    float z=0.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=floor(g)+vec2(i,j);
        vec2 v=g-k-.1-.8*hash22(k);
        z=max(z,bell(length(v)*2.5)*(.35+hash12(k)));
    }
    vec3 heart=mix(vec3(.12,.018,.003),vec3(2.6,.72,.012),smoothstep(.08,.24,r));
    heart=heart*(.32+z)+vec3(5.,2.5,.17)*z*z;
    return mix(c,heart,1.-smoothstep(.223,.253,r-z*.025));
}
vec3 garden(vec3 o,vec3 v,float blur){
    vec2 q=v.xy/max(.3,-v.z);
    float canopy=valueNoise(q*4.+1.3)+.55*valueNoise(q*9.);
    vec3 c=mix(vec3(.001,.009,.015),vec3(.045,.27,.22),smoothstep(.39,1.42,canopy+q.y*.22));
    c+=vec3(.24,.39,.47)*smoothstep(.18,.74,v.y);
    for(int i=0;i<58;i++){
        vec2 h=hash22(vec2(i,37));
        float d=length(q-(h-.5)*vec2(1.08,.73));
        float w=.012+.055*hash11(float(i));
        float b=.005+.20*w*blur;
        c+=mix(vec3(.15,.7,.68),vec3(1.,.65,.16),h.y)*
            (.04+1.15*pow(hash11(float(i)+21.),4.))*smoothstep(.04,.21,abs(q.x))*(1.-smoothstep(w-b,w+b,d))*(.68+.38*bell((d-w)/b));
    }
    vec2 p=(o.xy+q*(o.z+5.)-vec2(-.44+.26*sin(phase),.055+.09*cos(phase)))/1.29;
    if(v.z<-.3){
        if(blur>.5){
            // Out-of-focus color of the flower, with a soft lobed edge.
            float r=length(p);
            float a=atan(p.y,p.x+.0001);
            c=mix(c,mix(vec3(.68,.056,.018),vec3(1.35,.047,.24),smoothstep(.05,.6,r)),
                .88*(1.-smoothstep(.37,1.48,r+.024*cos(15.*a))));
        }else if(length(p)<1.2)c=bloom(c,p);
    }
    float sun=max(dot(v,normalize(vec3(-.68,.65,-.33))),0.);
    return c+vec3(1.,.84,.55)*(430.*pow(sun,760.)+22.*pow(sun,54.))
        +vec3(2.,3.,4.)*smoothstep(.48,.65,v.y)*smoothstep(-.1,.6,v.x);
}
// Longitudinal vascular bundles, finer wax cells and raking backlight.
vec3 leaf(vec2 p){
    float focus=bell(.85*(p.y-.42));
    float u=p.y+.56*p.x+.12*sin(p.x*1.5)+.038*valueNoise(p*4.);
    vec2 g=vec2(p.x*19.,u*68.);
    vec3 cell=valueNoiseD(g);
    vec3 fibre=valueNoiseD(g*vec2(.19,.48));
    float vein=bell(sin(8.*u+.4*fibre.x)*6.);
    vec3 n=normalize(vec3(.18*cell.y,1.,.33*cell.z+.46*fibre.z));
    float wax=pow(max(0.,dot(n,normalize(vec3(-.3,1.,.57)))),28.);
    float stria=valueNoise(vec2(p.x*2.,u*16.));
    float tissue=.35+fibre.x*.64+cell.x*.49+vein*.34;
    vec3 c=mix(vec3(.004,.031,.022),vec3(.086,.34,.063),.7*stria+.3*valueNoise(p*2.));
    float back=bell((p.y+.76)*1.55);
    c*=mix(.38,tissue,focus)*(.67+.8*back);
    c+=vec3(.12,.29,.23)*wax*(.42+back)*focus;
    for(int i=0;i<4;i++){
        vec4 b=drops[i];
        vec2 q=(p-b.xy)/b.z;
        float contact=sqrt(1.-b.w*b.w/(b.z*b.z));
        float shadow=length(q-vec2(.86,.43));
        c*=.23+.77*smoothstep(.61,1.31,shadow);
        vec2 l=mat2(.894,-.447,.447,.894)*q;
        float caustic=bell(3.*l.y)*bell(3.1*(l.x+.7*b.w/b.z-1.96+1.65*l.y*l.y));
        c+=vec3(.71,1.,.19)*caustic*(tissue*.42+wax)*(.4+stria);
        c*=.055+.945*smoothstep(contact-.04,contact+.57,length(q));
    }
    return c;
}
// Fine dew on the exposed wax. Search the few rows spanned by a grazing ray.
vec3 mist(vec2 p,vec3 rd,vec3 base){
    vec2 grid=floor(p*5.);
    float shade=1.;
    float nearest=100.;
    vec3 result=base;
    for(int j=-1;j<4;j++)for(int ix=-1;ix<=1;ix++){
        float shift=hash11(grid.y+float(j));
        vec2 k=grid+vec2(ix,j);
        k.x-=step(fract(p.x*5.),shift);
        vec3 h=hash32(k);
        if(h.z<.63)continue;
        vec2 center=(k+vec2(shift,0)+.20+.60*h.xy)*.2;
        float r=.007+.027*pow((h.z-.63)/.37,3.);
        if(abs(center.x-p.x)>.18 || center.y< -1.0+.22*center.x || center.y>1.55)continue;
        float room=10.;
        // Static exclusion radii prevent specks popping as the large drops flex.
        vec4 clearance=vec4(.90,.37,.23,.14);
        for(int i=0;i<4;i++)room=min(room,length(center-drops[i].xy)-clearance[i]);
        if(room<r+.018)continue;
        shade*=1.-.91*bell(length((p-center)/r-vec2(.58,.32))*.68);
        vec3 q=vec3(p.x-center.x,-.64*r,p.y-center.y);
        float t=-dot(q,rd);
        vec3 d=q+t*rd;
        float w=r*r-dot(d,d);
        if(w>0. && t-sqrt(max(0.,w))<nearest){
            vec3 n=(d-sqrt(w)*rd)/r;
            if(n.y<-.64)continue;
            nearest=t-sqrt(w);
            float sky=smoothstep(-.73,.24,-n.y);
            float gleam=pow(max(0.,dot(n,normalize(vec3(-.44,.61,.66)))),38.);
            result=mix(vec3(.002,.012,.01),vec3(.074,.19,.12),sky)*smoothstep(-.67,-.18,n.y)
                  +vec3(7.,5.4,3.2)*gleam+.18*base;
        }
    }
    return nearest<100.?result:base*shade;
}
vec3 environment(vec3 o,vec3 v,float blur){
    if(v.y<-.0001){
        vec2 p=o.xz-o.y*v.xz/v.y;
        if(p.y> -1.38+.22*p.x+.034*sin(7.*p.x)){
            vec3 c=leaf(p);
            if(blur>.5 && p.y<1.7)c=mist(p,v,c);
            return c;
        }
    }
    return garden(o,v,blur);
}
vec3 photo(vec2 uv,vec2 lens){
    vec3 f=normalize(vec3(0,-.182,-1));
    vec3 ro=vec3(.04,.78,0)-f*7.;
    vec3 rd=normalize(5.25*f+vec3(uv.x,-f.z*uv.y,f.y*uv.y));
    vec3 offset=aperture*vec3(lens.x,-f.z*lens.y,f.y*lens.y);
    rd=normalize(rd*(7./dot(rd,f))-offset);
    ro+=offset;
    float t=4.;
    vec2 m;
    for(int i=0;i<72;i++){
        m=map(ro+t*rd);
        if(m.x<.00012 || t>10.)break;
        t+=m.x;
    }
    if(m.x>.0002 || t>10.)return environment(ro,rd,1.1);
    vec4 b=drops[int(m.y)];
    // Refine the spherical surface for the critical-angle rays at the silhouette.
    vec3 oc=ro-vec3(b.x,-b.w,b.y);
    float disc=b.z*b.z-dot(cross(oc,rd),cross(oc,rd));
    if(disc<0.)return environment(ro,rd,1.1);
    t=-dot(oc,rd)-sqrt(disc);
    vec3 p=ro+t*rd;
    vec3 n=normalize(oc+t*rd);
    if(DEBUG_MODE==2)return .5+.5*n;
    vec3 v=refract(rd,n,.75);
    float path=-2.*b.z*dot(v,n);
    vec3 exitP=p+path*v;
    vec3 tx;
    if(exitP.y<0.)tx=leaf(p.xz-p.y*v.xz/v.y);
    else{
        vec3 outN=normalize(n*b.z+path*v);
        tx=environment(exitP,refract(v,-outN,1./.75),.022);
    }
    float F=.021+.979*pow(clamp(1.+dot(n,rd),0.,1.),5.);
    vec3 water=mix(tx,environment(p,reflect(rd,n),.06),F);
    return water*(.24+.76*smoothstep(.025,.41,p.y/b.z));
}
void mainImage(out vec4 color,in vec2 fragCoord){
    phase=TAU_DROP*fract(iTime/3.);
    drops[0]=bead(vec2(-.22,0),.91,-.872+swing*sin(phase));
    drops[1]=bead(vec2(1.16,-.07),.37,-.8+.045*sin(phase-.6));
    drops[2]=bead(vec2(-1.63,-.26),.23,-.78+.045*sin(phase+.9));
    drops[3]=bead(vec2(1.91,-.35),.14,-.86+.045*sin(phase));
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec3 c=vec3(0);
    for(int i=0;i<samples;i++){
        float a=2.39996323*float(i);
        vec2 lens=vec2(cos(a),sin(a))*sqrt((float(i)+.5)/float(samples));
        vec2 j=(fract(vec2(.754877,.56984)*(float(i)+.5))-.5)*2./iResolution.y;
        vec2 xy=mat2(.996,.089,-.089,.996)*(uv+j);
        c+=tonemapAgXPunchy(photo(xy,lens)*1.28/(1.+.28*dot(uv,uv)));
    }
    color=vec4(linearToSrgb(c/float(samples))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
