#version 300 es
// float phaseCornetteShanks(float mu, float g) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/volume/fn-249-phaseCornetteShanks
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
const float PI  = 3.14159265358979;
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

// ---- shader-skills library: volume ----
// Cornette-Shanks phase (a better-normalized Mie approximation). g = 0.8 for atmospheric haze.
float phaseCornetteShanks(float mu, float g) {
    float g2 = g * g;
    return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + mu * mu)
         / ((2.0 + g2) * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// First lift • silk over the flood plain
const float hazeG=.8;
const float eye=.115;
float cover(float d,float w){return 1.-smoothstep(-w,w,d);}
float sqrA(float x){return x*x;}
float bell(vec2 p){return exp(-dot(p,p));}

// Height above the river. Fold ridges away from a meandering channel.
float land(vec2 v){
    float d=abs(v.x-.28*v.y-.57*sin(2.23*v.y));
    vec2 b=v*vec2(1.16,.84);
    float h=.59+.78*fbm(b,6)+.17*fbm(3.6*b,5);
    return max(.0,h)*smoothstep(.47,1.37,v.y)*smoothstep(.16,1.55,d);
}
vec3 valley(vec2 p,vec2 sun,float angle){
    vec3 ray=normalize(vec3(p,1.));
    float mu=clamp(dot(ray,normalize(vec3(sun,1.))),-1.,1.);
    float phase=phaseCornetteShanks(mu,hazeG);
    vec3 gold=vec3(1.,.42,.115);
    // Thin passing cloud attenuates the direct beam feeding the aerosol lobe.
    float beam=.82+.18*cos(angle-2.);
    vec3 halo=gold*phase*beam;
    vec2 l=p-sun;
    float dist=length(l);
    float drift=.012*sin(angle);
    vec2 cloud=vec2(p.x+drift,p.y+.08*p.x)*vec2(3.5,18.);
    float wisps=fbm(cloud+1.35*fbm(cloud*.38,4),7);
    float veil=smoothstep(-.06,.55,wisps);
    vec3 sky=mix(vec3(.29,.29,.31),vec3(.022,.094,.18),smoothstep(.08,.51,p.y));
    sky+=halo*(1.42+.57*veil)+veil*vec3(.28,.19,.13);
    sky+=gold*beam*(4.*exp(-dist*23.)+45.*cover(dist-.025,.0014))*(1.-.83*veil);
    // Find the nearest surface, then bisect the crossing to keep the banks continuous.
    float fall=eye-p.y;
    float water=.93/max(.001,fall);
    float t=min(14.,water);
    float lo=.52;
    bool hit=false;
    for(int i=0;i<216;i++){
        float z=min(t,lo*1.016);
        if(.93-fall*z<land(vec2(p.x,1.)*z)){
            t=z;
            hit=true;
            break;
        }
        if(z>=t)break;
        lo=z;
    }
    vec3 c=sky;
    vec2 dir=vec2(p.x,1.);
    if(hit){
        for(int j=0;j<9;j++){
            float mid=.5*(lo+t);
            if(.93-fall*mid<land(dir*mid))t=mid;
            else lo=mid;
        }
        vec2 v=dir*t;
        float h=land(v);
        float e=.0016*t;
        vec3 n=normalize(vec3(land(v-vec2(e,0.))-land(v+vec2(e,0.)),2.*e,
                              land(v-vec2(0.,e))-land(v+vec2(0.,e))));
        float light=max(0.,dot(n,normalize(vec3(sun.x,sun.y-eye,1.))));
        float vis=1.;
        for(int j=1;j<=9;j++){
            float f=float(j);
            float z=.009*f*f;
            float rise=land(v+vec2(sun.x,1.)*z)-h;
            vis=min(vis,smoothstep(-.09,.12,sun.y-eye-rise/z));
        }
        float trees=fbm(v*113.,3);
        c=vec3(.009,.023,.029)*(.40+.52*n.y+.28*trees);
        c+=gold*beam*(.55+.38*trees)*light*vis;
        c+=vec3(.035,.033,.022)*exp(-h*100.);
    }else if(water<14.){
        vec2 v=dir*water;
        float ripple=fbm(v*vec2(32.,51.)+vec2(drift*12.,.12*cos(angle)),4);
        float glint=exp(-26.*abs(l.x+.15*ripple));
        c=vec3(.048,.089,.11)+halo*.15+gold*beam*.95*glint*(1.+ripple);
        c*=.89+.23*ripple;
    }
    // Integrate stratified haze and shallow banks of moving valley fog.
    vec3 sum=vec3(0.);
    float T=1.;
    float dz=t/36.;
    for(int j=0;j<36;j++){
        float z=(float(j)+.5)*dz;
        float y=.93-fall*z;
        vec2 v=dir*z;
        float density=exp(-max(0.,y-.51)*2.9);
        float fog=0.;
        if(y<1.05){
            float vapor=fbm(v*vec2(1.6,2.4)+vec2(.034*sin(angle),.019*cos(angle)),5);
            fog=exp(-sqrA((y-.36-.24*vapor)/.21))*smoothstep(-.32,.44,vapor+.08);
        }
        float tau=dz*(.17*density+fog*1.37);
        vec3 scatter=vec3(.074,.146,.217)+halo*1.18;
        scatter+=fog*(vec3(.25,.25,.24)+halo*.72);
        scatter*=smoothstep(.0,4.5,z)*.86+.14;
        sum+=T*scatter*(1.-exp(-tau));
        T*=exp(-tau);
    }
    return c*T+sum;
}
float radiusAt(float y){
    return y<-.91 ? .16+.96*(y+1.48) : sqrt(max(0.,1.-y*y*(y<0.?.60:1.)));
}
vec3 silk(vec3 bg,vec2 q,float w,float a,float seed){
    float y=q.y;
    float r=radiusAt(y);
    if(abs(q.x)>max(r,.18)+.05||y>1.03||y< -1.9)return bg;
    float burn=smoothstep(.08,.89,cos(a-2.4+seed)+.07*sin(17.*a));
    // Guy lines, basket and burner cage
    if(y< -1.44){
        for(int i=-2;i<=2;i++){
            float line=abs(q.x-float(i)*(.078+.17*(y+1.48)));
            bg=mix(bg,vec3(.009,.006,.005),cover(max(line-.0035,abs(y+1.60)-.14),w));
        }
        float bx=abs(q.x);
        // Pilot silhouetted above the padded rim.
        float pilot=min(length(q-vec2(-.039,-1.678))-.017,
                        max(abs(q.x+.039)-.023,abs(y+1.72)-.028));
        bg=mix(bg,vec3(.006,.004,.003),cover(pilot,w));
        float basket=max(bx-.08-.08*(y+1.76),abs(y+1.78)-.064);
        vec3 wicker=vec3(.058,.022,.008)*(.67+.18*sin(270.*y)+4.*q.x+burn*.65);
        if(y> -1.74)wicker*=.24;
        bg=mix(bg,wicker,cover(basket,w));
        bg=mix(bg,vec3(.009),cover(max(bx-.067,abs(y+1.65)-.013),w));
        bg+=vec3(7.,2.6,.45)*burn*bell((q-vec2(.003*sin(18.*a),-1.54))*vec2(52.,14.));
    }
    float x=clamp(q.x/max(.01,r),-.99999,.99999);
    float z=sqrt(1.-x*x);
    float u=asin(x)*4.456+.075*sin(a)+seed;
    float k=floor(u);
    float panel=fract(u)-.5;

    float edge=length(vec2(q.x,y*(y<0.?.77459667:1.)))-1.;
    float d=max(y<-.91?(abs(q.x)-r)*.72:edge,-1.48-y);
    float v=asin(clamp(max(y,-.84)*.997,-.997,.997))*8.5+min(y+.84,0.)*11.+.55*z*r;
    float row=floor(v);
    float seam=abs(fract(v)-.5);
    float slope=y<-.91?.96:-y*(y<0.?.6:1.)/max(r,.01);
    vec3 n=normalize(vec3(x,-slope,z)+.87*panel*vec3(z,0.,-x));
    // Dyed nylon, stepped diamonds woven through the waist
    float band=abs(row+1.);
    float tooth=abs(mod(k,6.)-3.);
    vec3 red=vec3(.82,.046,.009), honey=vec3(1.,.51,.11), ink=vec3(.024,.042,.058);
    vec3 dye=mix(red,vec3(.98,.149,.012),step(1.,mod(k,2.)));
    if(band+tooth<4.)dye=honey;
    if(band==5.)dye=ink;
    if(band+tooth==2.)dye=red;
    if(band==4.&&mod(k,2.)==0.)dye=ink;
    if(row>7.||y< -1.34)dye=ink;
    if(row==7.||(band==4.&&mod(k,2.)==1.))dye=honey;
    if(seed>0.)dye=mix(vec3(.014,.082,.115),vec3(.98,.65,.28),step(.5,dye.g+.06));
    float tape=cover(.457-abs(panel),.031+2.*w/max(.02,r*z));
    float stitch=smoothstep(.41,.50,seam);
    float folds=fbm(vec2(u*8.,y*12.),4);
    float crease=fbm(vec2(u*18.,y*7.),3)*(.16+.66*seam);
    n=normalize(n+vec3(crease,.24*folds,0.));
    float weave=.91+.16*hash12(vec2(k,row))+.27*folds+.19*crease;
    weave*=1.-.32*tape-.17*stitch;
    float light=max(0.,dot(n,normalize(vec3(1.,.26,-.62))));
    float rim=pow(1.-clamp(n.z,0.,1.),4.);
    vec3 c=dye*(vec3(.053,.10,.18)*(.6+.4*n.y)+vec3(1.,.48,.18)*(.21+.162*x+.87*light+rim*.45));
    c+=vec3(.005,.009,.015)*(.8+.4*n.y)+vec3(1.,.56,.23)*light*light*.24;
    c+=burn*vec3(3.8,1.1,.15)*dye*bell(vec2(q.x*1.86,(y+1.23)*1.63));
    return mix(bg,c*weave,cover(d,w));
}
void mainImage(out vec4 fragColor,in vec2 fragCoord){
    vec2 p=(fragCoord-.5*iResolution.xy)/iResolution.y;
    float a=2.*PI*fract(iTime/3.);
    vec2 sun=vec2(.246,.20);
    vec3 c=valley(p,sun,a);
    vec3 result=vec3(0.);
    float px=1./iResolution.y;
    for(int i=0;i<4;i++){
        vec2 f=p+(vec2(i%2,i/2)-.5)*.5*px;
        vec2 small=(f-vec2(.485+.004*cos(a),.072+.006*sin(a)))/.047;
        // Undo a thin foreground haze layer before inserting the distant envelope.
        vec3 air=.16*vec3(.42,.24,.135);
        vec3 scene=.84*silk((c-air)/.84,small,.54*px/.047,a,4.)+air;
        vec2 large=(f-vec2(-.305+.017*cos(a),.145+.012*sin(a)))/.242;
        scene=silk(scene,large,.54*px/.242,a,0.);
        result+=.25*tonemapAgXPunchy(scene*(1.-.38*dot(p,p)));
    }
    fragColor=vec4(linearToSrgb(result)+ditherTPDF(fragCoord,0),1.);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
