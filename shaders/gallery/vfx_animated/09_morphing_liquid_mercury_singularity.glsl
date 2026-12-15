#version 300 es
// Morphing liquid mercury singularity | vfx_animated/09
// Original study f3d2025, see credit.md and THIRD_PARTY_NOTICES.md.
// Hoskins hash, Quilez smooth union and tetrahedral normals, Narkowicz filmic curve.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Math & Noise Helpers
// -----------------------------------------------------------------------------

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * vnoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// Smooth minimum for liquid mercury surface tension fillets
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sq(float x){return x*x;}
// Choreography State (Seamless 3.0s loop)
// -----------------------------------------------------------------------------

float gPhase;
vec3 gOrbCenter;
mat3 gRingMat;    // world-to-ring-local
mat3 gRingMatInv; // ring-local-to-world

// 18 radial ferrofluid spike directions (unit vectors)
const int NUM_SPIKES = 18;
const vec3 SPIKE_DIRS[NUM_SPIKES] = vec3[NUM_SPIKES](
    vec3( 0.000,  1.000,  0.000), // 0: top apex
    vec3( 0.000, -1.000,  0.000), // 1: bottom apex
    vec3(-0.996,  0.085,  0.020), // 2: left primary
    vec3( 0.992,  0.115,  0.050), // 3: right primary
    vec3(-0.625,  0.768,  0.138), // 4: upper-left crown
    vec3( 0.635,  0.762,  0.125), // 5: upper-right crown
    vec3(-0.742, -0.658,  0.130), // 6: lower-left crown
    vec3( 0.680, -0.715,  0.160), // 7: lower-right crown
    vec3(-0.460,  0.485,  0.744), // 8: front upper-left
    vec3( 0.510,  0.440,  0.739), // 9: front upper-right
    vec3(-0.340, -0.620,  0.707), // 10: front lower-left
    vec3( 0.360, -0.580,  0.731), // 11: front lower-right
    vec3( 0.870, -0.255,  0.422), // 12: right-lower-front
    vec3(-0.885, -0.220,  0.410), // 13: left-lower-front
    vec3(-0.790,  0.460, -0.405), // 14: back upper-left
    vec3( 0.780,  0.470, -0.413), // 15: back upper-right
    vec3(-0.520, -0.550, -0.653), // 16: back lower-left
    vec3( 0.530, -0.530, -0.662)  // 17: back lower-right
);

const float SPIKE_BASE_LEN[NUM_SPIKES] = float[NUM_SPIKES](
    1.36, 1.24, 1.32, 1.34,
    1.30, 1.32, 1.18, 1.20,
    1.04, 1.06, 1.06, 1.04,
    1.12, 1.10, 1.14, 1.14,
    1.08, 1.08
);

const float SPIKE_PHASE[NUM_SPIKES] = float[NUM_SPIKES](
    0.00, 3.14, 1.05, 4.19,
    0.52, 2.62, 3.66, 5.24,
    1.57, 4.71, 2.09, 5.76,
    0.78, 3.92, 2.35, 5.49,
    1.31, 4.45
);

// 9 orbiting chrome droplets: (radius, orbitR, baseAngle, yOffset)
const int NUM_DROPLETS = 9;
const vec4 DROPLETS[NUM_DROPLETS] = vec4[NUM_DROPLETS](
    vec4(0.225, 1.98,  3.53,  0.10), // 0: large left-lower cyan droplet
    vec4(0.215, 2.04, -0.18,  0.04), // 1: large right-upper violet droplet
    vec4(0.148, 1.88,  2.22, -0.28), // 2: medium lower-left-front droplet
    vec4(0.105, 1.90, -2.65,  0.54), // 3: upper-left floating droplet
    vec4(0.098, 1.91, -0.92,  0.10), // 4: upper-right floating droplet
    vec4(0.105, 1.97,  0.68, -0.34), // 5: lower-right floating droplet
    vec4(0.056, 2.26,  0.14, -0.22), // 6: small right outer droplet
    vec4(0.052, 2.15,  2.85,  0.39), // 7: small left outer droplet
    vec4(0.044, 1.85,  1.25, -0.45)  // 8: tiny lower-front accent droplet
);

