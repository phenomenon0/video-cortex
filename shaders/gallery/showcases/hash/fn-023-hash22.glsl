#version 300 es
// vec2 hash22(vec2 p) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/hash/fn-023-hash22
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
// Reed sentinel | damselfly
// @render time=0.35
#define DEBUG_MODE 0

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
// 2D gradient noise.
float gradientNoise(vec2 p) { return gradientNoiseD(p).x; }
// Dot product of a hashed 3D gradient with the offset to its lattice corner.
float latticeGradDot(vec3 cell, vec3 corner, vec3 f) {
    vec3 g = hash33(cell + corner) * 2.0 - 1.0;
    return dot(g, f - corner);
}
// 3D gradient noise.
float gradientNoise(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = quinticFade(f);
    return mix(mix(mix(latticeGradDot(i, vec3(0, 0, 0), f), latticeGradDot(i, vec3(1, 0, 0), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 0), f), latticeGradDot(i, vec3(1, 1, 0), f), u.x), u.y),
               mix(mix(latticeGradDot(i, vec3(0, 0, 1), f), latticeGradDot(i, vec3(1, 0, 1), f), u.x),
                   mix(latticeGradDot(i, vec3(0, 1, 1), f), latticeGradDot(i, vec3(1, 1, 1), f), u.x), u.y), u.z);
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
const int FBM_MAX_OCTAVES = 12;
// Fractional Brownian motion over 2D gradient noise. Each octave is rotated to hide lattice alignment. persistence 0.5 is the classic look (H = 1). Lower is smoother, higher is rougher.
float fbm(vec2 p, int octaves, float lacunarity, float persistence) {
    const mat2 octaveRotation = mat2(0.8, 0.6, -0.6, 0.8);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec2(17.13, -3.71);
    }
    return 1.4 * sum / max(norm, 1e-8);
}
// 2D fBm with the usual defaults (lacunarity 2.01 so octave peaks never re-align, persistence 0.5).
float fbm(vec2 p, int octaves) { return fbm(p, octaves, 2.01, 0.5); }
// fBm over 3D gradient noise.
float fbm(vec3 p, int octaves, float lacunarity, float persistence) {
    const mat3 octaveRotation = mat3(0.00, 0.80, 0.60,
                                     -0.80, 0.36, -0.48,
                                     -0.60, -0.48, 0.64);
    float sum = 0.0, amp = 1.0, norm = 0.0;
    for (int i = 0; i < FBM_MAX_OCTAVES; i++) {
        if (i >= octaves) break;
        sum += amp * gradientNoise(p);
        norm += amp;
        amp *= persistence;
        p = lacunarity * (octaveRotation * p) + vec3(17.13, -3.71, 5.29);
    }
    return sum / max(norm, 1e-8);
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
const float density=26.;
vec3 sun;
float yaw;
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float bell(float x){return exp(-x*x);}
float sqr2(vec2 v){return dot(v,v);}
float mask(float d,float w){return 1.-smoothstep(-w,w,d);}
vec3 marsh(vec2 p,float t){
    p+=.025*vec2(sin(t),cos(t));
    float f=fbm(p*1.35,4);
    vec3 col=mix(vec3(.001,.005,.009),vec3(.045,.127,.115),smoothstep(-.45,.63,f*.55+.25*p.y-.35*p.x));
    for(int i=0;i<34;i++){
        vec2 r=hash22(vec2(i,47)), k=hash22(vec2(i,17));
        float d=length(p-(r-.5)*vec2(4.,2.6)-.085*k*sin(t+k.x*6.));
        col+=vec3(1.,.83,.37)*(.012+.33*k.y*k.y)*max(.023,.6-.48*p.x+.34*p.y)*mask(d-.04-k.x*.21,.036+.09*k.x);
    }
    return col;
}
// Return displacement from the nearest corneal lens and its individual tint.
vec4 lens(vec2 uv){
    float row=floor(uv.y/.8660254+.5);
    vec4 hit=vec4(9.);
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 id=vec2(0.,row+float(y));
        id.x=floor(uv.x+.5-.5*mod(id.y,2.))+float(x);
        vec2 seed=hash22(id);
        vec2 q=uv-id*vec2(1.,.8660254)-vec2(.5*mod(id.y,2.),0.)-.18*(seed-.5);
        float d=dot(q,q);
        if(d<sqr2(hit.xy)) hit=vec4(q,seed.x,sqr2(hit.xy));
        else hit.w=min(hit.w,d);
    }
    return hit;
}
vec3 sky(vec3 n){
    vec3 r=reflect(vec3(0,0,-1),n);
    float a=dot(r,sun);
    float tree=sin(13.*r.x+2.*sin(r.y*19.))*.05+sin(r.x*42.)*.023;
    vec3 canopy=vec3(.32,.69,1.)*(.082*smoothstep(.05,.7,r.y+tree)
        +.15*bell((r.y-.48+tree)*13.)*smoothstep(-.4,.6,-r.x));
    return canopy+vec3(1.,.85,.57)*(6.*exp(245.*(a-1.))+.56*exp(18.*(a-1.)))
       +vec3(.48,.82,1.1)*.44*bell((r.x-.91)*16.)*bell((r.y-.3)*4.);
}
vec3 eye(vec2 u,float side,float w){
    float z=sqrt(max(.00001,1.-dot(u,u)));
    vec3 n=vec3(u.x*side,u.y,z);
    // Rotate the lens array under a view-dependent pseudopupil.
    vec2 mat=u-vec2(side*yaw*z,.0);
    vec2 uv=mat*vec2(1.,1.11)*density*(1.+.24*(1.-z));
    uv+=.29*vec2(sin(uv.y*.43),sin(uv.x*.27));
    vec4 cell=lens(uv+side*34.);
    float vis=smoothstep(.16,.61,z)*mask(w*density-.29,.19);
    float pigment=fbm(uv*.16,4);
    float y=mat.y+.22*pigment+.12*mat.x;
    vec3 shell=mix(vec3(.48,.34,.054),vec3(.025,.71,.36),smoothstep(-.81,-.14,y));
    shell=mix(shell,vec3(.002,.21,.32),smoothstep(-.28,.33,y));
    shell=mix(shell,vec3(.001,.015,.045),smoothstep(.32,.59,y));
    float pupil=length((u-vec2(.062,.065))*vec2(.93,1.));
    shell*=.005+.995*smoothstep(.18,.51,pupil+.049*pigment+.046*cell.z*vis);
    shell*=1.-.83*smoothstep(.31,.62,pigment+vis*.17*cell.z)*smoothstep(.06,.24,abs(y));
    vec3 m=normalize(n+vis*.17*vec3(side*cell.x,cell.y,0));
    vec3 c=shell*(.064+.99*max(0.,dot(m,sun))+.28*z+.14*max(-u.y,0.));
    float border=sqrt(cell.w)-length(cell.xy);
    c*=mix(1.,(.79+.44*cell.z)*(.54+.46*smoothstep(0.,.22,border)),vis);
    c+=sky(m)*.69+sky(n)*.19;
    c*=smoothstep(-1.25,-.53,u.x)*(.38+.62*smoothstep(.0,.29,z));
    c+=vec3(1.,.66,.23)*pow(1.-z,4.)*max(0.,dot(n,sun))*2.2;
    if(DEBUG_MODE==5)c=vec3(cell.xy+.5,cell.z);
    return c;
}
float segment(vec2 p,vec2 a,vec2 b,float ra,float rb){
    vec2 v=b-a; float s=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    return length(p-a-s*v)-mix(ra,rb,s);
}
// Sculpted chitin plates. A rolled seam catches the grazing light.
void plate(inout vec3 c,vec2 p,vec2 size,float angle,vec3 dye,float side,float w){
    vec2 u=spin(angle)*p/size;
    float r=length(u);
    float d=(r-1.)*min(size.x,size.y);
    if(d>.12)return;
    float focus=mask(w-.024,.009);
    float rough=fbm(p*(12.+focus*27.)+side,3);
    d+=.005*rough;
    c*=1.-.92*mask(d+.003+p.y*.105-side*p.x*.077,.042);
    if(d>w)return;
    float z=sqrt(max(.0,1.-r*r));
    vec2 g=spin(-angle)*(u/size)*min(size.x,size.y);
    vec3 n=normalize(vec3(g.x*side,g.y,z+.26*bell((d+.012)*155.))+.12*rough);
    float facing=dot(n,sun);
    vec3 a=dye*(.22+.96*max(facing,0.))*(1.+.72*rough);
    a+=sky(n)*(.13+.34*focus+.17*rough)+dye*.23*z;
    // Follicles on the broad plates, with a bright lower lip around each pit.
    if(focus>.5 && size.x>.22 && size.y<.21){
        vec2 st=spin(.39)*p*36.+.47*vec2(sin(p.y*25.),sin(p.x*24.));
        vec2 rnd=hash22(floor(st));
        vec2 pore=fract(st)-.23-.54*rnd;
        float r0=length(pore);
        a*=1.-.64*mask(r0-.117,.085)*smoothstep(.36,.68,rnd.x);
        a+=vec3(.26,.21,.12)*smoothstep(.28,.62,rnd.x)*bell((r0-.154)*14.)*max(0.,-pore.y*4.)*rnd.y;
    }
    a*=.54+.46*smoothstep(.0,.32,z);
    a+=vec3(1.,.72,.4)*max(facing,0.)*focus*bell(d*231.)*.52;
    c=mix(c,a,mask(d,w));
}
// Sparse tapered setae. Evaluate only nearby roots along each arc.
void fringe(inout vec3 c,vec2 p,vec2 size,float count,float len,float side,float w){
    vec2 u=p/size;
    if(abs(length(u)-1.)*min(size.x,size.y)>len+.04)return;
    float theta=dot(u,u)>1e-9 ? atan(u.y,u.x) : 0.;
    float freq=count/6.2831853;
    for(int i=-8;i<=8;i++){
        float id=floor(theta*freq)+float(i);
        vec2 h=hash22(vec2(mod(id,count),count+side));
        float a=(id+h.x)/freq;
        vec2 dir=vec2(cos(a),sin(a));
        vec2 root=size*dir-dir*(.004+.029*h.x);
        vec2 tip=root+spin((h.x-.5)*1.04)*dir*len*(.32+.68*h.y);
        vec2 mid=mix(root,tip,.46)+vec2(-dir.y,dir.x)*len*(h.y-.5)*.22;
        float d=min(segment(p,root,mid,.00195,.0011),segment(p,mid,tip,.0011,.00016));
        vec3 silk=vec3(.98,.76,.46)*(.06+1.26*max(0.,dot(dir,sun.xy*vec2(side,1.))))*h.y;
        c=mix(c,silk,mask(d,w)*.65);
    }
}
vec3 portrait(vec2 st,float t,float w){
    sun=normalize(vec3(-.79,.55,.174));
    vec3 c=marsh(st,t);
    vec3 black=vec3(.006,.013,.018),blue=vec3(.004,.38,.41),ivory=vec3(.69,.44,.118);
    vec2 b=vec2(abs(st.x),st.y);
    b.y+=.054*sin(2.7*b.x)+.029*sin(4.9*b.x);
    float leg=segment(b,vec2(.21,-.54),vec2(1.36,-.68),.092,.048);
    leg=min(leg,segment(b,vec2(1.36,-.68),vec2(1.61,-1.25),.053,.025));
    leg=min(leg,length(b-vec2(1.36,-.68))-.068);
    c=mix(c,black+vec3(.052,.071,.057)*bell((leg+.035)*19.)*smoothstep(-.79,-.55,b.y),mask(leg,.061));
    float side=sign(st.x);
    b.x+=.008*sin(b.y*12.)+.056*cos(b.y*6.);
    plate(c,b-vec2(.18,-.81),vec2(.38,.79),-.35,black,side,.038);
    plate(c,b-vec2(.37,-.95),vec2(.085,.69),-.33,blue*.28,side,.035);
    c*=.29+.71*smoothstep(.43,1.04,length(st*vec2(.74,1.)));
    float tilt=.105*sin(t)+.039*sin(2.*t+.65);
    sun=normalize(vec3(spin(tilt)*vec2(-.79,.55),.174));
    yaw=.137*cos(t+.45);
    vec2 a=spin(tilt)*(st-vec2(.04*sin(t),.079+.023*cos(t)));
    a.x-=yaw*.74*exp(-1.87*a.x*a.x);
    float s=a.x<0.?-1.:1.;
    vec2 p=vec2(abs(a.x),a.y);
    vec2 crown=a;
    crown.y+=.067*cos(7.*a.x);
    plate(c,crown,vec2(.98,.534),0.,black,1.,w);
    fringe(c,crown,vec2(.95,.526),436.,.077,1.,w);
    vec2 u=spin(-.19)*(p-vec2(.786,.045))/vec2(.567,.637);
    u.x*=1.+.143*u.y;
    u.y+=.11*u.x*u.x-.065*u.x;
    float d=length(u)-1.;
    if(d<1.8*w)c=mix(c,eye(u,s,w),mask(d,w*1.8));
    vec2 front=a;
    front.x*=1.+.19*sin(11.*a.y);
    front.y+=.056*cos(a.x*11.);
    plate(c,front-vec2(0,.12),vec2(.351,.375),0.,black,1.,w);
    fringe(c,a-vec2(0,.157),vec2(.31,.238),162.,.073,1.,w);
    vec2 mark=p-vec2(.195,.263);
    mark.y+=.010*sin(mark.x*32.)+.011*sin(mark.x*18.);
    plate(c,mark,vec2(.119,.036),.32,blue*.67,s,w);
    plate(c,p-vec2(.057,.207),vec2(.031,.033),0.,black,s,w);
    plate(c,a-vec2(0,.261),vec2(.035,.031),0.,black,1.,w);
    vec2 jaw=p-vec2(.258,-.315);
    jaw.x+=.051*cos(jaw.y*10.);
    plate(c,jaw,vec2(.185,.269),-.38,black,s,w);
    fringe(c,p-vec2(.258,-.315),vec2(.173,.244),142.,.087,s,w);
    vec2 lip=p-vec2(.137,-.442+.009*sin(2.*t+s));
    lip.y+=.019*sin(lip.x*18.);
    plate(c,lip,vec2(.151,.145),.22,ivory*.61,s,w);
    fringe(c,lip,vec2(.15,.134),89.,.079,s,w);
    vec2 bridge=a-vec2(0,-.194);
    bridge.y+=.018*cos(bridge.x*13.);
    plate(c,bridge,vec2(.366,.192),0.,blue,1.,w);
    fringe(c,a-vec2(0,-.194),vec2(.331,.158),211.,.065,1.,w);
    vec2 face=a-vec2(0,-.356);
    face.y+=.009*cos(face.x*21.)-.019*cos(face.x*9.);
    face.x*=1.-face.y;
    plate(c,face,vec2(.315,.138),0.,black,1.,w);
    plate(c,face-vec2(0,.01),vec2(.291,.109),0.,ivory,1.,w);
    fringe(c,a-vec2(0,-.356),vec2(.28,.102),159.,.071,1.,w);
    vec2 root=vec2(.295,.062),joint=vec2(.355,.302);
    vec2 tip=joint+spin(.21*sin(t*2.+s))*vec2(.211,.337);
    plate(c,p-root,vec2(.092,.079),0.,black,s,w);
    plate(c,p-root,vec2(.061,.052),0.,ivory*.46,s,w);
    vec2 last=root;
    for(int i=0;i<7;i++){
        float f=float(i)/6.;
        vec2 end=mix(joint,tip,f)+vec2(-.047*sin(3.14159*f),0.);
        float r=.022-.019*f;
        float ant=segment(p,last,end,r*1.19,r*.83);
        vec2 axis=normalize(end-last);
        float crossSection=dot(p-last,vec2(-axis.y,axis.x))*s;
        float glow=bell((crossSection-r*.57)/(r*.26+.001));
        c*=1.-.74*mask(ant+.015,.038);
        c=mix(c,black+vec3(.39,.32,.21)*(.65*glow+.38*bell(length(p-last)*98.)),mask(ant,w));
        last=end;
    }
    return c*(1.28-.19*dot(st,st));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    float t=6.2831853*mod(iTime,3.)/3.;
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 delta=spin(.46)*(vec2(i%2,i/2)-.5)*.54;
        vec2 st=(2.*(fragCoord+delta)-iResolution.xy)/iResolution.y;
        c+=tonemapAgX(max(vec3(0.),portrait(st,t,1.36/iResolution.y))*1.63);
    }
    fragColor=vec4(linearToSrgb(c*.25),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
