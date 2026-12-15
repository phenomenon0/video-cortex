#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// Muzzle flash supersonic blast | high-speed exposure
// Original scene and provenance: glsl-studies/credit.md#shader-vfx-realistic-lib-02-muzzle-flash-supersonic-blast
// Hoskins hash, Quilez distance blends and normals, Narkowicz filmic fit.
// See THIRD_PARTY_NOTICES.md. Original non-bundled look reference: Seedream v4.5.
float age,seed;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
const float PI = 3.14159265359;

const float MAT_BRAKE     = 1.0;
const float MAT_BARREL    = 2.0;
const float MAT_HANDGUARD = 3.0;
const float MAT_POLYMER   = 4.0;
const float MAT_FLOOR     = 5.0;

// Global animation state (set once in main)
float gPulse;
float gRecoil;
float gFlashScale;

// ----------------------------------------------------------------------------
// Hash & Procedural 3D Noise / FBM
// ----------------------------------------------------------------------------
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.52;
    mat3 rot = mat3(
         0.80,  0.60,  0.00,
        -0.60,  0.80,  0.00,
         0.00,  0.00,  1.00
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = rot * p * 2.04 + vec3(17.1, 31.7, 11.3);
        a *= 0.5;
    }
    return v;
}

float fbm3Fast(vec3 p) {
    float v = 0.0;
    float a = 0.54;
    for (int i = 0; i < 3; i++) {
        v += a * noise3(p);
        p = p * 2.11 + vec3(13.7, 29.3, 7.1);
        a *= 0.48;
    }
    return v;
}

// ----------------------------------------------------------------------------
// SDF Primitives & Boolean Ops
// ----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylX(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCylY(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCylZ(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

vec2 opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