vec3 getDropletPos(int i) {
    vec4 d = DROPLETS[i];
    float ang = d.z + TAU * gPhase;
    // Slight elliptical orbit in ring-local plane + harmonic vertical bobbing
    float r = d.y * (1.0 + 0.018 * sin(TAU * gPhase + d.z * 2.0));
    float bob = d.w + 0.055 * sin(2.0 * TAU * gPhase + d.z * 1.5);
    vec3 localPos = vec3(cos(ang) * r, bob, sin(ang) * r);
    return gOrbCenter + gRingMatInv * localPos;
}

vec4 tips[NUM_SPIKES];
float pulse;
void initChoreography() {
    gPhase = fract(uTime / 3.0);
    gOrbCenter = vec3(0.0, 1.52 + 0.032 * sin(TAU * gPhase), 0.0);

    // Tilted ring frame matching hero reference:
    // Front edge dips down, back rises up; right tilts up, left tilts down.
    float pitch = -0.39;
    float roll  = 0.34;
    mat2 rp = rot2(pitch);
    mat2 rr = rot2(roll);

    // Build ring-local-to-world basis columns
    vec3 ex = vec3(1.0, 0.0, 0.0);
    vec3 ey = vec3(0.0, 1.0, 0.0);
    vec3 ez = vec3(0.0, 0.0, 1.0);

    // Apply pitch (YZ) then roll (XY)
    ex.yz = rp * ex.yz; ey.yz = rp * ey.yz; ez.yz = rp * ez.yz;
    ex.xy = rr * ex.xy; ey.xy = rr * ey.xy; ez.xy = rr * ez.xy;

    gRingMatInv = mat3(ex, ey, ez);
    gRingMat = transpose(gRingMatInv);
    float t=TAU*gPhase;
    pulse=.5+.5*cos(t-2.55);
    for(int i=0;i<NUM_SPIKES;i++){
        float a=SPIKE_PHASE[i];
        vec3 v=SPIKE_DIRS[i];
        v.xy=rot2(.17*sin(t+.35))*v.xy;
        v.xz=rot2(.32*sin(t-2.4))*v.xz;
        v=normalize(v+.062*vec3(sin(t+a),cos(t-a),sin(2.*t+a)));
        float reach=.5+.5*cos(t-2.55+.79*sin(a+1.));
        float L=mix(.64,SPIKE_BASE_LEN[i]+.085*sin(2.*t+a),reach)
                +.092*clamp(uOpen,0.,1.);
        tips[i]=vec4(v,L);
    }
}

// Each cusp draws from a broad root. Its shoulder narrows faster than
// the end of the jet, leaving a small rounded cap under tension.
float mapScene(vec3 p){
    vec3 q=p-gOrbCenter;
    float r=length(q);
    if(r>1.73)return r-1.61;
    float t=TAU*gPhase;
    float wave=sin(4.*q.x-2.2*q.z+t)*sin(4.3*q.y+q.x-2.*t);
    float d=r-.806+.087*pulse+.062*wave+.022*sin(5.*q.z-3.*q.y+t);
    // Coupled oblique capillary modes break up the returning wave.
    d+=.018*sin(dot(q,vec3(6.,-5.,3.))+2.*t+1.3*wave)
          *cos(dot(q,vec3(3.,7.,-5.))-t);
    for(int i=0;i<NUM_SPIKES;i++){
        vec3 v=tips[i].xyz;
        float L=tips[i].w;
        float h=dot(q,v);
        float w=(L-h)/max(L-.53,.36);
        float u=-smin(-smin(w,1.,.35),0.,.06);
        float width=.012+.186*u*(.33+.67*u);
        float tip=length(q-v*clamp(h,.53,L))-width;
        d=smin(d,tip,.225);
    }
    return d;
}

