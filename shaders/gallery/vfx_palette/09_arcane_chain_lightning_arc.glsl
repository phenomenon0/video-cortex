#version 300 es
// Arcane chain lightning arc | vfx_palette/09, original study 913ad1c
// Hoskins hash, Quilez tetrahedral normal, Narkowicz filmic curve.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-vfx_palette-lib-09-arcane-chain-lightning-arc-glsl
precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

// ============================================================================
// UNIFIED ARCANE PALETTE (LOCKED)
// ============================================================================
const vec3 COL_FLOOR  = vec3(0.03, 0.05, 0.12);
const vec3 COL_COBALT = vec3(0.08, 0.32, 0.98);
const vec3 COL_CYAN   = vec3(0.10, 0.85, 1.00);
const vec3 COL_GOLD   = vec3(1.00, 0.68, 0.18);
const vec3 COL_CORE   = vec3(1.00, 0.96, 0.86);

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Pylon world base centers & tip apexes
const vec3 P0_BASE = vec3(-1.26, 0.0,  0.66);
const vec3 P1_BASE = vec3( 0.04, 0.0, -0.78);
const vec3 P2_BASE = vec3( 1.30, 0.0,  0.60);

const float P0_H = 1.36;
const float P1_H = 1.44;
const float P2_H = 1.38;

const vec3 P0_TIP = vec3(-1.26, 1.36,  0.66);
const vec3 P1_TIP = vec3( 0.04, 1.44, -0.78);
const vec3 P2_TIP = vec3( 1.30, 1.38,  0.60);

const float MAT_FLOOR    = 1.0;
const float MAT_PEDESTAL = 2.0;
const float MAT_OBSIDIAN = 3.0;

// ============================================================================
// DETERMINISTIC HASHES & NOISE (NaN-SAFE)
// ============================================================================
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

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = m * p * 2.03 + vec2(11.3, 7.1);
        a *= 0.5;
    }
    return v;
}

// 3D Voronoi cell + fracture edge distance for obsidian crystal facets & veins
vec2 voronoi3Edge(vec3 x) {
    vec3 n = floor(x);
    vec3 f = fract(x);
    float md1 = 8.0;
    float md2 = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = hash33(n + g);
                vec3 r = g + o - f;
                float d = dot(r, r);
                if (d < md1) {
                    md2 = md1;
                    md1 = d;
                } else if (d < md2) {
                    md2 = d;
                }
            }
        }
    }
    float d1 = sqrt(max(md1, 1e-6));
    float d2 = sqrt(max(md2, 1e-6));
    return vec2(d1, d2 - d1);
}

// ============================================================================
// SDF PRIMITIVES & SCULPTED OBELISK PYLONS
// ============================================================================
float sdHex2D(vec2 p, float r) {
    const vec3 k = vec3(-0.866025404, 0.5, 0.577350269);
    p = abs(p);
    p -= 2.0 * min(dot(k.xy, p), 0.0) * k.xy;
    p -= vec2(clamp(p.x, -k.z * r, k.z * r), r);
    return length(p) * sign(p.y);
}

float sdBevelHexTier(vec3 p, float y0, float y1, float r, float bevel) {
    float h = 0.5 * (y1 - y0);
    float yc = 0.5 * (y0 + y1);
    float dy = abs(p.y - yc) - h;
    float dh = sdHex2D(p.xz, r);
    // Chamfer top rim
    float chamf = dh + max(p.y - (y1 - bevel), 0.0) * 0.85;
    vec2 q = vec2(max(dh, chamf), dy);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - 0.008;
}

vec2 opU(vec2 a, vec2 b) {
    return (a.x < b.x) ? a : b;
}

