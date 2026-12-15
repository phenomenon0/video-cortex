#version 300 es
// vec3 atmosphereSky(vec3 rd, vec3 sunDir, float viewHeightKm, float sunIntensity) | Shader Skills, MIT | Copyright (c) 2026 gokayfem
// https://github.com/gokayfem/shader-skills/tree/main/skills/shader-art-coding/showcases/atmosphere/fn-274-atmosphereSky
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
// Contrast curve on [0,1] that keeps 0, 0.5 and 1 fixed. k > 1 adds contrast, k < 1 flattens.
float gain(float x, float k) {
    float a = 0.5 * pow(2.0 * ((x < 0.5) ? x : 1.0 - x), k);
    return (x < 0.5) ? a : 1.0 - a;
}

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

// ---- shader-skills library: intersect ----
// Ray vs sphere centered at c with radius r. Returns vec2(tNear, tFar), or vec2(-1) on a miss. Uses the precision-friendly form that measures from the closest point on the ray.
vec2 iSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    vec3 qc = oc - b * rd;
    float h = r * r - dot(qc, qc);
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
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

// ---- shader-skills library: volume ----
// Rayleigh phase function.
float phaseRayleigh(float mu) { return 3.0 / (16.0 * PI) * (1.0 + mu * mu); }
// Cornette-Shanks phase (a better-normalized Mie approximation). g = 0.8 for atmospheric haze.
float phaseCornetteShanks(float mu, float g) {
    float g2 = g * g;
    return 3.0 / (8.0 * PI) * (1.0 - g2) * (1.0 + mu * mu)
         / ((2.0 + g2) * pow(max(1.0 + g2 - 2.0 * g * mu, 1e-6), 1.5));
}
// One energy-conserving step of volume integration. sigmaT is extinction per unit length (RGB for tinted media), inScatter is in-scattered radiance at this point (including sigmaS, phase and light), ds is step length. Accumulates into radiance and transmittance. At zero extinction the source contributes inScatter * ds.
void volumeStep(inout vec3 radiance, inout vec3 transmittance, vec3 sigmaT, vec3 inScatter, float ds) {
    vec3 tau = sigmaT * ds;
    vec3 stepT = exp(-tau);
    // (1 - exp(-x)) / x loses precision near zero. Use its Taylor limit per channel.
    vec3 x = min(tau, vec3(0.05));
    vec3 thin = 1.0 + x * (x * (1.0 / 6.0 - x / 24.0) - 0.5);
    vec3 weight = mix(thin, (1.0 - stepT) / max(tau, vec3(0.05)), step(vec3(0.05), tau));
    radiance += transmittance * inScatter * (ds * weight);
    transmittance *= stepT;
}