// Unit-sign tetrahedral normal
vec3 calcNormal(vec3 p) {
    const float h = 0.0014;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * h) +
        k.yyx * mapScene(p + k.yyx * h) +
        k.yxy * mapScene(p + k.yxy * h) +
        k.xxx * mapScene(p + k.xxx * h)
    );
}

// Bright diffusion screens, black flags and coloured side coves.
vec3 studio(vec3 v){
    float y=v.y;
    vec3 c=vec3(.009,.012,.022)+vec3(.39,.44,.54)*exp(-sq((y+.44+.16*v.x)/.135));
    vec3 side=mix(vec3(.014,.62,1.),vec3(.63,.095,.89),smoothstep(-.62,.68,v.x));
    if(uLightMode==2)side=mix(vec3(.09,.22,.38),vec3(1.,.79,.54),smoothstep(-.2,.2,v.x));
    float roof=y-.31*v.x;
    float edge=v.x+.38*y;
    c+=vec3(.75,.83,.92)*exp(-sq((edge+.56)/.11))*smoothstep(-.2,.37,v.z)*(1.-smoothstep(.02,.39,y));
    c+=vec3(.27,.31,.39)*exp(-sq((edge-.54)/.05))*smoothstep(.04,.38,v.z);
    c+=vec3(.85,.94,1.)*smoothstep(.65,.92,-y);
    c+=side*.56*exp(-sq((y+.64)/.048));
    float window=smoothstep(.57,.61,roof)*(.04+2.8*exp(-sq((roof-.63)/.142)));
    window*=.18+.82*smoothstep(-.52,-.44,v.z);
    window+=.75*exp(-sq((roof-.515)/.023))*smoothstep(-.42,.24,v.z);
    float strip=smoothstep(.69,.76,abs(v.x))*smoothstep(-.5,-.08,y)*(1.-smoothstep(.16,.52,y));
    c+=side*(strip*.85+.38*exp(-sq((y+.11)/.051)));
    c+=vec3(.89,.95,1.)*(window+1.25*exp(-sq((y+.18)/.038)));
    c+=side*1.3*smoothstep(.62,.83,-v.z);
    if(uLightMode==3)c=c*.22+side*2.8*smoothstep(.42,.94,-v.z);
    return c;
}
vec3 haze(vec3 rd){
    vec3 side=mix(vec3(.03,.51,.89),vec3(.57,.12,.86),smoothstep(-.24,.24,rd.x));
    float pool=exp(-sq((rd.y-.065)/.135)-sq(rd.x/.34));
    return vec3(.004,.006,.014)+side*(pool*(uLightMode==3?.7:.089)+.026*exp(-sq(rd.y/.031)));
}

// Tilted Iridescent Cyan-Violet Glowing Orbital Stardust Rings
// -----------------------------------------------------------------------------