vec2 sdPylon(vec3 p, vec3 basePos, float height, float yaw) {
    vec3 q = p - basePos;
    // Quick bounding sphere/cylinder reject
    float rBound = length(vec2(max(length(q.xz) - 0.56, 0.0), max(abs(q.y - height * 0.5) - (height * 0.55 + 0.12), 0.0)));
    if (rBound > 0.35) {
        return vec2(rBound, MAT_OBSIDIAN);
    }

    q.xz = rot2(yaw) * q.xz;

    // 1. Floor medallion ring
    float rXZ = length(q.xz);
    float dRing = max(rXZ - 0.48, abs(q.y - 0.009) - 0.009);
    dRing = max(dRing, -(abs(rXZ - 0.445) - 0.008) * 0.5 - (0.014 - q.y));

    // 2. Two-tier beveled hexagonal stone pedestal
    float dTier1 = sdBevelHexTier(q, 0.0, 0.088, 0.355, 0.025);
    float dTier2 = sdBevelHexTier(q, 0.082, 0.162, 0.295, 0.024);
    float dPed = min(dRing, min(dTier1, dTier2));

    // 3. Tapered faceted obsidian obelisk shaft + chiseled pyramid apex
    float shoulderY = height - 0.29;
    float tShaft = clamp((q.y - 0.15) / max(shoulderY - 0.15, 0.01), 0.0, 1.0);
    float rShaft = mix(0.242, 0.158, tShaft);

    // Taper smoothly to pointed crystal tip above shoulderY
    float tTip = clamp((q.y - shoulderY) / max(height - shoulderY, 0.01), 0.0, 1.0);
    float rOb = mix(rShaft, 0.010, tTip);

    // Subtle hexagonal cross-section slightly rotated for sculpted facet look
    vec2 obXZ = rot2(0.5236) * q.xz;
    float dHex = sdHex2D(obXZ, rOb);

    // Vertical bounds of obelisk
    float dVert = max(0.145 - q.y, q.y - height);
    float dOb = max(dHex * 0.86, dVert);

    // Inset gold binding at shoulder and socket. Round the facet intersections.
    dOb = max(dOb,(length(obXZ)-rOb*1.113)*.83);
    float binding = max(dHex-.012, min(abs(q.y-.228)-.033,abs(q.y-shoulderY+.048)-.019));
    dPed = min(dPed,binding*.86-.003);
    dPed = min(dPed,sdBevelHexTier(q,.036,.051,.358,.004));
    return opU(vec2(dPed, MAT_PEDESTAL), vec2(dOb, MAT_OBSIDIAN));
}

// Floor tile coordinates & grout SDF
void tileInfo(vec2 xz, out vec2 tileId, out vec2 localUV, out float grout) {
    vec2 p = rot2(0.35) * xz;
    float tileSize = 1.24;
    vec2 g = p / tileSize;
    tileId = floor(g);
    localUV = fract(g) - 0.5;
    vec2 edge = 0.5 - abs(localUV);
    float dEdge = min(edge.x, edge.y) * tileSize;
    grout = 1.0-smoothstep(0.002, 0.012, dEdge);
}

vec2 mapScene(vec3 p) {
    // Wet tiled obsidian floor
    vec2 tid, luv;
    float grout;
    tileInfo(p.xz, tid, luv, grout);

    float dFloor = p.y + grout * 0.004;

    vec2 res = vec2(dFloor, MAT_FLOOR);
    res = opU(res, sdPylon(p, P0_BASE, P0_H,  0.22));
    res = opU(res, sdPylon(p, P1_BASE, P1_H, -0.08));
    res = opU(res, sdPylon(p, P2_BASE, P2_H, -0.26));
    return res;
}

// Pylons-only SDF for fast planar reflection raymarch
vec2 mapPylonsOnly(vec3 p) {
    vec2 res = sdPylon(p, P0_BASE, P0_H,  0.22);
    res = opU(res, sdPylon(p, P1_BASE, P1_H, -0.08));
    res = opU(res, sdPylon(p, P2_BASE, P2_H, -0.26));
    return res;
}

// Unit-weight tetrahedral normal (zero-bug rule)
vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float eps = 0.0014;
    return normalize(
        k.xyy * mapScene(p + k.xyy * eps).x +
        k.yyx * mapScene(p + k.yyx * eps).x +
        k.yxy * mapScene(p + k.yxy * eps).x +
        k.xxx * mapScene(p + k.xxx * eps).x
    );
}

vec3 calcPylonNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float eps = 0.0018;
    return normalize(
        k.xyy * mapPylonsOnly(p + k.xyy * eps).x +
        k.yyx * mapPylonsOnly(p + k.yyx * eps).x +
        k.yxy * mapPylonsOnly(p + k.yxy * eps).x +
        k.xxx * mapPylonsOnly(p + k.xxx * eps).x
    );
}

// ============================================================================
// RAYMARCHING & SOFT SHADOWS / AO
// ============================================================================
vec2 raymarch(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float mat = -1.0;
    for (int i = 0; i < 96; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapScene(p);
        if (h.x < 0.00032 * (1.0 + t * 0.1)) {
            mat = h.y;
            break;
        }
        t += h.x * 0.82;
        if (t > tMax) break;
    }
    return vec2(t, mat);
}

vec2 raymarchPylons(vec3 ro, vec3 rd, float tMax) {
    float t = 0.02;
    float mat = -1.0;
    for (int i = 0; i < 42; i++) {
        vec3 p = ro + rd * t;
        vec2 h = mapPylonsOnly(p);
        if (h.x < 0.0025 * (1.0 + t * 0.3)) {
            mat = h.y;
            break;
        }
        t += h.x * 0.95;
        if (t > tMax) break;
    }
    return vec2(t, mat);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.03 + 0.09 * float(i);
        float d = mapScene(p + n * h).x;
        occ += (h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 1.8 * occ, 0.15, 1.0);
}

