#version 300 es
// float waterDispersion(float k, float depth, float gravity) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/water/fn-204-waterDispersion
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

// ---- shader-skills library: water ----
// Angular frequency sqrt(g*k*tanh(k*depth)) for finite-depth gravity waves. Nonpositive inputs are clamped.
float waterDispersion(float k, float depth, float gravity) {
    k = max(k,0.0);
    float e = exp(-2.0*k*max(depth,0.0));
    return sqrt(max(gravity,0.0)*k*(1.0-e)/(1.0+e));
}
// Exact unpolarized dielectric Fresnel for a positive incident cosine and positive refractive indices. Returns 1 for total internal reflection. Caller chooses etaIncident/etaTransmitted for the ray's side.
float fresnelDielectric(float cosIncident, float etaIncident, float etaTransmitted) {
    float ci = clamp(abs(cosIncident),0.0,1.0);
    float ei = max(etaIncident,0.000001), et = max(etaTransmitted,0.000001);
    if (abs(ei-et)<0.0000001) return 0.0;
    float sinT2 = (ei*ei)/(et*et)*max(0.0,1.0-ci*ci);
    if (sinT2>=1.0) return 1.0;
    float ct = sqrt(max(0.0,1.0-sinT2));
    float rs = (ei*ci-et*ct)/max(ei*ci+et*ct,0.000001);
    float rp = (et*ci-ei*ct)/max(et*ci+ei*ct,0.000001);
    return clamp(0.5*(rs*rs+rp*rp),0.0,1.0);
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
// The collector's shallows. Metres, z up.
// @render time=1.2
const float DEPTH=.14, GRAVITY=9.81, SLOPE=1.;
const vec3 SUN=vec3(-.64,.28,.715);
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
// Precomputed roots k tanh(kD) = (2 pi n / .75)^2 / g
vec3 sea(vec2 p,float t){
    const float ks[5]=float[5](8.578686,28.636131,64.388858,114.469078,178.857935);
    const float steep[5]=float[5](.085,.063,.051,.042,.024);
    vec3 s=vec3(0);
    for(int i=0;i<15;i++){
        int j=i/3;
        float a=.52+float(i)*2.41+.34*sin(float(i)*4.3);
        vec2 dir=vec2(cos(a),sin(a));
        float k=ks[j];
        float phase=k*dot(p,dir)-waterDispersion(k,DEPTH,GRAVITY)*t+float(i)*7.3;
        s+=steep[j]*vec3(sin(phase)/k,dir*cos(phase));
    }
    return s*SLOPE;
}
// Polar growth field. Angular lobes attenuate into the umbo.
float fan(vec2 p,out vec3 g){
    float r=length(p),a=atan(p.x,max(.024,p.y));
    float rib=cos(55.*a+.65*sin(a*11.)+.23*sin(19.*r+4.*a));
    float radius=.57+.47*cos(1.58*a)+.013*rib+.006*sin(34.*a);
    float d=min(p.y,min(radius-r,(1.09-abs(a))*r));
    g=vec3(r/radius,a,rib);
    vec2 w=vec2(abs(p.x+.018)-.21,p.y);
    float ear=min(-w.x,min(w.y+.048-.14*abs(p.x),.222-w.y-.52*abs(p.x)));
    return max(d,ear-.23*max(0.,.048-w.y+w.x));
}
float valve(vec2 p){
    vec3 g;
    float d=fan(p,g);
    float u=clamp(g.x,0.,1.);
    float h=smoothstep(.025,.23,p.y)*(.086+.34*u)*sqrt(1.-u)*smoothstep(-.035,.195,d);
    h+=.015*g.z*smoothstep(.09,.58,u)*smoothstep(.0,.08,d);
    return smoothstep(-.003,.022,d)*(.028+.024*smoothstep(.05,.24,p.y)+h+.003*cos(p.x*78.)*(1.-smoothstep(.02,.2,p.y)));
}
void shell(vec2 q,vec2 view,vec2 center,float size,float ang,vec3 dye,inout vec3 col,inout float z){
    mat2 R=turn(ang);
    vec2 p=R*(q-center)/size+vec2(0,.46);
    if(dot(p-vec2(0,.46),p-vec2(0,.46))>.85)return;
    vec3 g;
    vec2 sun=R*SUN.xy/SUN.z;
    // Trace the refracted sightline against the ribbed relief.
    vec2 origin=p;
    float hi=.31,lo=0.;
    for(int j=1;j<=24;j++){
        float h=.31*(1.-float(j)/24.);
        if(valve(origin+R*view*h)>h){lo=h;break;}
        hi=h;
    }
    for(int j=0;j<6;j++){
        float h=.5*(hi+lo);
        if(valve(origin+R*view*h)>h)lo=h;else hi=h;
    }
    p+=R*view*lo;
    float d=fan(p,g);
    if(lo<=0.){
        float occ=0.;
        for(int j=1;j<=10;j++){
            float v=float(j)*.026;
            occ=max(occ,smoothstep(-.38*v,.38*v,valve(p+sun*v)-v));
        }
        col*=mix(vec3(1),vec3(.115,.22,.29),occ)*(1.-.52*exp(39.*d));
        return;
    }
    z=lo*size;
    vec2 e=vec2(.004,0);
    vec3 n=normalize(vec3((vec2(valve(p-e.xy),valve(p-e.yx))-vec2(valve(p+e.xy),valve(p+e.yx)))*R,.008));
    float u=mix(length(p),g.x,smoothstep(.06,.24,p.y));
    float band=u+.004*valueNoise(p*34.)+.015*sin(g.y*9.);
    float growth=sin(254.*band+3.*sin(45.*band));
    float pigment=.09*valueNoise(p*135.)+valueNoise(vec2(g.y*11.,band*8.))+.16*sin(band*34.)+.24*valueNoise(vec2(58.*g.y,band*38.));
    float pearl=smoothstep(.84,1.02,u)+.29*(1.-smoothstep(.03,.32,p.y));
    vec3 base=mix(vec3(1,.8,.54),dye,smoothstep(.36,.72,pigment));
    base=mix(base,vec3(1.,.77,.52),pearl*.8);
    float hinge=1.-smoothstep(.052,.18,p.y+.03*cos(12.*p.x));
    base=mix(base,vec3(.96,.6,.36)*(.7+.22*sin(145.*p.y+abs(p.x)*25.)+.18*valueNoise(p*97.)),hinge);
    base*=.84+.128*growth+.075*g.z+.115*valueNoise(p*150.);
    float vis=1.;
    for(int j=1;j<=12;j++){
        float h=float(j)*.012;
        vis=min(vis,smoothstep(-.32*h,.25*h,lo+h-valve(p+sun*h)+.003));
    }
    float light=max(0.,dot(n,SUN))*vis;
    col=base*(vec3(.19,.24,.29)+1.28*light)+.53*vis*pow(max(0.,dot(n,normalize(SUN+vec3(view,1)))),36.);
}
// Coarse grit, calcareous chips and water-worn gravel
void chips(vec2 q,float scale,float density,inout vec3 c){
    vec2 x=q*scale;
    vec2 id=floor(x);
    float seed=hash12(id);
    if(seed>density)return;
    vec2 v=turn(seed*312.)*(fract(x)-.5+.26*(hash22(id+4.)-.5));
    v.y*=1.+hash12(id+7.);
    float radius=.075+.185*hash12(id+18.);
    float d=length(v)/radius+.26*(valueNoise(11.*v+id)-.5);
    c*=1.-.57*exp(-2.2*max(0.,d-.78));
    if(d<1.){
        vec3 n=normalize(vec3(v/radius,sqrt(max(.01,1.-d*d))));
        vec3 albedo=mix(vec3(.076,.033,.015),vec3(1,.86,.62),hash12(id-5.));
        c=albedo*(.23+max(0.,dot(n,SUN)))*(.64+.53*valueNoise(21.*v+id));
    }
}
// Curved blades rooted beyond the frame, bent toward the light.
void grass(float t,vec2 q,vec2 root,float angle,float len,float width,float seed,inout vec3 c){
    vec2 v=turn(angle)*(q-root);
    float u=clamp(v.y/len,0.,1.);
    if(v.y<0.||u>=1.||abs(v.x)>.08)return;
    float surge=sea(root,t-.05*u).x;
    float bend=.016*sin(5.*u+seed)+(.022+.35*surge)*u*u;
    float r=width*(1.-.94*u)*(.8+.2*cos(9.*u+seed));
    float x=(v.x-bend)/r;

    float shadow=(v.x-bend-.012*u);
    c*=1.-.54*exp(-shadow*shadow/(r*r+.00008*u))*(1.-smoothstep(.89,1.,u));
    float ridge=.5+.5*cos(3.*x+2.*sin(6.*u));
    vec3 leaf=mix(vec3(.022,.05,.004),vec3(.27,.38,.05),ridge);
    leaf*=.68+.14*sin(22.*x)*smoothstep(.002,.007,r)+.33*valueNoise(v*286.);
    leaf+=vec3(.15,.13,.04)*smoothstep(.73,1.,abs(x));
    c=mix(c,leaf,1.-smoothstep(r-.0005,r+.0005,abs(v.x-bend)));
}
vec3 bottom(float t,vec2 q,vec2 view,out float z){
    z=0.;
    float ripple=sin(63.*q.x+27.*q.y+4.*valueNoise(8.*q));
    float grain=valueNoise(q*920.);
    vec3 c=vec3(.84,.63,.37)*(.28+.65*grain+.16*ripple+.23*valueNoise(q*68.));
    float bank=smoothstep(.42,.8,valueNoise(q*11.+17.));
    chips(q,225.,.19+.46*bank,c);
    chips(q,88.,.045+.36*bank,c);
    chips(q,33.,.014+.24*bank,c);
    grass(t,q,vec2(-.245,-.19),1.13,.188,.008,2.,c);
    grass(t,q,vec2(-.23,-.19),.66,.136,.007,4.,c);
    grass(t,q,vec2(-.25,-.19),.42,.17,.01,3.,c);
    grass(t,q,vec2(.255,.19),-2.54,.166,.009,1.,c);
    grass(t,q,vec2(.255,.19),-2.14,.196,.007,4.,c);
    shell(q,view,vec2(-.043,.004),.16,-.98,vec3(.61,.061,.017),c,z);
    shell(q,view,vec2(.092,-.039),.081,2.28,vec3(.37,.097,.036),c,z);
    return c;
}
vec3 lagoon(vec2 uv,float t){
    vec3 eye=normalize(vec3(.04,-.59,1.));
    vec2 slope=eye.xy/eye.z;
    vec3 flatRay=refract(-eye,vec3(0,0,1),1./1.333);
    // Iterate the height of the entry point along an orthographic ray.
    vec2 center=uv*vec2(.126,.146)+flatRay.xy*DEPTH/flatRay.z;
    vec2 p=center+slope*sea(center,t).x;
    p=center+slope*sea(p,t).x;
    vec3 w=sea(p,t);
    vec3 n=normalize(vec3(-w.yz,1));
    vec3 ray=refract(-eye,n,1./1.333);
    float depth=DEPTH+w.x;
    vec2 q=p-ray.xy*depth/ray.z;
    float z;
    vec3 c=bottom(t,q,ray.xy/ray.z,z);
    q+=z*ray.xy/ray.z;
    // Approximate inverse sun-ray map and regularized area compression.
    vec2 l=q+(depth-z)*SUN.xy/SUN.z;
    vec2 eps=vec2(.0006,0.);
    l-=.32*(depth-z)*sea(l,t).yz;
    vec2 s=sea(l,t).yz;
    mat2 J=mat2((sea(l+eps.xy,t).yz-s),(sea(l+eps.yx,t).yz-s))/.0006;
    float det=determinant(mat2(1.)+J*(depth-z)*.47);
    float focus=.24+.57/sqrt(.006+det*det);
    float beam=smoothstep(-.08,.115,.101-abs(q.y-.34*q.x)+.085*(valueNoise(q*16.)-.5));
    c*=mix(vec3(.09,.25,.34),vec3(1.2,1.09,.88)*focus,beam)*exp(-vec3(4.,1.9,1.6)*(depth-z));
    // A bright patch of sky separate from the transmitted key.
    vec3 sky=vec3(.28,.63,.86)*smoothstep(-.4,.4,n.y*3.+uv.y);
    float spec=dot(reflect(-eye,n),normalize(vec3(-.51,.96,.73)));
    float F=fresnelDielectric(max(0.,dot(n,eye)),1.,1.333);
    c=mix(c+vec3(.004,.018,.019),sky+vec3(98.,83.,62.)*pow(max(0.,spec),1750.),F);
    return tonemapAgXPunchy(c*1.64);
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=(vec2(i%2,i/2)-.5)*.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        c+=.25*lagoon(uv,.25*mod(iTime,3.));
    }
    fragColor=vec4(linearToSrgb(c)+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
