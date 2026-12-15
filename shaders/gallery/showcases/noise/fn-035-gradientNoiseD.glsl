#version 300 es
// vec3 gradientNoiseD(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/noise/fn-035-gradientNoiseD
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
// Unit gradient for a 2D lattice point.
vec2 latticeGradient(vec2 cell) {
    float a = TAU * hash12(cell);
    return vec2(cos(a), sin(a));
}
// 2D gradient (Perlin-style) noise with analytic derivatives. Returns vec3(value, d/dx, d/dy). Gradient noise has less grid-aligned blockiness than value noise. Prefer it for fBm.
vec3 gradientNoiseD(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec2 ga = latticeGradient(i);
    vec2 gb = latticeGradient(i + vec2(1.0, 0.0));
    vec2 gc = latticeGradient(i + vec2(0.0, 1.0));
    vec2 gd = latticeGradient(i + vec2(1.0, 1.0));
    float va = dot(ga, f);
    float vb = dot(gb, f - vec2(1.0, 0.0));
    float vc = dot(gc, f - vec2(0.0, 1.0));
    float vd = dot(gd, f - vec2(1.0, 1.0));
    float k = va - vb - vc + vd;
    float value = va + u.x * (vb - va) + u.y * (vc - va) + u.x * u.y * k;
    vec2 deriv = ga + u.x * (gb - ga) + u.y * (gc - ga) + u.x * u.y * (ga - gb - gc + gd)
               + du * (vec2(vb - va, vc - va) + u.yx * k);
    return vec3(value, deriv);
}
// 3D gradient noise with analytic derivatives. Returns vec4(value, d/dx, d/dy, d/dz); value equals gradientNoise(p). The trilinear blend is expanded as a polynomial in the fade weights, so the gradient is the same blend of the corner gradients plus the chain-rule term of the fade.
vec4 gradientNoiseD(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f), du = quinticFadeDeriv(f);
    vec3 g000 = hash33(i) * 2.0 - 1.0;
    vec3 g100 = hash33(i + vec3(1, 0, 0)) * 2.0 - 1.0;
    vec3 g010 = hash33(i + vec3(0, 1, 0)) * 2.0 - 1.0;
    vec3 g110 = hash33(i + vec3(1, 1, 0)) * 2.0 - 1.0;
    vec3 g001 = hash33(i + vec3(0, 0, 1)) * 2.0 - 1.0;
    vec3 g101 = hash33(i + vec3(1, 0, 1)) * 2.0 - 1.0;
    vec3 g011 = hash33(i + vec3(0, 1, 1)) * 2.0 - 1.0;
    vec3 g111 = hash33(i + vec3(1, 1, 1)) * 2.0 - 1.0;
    float v000 = dot(g000, f);
    float v100 = dot(g100, f - vec3(1, 0, 0));
    float v010 = dot(g010, f - vec3(0, 1, 0));
    float v110 = dot(g110, f - vec3(1, 1, 0));
    float v001 = dot(g001, f - vec3(0, 0, 1));
    float v101 = dot(g101, f - vec3(1, 0, 1));
    float v011 = dot(g011, f - vec3(0, 1, 1));
    float v111 = dot(g111, f - vec3(1, 1, 1));
    // value = v000 + kx u.x + ky u.y + kz u.z + kxy u.x u.y + kyz u.y u.z + kzx u.z u.x + kxyz u.x u.y u.z
    float kx = v100 - v000, ky = v010 - v000, kz = v001 - v000;
    float kxy = v000 - v100 - v010 + v110;
    float kyz = v000 - v010 - v001 + v011;
    float kzx = v000 - v100 - v001 + v101;
    float kxyz = -v000 + v100 + v010 - v110 + v001 - v101 - v011 + v111;
    float value = v000 + kx * u.x + ky * u.y + kz * u.z
                + kxy * u.x * u.y + kyz * u.y * u.z + kzx * u.z * u.x + kxyz * u.x * u.y * u.z;
    vec3 grad = g000 + (g100 - g000) * u.x + (g010 - g000) * u.y + (g001 - g000) * u.z
              + (g000 - g100 - g010 + g110) * u.x * u.y
              + (g000 - g010 - g001 + g011) * u.y * u.z
              + (g000 - g100 - g001 + g101) * u.z * u.x
              + (-g000 + g100 + g010 - g110 + g001 - g101 - g011 + g111) * u.x * u.y * u.z
              + du * vec3(kx + kxy * u.y + kzx * u.z + kxyz * u.y * u.z,
                          ky + kxy * u.x + kyz * u.z + kxyz * u.x * u.z,
                          kz + kyz * u.y + kzx * u.x + kxyz * u.x * u.y);
    return vec4(value, grad);
}