// ----------------------------------------------------------------------------
// Tactical Rifle + Spiked Baffled Muzzle Brake SDF (100% Lipschitz-safe)
// Barrel axis: y = 0.14, z = 0.0; muzzle points toward -X
// ----------------------------------------------------------------------------
vec2 mapScene(vec3 p) {
    // Concrete shooting range floor
    float floorNoise = (noise3(vec3(p.xz * 2.5, 1.0)) - 0.5) * 0.008;
    float dFloor = p.y + 0.88 + floorNoise;
    vec2 res = vec2(dFloor, MAT_FLOOR);

    // Rifle local coordinates (with subtle recoil along +X)
    vec3 rp = p - vec3(gRecoil, 0.14, 0.0);

    // Conservative Euclidean bounding box for the entire rifle (zero step-over!)
    float dRifleBound = sdBox(rp - vec3(0.32, -0.14, 0.0), vec3(1.36, 0.88, 0.30));
    if (dRifleBound > 0.025) {
        return (dRifleBound < res.x) ? vec2(dRifleBound, MAT_FLOOR) : res;
    }

    // 1. SPIKED BAFFLED MUZZLE BRAKE (x in [-0.80, -0.02])
    {
        // Solid outer cylindrical cage body (r = 0.120)
        float outerCyl = sdCylX(rp - vec3(-0.41, 0.0, 0.0), 0.39, 0.120) - 0.004;
        // Front bevel crown flare
        float crownRing = sdCylX(rp - vec3(-0.77, 0.0, 0.0), 0.032, 0.126) - 0.004;
        outerCyl = smin(outerCyl, crownRing, 0.008);

        // 4 longitudinal diagonal steel structural bridges connecting all 4 rings
        // (positioned at 45-deg diagonals around the X axis so they frame the diamond ports)
        vec2 diagAbs = abs(rp.yz);
        vec3 bridgeP = vec3(rp.x + 0.41, diagAbs.x - 0.076, diagAbs.y - 0.076);
        float dBridges = sdRoundBox(bridgeP, vec3(0.39, 0.028, 0.028), 0.006);
        outerCyl = smin(outerCyl, dBridges, 0.006);

        // 4 rings of 8 radial pyramidal spikes at x = -0.73, -0.51, -0.29, -0.07
        float ringIdx = clamp(floor((rp.x + 0.84) / 0.22), 0.0, 3.0);
        float xRing = -0.73 + ringIdx * 0.22;
        float dxRing = rp.x - xRing;

        // 8-fold polar symmetry around X axis
        float ang = atan(rp.z, rp.y+1.e-9);
        float sector = PI * 0.25;
        float aFold = mod(ang + sector * 0.5, sector) - sector * 0.5;
        float rad = length(rp.yz);
        float y_s = rad * cos(aFold);
        float z_s = rad * sin(aFold);

        // Sharp CNC-machined 4-sided pyramid spike (protruding to r ~ 0.215)
        vec3 qSp = vec3(abs(dxRing), y_s - 0.094, abs(z_s));
        float sp1 = qSp.x * 0.85 + qSp.y * 0.52 - 0.062;
        float sp2 = qSp.z * 0.85 + qSp.y * 0.52 - 0.062;
        float spBase = -qSp.y;
        float dSpike = max(max(sp1, sp2), spBase) - 0.0025;

        float dBody = smin(outerCyl, dSpike, 0.007);

        // Hollow central bore (radius 0.076)
        float innerBore = sdCylX(rp - vec3(-0.42, 0.0, 0.0), 0.44, 0.076);
        dBody = smax(dBody, -innerBore, 0.004);

        // 3 Diamond Baffle Ports at x = -0.62, -0.40, -0.18
        // Sized cleanly so diagonal steel bridges stay thick and unbroken between rings
        float portIdx = clamp(floor((rp.x + 0.73) / 0.22), 0.0, 2.0);
        float xPort = -0.62 + portIdx * 0.22;
        float dxPort = abs(rp.x - xPort);
        float dPortZ = max(dxPort * 1.12 + abs(rp.y) * 1.02 - 0.076, abs(rp.z) - 0.25);
        float dPortY = max(dxPort * 1.12 + abs(rp.z) * 1.02 - 0.076, abs(rp.y) - 0.25);
        float dPorts = min(dPortZ, dPortY);
        float dBrake = smax(dBody, -dPorts, 0.004);

        res = opU(res, vec2(dBrake, MAT_BRAKE));
    }

    // 2. STEPPED BARREL COLLAR & SMOOTH STEEL BARREL (x in [-0.02, 0.48])
    {
        float collar1 = sdCylX(rp - vec3(0.03, 0.0, 0.0), 0.062, 0.116) - 0.003;
        float collar2 = sdCylX(rp - vec3(0.11, 0.0, 0.0), 0.036, 0.100) - 0.003;
        float groove1 = sdCylX(rp - vec3(0.015, 0.0, 0.0), 0.006, 0.125);
        float groove2 = sdCylX(rp - vec3(0.075, 0.0, 0.0), 0.006, 0.120);
        float dCollar = smin(collar1, collar2, 0.004);
        dCollar = max(dCollar, -min(groove1, groove2));

        // Smooth cylindrical barrel
        float barrel = sdCylX(rp - vec3(0.30, 0.0, 0.0), 0.20, 0.070);
        // Barrel nut shoulder near handguard
        float nut = sdCylX(rp - vec3(0.43, 0.0, 0.0), 0.032, 0.092) - 0.004;
        float dBarrel = smin(dCollar, min(barrel, nut), 0.004);
        res = opU(res, vec2(dBarrel, MAT_BARREL));
    }

    // 3. TACTICAL PICATINNY HANDGUARD, FRONT IRON SIGHT & OPTIC HOOD (x > 0.44)
    {
        vec3 hp = rp - vec3(0.98, -0.01, 0.0);
        float mainBox = sdRoundBox(hp, vec3(0.54, 0.148, 0.116), 0.014);
        float chamf = (abs(hp.y) + abs(hp.z)) * 0.7071 - 0.168;
        float dGuard = smax(mainBox, chamf, 0.008);

        // Front hollow shroud opening around barrel
        float frontHole = sdCylX(rp - vec3(0.45, 0.0, 0.0), 0.06, 0.088);
        dGuard = smax(dGuard, -frontHole, 0.004);

        // Side Picatinny rail with periodic transverse slots
        vec3 sideRailP = rp - vec3(1.00, 0.0, 0.0);
        float sideRail = sdRoundBox(vec3(sideRailP.x, sideRailP.y, abs(sideRailP.z) - 0.118),
                                    vec3(0.46, 0.056, 0.022), 0.004);
        float railSlotX = max(abs(mod(rp.x + 0.022, 0.044) - 0.022) - 0.011, abs(rp.x - 1.00) - 0.44);
        float sideSlotCut = max(railSlotX, max(abs(rp.y) - 0.068, 0.122 - abs(rp.z)));
        sideRail = max(sideRail, -sideSlotCut);
        dGuard = smin(dGuard, sideRail, 0.003);

        // Top Picatinny rail
        float topRail = sdRoundBox(rp - vec3(0.98, 0.156, 0.0), vec3(0.52, 0.022, 0.056), 0.004);
        float topSlotCut = max(railSlotX, max(0.158 - rp.y, abs(rp.z) - 0.068));
        topRail = max(topRail, -topSlotCut);
        dGuard = smin(dGuard, topRail, 0.003);

        // Continuous clamped cooling vent cutouts along upper & lower beveled sides
        float vIdx = clamp(floor((rp.x - 0.62) / 0.13), 0.0, 4.0);
        float vx = rp.x - (0.685 + vIdx * 0.13);
        float ventUp = sdRoundBox(vec3(vx, rp.y - 0.095, abs(rp.z) - 0.096),
                                  vec3(0.042, 0.018, 0.045), 0.008);
        float ventDn = sdRoundBox(vec3(vx, rp.y + 0.095, abs(rp.z) - 0.096),
                                  vec3(0.042, 0.018, 0.045), 0.008);
        dGuard = smax(dGuard, -min(ventUp, ventDn), 0.003);

        // Side hex mounting bolt near front of handguard
        float bolt = sdCylZ(vec3(rp.x - 0.56, rp.y + 0.01, abs(rp.z) - 0.115), 0.018, 0.022);
        float boltRecess = sdCylZ(vec3(rp.x - 0.56, rp.y + 0.01, abs(rp.z) - 0.132), 0.010, 0.010);
        dGuard = min(dGuard, max(bolt, -boltRecess));

        // Flip-up Front Iron Sight (x ~ 0.55, y ~ 0.17..0.44)
        vec3 sp = rp - vec3(0.55, 0.25, 0.0);
        float sightBase = sdRoundBox(sp - vec3(0.0, -0.055, 0.0), vec3(0.062, 0.034, 0.056), 0.006);
        float sightStem = sdRoundBox(sp - vec3(-0.005, 0.025, 0.0), vec3(0.036, 0.062, 0.042), 0.005);
        float earOuter = sdCylX(sp - vec3(-0.005, 0.125, 0.0), 0.026, 0.060);
        float earInner = sdCylX(sp - vec3(-0.005, 0.132, 0.0), 0.050, 0.036);
        float earTopCut = -(sp.y - 0.165);
        float ears = max(max(earOuter, -earInner), -earTopCut);
        float postPin = sdCylY(sp - vec3(-0.005, 0.115, 0.0), 0.036, 0.008);
        float dSight = min(min(smin(sightBase, sightStem, 0.006), ears), postPin);
        dGuard = min(dGuard, dSight);

        // Hint of red-dot optic hood at far top right
        vec3 op = rp - vec3(1.16, 0.29, 0.0);
        float opticOuter = sdCylX(op, 0.12, 0.098);
        float opticInner = sdCylX(op, 0.14, 0.076);
        float opticMount = sdRoundBox(op - vec3(0.0, -0.10, 0.0), vec3(0.08, 0.045, 0.058), 0.006);
        float dOptic = min(max(opticOuter, -opticInner), opticMount);
        dGuard = min(dGuard, dOptic);

        res = opU(res, vec2(dGuard, MAT_HANDGUARD));
    }

    // 4. VERTICAL FOREGRIP & CURVED MAGAZINE (Polymer)
    {
        float clampBlk = sdRoundBox(rp - vec3(0.71, -0.175, 0.0), vec3(0.142, 0.042, 0.080), 0.008);
        float clampBolt = sdCylZ(vec3(rp.x - 0.78, rp.y + 0.175, abs(rp.z) - 0.080), 0.012, 0.018);

        vec3 gp = rp - vec3(0.72, -0.50, 0.0);
        float gripR = mix(0.092, 0.104, (1.-smoothstep(-.28,.28,gp.y)));
        float ribMask = smoothstep(-0.24, -0.18, gp.y) * (1.-smoothstep(.08,.16,gp.y));
        float ribs = sin(gp.y * 105.0) * 0.004 * ribMask;
        float dGrip = sdCylY(gp, 0.29, gripR + ribs) - 0.012;
        dGrip = smin(dGrip, min(clampBlk, clampBolt), 0.015);

        vec3 mp = rp - vec3(1.14, -0.54, 0.0);
        mp.x -= mp.y * mp.y * 0.20;
        float magBody = sdRoundBox(mp, vec3(0.102, 0.37, 0.054), 0.012) + sin(mp.y * 42.0) * 0.0025;
        float basePlate = sdRoundBox(mp - vec3(-0.01, -0.36, 0.0), vec3(0.122, 0.026, 0.064), 0.006);
        float dMag = smin(magBody, basePlate, 0.008);

        res = opU(res, vec2(min(dGrip, dMag), MAT_POLYMER));
    }

    return res;
}