// ---- shader-skills library: atmosphere ----
// Sun disk with antialiased edge and limb darkening (Neckel 1996). angularRadius in radians (the real sun is 0.00476; art often uses 3-10x). pixelAngle is the angular size of a pixel (about 2 / (iResolution.y * focal)). Returns a 0..1 shape tinted by limb darkening; multiply by a bright sun color (10-50).
vec3 sunDisk(vec3 rd, vec3 sunDir, float angularRadius, float pixelAngle) {
    float ang = acos(clamp(dot(rd, sunDir), -1.0, 1.0));
    float edge = 1.0 - smoothstep(angularRadius - pixelAngle, angularRadius + pixelAngle, ang);
    float r = clamp(ang / angularRadius, 0.0, 1.0);
    float muLimb = sqrt(max(1.0 - r * r, 0.0));
    vec3 limb = pow(vec3(muLimb), vec3(0.397, 0.503, 0.652));
    return edge * limb;
}
const float ATMOSPHERE_GROUND_KM = 6360.0;
const float ATMOSPHERE_TOP_KM = 6460.0;
// Densities (rayleigh, mie, ozone) at altitude h km above the ground.
vec3 atmosphereDensity(float h) {
    return vec3(exp(-h / 8.0), exp(-h / 1.2), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}
// Extinction per km for the given densities.
vec3 atmosphereExtinction(vec3 density) {
    const vec3 rayleigh = vec3(5.802, 13.558, 33.1) * 1e-3;
    const float mie = (3.996 + 4.40) * 1e-3;
    const vec3 ozone = vec3(0.650, 1.881, 0.085) * 1e-3;
    return rayleigh * density.x + mie * density.y + ozone * density.z;
}
// Physically based sky radiance along rd for a viewer viewHeightKm above the ground, with single scattering (16 view steps x 8 light steps). sunIntensity about 20. Sunsets come out somewhat dark because multiple scattering is ignored; add a small ambient term if needed.
vec3 atmosphereSky(vec3 rd, vec3 sunDir, float viewHeightKm, float sunIntensity) {
    const vec3 rayleighScatter = vec3(5.802, 13.558, 33.1) * 1e-3;
    const float mieScatter = 3.996e-3;
    vec3 ro = vec3(0.0, ATMOSPHERE_GROUND_KM + max(viewHeightKm, 0.001), 0.0);
    vec2 top = iSphere(ro, rd, vec3(0.0), ATMOSPHERE_TOP_KM);
    if (top.y <= 0.0) return vec3(0.0);
    vec2 ground = iSphere(ro, rd, vec3(0.0), ATMOSPHERE_GROUND_KM);
    float tStart = max(top.x, 0.0);
    float tEnd = (ground.x > 0.0) ? ground.x : top.y;
    float mu = dot(rd, sunDir);
    float pR = phaseRayleigh(mu);
    float pM = phaseCornetteShanks(mu, 0.8);
    const int VIEW_STEPS = 16;
    const int LIGHT_STEPS = 8;
    float dt = (tEnd - tStart) / float(VIEW_STEPS);
    vec3 radiance = vec3(0.0), transmittance = vec3(1.0);
    for (int i = 0; i < VIEW_STEPS; i++) {
        vec3 p = ro + rd * (tStart + (float(i) + 0.5) * dt);
        vec3 dens = atmosphereDensity(length(p) - ATMOSPHERE_GROUND_KM);
        vec3 sunT = vec3(0.0);
        if (iSphere(p, sunDir, vec3(0.0), ATMOSPHERE_GROUND_KM).x < 0.0) {
            float tl = iSphere(p, sunDir, vec3(0.0), ATMOSPHERE_TOP_KM).y;
            float dl = tl / float(LIGHT_STEPS);
            vec3 depth = vec3(0.0);
            for (int j = 0; j < LIGHT_STEPS; j++) {
                vec3 q = p + sunDir * ((float(j) + 0.5) * dl);
                depth += atmosphereExtinction(atmosphereDensity(length(q) - ATMOSPHERE_GROUND_KM)) * dl;
            }
            sunT = exp(-depth);
        }
        vec3 scatter = sunT * (rayleighScatter * dens.x * pR + mieScatter * dens.y * pM) * sunIntensity;
        volumeStep(radiance, transmittance, atmosphereExtinction(dens), scatter, dt);
    }
    return radiance;
}

// ---- shader-skills library: post ----
// Triangular-PDF dither of +-1 LSB for 8-bit output. Add AFTER linearToSrgb, right before writing fragColor.
vec3 ditherTPDF(vec2 fragCoord, int frame) {
    vec2 r = hash22(vec2(floor(fragCoord) + 7919.0 * float(frame % 1024)));
    return vec3((r.x + r.y - 1.0) / 255.0);
}

// ---- shader ----
// Night crossing | orbital civil twilight. Units are km.
// @render time=1.2
const float altitude = 420.0;
const float focal = 2.65;
const float roll = 0.235;
const float powerSun = 20.0;
const float radius = 6360.0;

mat2 spin(float a) {
    return mat2(cos(a),sin(a),-sin(a),cos(a));
}
float weather(vec2 p, float pixel) {
    float n=0.0, gain=0.53;
    for(int j=0;j<9;j++) {
        n+=gain*(valueNoise(p)-0.5)*(1.0-smoothstep(0.32,1.25,pixel));
        gain*=0.56;
        p=mat2(1.63,1.23,-1.23,1.63)*p+13.7;
        pixel*=2.04;
    }
    return n;
}
// Tangential advection winds a broken front around the clear eye.
const vec2 eye=vec2(-196.,690.);
float vapor(vec2 p, float px) {
    vec2 q=p-eye;
    float r=length(q);
    q=spin(4.7*exp(-r/192.))*q;
    vec2 warp=vec2(weather(q/83.,px/83.),weather(q/98.+31.,px/98.));
    q+=warp*52.;
    float w=weather(q/105.+9.,px/105.);
    float curl=weather(q*vec2(.008,.024),px*.019);
    float bands=.105*cos(q.y*.105+warp.x*3.+q.x*.024);
    float front=mix(curl*.53-.079,.415+bands+curl*.48,exp(-r*r/37600.));
    float eyeWall=.235*exp(-abs(r-38.)/13.);
    return smoothstep(0.,.52,w*.94+front+eyeWall)*smoothstep(14.,29.,r+warp.y*9.);
}
// Roads follow branching contours at several scales. Integrate unresolved lights into haze.
vec3 network(vec2 p,float px) {
    float field=weather(p/420.+1.,px/420.);
    field=min(field,(length(p-eye)-135.)*.003+weather(p/87.+3.,px/87.)*.41);
    float land=smoothstep(-.009,.009,field);
    float towns=weather(p/67.,px/67.);
    float cities=land*exp(-abs(field)*8.)*smoothstep(-.058,.29,towns);
    vec3 col=mix(vec3(.002,.012,.024),vec3(.003,.006,.012),land);
    float roads=0.;
    vec2 q=p*.032;
    for(int j=0;j<3;j++){
        float v=abs(valueNoise(q)-.5);
        float width=.014+px*(.018+.013*float(j));
        roads+=exp(-v/width)*.024/width;
        q=mat2(1.71,1.26,-1.26,1.71)*q+37.;
    }
    float lamps=valueNoise(spin(.65)*p*.54)*valueNoise(p*.33+11.);
    float nodes=smoothstep(.06,.31,weather(p/14.,px/14.));
    float lights=(.035+roads+nodes*1.4)*(.048+13.*lamps*lamps*lamps);
    lights=mix(lights,.18,smoothstep(1.7,5.,px));
    vec3 sodium=mix(vec3(1.,.27,.042),vec3(1.,.71,.37),smoothstep(.28,.8,lamps));
    return col+cities*(sodium*lights*2.12+vec3(.098,.022,.004));
}
float flash(float phase,float offset) {
    return pow(.5+.5*cos(phase-offset),90.)+.49*pow(.5+.5*cos(phase-offset-.42),180.);
}
vec3 surface(vec3 ro, vec3 rd, vec3 sun, float t, float pixel, float phase) {
    vec3 point=ro+t*rd;
    float elevation=dot(normalize(point),sun);
    float incidence=max(.025,-dot(normalize(point),rd));
    float px=t*pixel/sqrt(incidence);
    vec3 col=network(point.xz,px);
    // Back-to-front cloud slabs with separate source depths and lateral extinction.
    vec2 base=point.xz;
    vec2 top=(ro+rd*iSphere(ro,rd,vec3(0),radius+13.).x).xz;
    float dawn=smoothstep(-.17,.04,elevation);
    float strike=flash(phase,2.31);
    float second=flash(phase,5.3);
    for(int k=0;k<9;k++) {
        float h=(float(k)+.5)/9.;
        vec2 c=mix(base,top,h);
        float cover=vapor(c,px);
        if(cover<h-.22) continue;
        vec3 cell=vec3(c,13.*h);
        float lumps=valueNoise(cell*.21)+.55*valueNoise(cell*.51);
        float density=smoothstep(.01,.17,cover)*smoothstep(-.15,.16,cover-h+.24*(lumps-.78));
        float shadow=vapor(c+sun.xz*7.,px);
        float rim=smoothstep(-.18,.21,h-shadow);
        vec3 deck=mix(vec3(.006,.012,.027),vec3(.084,.162,.27),rim)*(.23+.77*h);
        deck+=vec3(.95,.26,.064)*dawn*(.12+rim)*h;
        float bolt=strike*exp(-length(cell-vec3(eye+vec2(-39.,-18.),5.))/21.)
                  +second*exp(-length(cell-vec3(eye+vec2(38.,48.),6.))/18.);
        deck+=vec3(.22,.45,1.)*bolt*4.;
        deck*=.58+.54*lumps;
        col=mix(col,deck,1.-exp(-density*.68/incidence));
    }
    // Thin outflow above the convective tops.
    vec2 outflow=top-eye;
    float dist=length(outflow);
    outflow=spin(3.8*exp(-dist/215.))*outflow;
    float silk=weather(outflow*vec2(.009,.046)+71.,px*.025);
    float veil=smoothstep(-.18,.26,silk)*smoothstep(17.,66.,dist)*exp(-dist*dist/62000.);
    col=mix(col,vec3(.058,.103,.18)*(1.+strike*exp(-dist/98.)),veil*.53);
    return col*exp(-vec3(.145,.167,.2)/incidence)
         + vec3(.002,.009,.027)*exp(-incidence*4.);
}
vec3 stars(vec2 p) {
    float b=hash12(p);
    vec2 d=fract(p)-.15-.7*hash22(p+31.);
    return vec3(.65,.8,1.)*exp(-dot(d,d)*360.)*pow(b,54.)*.23;
}
void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 uv=(2.*fragCoord-iResolution.xy)/iResolution.y;
    float phase=6.2831853*fract(iTime/3.);
    float pixel=2./(iResolution.y*focal);
    vec3 ro=vec3(0,radius+altitude,0);
    float dip=acos(radius/ro.y);
    vec3 rd=normalize(vec3(spin(roll)*uv,focal));
    rd.zy=spin(-dip-.075)*rd.zy;
    float a=-dip+.009-.017*cos(phase);
    float az=.245+.026*sin(phase);
    vec3 sun=vec3(sin(az)*cos(a),sin(a),cos(az)*cos(a));
    vec3 air=atmosphereSky(rd,sun,altitude,powerSun);
    float t=iSphere(ro,rd,vec3(0),radius).x;
    vec3 col=air*vec3(1.12,1.45,2.25);
    if(t>0.) col+=surface(ro,rd,sun,t,pixel,phase);
    else col+=stars(uv*29.)*smoothstep(-dip+.008,-dip+.045,asin(rd.y));
    float d=length(rd-sun);
    float visible=smoothstep(-.004,.011,a+dip);
    if(t<0.) col+=visible*visible*vec3(90.,39.,10.)*sunDisk(rd,sun,.005,pixel);
    // Sensor bloom and six aperture rays centered on the projected sun.
    vec3 lens=sun;
    lens.zy=spin(dip+.075)*lens.zy;
    vec2 delta=uv/focal-spin(-roll)*(lens.xy/lens.z);
    float spike=0.;
    for(int j=0;j<3;j++) {
        spike+=exp(-abs(delta.y)*650.-abs(delta.x)*31.);
        delta=spin(1.04719755)*delta;
    }
    col+=visible*vec3(1.,.38,.086)*(.004/(.00022+d*d*21.)+.66*spike+.091*exp(-d*12.));
    col*=1.6/(1.+.14*dot(uv,uv));
    fragColor=vec4(linearToSrgb(tonemapAgX(col))+ditherTPDF(fragCoord,0),1);
}

void main() { mainImage(st_FragColor, gl_FragCoord.xy); st_FragColor.a = 1.0; }