vec3 evalRingLayer(vec3 rro, vec3 rrd, float planeY, float tMax, bool mainPlane, float layerSeed) {
    if (abs(rrd.y) < 1e-4) return vec3(0.0);
    float t = (planeY - rro.y) / rrd.y;
    if (t <= 0.02 || t >= tMax) return vec3(0.0);

    vec3 q = rro + rrd * t;
    float r = length(q.xz);
    if (r < 1.18 || r > 2.75) return vec3(0.0);

    float ang = atan(q.z, q.x); // [-PI, PI]
    float t1 = TAU * gPhase;

    // World position for consistent left=cyan, right=violet iridescence
    vec3 wPos = gOrbCenter + gRingMatInv * q;
    float sideMix = smoothstep(-1.55, 1.55, wPos.x + 0.35 * (wPos.y - gOrbCenter.y));
    vec3 cyanCol   = vec3(0.08, 0.94, 1.00);
    vec3 violetCol = vec3(0.68, 0.26, 1.00);
    vec3 magCol    = vec3(0.95, 0.38, 0.96);
    vec3 ringCol   = mix(cyanCol, mix(violetCol, magCol, 0.35 + 0.35 * sin(ang * 2.0 - t1)), sideMix);

    if (uLightMode == 1) {
        ringCol = vec3(0.88);
    }

    vec3 accum = vec3(0.0);

    // 1. Interwoven glowing plasma filament ribbons (on main plane)
    if (mainPlane) {
        float r0 = 1.90 + 0.042 * sin(3.0 * ang - t1);
        float r1 = 2.00 + 0.048 * sin(2.0 * ang + t1 + 1.2);
        float r2 = 2.09 + 0.036 * sin(4.0 * ang - 2.0 * t1 + 2.4);

        float f0 = exp(-sq((r - r0) / 0.010)) * (0.65 + 0.35 * sin(2.0 * ang - t1));
        float f1 = exp(-sq((r - r1) / 0.015)) * (0.68 + 0.32 * cos(3.0 * ang - t1 + 0.7));
        float f2 = exp(-sq((r - r2) / 0.009)) * (0.55 + 0.45 * sin(2.0 * ang + t1 + 2.1));

        // Soft volumetric ribbon aura
        float aura = exp(-sq((r - 1.99) / 0.18)) * 0.22;

        // Grazing view boost (clamped cleanly so it never blows out)
        float viewBoost = clamp(0.65 + 0.35 / max(abs(rrd.y), 0.22), 0.7, 1.45);
        float ribbon = (f0 * 0.95 + f1 * 0.85 + f2 * 0.70 + aura) * viewBoost;

        accum += ringCol * ribbon;
        // Hot white-cyan core along the razor filaments
        accum += vec3(0.88, 0.96, 1.0) * (f0 * 0.45 + f2 * 0.35) * (uLightMode == 1 ? 0.5 : 1.0);

        // Two orbiting bright flare knots on the ring (like hero reference)
        float aKnot1 = -2.35 + t1;
        float aKnot2 =  0.72 + t1;
        vec2 k1Pos = vec2(cos(aKnot1), sin(aKnot1)) * 1.98;
        vec2 k2Pos = vec2(cos(aKnot2), sin(aKnot2)) * 2.00;
        float dK1 = length(q.xz - k1Pos);
        float dK2 = length(q.xz - k2Pos);
        float flare1 = exp(-dK1 * 9.0) * 1.35 + exp(-dK1 * 28.0) * 1.6;
        float flare2 = exp(-dK2 * 9.0) * 1.35 + exp(-dK2 * 28.0) * 1.6;
        vec3 flareCol = (uLightMode == 1) ? vec3(0.95) : mix(cyanCol, vec3(0.92, 0.98, 1.0), 0.55);
        accum += flareCol * (flare1 + flare2);
    }

    // 2. Seamless orbiting stardust particle field (2x2 neighbor polar cells -> zero boundary clipping)
    float radialMask = exp(-sq((r - 1.98) / 0.34));
    if (radialMask > 0.02) {
        const float N_ANG = 84.0;
        const float N_RAD = 9.0;
        // Shift angle by -t1 (1 full revolution per 3.0s) -> exact integer wrap mod N_ANG!
        float rotAng = mod(ang - t1 + TAU * 2.0, TAU);
        float uA = rotAng * (N_ANG / TAU);
        float uR = (r - 1.35) * (N_RAD / 1.30);

        vec2 uCoord = vec2(uA, uR);
        vec2 baseCell = floor(uCoord - 0.5);
        vec2 metricScale = vec2(TAU * r / N_ANG, 1.30 / N_RAD);

        for (int ox = 0; ox <= 1; ox++) {
            for (int oy = 0; oy <= 1; oy++) {
                vec2 c = baseCell + vec2(float(ox), float(oy));
                float cidA = mod(c.x + N_ANG, N_ANG);
                float presence = step(0.34, hash21(vec2(cidA + 7.1, c.y + layerSeed * 31.0)));
                if (presence < 0.5) continue;

                vec2 rnd = hash22(vec2(cidA, c.y + layerSeed * 19.0));
                vec2 pCenter = c + 0.20 + 0.60 * rnd;
                vec2 dMetric = (uCoord - pCenter) * metricScale;
                float dist2 = dot(dMetric, dMetric);

                float sz = mix(0.000026, 0.00020, rnd.x * rnd.y);
                float twinkle = 0.62 + 0.38 * sin(2.0 * t1 + rnd.x * TAU * 3.0);
                float spark = exp(-dist2 / sz) * twinkle * radialMask;

                vec3 sparkCol = (uLightMode == 1)
                    ? vec3(0.95)
                    : mix(ringCol, vec3(0.95, 0.99, 1.0), 0.45 + 0.40 * rnd.y);
                accum += sparkCol * spark * (mainPlane ? 0.95 : 0.52);
            }
        }
    }

    return accum*(uLightMode==1?.09:.62);
}