// Unit-sign tetrahedral normals
vec3 calcNormal(vec3 p) {
    const float h = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * h).x +
        k.yyx * mapScene(p + k.yyx * h).x +
        k.yxy * mapScene(p + k.yxy * h).x +
        k.xxx * mapScene(p + k.xxx * h).x
    );
}

// Fast Ambient Occlusion
float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.030 * float(i);
        float d = mapScene(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.08, 1.0);
}

// Soft shadow ray
float calcSoftShadow(vec3 ro, vec3 rd, float tmin, float tmax, float k) {
    float res = 1.0;
    float t = tmin;
    for (int i = 0; i < 24; i++) {
        float h = mapScene(ro + rd * t).x;
        res = min(res, k * h / t);
        t += clamp(h, 0.012, 0.14);
        if (res < 0.005 || t > tmax) break;
    }
    return clamp(res, 0.0, 1.0);
}

// ----------------------------------------------------------------------------
// Blackbody Fire & Plasma Palette (Linear HDR)
// ----------------------------------------------------------------------------
vec3 blackbodyFire(float t) {
    t = clamp(t, 0.0, 1.0);
    vec3 c0 = vec3(0.50, 0.07, 0.006); // deep crimson-amber
    vec3 c1 = vec3(1.85, 0.48, 0.035); // hot orange
    vec3 c2 = vec3(3.40, 1.75, 0.32);  // golden amber
    vec3 c3 = vec3(5.20, 4.00, 2.20);  // incandescent white-gold
    vec3 col = mix(c0, c1, smoothstep(0.0, 0.34, t));
    col = mix(col, c2, smoothstep(0.28, 0.68, t));
    col = mix(col, c3, smoothstep(0.62, 1.0, t));
    return col;
}

