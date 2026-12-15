#version 300 es
// vec3 temporalProjectUV(vec3 worldPos, vec3 ro, mat3 cam, float focal, float aspect) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/temporal/fn-283-temporalProjectUV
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
// Random vec3 in [0,1)^3 for an integer-valued 3D input.
vec3 hash33(vec3 p) { return uintToUnit(pcg3d(uvec3(ivec3(floor(p))))); }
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

// ---- shader-skills library: camera ----
// Camera-to-world matrix looking from ro toward ta, with roll in radians. Columns are (right, up, forward).
mat3 cameraMatrix(vec3 ro, vec3 ta, float roll) {
    vec3 w = normalize(ta - ro);
    vec3 up = vec3(sin(roll), cos(roll), 0.0);
    vec3 u = normalize(cross(w, up));
    vec3 v = cross(u, w);
    return mat3(u, v, w);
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

// ---- shader-skills library: temporal ----
// Project a world-space point into normalized texture UV [0,1]^2 and positive forward depth z. Returns vec3(texUv, forwardDepth); forwardDepth <= 0 means the point is behind the camera.
vec3 temporalProjectUV(vec3 worldPos, vec3 ro, mat3 cam, float focal, float aspect) {
    vec3 q = worldPos - ro;
    float z = dot(q, cam[2]);
    if (z <= 1e-5) return vec3(-1.0, -1.0, z);
    vec2 screenUv = focal * vec2(dot(q, cam[0]), dot(q, cam[1])) / z;
    vec2 texUv = 0.5 + 0.5 * vec2(screenUv.x / max(aspect, 1e-5), screenUv.y);
    return vec3(texUv, z);
}

// ---- shader ----
// Lantern nursery | three seconds at the forest floor
// @render time=0.6
const float lens=2.4;
const float turn=6.2831853;
vec3 eye;
mat3 basis;
float phase,px;
vec3 projectPoint(vec3 p){
    vec3 uvz=temporalProjectUV(p,eye,basis,lens,iResolution.x/iResolution.y);
    return vec3((uvz.xy-.5)*iResolution.xy*(2./iResolution.y),uvz.z);
}
float sq(float x){return x*x;}
vec3 flight(float i,float t){
    vec3 h=hash32(vec2(i,8));
    if(i==0.)return vec3(.60+.22*cos(t),.10+.19*sin(t)+.045*cos(2.*t),.12+.05*sin(t));
    return vec3((h.xy-.5)*vec2(5.8,3.6),-4.5*h.z-.4)+.11*vec3(cos(t+i),sin(t*2.+i),sin(i+t));
}
vec3 cameraAt(float t){return vec3(.105*sin(t),.04*cos(t),lens);}
vec3 lanterns(vec3 c,vec2 uv,float lo,float hi){
    // Both endpoints move during the shutter interval.
    float previous=phase-.07;
    vec3 oldEye=cameraAt(previous);
    mat3 oldBasis=cameraMatrix(oldEye,vec3(0),0.);
    for(int j=1;j<27;j++){
        float i=float(j);
        vec3 a=projectPoint(flight(i,phase));
        if(a.z<=lo||a.z>hi)continue;
        vec3 prev=temporalProjectUV(flight(i,previous),oldEye,oldBasis,lens,iResolution.x/iResolution.y);
        vec2 oldUV=(prev.xy-.5)*iResolution.xy*(2./iResolution.y);
        vec2 v=oldUV-a.xy,d=uv-a.xy;
        d-=v*clamp(dot(d,v)/max(dot(v,v),1.e-8),0.,1.);
        float r=length(d);
        float w=.004*lens/a.z;
        float blur=.089*abs(1.-lens/a.z);
        float pulse=.035+.62*pow(.5+.5*cos(phase*2.+i*13.-2.),3.);
        float disk=1.-smoothstep(w+blur*.65,w+blur+px,r);
        c+=vec3(1.,.63,.056)*pulse*(disk*4.*w/(w+blur)+.42*exp(-r/(3.*w))+.04*exp(-r/(10.*w)));
    }
    return c;
}
// Bent rachis with opposite tapered pinnae.
vec3 fern(vec3 c,vec2 uv,vec3 base,float angle,float size,float shade){
    vec3 a=projectPoint(base);
    float sc=size*lens/a.z;
    vec2 axis=vec2(cos(angle),sin(angle));
    vec2 p=(uv-a.xy)/sc;
    p=vec2(dot(p,vec2(axis.y,-axis.x)),dot(p,axis));
    p.x-=p.y*p.y*(.25+.04*sin(phase+angle));
    float x=abs(p.x),y=p.y-.43*x-.72*x*x;
    y+=.018*smoothstep(-.07,.07,p.x)+.013*sin(p.y*20.+angle);

    float u=fract(y*21.)-.5;
    float len=.21*sqrt(max(0.,1.-sq((y*21.-7.)/13.)))*(.87+.13*sin(y*32.+angle));
    float f=x/max(len,.001);
    float blade=max((abs(u)-.48*sqrt(max(0.,1.-f*f)))/21.,x-len);
    blade=max(blade,max(-y,y-.94));
    blade+=.023*abs(sin(15.*y+angle))*x;
    float dist=min(blade,max(x-.008*(1.-p.y),abs(p.y-.5)-.5));
    float soft=(px+.11*abs(1.-lens/a.z))/sc;
    vec3 leaf=vec3(.044,.18,.089)*shade*(.65+.32*x+.27*sin(p.y*18.+angle));
    return mix(c,leaf,1.-smoothstep(-soft,soft,dist));
}

// Log spiral with a tangent-matched stalk
vec3 stem(float s){
    float a=s*10.2;
    float r=.621*exp(-.155*a);
    vec2 p=r*vec2(-cos(a),sin(a));
    if(s<0.)p=vec2(-.621+.982*s+2.*s*s,s*6.334);
    p+=vec2(-.27+.041*sin(phase)*smoothstep(-.22,0.,s),.12);
    return vec3(p,.024*sin(a));
}
float widthAt(float s){return .093-.054*s;}
float pulse(){return .22+.78*pow(.5+.5*cos(phase*2.-2.),2.);}
vec3 crozier(vec3 c,vec2 uv){
    float best=10.,along=0.,side=0.;
    vec3 a=projectPoint(stem(-.24));
    float hair=0.,shade=0.,fold=0.;
    vec3 bud=vec3(0);
    for(int j=1;j<=155;j++){
        float s=-.24+.008*float(j);
        vec3 b=projectPoint(stem(s));
        vec2 v=b.xy-a.xy;
        float k=clamp(dot(uv-a.xy,v)/dot(v,v),0.,1.);
        vec2 d=uv-a.xy-v*k;
        float w=widthAt(s-.008*(1.-k))*lens/mix(a.z,b.z,k);
        float dist=length(d)/w;
        vec2 T=normalize(v),N=vec2(T.y,-T.x);
        if(dist<best){
            best=dist;
            along=s-.008*(1.-k);
            side=dot(d,N)/w;
        }
        vec3 seed=hash32(vec2(j,73));
        if(dist<4.6){
            vec2 q=vec2(dot(uv-b.xy,N),dot(uv-b.xy,T))/w;
            // Curved overlapping pinnae in the sheltered inner groove
            if(j%3==0){
                float span=(2.74-s*1.74)*(.83+.29*seed.x);
                float x=(q.x-.29)/span;
                float y=(q.y-(.68+.46*seed.z)*x-.46*x*x)/(.79+.28*seed.y);
                float u=2.*x-1.;
                float r=length(vec2(u,y))+.062*sin(34.*x+seed.z)*abs(y);
                shade=max(shade,1.-smoothstep(.76,1.52,r));
                float mask=1.-smoothstep(1.-px/w,1.+px/w,r);
                if(r<1.37){
                    float rib=sin(48.*x-3.*abs(y)+seed.x*2.);
                    float curl=sqrt(max(0.,1.-r*r));
                    float light=.06+.52*curl*curl+.28*y+.21*rib*curl+.41*exp(-abs(y)*18.);
                    vec3 green=mix(vec3(.026,.085,.005),vec3(.36,.49,.036),clamp(x+.15*seed.x,0.,1.));
                    vec3 ink=green*max(.08,light)+vec3(.28,.48,.21)*pow(max(0.,curl*.82+y*.56),18.);
                    ink+=vec3(.31,.44,.056)*pow(max(x,0.),6.);
                    bud*=1.-.84*(1.-smoothstep(.79,1.37,r));
                    bud=mix(bud,ink*(.57+.43*seed.y),mask);
                    fold=mix(fold,1.,mask);
                }
            }
            for(int h=0;h<4;h++){
                vec3 rnd=hash32(vec2(j,h));
                float t=(-q.x-.86)/(.14+.38*rnd.x);
                float line=abs(q.y+(rnd.y*length(v)/w)-t*(rnd.z-.15)-.12*t*t);
                hair=max(hair,(1.-smoothstep(.0,px/w*1.1,line))*smoothstep(0.,.3,t)*(1.-smoothstep(.48,1.,t)));
            }
        }
        a=b;
    }
    vec2 flame=projectPoint(flight(0.,phase)).xy;
    float lamp=pulse()*exp(-length(uv-flame)*4.8);
    c=mix(c,bud+lamp*vec3(1.8,.69,.015),fold);
    if(best<1.1){
        float h=sqrt(max(0.,1.-best*best));
        float u=asin(clamp(side,-1.,1.));
        float fiber=fbm(vec2(u*14.,along*32.),3);
        float ridge=sin(21.*u+fiber*1.7);
        float mottling=fbm(vec2(u*6.,along*107.),4);
        vec3 leaf=mix(vec3(.016,.052,.004),vec3(.15,.28,.027),.52+.36*side+.35*mottling);
        leaf*=max(.07,.48+.37*side+.15*ridge+.43*fiber);
        leaf*=1.-.88*shade;
        leaf+=vec3(.21,.48,.28)*pow(max(0.,h*.81-side*.58+.036*ridge),28.)*(.39+.32*fiber);
        leaf+=vec3(.46,.86,.23)*pow(min(best,1.),7.)*(.55-.39*side);
        leaf+=vec3(2.,.75,.04)*lamp*(.5+.5*abs(side));
        c=mix(c,leaf,1.-smoothstep(.96,1.04,best));
    }
    return mix(c,vec3(1.35,1.17,.43)+lamp,hair*.39);
}
float oval(vec2 p,vec2 size){
    return 1.-smoothstep(.92,1.08,length(p/size));
}

// Sessile dew beads: inverted canopy, specular window and a transmitted crescent.
vec3 dew(vec3 c, vec2 uv, float s, float offset,float radius){
    vec3 a=projectPoint(stem(s)), b=projectPoint(stem(s+.001));
    vec2 t=normalize(b.xy-a.xy);
    vec2 q=(uv-a.xy-offset*widthAt(s)*vec2(t.y,-t.x)*lens/a.z)*a.z/(radius*lens);
    float r=length(q);
    if(r>2.)return c;
    c*=1.-.78*exp(-2.*dot(q+vec2(.12,.41),q+vec2(.12,.41)));
    float z=sqrt(max(0.,1.-r*r));
    vec3 n=vec3(q,z);
    vec3 sky=vec3(.12,.32,.38)*smoothstep(.05,.92,q.y)+vec3(.009,.031,.017);
    vec3 glass=mix(c*(.32+.63*z),sky,.38+.62*pow(1.-z,3.));
    glass+=vec3(.86,1.,.26)*exp(-25.*sq(r-.72))*max(0.,-q.y)*.95;
    glass+=vec3(3.,4.,4.)*exp(-53.*dot(q-vec2(-.29,.54),q-vec2(-.29,.54)));
    glass+=vec3(1.,.65,.09)*pulse()*pow(max(0.,dot(n,normalize(vec3(.78,.16,.52)))),74.);
    return mix(c,glass,1.-smoothstep(.91,1.08,r));
}
vec3 beetle(vec3 c,vec2 uv){
    vec3 a=projectPoint(flight(0.,phase));
    vec2 q=(uv-a.xy)*a.z/lens;
    float r=length(q);
    q=mat2(.8,.6,-.6,.8)*q;
    q.x=abs(q.x);
    vec2 wing=q-vec2(.052,.054);
    wing=mat2(.83,-.55,.55,.83)*wing;
    wing.y*=1.2+.48*sin(phase*23.);
    float edge=length(wing/vec2(.074,.022));
    c=mix(c,vec3(.37,.63,.57),oval(wing,vec2(.074,.022))*(.12+.46*pow(min(edge,1.),6.)+.09*sq(cos(wing.y*270.+wing.x*31.))));
    c=mix(c,vec3(.018,.012,.005),oval(q-vec2(0,.046),vec2(.022,.048)));
    c+=vec3(.58,.12,.009)*oval(q-vec2(0,.062),vec2(.021,.015));
    c+=vec3(.48,.74,.67)*oval(q-vec2(.013,.081),vec2(.007,.005));
    c+=vec3(1.,.54,.028)*pulse()*(oval(q,vec2(.021,.032))*13.+1.62*exp(-r*29.)+.21*exp(-r*5.));
    return c;
}
vec3 exposure(vec2 fragCoord){
    phase=turn*fract(iTime/3.);
    px=2./iResolution.y;
    eye=cameraAt(phase);
    basis=cameraMatrix(eye,vec3(0),0.);
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    vec2 q=uv+.24*eye.xy;
    float haze=fbm(q*vec2(3.2,1.2),5);
    vec3 c=vec3(.001,.004,.008)+vec3(.048,.21,.25)*exp(-length(q-vec2(-.15,.88))*2.1+2.1*haze);
    for(int j=0;j<56;j++){
        vec3 rnd=hash32(vec2(j,1));
        float r=length(q-(rnd.xy-.5)*vec2(4.,2.3));
        c+=vec3(.034,.078,.063)*sq(rnd.z)*smoothstep(-.45,.9,q.y)*(1.-smoothstep(.032,.163,r));
    }
    c=fern(c,uv,vec3(-2.,-1.65,-1.3),1.78,3.2,.13);
    c=fern(c,uv,vec3(2.4,-1.6,-1.1),2.04,2.67,.09);
    c=lanterns(c,uv,0.,10.);
    c=crozier(c,uv);
    c=dew(c,uv,-.073,-.69,.048);
    c=dew(c,uv,-.085,-.42,.014);
    c=dew(c,uv,.134,-.7,.028);
    c=dew(c,uv,.145,-.53,.011);
    c=dew(c,uv,.273,-.78,.021);
    c=beetle(c,uv);
    c=fern(c,uv,vec3(.1,-1.14,.46),.58,1.77,.14);
    c=fern(c,uv,vec3(-1.1,-.95,.43),1.69,1.04,.052);
    c*=exp(-.42*dot(uv,uv));
    return tonemapAgX(c*1.65);
}

void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec3 sum=vec3(0);
    for(int j=0;j<4;j++){
        vec2 offset=vec2(float(j%2),float(j/2))*.5-.25;
        sum+=exposure(fragCoord+offset);
    }
    fragColor=vec4(linearToSrgb(.25*sum),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