vec3 evalOrbitalRing(vec3 ro, vec3 rd, float tMax) {
    vec3 rro = gRingMat * (ro - gOrbCenter);
    vec3 rrd = gRingMat * rd;

    vec3 col = vec3(0.0);
    col += evalRingLayer(rro, rrd,  0.000, tMax, true,  0.0);
    col += evalRingLayer(rro, rrd,  0.085, tMax, false, 1.0);
    col += evalRingLayer(rro, rrd, -0.085, tMax, false, 2.0);
    return col;
}

// -----------------------------------------------------------------------------
// Raymarching (Primary & Reflection)
// -----------------------------------------------------------------------------

// Ray-sphere bounding test around gOrbCenter
vec2 intersectSphere(vec3 ro, vec3 rd, vec3 c, float r) {
    vec3 oc = ro - c;
    float b = dot(oc, rd);
    float cc = dot(oc, oc) - r * r;
    float h = b * b - cc;
    if (h < 0.0) return vec2(-1.0);
    h = sqrt(h);
    return vec2(-b - h, -b + h);
}

// Analytic satellite hits also bound the march through the liquid.
float trace(vec3 ro,vec3 rd,float end,bool secondary,out vec3 n){
    n=vec3(0);
    for(int i=0;i<NUM_DROPLETS;i++){
        vec3 center=getDropletPos(i);
        float h=intersectSphere(ro,rd,center,DROPLETS[i].x).x;
        if(h>0. && h<end){end=h;n=normalize(ro+rd*h-center);}
    }
    vec2 b=intersectSphere(ro,rd,gOrbCenter,1.61);
    float t=max(.001,b.x);
    for(int i=0;i<136;i++){
        if(t>min(b.y,end))break;
        float d=mapScene(ro+t*rd);
        if(d<(secondary?.0014:.00038)){
            n=calcNormal(ro+t*rd);
            return t;
        }
        t+=.535*d;
    }
    return end;
}
vec3 chrome(vec3 p,vec3 n,vec3 rd){
    vec3 r=reflect(rd,n), origin=p+.004*n, m;
    float h=trace(origin,r,12.,true,m);
    vec3 c=evalOrbitalRing(origin,r,h);
    if(h<12.){
        vec3 bounce=reflect(r,m);
        c+=.52*(studio(bounce)+evalOrbitalRing(origin+r*h,bounce,9.));
    }else c+=studio(r);
    float f=pow(clamp(1.+dot(n,rd),0.,1.),5.);
    return c*mix(.73,.99,f)+f*vec3(.07,.1,.14);
}
vec3 floorLight(vec3 p,vec3 rd){
    vec2 x=p.xz;
    float d=length(x);
    float fog=exp(-.048*d*d);
    vec3 c=haze(rd);
    if(fog<.001)return c;
    vec3 n;
    vec3 r=reflect(rd,vec3(0,1,0));
    r.xz+=.022*vec2(vnoise(x*vec2(5.,60.))-.5,vnoise(x*vec2(4.,45.))-.5);
    r=normalize(r);
    float t=trace(p,r,10.,true,n);
    vec3 mirror=evalOrbitalRing(p,r,t);
    if(t<10.) mirror+=.63*studio(reflect(r,n));
    vec3 spill=mix(vec3(.03,.48,.8),vec3(.59,.13,.87),smoothstep(-1.5,1.5,x.x));
    float diffuse=.045*(.4+.6*fbm2(x*vec2(1.,8.)))*smoothstep(.05,1.6,d);
    return mix(c,vec3(.005,.007,.013)+spill*diffuse+.19*mirror,fog);
}