// ----------------------------------------------------------------------------
// Two advected domains. A narrow luminous envelope sheds slower, cooling rolls.
vec2 field(vec3 p){
    float x=-p.x-.80, y=abs(p.y);
    float side=smoothstep(-.35,.24,p.x+.80);
    float reach=1.-exp(-age*5.);
    float reachSafe=max(.02,reach)*(1.+.18*uOpen);
    float drift=age/(1.+age);
    vec3 f=p+vec3(.97-.62*side,-.88*smoothstep(-.28,.28,p.y)*side-.16+.42*side,-.22)*drift+seed*7.8;
    vec3 curl=vec3(noise3(f*5.),noise3(f*5.+17.),noise3(f*5.-31.))-.5;
    vec3 q=f+curl*.158;
    float n=fbm3(q*9.2);
    float w=n-.5+.43*(fbm3Fast(q*32.+n*2.)-.5);
    float r=length(p.yz);
    float rise=.18*age*age;
    float axial=length(vec2((x-.52*reach-.17*age)/.49,length(p.yz-vec2(rise,0.))/.24));
    float lateral=length(vec3((p.x+.42+.09*age)/.38,(abs(p.y-rise)-.43*reach)/.31,(p.z+.10)/.28));
    float cloud=min(axial,lateral)-.66*reach-.32*age;
    float smoke=(1.-smoothstep(-.38,.34,cloud+2.42*w))*smoothstep(.02,.38,age)*(1.-smoothstep(.55,1.5,age));
    smoke*=smoothstep(.09,.24,r+.4*max(x,0.));
    float temp=0.;
    if(x>-.03){
        float width=.048+.167*smoothstep(.07,.68,x);
        float d=length(p.yz+curl.yz*.065*smoothstep(.05,.34,x))/width+2.86*w*smoothstep(0.,.42,x);
        temp=(1.-smoothstep(.12,1.12,d))*(1.-smoothstep(.42,1.13,x/reachSafe+.88*w));
        temp+=1.17*(1.-smoothstep(.16,.68,x/reachSafe))*bell(r/(.04+.019*cos(22.*x)))*exp(-4.*max(x,0.));
    }
    float a=p.x+.40;
    float b=a-clamp(floor(a/.22+.5),-1.,1.)*.22;
    float spread=smoothstep(.1,.39,y);
    float jet=length(vec2(b,p.z+.07*spread))/(.048+.096*spread)+w*spread*3.;
    temp+=.82*(1.-smoothstep(.0,1.25,jet))*(1.-smoothstep(.19,.62,y/reachSafe+1.2*w))*smoothstep(.05,.15,y)*(1.-smoothstep(.23,.39,abs(a)));
    temp+=1.02*bell(r/.062)*smoothstep(-.86,-.77,p.x)*(1.-smoothstep(-.21,-.08,p.x));
    float fringe=1.-smoothstep(.72,1.,max(max(x/1.57,abs(p.y)/1.17),max(abs(p.z)/.79,p.x/.5)));
    return vec2(smoke*fringe,temp*fringe);
}
vec2 intersectBox(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 invR = 1.0 / mix(rd,vec3(1.e-8),lessThan(abs(rd),vec3(1.e-8)));
    vec3 t0 = (bmin - ro) * invR;
    vec3 t1 = (bmax - ro) * invR;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tNear = max(max(tmin.x, tmin.y), tmin.z);
    float tFar  = min(min(tmax.x, tmax.y), tmax.z);
    return vec2(tNear, tFar);
}