// ---- shader-skills library: operators ----
// Smooth union (polynomial, C1). Blends where |a - b| < k, with a max bulge of k/4.
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}
// Smooth intersection, the mirror of smin.
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

// ---- shader-skills library: color ----
// Exact sRGB encode (OETF): linear -> display [0,1]. Apply exactly once, after tonemapping. pow(c, 1/2.2) is visibly wrong near black (0.001 encodes to 0.013 here vs 0.043 with 2.2).
vec3 linearToSrgb(vec3 c) {
    c = max(c, 0.0);
    return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c));
}

// ---- shader ----
// Passage | a reef manta sculling against the current
// @render time=1.2
const float SPAN=.845;
const float CHOP=.0038;
const float BANK=.78;
const int AA=2;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float oval(vec2 p,vec2 r){return (length(p/r)-1.)*min(r.x,r.y);}
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
float sq(float x){return x*x;}

// Return wave height and world slopes. Row-vector multiplication applies
// the transpose of the octave rotation. Frequency cancels in the slope.
vec3 swell(vec2 p,float t){
    vec3 s=vec3(0.);
    for(int i=0;i<4;i++){
        float f=4.6*exp2(float(i)), a=t*float(i+1);
        mat2 m=turn(float(i)*2.1);
        vec3 h=gradientNoiseD(m*p*f+vec2(.49*cos(a),.32*sin(a)));
        s+=pow(.59,float(i))*vec3(h.x/f,h.yz*m);
    }
    return s;
}
// Inverse projection of the flexed fins. Tips lag behind the roots.
vec2 rest(vec2 p,float t){
    float x=abs(p.x);
    float a=t-2.4*x+1.6*p.y+.22*p.x;
    p.x*=1.+.23*x*x*sq(sin(a));
    p.y+=.105*x*x*sin(a)+.026*cos(t)*x;
    return p;
}
// Signed outline and dorsal height in body coordinates
vec2 mantle(vec2 p,float t){
    float x=abs(p.x), y=p.y;
    float u=max(x-.20,0.)*1.25;
    float front=.337-.34*u-.065*u*u;
    float back=-.433+.60*u-.231*u*u;
    float fin=smax(y-front,back-y,.025);
    fin=smax(fin,x-.996,.036);
    float head=smax(x-.226,abs(y-.225)-.151,.07);
    float d=smin(fin,head,.07);
    float lobe=oval(vec2(x-.153-.16*(y-.4),y-.404),vec2(.045,.117));
    d=smin(d,lobe,.026);
    float z=.058*sqrt(clamp(-fin*4.,0.,1.));
    z+=.122*exp(-sq(4.9*x)-sq((y-.04)*2.8));
    z+=.046*exp(-sq((x-.205)*24.)-sq((y-.304)*16.));
    z+=.025*exp(-sq((x-.15)*41.)-sq((y-.421)*10.));
    z+=.022*exp(-sq(31.*x)-sq((y+.26)*6.));
    z+=.34*x*x*sin(t-2.4*x+1.6*y+.22*p.x);
    return vec2(d,z);
}
float whip(vec2 p,float t){
    float l=clamp((-p.y-.37)*1.18,0.,1.);
    float x=p.x-.088*l*l*sin(t-4.*l);
    return max(abs(x)-mix(.013,.002,l),abs(p.y+.788)-.423);
}
// Warped gaps between the nearest two light pools
float focusLight(vec2 p,float t){
    vec2 cell=floor(p);
    vec2 best=vec2(5.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=cell+vec2(i,j), h=hash22(id);
        vec2 v=id+.27+.46*h+.18*sin(6.28*h.yx+t)-p;
        float d=dot(v,v);
        best=vec2(min(d,best.x),min(best.y,max(best.x,d)));
    }
    return exp(-10.*(best.y-best.x));
}
vec3 bottomColor(vec2 p,float t,out float depth){
    vec3 base=gradientNoiseD(p*1.84+5.);
    float reef=p.x+.46*p.y+.15+base.x*.65;
    float detail=0., w=.39;
    vec2 q=p*5.;
    for(int i=0;i<6;i++){
        float n=gradientNoiseD(q).x;
        reef+=w*n;
        detail+=abs(n)*sqrt(w);
        q=turn(.76)*q*2.08;
        w*=.62;
    }
    float rock=smoothstep(.83,1.08,reef+.25*detail);
    depth=smoothstep(-1.8,1.65,reef);
    vec2 dir=vec2(.38,.92);
    float a=dot(dir,p)*79.+12.*base.x+2.5*gradientNoiseD(p*6.).x;
    float ripple=sin(a+.48*sin(a))*(.11+.068*base.x);
    float grit=gradientNoiseD(p*133.).x;
    vec3 sand=vec3(1.15,.89,.52)*(.87+ripple+.18*grit+.23*base.x-.24*detail);
    vec3 coral=mix(vec3(.026,.072,.055),vec3(.48,.35,.15),smoothstep(.22,.77,detail+.16*grit));
    return mix(sand,coral,rock);
}
// Small attendant fish in the water column over the reef.
float fishBody(vec2 p,float beat){
    p.x+=.009*sin(beat+31.*p.y)*smoothstep(.0,.06,-p.y);
    float d=oval(p,vec2(.014,.052));
    float fin=max(abs(p.x)+.55*(p.y+.046),abs(p.y+.059)-.014);
    return min(d,fin);
}
vec3 scene(vec2 uv,float t,float px){
    vec3 s=swell(uv,t);
    vec2 p=uv+CHOP*3.*s.yz;
    float depth;
    vec3 bed=bottomColor(p,t,depth);
    mat2 rot=turn(BANK+.043*sin(t));
    vec2 center=vec2(-.115,.079)+vec2(.053*sin(t),.038*cos(t));
    vec2 q=rot*(p-center)/SPAN;
    vec2 shade=q+vec2(.36,.15);
    float lift=sin(t-2.4*abs(shade.x)+1.6*shade.y);
    shade+=vec2(.19,.08)*sq(shade.x)*lift;
    float shadow=cover(mantle(rest(shade,t),t).x,.058+.025*lift);
    shadow+=.17*cover(whip(shade,t),.039);
    float ca=focusLight(p*4.8+s.yz*.166,t);
    bed*= (.81+.72*ca*(1.-.75*depth))*(1.-.78*shadow);
    vec3 trans=exp(-vec3(2.9,.58,.64)*(.32+1.78*depth));
    vec3 col=bed*trans+vec3(.002,.068,.115)*(1.-trans);
    vec2 b=rot*(uv+CHOP*s.yz-center)/SPAN;
    vec2 r=rest(b,t);
    vec2 dz=mantle(r,t);
    float tail=whip(b,t);
    if(min(tail,dz.x)<px*2.){
        vec2 e=vec2(.003,0.);
        vec3 N=normalize(vec3(mantle(r-e,t).y-mantle(r+e,t).y,
                              mantle(r-e.yx,t).y-mantle(r+e.yx,t).y,.006));
        vec3 L=normalize(vec3(.85,.36,.73));
        float x=abs(r.x),y=r.y;
        float n=gradientNoiseD(r*29.).x;
        float grain=gradientNoiseD(r*119.).x;
        float saddle=oval(vec2(x-.273+.8*(y-.18)+.028*sin(22.*y),y-.184),vec2(.089,.104));
        saddle=max(saddle,.165-x+.073*cos(18.*y));
        float rim=dz.x+.013+.015*n;
        float white=cover(min(saddle+.056*n+.018*grain,-rim+.008),.017);
        white*=smoothstep(.24,.52,x)+.72*cover(x-.32,.09);
        // Broken ivory edging and pores follow the trailing margin.
        vec2 spots=vec2(r.x*24.,(y+.433-.60*max(0.,x-.2)*1.25)*26.);
        vec2 id=floor(spots);
        float speck=length(fract(spots)-.25-.5*hash22(id));
        white+=.42*cover(speck-.105,.065)*cover(abs(spots.y-1.9)-1.3,1.1)*smoothstep(.22,.58,hash12(id));
        float fold=exp(-sq((x-.145-.12*(y-.42))*70.))*smoothstep(.35,.42,y);
        float eye=length(vec2(x-.211,y-.31));
        vec3 pigment=mix(vec3(.009,.018,.023),vec3(.63,.76,.72),clamp(white+.65*fold,0.,1.));
        pigment*=1.+.24*grain+.2*n;
        float sheen=pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),22.);
        vec3 skin=pigment*(.33+.87*max(0.,dot(N,L)))+vec3(.083,.123,.151)*sheen;
        // Short dorsal fin with an oblique shadow on the tail root.
        float dorsal=oval(vec2(r.x+.14*(y+.374),y+.374),vec2(.018,.064));
        skin*=1.-.72*cover(oval(vec2(r.x+.031,y+.389),vec2(.032,.061)),.011);
        skin=mix(skin,vec3(.012,.028,.037)+.105*smoothstep(.0,.02,r.x),cover(dorsal,.005));
        skin*=1.-.88*cover(eye-.014,.004);
        skin+=.46*cover(length(vec2(x-.207,y-.316))-.004,.003);
        skin*=.82+.63*focusLight(uv*5.+.094*s.yz,t);
        skin=mix(vec3(.005,.017,.019),skin,cover(dz.x,px));
        skin=skin*vec3(.56,.88,.92)+vec3(.001,.019,.027);
        col=mix(col,skin,cover(min(tail,dz.x),px));
    }
    const vec2 shoal[7]=vec2[7](vec2(.67,-.29),vec2(.86,-.06),
        vec2(.78,-.43),vec2(1.08,.21),vec2(1.16,-.035),
        vec2(1.36,.47),vec2(.94,.35));
    for(int i=0;i<7;i++){
        float k=float(i);
        vec2 h=hash22(vec2(k,81.));
        float beat=3.*t+21.*h.x;
        vec2 pos=shoal[i];
        pos+=vec2(.065*cos(t+2.*h.x),.08*sin(t+h.y));
        mat2 m=turn(.42+.32*h.y+.15*sin(beat));
        vec2 fish=m*(uv+s.yz*.006-pos)/(.66+.36*h.y);
        col*=1.-.29*cover(fishBody(m*(p-pos+vec2(.14,-.052)),beat),.038);
        float d=fishBody(fish,beat);
        vec3 scales=mix(vec3(.036,.095,.116),vec3(.87,.81,.45),smoothstep(-.008,.012,fish.x));
        scales*=.74+.26*cos(219.*fish.y);
        if(fish.y<-.042)scales=vec3(.58,.35,.05);
        scales*=1.-.84*cover(length(fish-vec2(.006,.031))-.0035,.002);
        col=mix(col,scales*vec3(.65,.89,.94)+vec3(.002,.04,.06),cover(d,px));
    }
    vec2 glint=s.yz-vec2(-1.82,.70)+uv*.75;
    col+=vec3(1.,.96,.78)*exp(-10.*dot(glint,glint))*.83;
    col+=vec3(.013,.033,.041)*sq(max(0.,.51+s.yz.x*.31-.26*uv.x));
    return col*(1.13-.149*dot(uv,uv));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 color=vec3(0.);
    for(int j=0;j<AA;j++)for(int i=0;i<AA;i++){
        vec2 offset=(vec2(i,j)+.5)/float(AA)-.5;
        vec2 uv=(2.*(fragCoord+offset)-iResolution.xy)/iResolution.y;
        color+=scene(uv,TAU*fract(iTime/3.),1.35/iResolution.y);
    }
    fragColor=vec4(linearToSrgb(color/float(AA*AA)),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