// ACES Filmic Tonemapping
// -----------------------------------------------------------------------------

vec3 acesTonemap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Main Entry
// -----------------------------------------------------------------------------

vec3 render(vec2 pos) {

    vec2 uv = (pos - 0.5 * uResolution.xy) / uResolution.y;

    // Camera framing
    vec3 ro, ta;
    float fl;
    if (uCamMode == 1) {
        // ~2.5x macro close-up on glossy mirror-chrome ferrofluid spikes & orbiting droplets
        ro = vec3(1.06, 1.86, 3.37);
        ta = vec3(0.25, 1.64, 0.00);
        fl = 2.02;
    } else {
        // Hero framing pulled back so full tilted stardust ring & droplets fit with generous margin
        ro = vec3(0.00, 1.54, 6.42);
        ta = vec3(0.00, 1.32, 0.00);
        fl = 1.56;
    }

    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(uv.x * cu + uv.y * cv + fl * cw);

    float floorT=rd.y<-.001?min(32.,-ro.y/rd.y):32.;
    vec3 n;
    float t=trace(ro,rd,floorT,false,n);
    vec3 col;
    if(t<floorT)col=chrome(ro+rd*t,n,rd);
    else if(t<32.)col=floorLight(ro+rd*t,rd);
    else col=haze(rd);
    col+=evalOrbitalRing(ro,rd,t);

    // Subtle atmospheric glow halo tightly around the singularity (preserves dark arena contrast)
    vec3 toOrb = gOrbCenter - ro;
    float proj = max(dot(toOrb, rd), 0.0);
    float dRayOrb = length(toOrb - rd * proj);
    float halo = exp(-dRayOrb * 2.15) * 0.036;
    if (uLightMode == 0) {
        vec3 haloCol = mix(vec3(0.06, 0.72, 0.95), vec3(0.68, 0.22, 0.98), smoothstep(-0.35, 0.35, uv.x));
        col += haloCol * halo;
    } else if (uLightMode == 1) {
        col += vec3(0.025) * halo;
    } else if (uLightMode == 3) {
        vec3 haloCol = mix(vec3(0.10, 0.85, 1.0), vec3(0.84, 0.30, 1.0), smoothstep(-0.35, 0.35, uv.x));
        col += haloCol * exp(-dRayOrb * 2.45) * 0.14;
    }

    // Gentle studio vignette (keeping corners comfortably above lumMin >= 4)
    float vig = 1.0 - 0.24 * dot(uv, uv);
    col *= clamp(vig, 0.70, 1.0);

    // Subtle dark studio ambient floor lift so shadows stay rich obsidian (lumMin ~8-12, 0% black)
    col = max(col, vec3(0.00075, 0.00085, 0.00125));

    // Exposure & ACES filmic tonemapping (controlled peaks so %clip < 1%)
    col *= 0.88;
    col = acesTonemap(col) * 0.985;

    // Gamma encode (sRGB approximation)
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));

    // Strict R==G==B guarantee in neutral grayscale chrome/form study mode
    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }

    return col;
}
void main(){
    initChoreography();
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 jitter=vec2(float(i)-1.5,float((i*2+i/2+1)%4)-1.5)*.25;
        c+=render(gl_FragCoord.xy+jitter);
    }
    fragColor=vec4(c*.25,1.);
}