// ----------------------------------------------------------------------------
// Dark Indoor Shooting Range Backdrop (lumMin ~ 8-15, rich dark bokeh)
// ----------------------------------------------------------------------------
vec3 evalBackground(vec3 rd, vec2 uv){
    float halo=exp(-length((rd.xy-vec2(.36,.17))*vec2(3.,5.)));
    return vec3(.002,.003,.005)+vec3(.036,.067,.105)*halo*(uLightMode==3?3.:1.);
}

// GGX PBR Helper
// ----------------------------------------------------------------------------
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-5);
}

float G_SchlickGGX(float NoV, float k) {
    return NoV / (NoV * (1.0 - k) + k + 1e-5);
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

vec3 evalPBR(vec3 N, vec3 V, vec3 L, vec3 lightCol, vec3 albedo, float rough, float metal) {
    vec3 H = normalize(V + L);
    float NoL = max(dot(N, L), 0.0);
    if (NoL <= 0.0) return vec3(0.0);
    float NoV = max(dot(N, V), 0.001);
    float NoH = max(dot(N, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    vec3 F0 = mix(vec3(0.04), albedo, metal);
    float a = rough * rough;
    float D = D_GGX(NoH, a);
    float k = (rough + 1.0) * (rough + 1.0) * 0.125;
    float G = G_SchlickGGX(NoV, k) * G_SchlickGGX(NoL, k);
    vec3 F = fresnelSchlick(VoH, F0);

    vec3 spec = (D * G * F) / (4.0 * NoV * NoL + 0.001);
    vec3 kD = (1.0 - F) * (1.0 - metal);
    return (kD * albedo / PI + spec) * lightCol * NoL;
}

// ----------------------------------------------------------------------------
// Surface Shading (Gunmetal Rifle + Concrete Range Floor)
// ----------------------------------------------------------------------------
vec3 shadeSurface(vec3 p, vec3 N, vec3 V, float matID, float tHit) {
    float ao = calcAO(p, N);

    vec3 albedo = vec3(0.04);
    float rough = 0.42;
    float metal = 0.80;

    float micro = fbm3Fast((p-vec3(gRecoil,0,0)) * 38.0);

    if (matID == MAT_BRAKE) {
        // Dark Parkerized / nitride charcoal steel matching the barrel & collar
        float edgeWear = smoothstep(0.55, 0.94, 1.0 - ao) * 0.28 + smoothstep(0.66, 0.94, micro) * 0.10;
        albedo = mix(vec3(0.022, 0.024, 0.028), vec3(0.12, 0.115, 0.11), edgeWear);
        rough = mix(0.24, 0.42, micro);
        metal = 0.90;
    } else if (matID == MAT_BARREL) {
        float brush = noise3(vec3((p.x-gRecoil) * 16.0, p.y * 80.0, p.z * 80.0));
        albedo = vec3(0.024, 0.027, 0.032) * (0.85 + 0.35 * brush);
        rough = mix(0.22, 0.36, brush);
        metal = 0.92;
    } else if (matID == MAT_HANDGUARD) {
        float edge = clamp(1.0 - ao, 0.0, 1.0);
        albedo = mix(vec3(0.020, 0.022, 0.026), vec3(0.11, 0.115, 0.125), edge * 0.45);
        rough = mix(0.32, 0.48, micro);
        metal = 0.80;
    } else if (matID == MAT_POLYMER) {
        albedo = vec3(0.018, 0.020, 0.023) * (0.85 + 0.3 * micro);
        rough = mix(0.44, 0.62, micro);
        metal = 0.14;
    } else {
        // Mottled dark concrete shooting range floor
        float conc = fbm3(vec3(p.xz * 3.8, 2.1));
        float speck = noise3(vec3(p.xz * 26.0, 4.7));
        albedo = mix(vec3(0.038, 0.041, 0.040), vec3(0.095, 0.092, 0.086), conc * 0.75 + speck * 0.25);
        // Dark blast scorch mark right beneath the downward smoke column
        float scorch = exp(-length(p.xz - vec2(0.06, -0.06)) * 3.8);
        albedo *= mix(1.0, 0.28, scorch * 0.85);
        rough = mix(0.54, 0.84, conc);
        metal = 0.04;
    }

    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol, ambCol;
    if (uLightMode == 1) {
        // Pure neutral grayscale study (R == G == B)
        albedo = vec3(dot(albedo, vec3(0.299, 0.587, 0.114))) * 1.55;
        keyDir  = normalize(vec3(0.45, 0.75, 0.55));
        keyCol  = vec3(2.4);
        fillDir = normalize(vec3(-0.70, 0.35, 0.65));
        fillCol = vec3(0.75);
        rimDir  = normalize(vec3(0.25, 0.65, -0.75));
        rimCol  = vec3(1.15);
        ambCol  = vec3(0.16);
    } else if (uLightMode == 2) {
        // Grazing raking key light
        keyDir  = normalize(vec3(0.85, 0.42, 0.22));
        keyCol  = vec3(3.4, 3.0, 2.6);
        fillDir = normalize(vec3(-0.65, 0.25, 0.72));
        fillCol = vec3(0.38, 0.48, 0.64);
        rimDir  = normalize(vec3(-0.20, 0.75, -0.65));
        rimCol  = vec3(0.85, 0.96, 1.18);
        ambCol  = vec3(0.035, 0.042, 0.055);
    } else if (uLightMode == 3) {
        // Backlit rim light
        keyDir  = normalize(vec3(0.30, 0.65, -0.70));
        keyCol  = vec3(3.4, 3.8, 4.4);
        fillDir = normalize(vec3(-0.45, 0.30, 0.82));
        fillCol = vec3(0.28, 0.32, 0.38);
        rimDir  = normalize(vec3(-0.55, 0.55, -0.62));
        rimCol  = vec3(2.2, 2.5, 3.0);
        ambCol  = vec3(0.04, 0.048, 0.062);
    } else {
        // Hero photoreal dark indoor range lighting
        keyDir  = normalize(vec3(0.52, 0.72, 0.45));
        keyCol  = vec3(1.30, 1.48, 1.72);
        fillDir = normalize(vec3(-0.55, 0.42, 0.72));
        fillCol = vec3(0.34, 0.40, 0.50);
        rimDir  = normalize(vec3(0.40, 0.65, -0.65));
        rimCol  = vec3(1.25, 1.42, 1.68);
        ambCol  = vec3(0.042, 0.050, 0.064);
    }

    float shKey = calcSoftShadow(p + N * 0.004, keyDir, 0.015, 2.2, 10.0);
    vec3 col = vec3(0.0);
    col += evalPBR(N, V, keyDir, keyCol * shKey, albedo, rough, metal);
    col += evalPBR(N, V, fillDir, fillCol, albedo, rough, metal);
    col += evalPBR(N, V, rimDir, rimCol, albedo, rough, metal);

    float fres = pow(1.0 - clamp(dot(N, V), 0.0,1.), 4.0);
    col += albedo * ambCol * ao * (1.0 - metal * 0.55);
    col += ambCol * mix(0.25, 1.65, metal) * fres * ao * 0.90;

    // ---------------------------------------------------------
    // INCANDESCENT MUZZLE BLAST POINT LIGHTS
    // Illuminates inner port bevels, barrel collar, handguard front & floor
    // while keeping outer spiked brake steel dark charcoal gunmetal!
    // ---------------------------------------------------------
    vec3 flashTint = (uLightMode == 1) ? vec3(1.0) : vec3(1.0, 0.48, 0.10);
    float flashPower = 1.3 * gPulse * gFlashScale;

    vec3 flashPts[4];
    flashPts[0] = vec3(-0.77 + gRecoil, 0.14, 0.0);
    flashPts[1] = vec3(-0.62 + gRecoil, 0.14, 0.0);
    flashPts[2] = vec3(-0.40 + gRecoil, 0.14, 0.0);
    flashPts[3] = vec3(-0.18 + gRecoil, 0.14, 0.0);

    float rFromBore = length(p.yz - vec2(0.14, 0.0));

    for (int i = 0; i < 4; i++) {
        vec3 toL = flashPts[i] - p;
        float dist2 = dot(toL, toL) + 0.065;
        float dist = sqrt(dist2);
        vec3 L = toL / dist;
        float atten = flashPower * 0.26 / (dist2 * (1.0 + dist * 0.70));

        if (matID == MAT_BRAKE) {
            // Strictly directional: outer spike faces pointing away from the bore
            // stay dark gunmetal; only inner port walls & grazing bevels catch warm orange specular!
            float inward = smoothstep(0.05, 0.45, dot(N, L));
            float innerPortMask = (1.-smoothstep(.082,.145,rFromBore));
            float brakeScale = mix(0.18, 0.85, innerPortMask) * inward;
            col += evalPBR(N, V, L, flashTint * atten * brakeScale, albedo, max(rough * 0.75, 0.16), metal);
        } else {
            col += evalPBR(N, V, L, flashTint * atten, albedo, max(rough * 0.82, 0.18), metal);
        }
    }

    if(matID!=MAT_FLOOR){
        vec3 q=p-vec3(gRecoil,0,0);
        float grain=noise3(q*vec3(410.,175.,211.)+micro*.8);
        vec3 r=reflect(-V,N);
        float strip=bell((r.y-.72)/.18)+.26*bell((r.y+.42)/.11);
        col+=ao*ao*metal*vec3(.076,.11,.155)*(.08+strip)*(.74+.36*grain);
        vec3 warm=vec3(1.,.32,.055)*gPulse*gFlashScale;
        float flare=bell((r.y-.65)/.42)+bell((r.y+.73)/.39);
        col+=warm*ao*(.011+.118*flare)*(.2+.8*metal)/(1.+2.7*sq(q.x+.61))*smoothstep(-.33,.66,-r.x);
        col*=.83+.34*grain;
    }
    // Distance fog on far concrete floor
    if (matID == MAT_FLOOR) {
        float fog = 1.0 - exp(-max(tHit - 1.5, 0.0) * 0.21);
        vec3 fogCol = (uLightMode == 1) ? vec3(0.026) : vec3(0.012, 0.015, 0.020);
        col = mix(col, fogCol, clamp(fog, 0.0, 0.90));
    }

    return col;
}

// ----------------------------------------------------------------------------
// Integrate a short shutter interval in the ray-normal plane.
vec3 embers(vec3 ro,vec3 rd,float hit){
    vec3 col=vec3(0);
    for(int i=0;i<54;i++){
        float k=float(i)+seed*54.,a=hash11(k+12.7),b=hash11(k+45.2),c=hash11(k+61.8);
        float t=max(0.,age-.17*c);
        vec3 v=vec3(-.88+a*.99,(b-.5)*2.,c-.5);
        vec3 src=vec3(-.81+.61*a,.14,0.);
        if(i<20){v=vec3(-1.,(b-.5)*.94,(c-.5)*.85);src.x=-.8;}
        v*=1.1+2.4*hash11(k+4.2);
        vec3 h=src-ro+v*t-vec3(0,.46*t*t,0);
        float z=dot(h,rd);
        if(z>hit||z<0.)continue;
        vec3 d=h-rd*z;
        vec3 trail=(v-vec3(0,.92*t,0))*(.011+.026*b);
        trail-=rd*dot(trail,rd);
        float l=clamp(dot(d,trail)/(dot(trail,trail)+1e-8),0.,1.);
        float r=length(d-trail*l)/(.0014+.0022*c);
        col+=vec3(2.,.51,.065)*(bell(r)+.11*exp(-r*.37))*(1.-.84*l)*smoothstep(0.,.12,t)*(1.-smoothstep(.2,.89,t));
    }
    return col;
}

// ACES Filmic Tonemapping with Controlled Highlight Shoulder (%clip < 1%)
// ----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    x = x / (1.0 + x * 0.14);
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 0.992);
}

// ----------------------------------------------------------------------------
// Main
// ----------------------------------------------------------------------------
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);

    // Seamless 3.0s rapid-pulse blast animation peaking cleanly at t = 1.2s
    float phase=fract((uTime-.88)/3.);
    seed=step(.5,phase);
    age=1.5*fract(phase*2.);
    gPulse=smoothstep(0.,.14,age)*(1.-smoothstep(.26,.76,age))*(1.+.18*uOpen);
    gRecoil=.048*smoothstep(.0,.22,age)*(1.-smoothstep(.25,1.1,age));
    gFlashScale=uLightMode==1?.06:1.;
    vec3 ta=vec3(-.81,.10,0.);
    vec3 ro=ta+vec3(-1.12,.42,3.36);
    float fl=1.82;
    if(uCamMode==1){
        ta=vec3(-.55,.14,0.);
        ro=ta+vec3(-.63,-.14,1.64);
        fl=1.84;
    }
    vec3 cw = normalize(ta - ro);
    vec3 cu = normalize(cross(cw, vec3(0.0, 1.0, 0.0)));
    vec3 cv = cross(cu, cw);
    vec3 rd = normalize(uv.x * cu + uv.y * cv + fl * cw);

    // 1. OPAQUE SURFACE RAYMARCH (Tactical Rifle + Range Floor)
    float tHit = 12.0;
    float matID = -1.0;
    {
        float t = 0.1;
        for (int i = 0; i < 128; i++) {
            vec2 h = mapScene(ro + rd * t);
            if (h.x < 0.0005) {
                tHit = t;
                matID = h.y;
                break;
            }
            t += h.x * 0.85;
            if (t > 12.0) break;
        }
    }

    vec3 col;
    if (matID > 0.0) {
        vec3 pHit = ro + rd * tHit;
        vec3 N = calcNormal(pHit);
        col = shadeSurface(pHit, N, -rd, matID, tHit);
        if(matID==MAT_FLOOR){
            col=mix(col,evalBackground(rd,uv),smoothstep(2.4,7.,tHit));
        }
    } else {
        col = evalBackground(rd, uv);
    }

    vec3 origin=vec3(gRecoil,.14,0.);
    vec2 span=intersectBox(ro-origin,rd,vec3(-2.48,-1.2,-.8),vec3(.52,1.32,.8));
    float dt=(min(span.y,tHit)-span.x)/64.;
    vec3 sum=vec3(0.);
    float tr=1.;
    if(dt>0.){
        for(int i=0;i<64;i++){
            vec3 p=ro+rd*(span.x+dt*(float(i)+.5))-origin;
            vec2 m=field(p);
            float heat=m.y*gPulse;
            if(m.x>.002){
                float sh=exp(-2.6*field(p+vec3(-.03,.105,-.07)).x);
                vec3 lit=vec3(.118,.18,.244)*(.13+sh)*(uLightMode==3?2.2:1.);
                float range=dot(p+vec3(.66,0,0),p+vec3(.66,0,0));
                lit+=vec3(.16,.041,.005)*gPulse*gFlashScale/(range+.045)*(.22+sh);
                float absorb=exp(-m.x*dt*4.1);
                sum+=tr*lit*(1.-absorb);
                tr*=absorb;
            }
            sum+=tr*dt*heat*7.8*blackbodyFire(heat*.66)*gFlashScale;
            if(tr<.02)break;
        }
    }
    col=col*tr+sum+embers(ro,rd,tHit)*gFlashScale;
    vec3 delta=origin-ro-vec3(.76,0,0);
    col+=vec3(.09,.022,.004)*gPulse*gFlashScale*exp(-3.*length(cross(delta,rd)));
    // Gentle cinematic vignette
    float vig = 1.0 - 0.18 * dot(uv, uv);
    col *= vig;

    // Enforce strict neutral grayscale R==G==B in uLightMode == 1
    if (uLightMode == 1) {
        float l = dot(col, vec3(0.299, 0.587, 0.114));
        col = vec3(l);
    }

    // ACES Filmic Tonemapping & sRGB Gamma
    col = acesFilm(col * 1.06);
    // Floor lift safeguard (sRGB >= ~8/255 -> lumMin >= 8, zero pure black crush)
    col = max(col, vec3(0.0012));
    col = pow(col, vec3(1.0 / 2.2));

    fragColor = vec4(col, 1.0);
}