float softShadow(vec3 ro, vec3 rd, float tMin, float tMax) {
    float res = 1.0;
    float t = tMin;
    for (int i = 0; i < 24; i++) {
        float h = mapPylonsOnly(ro + rd * t).x;
        res = min(res, 9.0 * h / max(t, 0.001));
        t += clamp(h, 0.03, 0.28);
        if (res < 0.02 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

// ============================================================================
// ANALYTICAL 3D CHAIN-LIGHTNING ENGINE (SEAMLESS 3-SECOND LOOP)
// ============================================================================
// Exact closest distance between ray (ro + t*rd, t>=0) and 3D segment (a..b)
float raySegDist(vec3 ro, vec3 rd, vec3 a, vec3 b, out float tRay, out float uSeg) {
    vec3 v = b - a;
    vec3 w = ro - a;
    float vv = max(dot(v, v), 1e-6);
    float rv = dot(rd, v);
    float rw = dot(rd, w);
    float vw = dot(v, w);
    float denom = max(vv - rv * rv, 1e-5);

    tRay = (rv * vw - vv * rw) / denom;
    uSeg = (vw + rv * tRay) / vv;

    if (uSeg < 0.0) {
        uSeg = 0.0;
        tRay = max(0.0, -rw);
    } else if (uSeg > 1.0) {
        uSeg = 1.0;
        tRay = max(0.0, -dot(rd, ro - b));
    } else if (tRay < 0.0) {
        tRay = 0.0;
        uSeg = clamp(vw / vv, 0.0, 1.0);
    }

    vec3 pRay = ro + rd * tRay;
    vec3 pSeg = a + v * uSeg;
    return length(pRay - pSeg);
}

float angle(){return TAU*fract(uTime/3.);}
float pulse(float path){
    float x=cos(angle()-.55-1.42*path);
    return exp(5.*(x-1.));
}

vec3 sweepCurve(float u,float a){
    float m=1.-u;
    return m*m*m*P1_TIP+3.*m*m*u*vec3(-.48,2.48,-.32)
         +3.*m*u*u*vec3(-.90,2.25,-.7)+u*u*u*vec3(.53,2.39,-.72)
         +sin(PI*u)*vec3(.12*cos(a),.066*sin(2.*a),.18*sin(a));
}

// Coherent leaders retain the large bends as the smaller kinks change.
vec3 kink(float i,float a){
    vec3 k=hash31(i)*2.-1.;
    return k*.61+.39*sin(a+6.28*hash31(i+114.));
}
vec3 channel(int id,float t,float a){
    if(t==0.) return id==0?P0_TIP:P1_TIP;
    if(t==1. && id!=2) return id==0?P1_TIP:P2_TIP;
    vec3 p=id==2?sweepCurve(t,a):mix(id==0?P0_TIP:P1_TIP,id==0?P1_TIP:P2_TIP,t);
    float f=sin(PI*t);
    if(id!=2) p.y+=f*(.235+.076*sin(a*2.+float(id)*3.+t*4.));
    float i=float(id)*78.;
    float k=t*8.;
    vec3 bend=mix(kink(i+floor(k),a*2.),kink(i+floor(k)+1.,a*2.),fract(k));
    return p+sqrt(max(f,0.))*(.126*bend+.048*kink(i+t*48.+23.,a*4.));
}

vec3 strand(vec3 ro,vec3 rd,float lim,vec3 start,vec3 end,float width,float power){
    float t,u;
    float d=raySegDist(ro,rd,start,end,t,u);
    float x=d/width;
    float core=exp(-x*x);
    float skin=1./(1.+x*x*.24);
    float haze=1./(1.+d*d*275.);
    return power*(1.-smoothstep(lim-.006,lim+.008,t))*
        (COL_CORE*core*3.+COL_CYAN*skin*.68+COL_COBALT*haze*.105*smoothstep(.002,.005,width));
}

void evalLightningSystem(vec3 ro,vec3 rd,float lim,float gain,inout vec3 accum){
    float a=angle(), boost=clamp(uOpen,0.,1.);
    for(int id=0;id<3;id++){
        vec3 prev=channel(id,0.,a);
        vec3 trunk=vec3(0),twigs=vec3(0);
        for(int i=1;i<=48;i++){
            float t=float(i)/48.;
            vec3 p=channel(id,t,a);
            float surge=pulse(id==2?1.+t:float(id)+t);
            float fade=id==2?1.-smoothstep(.58,1.,t):1.;
            float w=(.0043+.0024*surge)*(.88+.23*hash11(float(i+id*81)));
            trunk=max(trunk,strand(ro,rd,lim,prev,p,w,(.55+1.24*surge)*fade));
            if((i%9==4 || (boost>0. && i%9==8)) && i<44){
                float seed=float(i+id*73);
                float flick=.5+.5*sin(3.*a+seed);
                float side=i%2==0?1.:-1.;
                vec3 dir=vec3((id==0?-1.:1.)*(.25+.24*hash11(seed)),side*.32,.18*cos(seed));
                if(id==2)dir=vec3(-.35,-.22,.28);
                dir*=.56+.34*flick+.32*boost;
                vec3 root=p;
                for(int j=1;j<=12;j++){
                    float u=float(j)/12.;
                    vec3 q=p+u*dir+.051*kink(seed*4.+float(j),a*3.)+.06*sin(u*PI)*kink(seed,a);
                    twigs=max(twigs,strand(ro,rd,lim,root,q,.0036-.002*u,
                        (i%9==4?1.:boost)*(.22+.46*flick+.62*boost)*(1.-u)*fade*(.5+surge)));
                    root=q;
                }
            }
            prev=p;
        }
        accum+=gain*(trunk+twigs);
        vec3 tip=id==0?P0_TIP:id==1?P1_TIP:P2_TIP;
        float t=dot(tip-ro,rd);
        vec3 v=tip-ro-rd*t;
        float d=dot(v,v),power=.58+1.6*pulse(float(id));
        accum+=gain*power*(COL_CORE*3.*exp(-d*820.)+COL_CYAN*.52/(1.+d*90.)+
                            COL_COBALT*.19/(1.+d*13.))*(1.-smoothstep(lim-.12,lim+.07,t));
    }
}

// ============================================================================
// ARCANE GOLDEN RUNE GLYPHS & DRIFTING SPARKS
// ============================================================================
float sdSeg2D(vec2 p, vec2 a, vec2 b) {
    vec2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * h);
}

// Crisp geometric arcane rune glyphs inspired by reference
float sdArcaneRune(vec2 p, int id) {
    if (id == 0) {
        // 4-point concave arcane diamond star
        vec2 q = abs(p);
        float d1 = sdSeg2D(q, vec2(0.0, 0.42), vec2(0.14, 0.14));
        float d2 = sdSeg2D(q, vec2(0.14, 0.14), vec2(0.42, 0.0));
        float dDot = length(p) - 0.045;
        return min(min(d1, d2), dDot);
    } else if (id == 1) {
        // Hourglass / Gemini arcane rune
        float topBar = sdSeg2D(p, vec2(-0.24,  0.34), vec2(0.24,  0.34));
        float botBar = sdSeg2D(p, vec2(-0.24, -0.34), vec2(0.24, -0.34));
        float midBar = sdSeg2D(p, vec2(-0.14,  0.00), vec2(0.14,  0.00));
        float leftC  = sdSeg2D(vec2(abs(p.x) - 0.16 + 0.06 * cos(p.y * 5.0), p.y), vec2(0.0, -0.34), vec2(0.0, 0.34));
        return min(min(topBar, botBar), min(midBar, leftC));
    } else if (id == 2) {
        // Crossed crescent / arcane A-sigil
        float dRing = abs(length(p - vec2(0.0, 0.04)) - 0.24);
        float dBar  = sdSeg2D(p, vec2(-0.32, -0.08), vec2(0.32,  0.14));
        float dVert = sdSeg2D(p, vec2( 0.00, -0.32), vec2(0.00,  0.34));
        return min(dRing, min(dBar, dVert));
    } else {
        // Arcane solar eye rune
        float dRing = abs(length(p) - 0.28);
        float dDot  = length(p) - 0.06;
        float dLine = sdSeg2D(p, vec2(-0.36, 0.0), vec2(0.36, 0.0));
        return min(dRing, min(dDot, dLine));
    }
}

void addSpark(vec3 ro, vec3 rd, float tMax, vec3 pos, float size, float bright, inout vec3 accum) {
    vec3 toP = pos - ro;
    float t = dot(toP, rd);
    if (t <= 0.01 || t > tMax) return;
    float d = length(toP - rd * t);
    float dn = d / max(size, 1e-4);
    float core = exp(-dn * dn * 2.2);
    float halo = 1.0 / (1.0 + dn * dn * 0.28);
    accum += (vec3(1.,.44,.055)*core*2.1 + COL_GOLD*halo*.24) * bright;
}

void addBillboardRune(vec3 ro, vec3 rd, float tMax, vec3 pos, vec3 camR, vec3 camU, float scale, int runeId, float bright, inout vec3 accum) {
    vec3 toP = pos - ro;
    float t = dot(toP, rd);
    if (t <= 0.02 || t > tMax) return;
    vec3 diff = (ro + rd * t) - pos;
    vec2 uv = vec2(dot(diff, camR), dot(diff, camU)) / max(scale, 1e-4);
    if (dot(uv, uv) > 0.65) return;
    float d = sdArcaneRune(uv, runeId);
    float line = exp(-d * d * 520.0);
    float glow = 1.0 / (1.0 + d * d * 55.0);
    accum += (vec3(1.,.46,.058)*line*1.7 + vec3(1.,.33,.04)*glow*.35*(1.-smoothstep(.23,.64,dot(uv,uv)))) * bright;
}

void evalGoldenSparksAndRunes(
    vec3 ro, vec3 rd, float tMax,
    vec3 camR, vec3 camU, float energyScale,
    inout vec3 accum
) {
    if (energyScale <= 0.001) return;

    float loopT = fract(uTime / 3.0);
    float loopAng = loopT * TAU;
    float open = clamp(uOpen, 0.0, 1.0);
    vec3 goldCol = vec3(0.0);

    for(int i=0;i<5;i++){
        float k=float(i);
        vec3 p=vec3(-.99+.141*k,2.05+.235*sqrt(k)+.021*sin(loopAng+k),-.80);
        addBillboardRune(ro,rd,tMax,p,camR,camU,.13,i&3,.8+.28*sin(loopAng-k),goldCol);
    }
    for(int i=0;i<72;i++){
        float k=float(i);
        vec3 h=vec3(hash22(vec2(k,7.4)),hash11(11.4*k+.71));
        float age=fract(loopT+hash11(k*1.97+6.2));
        vec3 origin=i<36?sweepCurve(h.x,loopAng):i<54?P0_TIP:P2_TIP;
        vec3 pos=origin+vec3(h.x-.5,h.z*.83-.46,h.y-.5)*age*1.15;
        pos.y-=age*age*.26;
        addSpark(ro,rd,tMax,pos,.003+.008*h.z,(.52+open)*sin(PI*age),goldCol);
    }
    accum += goldCol * energyScale;
}

// Brass meridian and graduated engraved track on the sanctuary floor.
vec3 evalFloorRunes(vec3 p){
    vec2 q=p.xz-vec2(.01,.478);
    float r=length(q), a=atan(q.x,q.y+.00001);
    float tick=abs(fract(a*24./PI+.5)-.5);
    float d=min(abs(r-.61),abs(r-.70));
    d=min(d,max(tick*.104,abs(r-.655)-.022));
    float outer=min(abs(r-2.04),abs(r-2.075));
    d=min(d,outer);

    float glyph=mod(a+PI/8.,PI/4.)-PI/8.;
    vec2 uv=vec2(glyph*.455,r-.455)/.22;
    float mark=sdArcaneRune(uv,int(floor(a*4./PI+.5))&3);
    float power=.27+.52*exp(3.*(cos(a-angle())-1.));
    return vec3(1.,.43,.085)*((.08+.33*power)*exp(-d*190.)+
                       power*(exp(-mark*mark*670.)+.115*exp(-abs(mark)*7.)));
}

// ============================================================================
// PBR LIGHTING & MATERIAL SHADING
// ============================================================================
void getKeyLight(out vec3 lDir, out vec3 lCol, out vec3 fillDir, out vec3 fillCol, out vec3 ambCol) {
    if (uLightMode == 1) {
        // Pure neutral grayscale studio lighting
        lDir    = normalize(vec3(0.55, 0.78, 0.45));
        lCol    = vec3(1.55);
        fillDir = normalize(vec3(-0.65, 0.45, -0.35));
        fillCol = vec3(0.55);
        ambCol  = vec3(0.24);
    } else if (uLightMode == 2) {
        // Grazing low-angle dramatic rim key
        lDir    = normalize(vec3(0.88, 0.18, 0.38));
        lCol    = vec3(0.85, 0.94, 1.15) * 1.45;
        fillDir = normalize(vec3(-0.75, 0.22, -0.55));
        fillCol = COL_COBALT * 0.55;
        ambCol  = COL_FLOOR * 1.65;
    } else if (uLightMode == 3) {
        // Strong cool backlit silhouette
        lDir    = normalize(vec3(-0.18, 0.42, -0.89));
        lCol    = mix(COL_CYAN, vec3(0.88, 0.95, 1.0), 0.55) * 1.75;
        fillDir = normalize(vec3(0.45, 0.65, 0.42));
        fillCol = COL_COBALT * 0.38;
        ambCol  = COL_FLOOR * 1.55;
    } else {
        // Hero cinematic Pixar arcane lighting
        lDir    = normalize(vec3(0.48, 0.75, 0.44));
        lCol    = vec3(0.68, 0.78, 0.98) * 1.05;
        fillDir = normalize(vec3(-0.62, 0.42, -0.65));
        fillCol = COL_COBALT * 0.52;
        ambCol  = COL_FLOOR * 1.85;
    }
}

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = normalize(v + l);
    float ndh = max(dot(n, h), 0.0);
    float a = max(rough * rough, 0.002);
    float a2 = a * a;
    float denom = ndh * ndh * (a2 - 1.0) + 1.0;
    return a2 / (PI * denom * denom + 1e-5);
}

vec3 fresnelSchlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

// Shade a pylon surface (used both for primary rays and wet-floor planar reflections)
vec3 shadePylon(vec3 p, vec3 n, vec3 v, float mat, float emissiveScale, float ao) {
    vec3 lDir, lCol, fillDir, fillCol, ambCol;
    getKeyLight(lDir, lCol, fillDir, fillCol, ambCol);

    bool left=length(p.xz-P0_BASE.xz)<.52;
    bool right=length(p.xz-P2_BASE.xz)<.52;
    vec3 q=p-(left?P0_BASE:right?P2_BASE:P1_BASE);
    float height=left?P0_H:right?P2_H:P1_H;
    float pulseNow=pulse(left?0.:right?2.:1.);
    q.xz=rot2((left?.22:right?-.26:-.08)+.5236)*q.xz;
    float angleFace=atan(q.x,q.z+.00001);
    float across=length(q.xz)*sin(mod(angleFace+PI/6.,PI/3.)-PI/6.);
    vec2 st=vec2(across,p.y);
    float grain=fbm2((p.xy+p.zy*.63)*72.);
    float flow=fbm2(st*vec2(49.,4.)+p.x*12.);
    bool metal=mat==MAT_PEDESTAL && (p.y>.18 || abs(p.y-.043)<.015 || length(q.xz)>.42);
    vec3 albedo=metal?vec3(.49,.202,.039):mat==MAT_PEDESTAL?vec3(.066,.076,.112):vec3(.017,.029,.071);
    albedo*=.44+.68*grain+.48*flow;
    vec3 r=reflect(-v,n);
    float fres=pow(1.-clamp(dot(v,n),0.,1.),4.);
    vec3 env=vec3(.038,.062,.15)+COL_CYAN*.48*exp(-abs(r.x+.52)*10.)
        +vec3(.97,.79,.58)*1.6*exp(-abs(r.y-.27)*15.)+COL_COBALT*.8*exp(-abs(r.z+.56)*12.);
    vec3 col=albedo*(ambCol+lCol*max(dot(n,lDir),0.)+fillCol*max(dot(n,fillDir),0.))*.5;
    env+=vec3(1.,.76,.38)*(metal?3.:.37)*exp(-abs(r.x-.18)*36.);
    col+=env*(metal?albedo:vec3(.058+.34*fres))*(.48+grain);
    for(int i=0;i<3;i++){
        vec3 delta=(i==0?P0_TIP:i==1?P1_TIP:P2_TIP)+vec3(0,.07,0)-p;
        vec3 l=normalize(delta);
        float diffuse=max(dot(n,l),0.);
        float shine=pow(max(dot(r,l),0.),36.);
        col+=mix(COL_COBALT,COL_CYAN,.43)*(.44+pulse(float(i)))*emissiveScale*
             (albedo*diffuse+shine*.44)/(.16+dot(delta,delta));
    }
    if(mat==MAT_OBSIDIAN){
        vec2 vor=voronoi3Edge(p*vec3(6.,2.8,6.)+.31*flow+.07*grain);
        float veins=exp(-abs(vor.y)*42.)*smoothstep(.28,.74,flow);
        float energy=(.56+pulseNow)*smoothstep(.21,height,p.y);
        col+=emissiveScale*(COL_CYAN*veins*.95+COL_COBALT*flow*flow*.34)*energy;
        vec2 uv=vec2(across,(p.y-.65)*.78);
        float border=abs(abs(uv.x)+.34*abs(uv.y)-.078);
        float rune=sdArcaneRune(uv/.166,left?1:right?2:0)*.166;
        float d=min(border,rune);
        col+=vec3(1.,.444,.08)*(.09+emissiveScale*(.48+pulseNow))*
             (exp(-d*d*55000.)+.136*exp(-abs(d)*64.));
    } else if(metal){
        col+=vec3(.12,.043,.009)*(.4+grain)*(.65+pulseNow);
        col*=.56+.44*smoothstep(.001,.006,abs(p.y-.221));
    }
    return col*ao;
}

// ============================================================================
// SKY / ATMOSPHERIC ARENA BACKGROUND
// ============================================================================
vec3 evalBackground(vec3 rd) {
    if (uLightMode == 1) {
        float g = clamp(0.18 + 0.14 * max(rd.y, 0.0), 0.14, 0.36);
        return vec3(g);
    }
    float cloud = fbm2(rd.xy*6.0 + vec2(2.2,3.1));
    return COL_FLOOR*(.035+.21*cloud*cloud) + COL_COBALT*(uLightMode==3?.23:.06)*exp(-abs(rd.y+.13)*9.)*cloud;
}

// ============================================================================
// ACES TONE MAPPING (ZERO-BUG RULE)
// ============================================================================
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// ============================================================================
// MAIN RENDER PIPELINE
// ============================================================================
vec3 render(vec2 offset) {
    vec2 res = max(uResolution, vec2(1.0));
    vec2 uv = (gl_FragCoord.xy + offset - 0.5 * res) / res.y;

    // Camera setup (0 = Hero cinematic 3/4 matching 09.png, 1 = ~2.5x macro on lightning junction)
    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        ro  = vec3(-0.47, 1.92, 1.95);
        ta  = vec3(-0.18, 1.32, -0.35);
        fov = 1.84; // ~2.5x closer framing on tips, crystal facets & plasma junction
    } else {
        ro  = vec3( 0.34, 3.05, 4.35);
        ta  = vec3(0.0, 1.16, 0.08);
        fov = 1.24;
    }

    vec3 camF = normalize(ta - ro);
    vec3 camR = normalize(cross(camF, vec3(0.0, 1.0, 0.0)));
    vec3 camU = cross(camR, camF);
    vec3 rd   = normalize(camF * fov + camR * uv.x + camU * uv.y);

    float emissiveScale = (uLightMode == 1) ? 0.0 : 1.0;

    // Primary raymarch
    const float T_MAX = 26.0;
    vec2 hit = raymarch(ro, rd, T_MAX);
    float tHit = hit.x;
    float mat  = hit.y;

    vec3 col = evalBackground(rd);

    if (mat > 0.5) {
        vec3 p = ro + rd * tHit;
        vec3 n = calcNormal(p);
        vec3 v = -rd;
        float ao = calcAO(p, n);

        if (mat == MAT_FLOOR) {
            vec3 lDir, lCol, fillDir, fillCol, ambCol;
            getKeyLight(lDir, lCol, fillDir, fillCol, ambCol);

            vec2 tid, luv;
            float grout;
            tileInfo(p.xz, tid, luv, grout);

            // Wet puddle distribution: glossy mirror puddles + damp textured stone islands
            float puddleNoise = fbm2(p.xz * 0.48 + vec2(1.8, -0.9));
            float wet = smoothstep(0.36, 0.62, puddleNoise) * (1.0 - grout * 0.85);

            // Subtle stone micro-bump (smoothed inside wet puddles)
            float micro = fbm2(p.xz * 8.5 + tid * 3.1);
            vec3 bumpN = normalize(n + vec3(
                (micro - 0.5) * 0.085 * (1.0 - wet * 0.88),
                0.0,
                (fbm2(p.xz * 8.5 + vec2(4.2, 2.7)) - 0.5) * 0.085 * (1.0 - wet * 0.88)
            ));

            float rough = mix(0.36, 0.045, wet);
            vec3 baseAlbedo;
            vec3 F0;
            if (uLightMode == 1) {
                baseAlbedo = vec3(0.27 + (hash12(tid) - 0.5) * 0.04) * (1.0 - grout * 0.35);
                F0 = vec3(0.05);
            } else {
                float tVar = hash12(tid);
                baseAlbedo = COL_FLOOR * mix(0.82, 1.35, tVar) * (1.0 - grout * 0.55);
                baseAlbedo *= mix(1.0, 0.68, wet); // Wet obsidian looks darker & richer
                F0 = mix(vec3(0.045, 0.058, 0.095), vec3(0.11, 0.14, 0.21), wet);
            }

            float ndv = max(dot(bumpN, v), 0.001);
            vec3 F = fresnelSchlick(ndv, F0);
            float sh = softShadow(p + bumpN * 0.02, lDir, 0.04, 6.0);

            // Base directional lighting on wet tiles
            float ndl1 = max(dot(bumpN, lDir), 0.0);
            float ndl2 = max(dot(bumpN, fillDir), 0.0);
            col = baseAlbedo * ambCol * ao;
            col += (baseAlbedo * (1.0 - F) / PI + F * ggxSpec(bumpN, v, lDir, rough)) * lCol * ndl1 * (0.28 + 0.72 * sh);
            col += (baseAlbedo * (1.0 - F) / PI + F * ggxSpec(bumpN, v, fillDir, rough + 0.10)) * fillCol * ndl2;

            // Direct cyan-cobalt illumination from the 3 pylon tips + upper lightning arc onto wet tiles
            if (emissiveScale > 0.001) {
                vec3 pLights[4];
                pLights[0] = P0_TIP;
                pLights[1] = P1_TIP;
                pLights[2] = P2_TIP;
                pLights[3] = vec3(-0.55, 2.05, -0.20);

                vec3 pLCols[4];
                pLCols[0] = mix(COL_COBALT, COL_CYAN, 0.60) * 1.15;
                pLCols[1] = mix(COL_COBALT, COL_CYAN, 0.75) * 1.65;
                pLCols[2] = mix(COL_COBALT, COL_CYAN, 0.60) * 1.15;
                pLCols[3] = mix(COL_COBALT, COL_CYAN, 0.45) * 1.10;

                for (int i = 0; i < 4; i++) {
                    vec3 toL = pLights[i] - p;
                    float d2 = dot(toL, toL) + 0.55;
                    vec3 L = normalize(toL);
                    float ndl = max(dot(bumpN, L), 0.0);
                    float spec = min(5.,ggxSpec(bumpN, v, L, mix(0.39, 0.21, wet)));
                    col += (baseAlbedo * 0.55 + F * spec * (0.45 + 0.95 * wet)) * pLCols[i] * (.38+.62*pulse(float(i))) * (ndl / d2) * emissiveScale;
                }
            }

            float grain = fbm2(p.xz*48.);
            col *= (uLightMode==1?.9:.27)*(.42+grain+micro*.35)*(1.-.8*grout);
            // TRUE PLANAR REFLECTION ON WET OBSIDIAN TILES
            vec3 rDir = reflect(rd, bumpN);
            rDir.y = max(rDir.y, 0.01);
            vec3 rRo = p + vec3(0.0, 0.012, 0.0);

            vec3 reflCol = evalBackground(rDir);
            vec2 rHit = raymarchPylons(rRo, rDir, 10.0);
            float rTMax = (rHit.y > 0.5) ? rHit.x : 10.0;
            if (rHit.y > 0.5) {
                vec3 rp = rRo + rDir * rHit.x;
                vec3 rn = calcPylonNormal(rp);
                reflCol = shadePylon(rp, rn, -rDir, rHit.y, emissiveScale, 0.85);
            }

            // Vivid blue-cyan lightning reflections & golden spark reflections across wet tiles!
            if (emissiveScale > 0.001) {
                vec3 rBolt = vec3(0.0);
                evalLightningSystem(rRo, rDir, rTMax, emissiveScale, rBolt);
                // Slightly soften & cool-shift reflected lightning on rougher damp stone
                reflCol += rBolt * mix(0.38, 0.92, wet);

                vec3 rGold = vec3(0.0);
                evalGoldenSparksAndRunes(rRo, rDir, rTMax, camR, camU, emissiveScale, rGold);
                reflCol += rGold * mix(0.28, 0.82, wet);
            }

            float reflStrength = mix(0.06, 0.36, wet) * (0.42 + 0.58 * F.b);
            float foot = min(length(p.xz-P0_BASE.xz),min(length(p.xz-P1_BASE.xz),length(p.xz-P2_BASE.xz)));
            col += reflCol * reflStrength * ao*(1.-.85*grout);
            col *= .16+.84*smoothstep(.465,.65,foot);

            // Floor-projected arcane golden rune glyphs
            if (emissiveScale > 0.001) {
                col += evalFloorRunes(p) * emissiveScale;
            }
        } else {
            col = shadePylon(p, n, v, mat, emissiveScale, ao);
        }

        // Smooth cinematic distance fog (keeps horizon rich deep obsidian, never pure black)
        float fog = 1.0 - exp(-tHit * tHit * 0.008);
        col = mix(col, evalBackground(rd), clamp(fog, 0.0, 1.0));
    }

    // Additive 3D analytical chain-lightning & drifting golden rune sparks (properly depth-occluded)
    if (emissiveScale > 0.001) {
        float occT = (mat > 0.5) ? tHit : T_MAX;
        evalLightningSystem(ro, rd, occT, emissiveScale, col);
        evalGoldenSparksAndRunes(ro, rd, occT, camR, camU, emissiveScale, col);
    }

    // Subtle cinematic vignette (gentle so corners stay >2% above pure black)
    float vig = 1.0 - 0.22 * dot(uv * vec2(0.75, 0.92), uv * vec2(0.75, 0.92));
    col *= clamp(vig, 0.72, 1.0);

    // Pure neutral grayscale guarantee for uLightMode == 1
    if (uLightMode == 1) {
        float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(lum);
    }

    // ACES filmic tone mapping + sRGB gamma (0% NaN, <1% clipped, <2% black)
    col = acesToneMap(min(vec3(2.6),max(col, vec3(.004)) * 0.84));
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    return col;
}

void main(){
    vec3 c=render(vec2(-.26,.16))+render(vec2(.26,-.16));
    fragColor=vec4(.5*c,1.);
}
