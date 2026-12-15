#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-11-curled-leaf
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// Smooth-min, Voronoi edges, and tetrahedral SDF normal helpers adapted from Inigo Quilez (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 11 · curled_leaf — Relightable light transfer for a deeply curled leaf
// =============================================================================
// Asymmetric folded blade, tapering bundles and undulating margins.
// Original SH2 coefficients retained as an approximation for the new shape.
// Mode 3 integrates the revised smooth surface directly. Lamp period 3 s.
// Standard uniforms (Standalone Shader Contract):
//   uResolution    : viewport size in pixels (renders cleanly when set alone)
//   uTime          : elapsed seconds (3.0 s seamless lamp loop; hero at 1.2)
//   uOpen          : 0.0 = canonical deep fold, 1.0 = partially unfurled blade
//   uLightMode     : 0 = Hero orbit, 1 = Neutral Grayscale (R==G==B),
//                    2 = Grazing (phi=1.85), 3 = Backlit (phi=PI)
//   uCamMode       : 0 = Hero 3/4 view into the fold, 1 = ~2.5x Macro crease
// Optional paired-viewer uniforms (default 0 when unset):
//   uTransportMode : 0 = Transfer (SH-2), 1 = Direct, 2 = Indirect, 3 = Ref
//   uLightDir      : custom unit light direction when length(uLightDir) > 0.01
//   uCamPos        : custom camera position when length(uCamPos) > 0.01
//   uCamTarget     : custom camera target (used with uCamPos)
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;
uniform int   uTransportMode;
uniform vec3  uLightDir;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// -----------------------------------------------------------------------------
// Noise & SDF Utilities (Hoskins hash, Quilez smin & Voronoi, Narkowicz ACES)
// -----------------------------------------------------------------------------
float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.56 * vnoise(p);
    v += 0.29 * vnoise(p * 2.07 + vec2(11.3, 5.7));
    v += 0.15 * vnoise(p * 4.19 - vec2(4.1, 13.9));
    return v;
}

// Botanical cellular areole reticle (Voronoi cell border distance, Quilez Voronoi edges)
float areoleNet(vec2 x) {
    vec2 n = floor(x);
    vec2 f = x - n;
    vec2 mr = vec2(0.0);
    float md = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < md) {
                md = d;
                mr = r;
            }
        }
    }
    float edge = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = hash22(n + g);
            vec2 r = g + o - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                edge = min(edge, 0.5 * (dot(r, r) - md) * inversesqrt(dr2));
            }
        }
    }
    return edge;
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Canonical Curled-Leaf Geometry, Rolled Margins & 3-Tier Venation (#23)
// -----------------------------------------------------------------------------
float leafXMid(float u) {
    return .066*sin(5.2*u-.32)+.036*u*u;
}
float leafYArch(float u) {
    return -.067+.136*sin(PI*u)-.08*u*u;
}
float leafHalfWidth(float u) {
    float t=clamp(u,.00001,.99999);
    return .447*pow(max(.00001,sin(PI*pow(t,.72))),.82)*(1.+.036*sin(14.*t));
}
float margin(float u,float side){
    float r=sin(17.*u+side)+.49*sin(35.*u-2.*side)+.16*sin(66.*u+side);
    return leafHalfWidth(u)*(1.+.052*r+.032*side);
}

float leafFoldScale() {
    return mix(1.0, 0.36, clamp(uOpen, 0.0, 1.0));
}

float leafYFold(float lx, float u, float v) {
    float q=abs(v), x=abs(lx);
    float twist=.17*sin(7.*u-.5)-.08;
    float curl=(.54+.46*sin(PI*u))*leafFoldScale();
    return curl*(.74*(sqrt(x*x+.0016)-.04)+2.51*x*x*x+
        lx*twist+.036*q*q*q*q*sin(PI*u)+x*q*(.054*sin(23.*u+v)+.021*sin(51.*u-2.*v)));
}

vec3 leafSurfacePoint(float u, float v) {
    float z = u * 1.60 - 0.80;
    float w = margin(u,sign(v));
    float lx = v * w;
    float x = leafXMid(u) + lx;
    float y = leafYArch(u) + leafYFold(lx, u, v);
    return vec3(x, y, z);
}

void leafSurfaceFrame(float u, float v, out vec3 P, out vec3 N, out float areaJac) {
    const float eps = 0.002;
    float u0 = clamp(u - eps, 1e-4, 1.0 - 1e-4);
    float u1 = clamp(u + eps, 1e-4, 1.0 - 1e-4);
    float v0 = clamp(v - eps, -1.0, 1.0);
    float v1 = clamp(v + eps, -1.0, 1.0);
    P = leafSurfacePoint(u, v);
    vec3 dPdu = (leafSurfacePoint(u1, v) - leafSurfacePoint(u0, v)) / max(u1 - u0, 1e-5);
    vec3 dPdv = (leafSurfacePoint(u, v1) - leafSurfacePoint(u, v0)) / max(v1 - v0, 1e-5);
    vec3 cr = cross(dPdu, dPdv);
    areaJac = length(cr);
    N = cr / max(areaJac, 1e-6);
}

// 3-tier sculpted venation (Tier 1 midrib + flanking grooves, Tier 2 camptodromous secondary veins + pillows)
void evalLeafVeins(
    float u, float lx, float v,
    out float midrib, out float flankGroove, out float secVein, out float pillow
) {
    float uc = clamp(u, 1e-5, 1.0);
    float q = abs(v);
    float midW = .002+.015*(1.-uc);
    midrib = exp(-lx*lx/(midW*midW));
    float flank=(abs(lx)-midW*1.24)/(.5*midW);
    flankGroove=exp(-flank*flank)*(1.-uc);
    float a=abs(lx);
    float phase=uc*10.1+.19*sin(6.*uc)+.09*sin(17.*uc+sign(lx))
               -sign(lx)*.19-a*(2.1+1.7*uc)-3.65*a*a+.026*sin(31.*a+18.*u)*sin(25.*a);
    float d=abs(fract(phase)-.5);
    float width=.031*(1.-.64*q)*(1.-.42*uc);
    float env=(1.-smoothstep(.79,.99,q))*smoothstep(0.,.018,a);
    secVein=exp(-d*d/(width*width))*env;
    pillow=.017*smoothstep(0.,.45,d)*env*(1.-.55*uc);
}

float petioleSDF(vec3 p) {
    float zc = clamp(p.z, -1.16, -0.76);
    float s = clamp((-0.80 - zc) / 0.36, 0.0, 1.0);
    float baseX = leafXMid(0.0);
    float baseY = leafYArch(0.0) - 0.002;
    vec3 cl = vec3(
        baseX - 0.080 * s,
        baseY - .095*s + .055*s*s,
        zc
    );
    float rad = mix(.016,.012,s)+.005 * smoothstep(0.75, 1.0, s);
    return length(p - cl) - rad;
}

// Fast distance-only query for raymarching and soft shadows
vec2 leafSDF(vec3 p,out vec4 attr,out float secVeinOut){
    float u=clamp((p.z+.80)/1.60,0.,1.);
    float lx=p.x-leafXMid(u);
    float w=margin(u,sign(lx));
    float v=clamp(lx/max(w,.0001),-1.,1.);
    float q=abs(v);
    float midrib,groove,pillow;
    evalLeafVeins(u,lx,v,midrib,groove,secVeinOut,pillow);
    float dy=p.y-leafYArch(u)-leafYFold(lx,u,v)-pillow;
    float slope=leafFoldScale()*(.80+8.*lx*lx+.35*q*q);
    float rib=midrib*(1.-.87*u);
    float halfT=.0025+.0018*secVeinOut+(.0012*q*q*q*q)
          +(dy>0.? .007*rib-.0013*groove:.012*rib);
    float wall=(abs(dy)-halfT)*inversesqrt(1.3+slope*slope);
    float plan=max((abs(lx)-w)*.60,abs(p.z)-.80);
    float blade=max(wall,plan)-.00065;
    float stem=petioleSDF(p);
    attr=vec4(midrib,sign(dy),u,v);
    return vec2(smin(blade,stem,.009),stem<blade?1.:0.);
}
float leafDistOnly(vec3 p){
    vec4 attr;float sec;
    return leafSDF(p,attr,sec).x;
}

// Unit-sign tetrahedral SDF gradient (Quilez normalsSDF, immune to eps^2 underflow)
vec3 leafNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * leafDistOnly(p + k.xyy * eps) +
        k.yyx * leafDistOnly(p + k.yyx * eps) +
        k.yxy * leafDistOnly(p + k.yxy * eps) +
        k.xxx * leafDistOnly(p + k.xxx * eps)
    );
}

// Zebra-free soft shadow over hero leaf SDF (prompt.md rule H.4)
float softShadow(vec3 ro, vec3 rd, float mint, float maxt, float kSharp) {
    float res = 1.0;
    float t = mint;
    for (int i = 0; i < 56; i++) {
        float h = leafDistOnly(ro + rd * t);
        if (h < 0.0005) return 0.0;
        res = min(res, kSharp * h / t);
        t += clamp(h * 0.70, 0.002, 0.070);
        if (t > maxt) break;
    }
    return clamp(res, 0.0, 1.0);
}

// Fast binary visibility test for reference interreflection emitter patches
float hardVisibility(vec3 ro, vec3 rd, float maxt) {
    float t = 0.020;
    for (int i = 0; i < 22; i++) {
        float h = leafDistOnly(ro + rd * t);
        if (h < 0.0012) return 0.0;
        t += max(h * 0.80, 0.024);
        if (t > maxt) break;
    }
    return 1.0;
}

// -----------------------------------------------------------------------------
// Real SH Order-2 Basis & Procedural Transfer Reconstruction
// Baked from the rolled-margin curled-leaf physical reference
// (20x29 surface patches, 384 Fibonacci dirs, 2-bounce fold radiosity + cosine-factored vis).
// -----------------------------------------------------------------------------
void evalSH2Basis(vec3 d, out float sh[9]) {
    sh[0] = 0.28209479;
    sh[1] = 0.48860251 * d.y;
    sh[2] = 0.48860251 * d.z;
    sh[3] = 0.48860251 * d.x;
    sh[4] = 1.09254843 * d.x * d.y;
    sh[5] = 1.09254843 * d.y * d.z;
    sh[6] = 0.31539157 * (3.0 * d.z * d.z - 1.0);
    sh[7] = 1.09254843 * d.x * d.z;
    sh[8] = 0.54627422 * (d.x * d.x - d.y * d.y);
}

void buildPolyBasis24(
    float u, float v,
    out vec4 p0, out vec4 p1, out vec4 p2, out vec4 p3, out vec4 p4, out vec4 p5
) {
    float uc = u - 0.5;
    float u2 = uc * uc;
    float su = sin(u * PI);
    float v2 = v * v;
    float v3 = v2 * v;
    float v4 = v2 * v2;
    float cr = exp(-v2 * 9.0);
    float rm = smoothstep(0.70, 1.0, abs(v));
    p0 = vec4(1.0, uc, u2, su);
    p1 = vec4(v, v * uc, v * su, v2);
    p2 = vec4(v2 * uc, v2 * su, v3, v3 * su);
    p3 = vec4(v4, v4 * su, cr, cr * uc);
    p4 = vec4(cr * su, cr * v, cr * v * su, u2 * v2);
    p5 = vec4(rm, rm * su, rm * v, cr * u2);
}

float evalSH2_BounceRefl(vec4 p0, vec4 p1, vec4 p2, vec4 p3, vec4 p4, vec4 p5, float sh[9]) {
    float acc = 0.0;
    acc += (dot(p0,vec4(0.4293,-0.0892,-2.0306,-0.0392))+dot(p1,vec4(0.0645,0.0085,-0.0674,-0.0050))+dot(p2,vec4(0.1181,-0.5327,-0.0461,0.0021))+dot(p3,vec4(-0.9016,1.2261,-0.0212,0.0372))+dot(p4,vec4(-0.1672,-0.0744,0.0088,2.9069))+dot(p5,vec4(0.4029,-0.4327,0.0162,0.5724))) * sh[0];
    acc += (dot(p0,vec4(0.5987,-0.0881,-2.7859,-0.1941))+dot(p1,vec4(0.0667,0.0076,-0.0570,-0.1767))+dot(p2,vec4(0.1301,-0.4643,-0.0486,-0.0071))+dot(p3,vec4(-1.0039,1.4225,-0.2726,0.0339))+dot(p4,vec4(0.0816,-0.0888,0.0393,3.9589))+dot(p5,vec4(0.4417,-0.4836,0.0192,1.6569))) * sh[1];
    acc += (dot(p0,vec4(-0.1440,0.1183,0.4664,0.1775))+dot(p1,vec4(-0.0029,0.0383,0.0061,0.6197))+dot(p2,vec4(-0.0055,-0.6831,0.0070,-0.0114))+dot(p3,vec4(-0.1004,0.1292,-0.0725,-0.0102))+dot(p4,vec4(0.0607,-0.0167,0.0222,-2.1917))+dot(p5,vec4(0.0334,-0.0313,0.0007,0.3898))) * sh[2];
    acc += (dot(p0,vec4(-0.0881,0.0018,0.4169,0.0770))+dot(p1,vec4(0.0182,-0.0451,0.3087,0.2954))+dot(p2,vec4(0.0012,-0.3116,0.0550,-0.3194))+dot(p3,vec4(0.1104,-0.1184,0.0057,0.0002))+dot(p4,vec4(-0.0121,0.0432,0.5382,-1.4486))+dot(p5,vec4(-0.0618,0.0710,0.0202,-0.1031))) * sh[3];
    acc += (dot(p0,vec4(-0.0824,0.0013,0.3876,0.0764))+dot(p1,vec4(0.0168,-0.0366,0.2647,0.2496))+dot(p2,vec4(0.0009,-0.2641,0.0522,-0.2854))+dot(p3,vec4(0.0970,-0.1045,0.0219,0.0008))+dot(p4,vec4(-0.0313,0.0058,0.6188,-1.2268))+dot(p5,vec4(-0.0549,0.0640,0.0166,-0.1584))) * sh[4];
    acc += (dot(p0,vec4(-0.0087,0.0655,-0.0570,0.0294))+dot(p1,vec4(-0.0021,0.0324,0.0051,0.3282))+dot(p2,vec4(0.0012,-0.3728,0.0057,-0.0098))+dot(p3,vec4(-0.0769,0.1004,-0.1227,-0.0033))+dot(p4,vec4(0.1164,-0.0161,0.0234,-1.0710))+dot(p5,vec4(0.0261,-0.0254,0.0007,0.5747))) * sh[5];
    acc += (dot(p0,vec4(-0.2160,0.0089,0.9053,0.1766))+dot(p1,vec4(-0.0044,-0.0011,0.0121,0.2752))+dot(p2,vec4(-0.0199,-0.2217,0.0049,-0.0070))+dot(p3,vec4(0.1473,-0.1874,0.0691,-0.0058))+dot(p4,vec4(-0.0494,0.0278,-0.0152,-1.5843))+dot(p5,vec4(-0.0705,0.0779,-0.0006,-0.3604))) * sh[6];
    acc += (dot(p0,vec4(0.0019,0.0089,-0.0094,-0.0016))+dot(p1,vec4(-0.0183,0.1176,0.0414,0.0483))+dot(p2,vec4(-0.0051,-0.0498,0.0197,-0.0418))+dot(p3,vec4(0.0093,-0.0095,0.0144,-0.0144))+dot(p4,vec4(-0.0158,-0.0806,0.1532,-0.2180))+dot(p5,vec4(-0.0047,0.0051,0.0032,-0.0581))) * sh[7];
    acc += (dot(p0,vec4(-0.3817,0.0307,1.7708,0.2220))+dot(p1,vec4(-0.0278,-0.0004,0.0018,0.1807))+dot(p2,vec4(-0.0568,0.1886,0.0202,0.0208))+dot(p3,vec4(0.4606,-0.7383,0.4466,-0.0052))+dot(p4,vec4(-0.3799,0.0417,-0.0596,-2.2602))+dot(p5,vec4(-0.1909,0.2210,-0.0116,-2.0766))) * sh[8];
    return acc;
}

float evalSH2_BounceTrans(vec4 p0, vec4 p1, vec4 p2, vec4 p3, vec4 p4, vec4 p5, float sh[9]) {
    float acc = 0.0;
    acc += (dot(p0,vec4(0.2030,-0.1245,-1.2642,0.3974))+dot(p1,vec4(0.0853,0.0089,-0.0805,0.6747))+dot(p2,vec4(0.1607,-1.5597,-0.0644,-0.0062))+dot(p3,vec4(-1.2841,1.8226,-0.0860,0.0472))+dot(p4,vec4(-0.1935,-0.1165,0.0350,1.3735))+dot(p5,vec4(0.5542,-0.5975,0.0253,1.0744))) * sh[0];
    acc += (dot(p0,vec4(-0.7729,0.0900,3.5564,0.3495))+dot(p1,vec4(-0.0703,-0.0065,0.0502,0.3168))+dot(p2,vec4(-0.1385,0.4190,0.0511,0.0164))+dot(p3,vec4(1.0969,-1.6018,0.5246,-0.0305))+dot(p4,vec4(-0.3326,0.1052,-0.0851,-4.8467))+dot(p5,vec4(-0.4771,0.5299,-0.0220,-2.7384))) * sh[1];
    acc += (dot(p0,vec4(0.0677,-0.0674,-0.1742,-0.0946))+dot(p1,vec4(0.0023,-0.0476,-0.0066,-0.4406))+dot(p2,vec4(-0.0035,0.4961,-0.0066,0.0130))+dot(p3,vec4(0.0739,-0.1021,0.0740,0.0104))+dot(p4,vec4(-0.0649,0.0234,-0.0327,1.5409))+dot(p5,vec4(-0.0238,0.0225,-0.0016,-0.3707))) * sh[2];
    acc += (dot(p0,vec4(0.0967,0.0017,-0.4628,-0.1018))+dot(p1,vec4(-0.0187,0.0810,-0.5609,-0.4926))+dot(p2,vec4(-0.0076,0.5692,-0.1362,0.5977))+dot(p3,vec4(-0.1535,0.1320,0.0185,-0.0035))+dot(p4,vec4(0.0114,0.0968,-1.6649,2.2729))+dot(p5,vec4(0.0953,-0.1103,-0.0222,0.0308))) * sh[3];
    acc += (dot(p0,vec4(-0.0838,-0.0018,0.3804,0.0944))+dot(p1,vec4(0.0254,-0.0323,0.2075,0.2421))+dot(p2,vec4(0.0043,-0.2894,0.0575,-0.2435))+dot(p3,vec4(0.0675,-0.0496,-0.0030,0.0026))+dot(p4,vec4(-0.0157,-0.0302,0.8512,-1.0921))+dot(p5,vec4(-0.0446,0.0522,0.0054,-0.0358))) * sh[4];
    acc += (dot(p0,vec4(-0.0131,0.0406,-0.0099,0.0283))+dot(p1,vec4(-0.0014,0.0267,0.0040,0.2175))+dot(p2,vec4(0.0030,-0.2499,0.0040,-0.0077))+dot(p3,vec4(-0.0526,0.0706,-0.0734,-0.0042))+dot(p4,vec4(0.0687,-0.0155,0.0230,-0.7036))+dot(p5,vec4(0.0181,-0.0180,0.0008,0.3485))) * sh[5];
    acc += (dot(p0,vec4(0.0107,0.0351,0.0785,-0.1681))+dot(p1,vec4(-0.0195,-0.0015,0.0193,-0.2671))+dot(p2,vec4(-0.0401,0.4980,0.0149,0.0023))+dot(p3,vec4(0.3181,-0.4565,0.0013,-0.0117))+dot(p4,vec4(0.0711,0.0328,-0.0113,0.0608))+dot(p5,vec4(-0.1353,0.1456,-0.0063,-0.1864))) * sh[6];
    acc += (dot(p0,vec4(0.0019,0.0219,-0.0235,0.0001))+dot(p1,vec4(-0.0079,0.0457,0.0170,0.0623))+dot(p2,vec4(-0.0056,-0.0681,0.0079,-0.0153))+dot(p3,vec4(-0.0098,0.0132,-0.0309,-0.0045))+dot(p4,vec4(0.0297,-0.0434,0.0982,-0.2171))+dot(p5,vec4(0.0030,-0.0032,0.0003,0.1456))) * sh[7];
    acc += (dot(p0,vec4(-0.6623,-0.0102,2.7527,0.7192))+dot(p1,vec4(-0.0050,0.0003,-0.0109,0.9791))+dot(p2,vec4(-0.0138,-0.9563,0.0012,0.0101))+dot(p3,vec4(0.0993,-0.1741,0.4806,0.0062))+dot(p4,vec4(-0.5127,0.0132,-0.0624,-4.3320))+dot(p5,vec4(-0.0502,0.0706,-0.0018,-1.9907))) * sh[8];
    return acc;
}

float evalSH2_VisBack(vec4 p0, vec4 p1, vec4 p2, vec4 p3, vec4 p4, vec4 p5, float sh[9]) {
    float acc = 0.0;
    acc += (dot(p0,vec4(6.7038,0.3309,-14.6271,-4.3530))+dot(p1,vec4(0.5332,-0.1868,-0.0769,-11.0804))+dot(p2,vec4(-0.4372,13.9532,-0.4040,0.0736))+dot(p3,vec4(-3.9120,1.1359,-2.2497,0.1119))+dot(p4,vec4(3.0829,-0.9192,2.5084,53.9729))+dot(p5,vec4(2.1020,-1.2584,-0.0535,10.1814))) * sh[0];
    acc += (dot(p0,vec4(0.5945,0.1852,-4.1264,-1.3242))+dot(p1,vec4(0.5684,-0.0901,-0.3870,-4.5210))+dot(p2,vec4(-0.2823,6.2801,-0.4646,0.3952))+dot(p3,vec4(-3.5944,2.1530,0.0275,0.2564))+dot(p4,vec4(0.3554,-0.7757,2.4023,26.3637))+dot(p5,vec4(1.8943,-1.5630,-0.0941,0.8082))) * sh[1];
    acc += (dot(p0,vec4(-0.5299,0.2674,1.9043,0.5429))+dot(p1,vec4(0.0306,-0.1467,-0.0588,0.3632))+dot(p2,vec4(-0.1542,-0.3231,0.0134,0.0646))+dot(p3,vec4(-0.2879,0.3490,-0.0420,-0.1482))+dot(p4,vec4(0.0642,0.0199,-0.0810,-0.7827))+dot(p5,vec4(0.1573,-0.2394,-0.0446,0.2404))) * sh[2];
    acc += (dot(p0,vec4(1.9477,0.2075,-8.6172,-2.4718))+dot(p1,vec4(0.0887,-0.1639,0.7808,-7.6301))+dot(p2,vec4(-0.1161,8.5576,0.2868,-0.7565))+dot(p3,vec4(-1.9700,1.6516,-1.5806,-0.2699))+dot(p4,vec4(2.0395,-0.2768,1.6887,35.3569))+dot(p5,vec4(1.0440,-1.1503,-0.2965,7.1591))) * sh[3];
    acc += (dot(p0,vec4(-0.0133,0.1196,-0.3346,-0.2898))+dot(p1,vec4(0.1935,-0.0683,0.1235,-1.9960))+dot(p2,vec4(-0.1150,2.6929,-0.0193,-0.1338))+dot(p3,vec4(-1.3158,0.9525,0.3852,-0.1533))+dot(p4,vec4(-0.1326,-0.2145,1.3223,10.6294))+dot(p5,vec4(0.7246,-0.7635,-0.1542,-1.1724))) * sh[4];
    acc += (dot(p0,vec4(-0.0108,0.1703,-0.1852,0.0301))+dot(p1,vec4(0.0291,-0.0866,-0.0461,0.2075))+dot(p2,vec4(-0.1373,-0.2349,-0.0142,0.0506))+dot(p3,vec4(-0.1536,0.2289,-0.4716,-0.0677))+dot(p4,vec4(0.4808,0.0370,-0.1252,-0.3436))+dot(p5,vec4(0.0707,-0.1247,-0.0212,2.0027))) * sh[5];
    acc += (dot(p0,vec4(0.1190,-0.0334,-0.1962,0.0121))+dot(p1,vec4(-0.0997,0.0213,0.0620,1.0708))+dot(p2,vec4(0.0468,-1.3903,0.0688,-0.0717))+dot(p3,vec4(0.7268,-0.3640,-0.0658,-0.0204))+dot(p4,vec4(-0.0293,0.1200,-0.3102,-5.9954))+dot(p5,vec4(-0.3752,0.2404,0.0207,0.0992))) * sh[6];
    acc += (dot(p0,vec4(-0.0888,0.0722,0.3190,0.1045))+dot(p1,vec4(0.1015,-0.1633,-0.1309,-0.1174))+dot(p2,vec4(-0.0100,0.0890,-0.1135,0.1155))+dot(p3,vec4(-0.0496,0.0202,0.3697,-0.0667))+dot(p4,vec4(-0.3923,-0.0025,0.0102,0.5895))+dot(p5,vec4(0.0310,0.0081,0.0128,-1.5049))) * sh[7];
    acc += (dot(p0,vec4(1.1277,0.0731,-4.0865,-1.3012))+dot(p1,vec4(-0.1634,-0.0451,0.3391,-3.1950))+dot(p2,vec4(-0.0671,3.6554,0.1563,-0.3663))+dot(p3,vec4(0.6392,-1.3366,-1.0368,-0.2138))+dot(p4,vec4(1.3065,0.0413,-0.5450,11.5487))+dot(p5,vec4(-0.2970,0.6077,0.0591,4.0045))) * sh[8];
    return acc;
}

float evalSH2_VisFront(vec4 p0, vec4 p1, vec4 p2, vec4 p3, vec4 p4, vec4 p5, float sh[9]) {
    float acc = 0.0;
    acc += (dot(p0,vec4(36.0867,-1.3689,-140.4808,-36.5366))+dot(p1,vec4(0.2609,0.1119,-0.1154,-17.6197))+dot(p2,vec4(1.1122,25.4825,-1.0919,1.2188))+dot(p3,vec4(3.0905,-7.6683,-22.0001,0.5905))+dot(p4,vec4(22.9746,-3.3212,2.6582,45.0986))+dot(p5,vec4(2.8580,-2.7361,-0.0850,80.7170))) * sh[0];
    acc += (dot(p0,vec4(-28.0161,1.4854,123.5527,30.0643))+dot(p1,vec4(-0.5935,-0.1902,0.6536,28.1971))+dot(p2,vec4(-1.4272,-32.3583,0.8826,-1.0268))+dot(p3,vec4(3.2414,-0.5465,15.8401,-0.2815))+dot(p4,vec4(-16.7725,2.9945,-2.8721,-114.9644))+dot(p5,vec4(-4.3621,4.5210,0.0778,-60.5456))) * sh[1];
    acc += (dot(p0,vec4(0.9039,1.3178,-0.8103,-0.9636))+dot(p1,vec4(-0.0557,-0.4522,0.0745,0.7065))+dot(p2,vec4(-0.9214,-0.8025,-0.1210,0.0445))+dot(p3,vec4(2.9670,-2.7582,1.5682,0.7849))+dot(p4,vec4(-1.4903,-0.0072,0.0583,-12.9907))+dot(p5,vec4(-1.0711,1.0074,0.1047,-8.9555))) * sh[2];
    acc += (dot(p0,vec4(-7.1401,0.0180,27.7443,7.0647))+dot(p1,vec4(-0.2867,0.0307,1.4725,6.7490))+dot(p2,vec4(-0.1982,-5.3850,-0.8760,-0.1196))+dot(p3,vec4(2.1404,-4.1914,11.1908,-0.1763))+dot(p4,vec4(-11.2965,3.4749,-12.3321,-31.2490))+dot(p5,vec4(-1.5335,2.2255,0.8960,-46.6559))) * sh[3];
    acc += (dot(p0,vec4(4.5744,-0.0022,-17.4881,-4.6618))+dot(p1,vec4(0.3622,0.1539,-2.4677,-7.3475))+dot(p2,vec4(0.0856,7.0469,0.0578,2.1695))+dot(p3,vec4(0.3777,0.3229,-6.4538,0.1392))+dot(p4,vec4(6.5070,-2.6502,8.6799,27.4336))+dot(p5,vec4(0.2379,-0.4022,-0.6794,26.4115))) * sh[4];
    acc += (dot(p0,vec4(2.4238,-0.1356,-12.2724,-2.3191))+dot(p1,vec4(0.1043,0.1364,-0.1616,0.0326))+dot(p2,vec4(-0.7374,-0.4338,-0.0562,0.1677))+dot(p3,vec4(-2.2521,2.4406,-4.2993,-0.2445))+dot(p4,vec4(4.2835,0.0201,-0.0272,8.0026))+dot(p5,vec4(0.7729,-0.7649,-0.0635,19.4325))) * sh[5];
    acc += (dot(p0,vec4(-6.8443,-0.0054,28.7275,8.0284))+dot(p1,vec4(-0.1055,-0.0354,-0.0131,4.4765))+dot(p2,vec4(-0.3265,-5.6327,0.3126,-0.1876))+dot(p3,vec4(-0.1782,0.6088,6.8083,-0.0484))+dot(p4,vec4(-7.1861,0.7691,-0.1629,-16.3020))+dot(p5,vec4(-0.4886,0.5259,-0.0599,-26.7428))) * sh[6];
    acc += (dot(p0,vec4(1.6016,-0.2833,-6.6950,-1.6133))+dot(p1,vec4(0.5219,-2.3112,-0.9897,-3.1552))+dot(p2,vec4(0.2221,3.1089,-0.4779,0.8358))+dot(p3,vec4(-0.3751,0.5449,-0.9628,0.0012))+dot(p4,vec4(0.9489,0.1969,0.0056,13.2985))+dot(p5,vec4(0.2431,-0.2658,-0.0267,3.8972))) * sh[7];
    acc += (dot(p0,vec4(-1.3832,0.6573,9.1476,0.0692))+dot(p1,vec4(-0.5144,-0.1189,0.8166,7.9976))+dot(p2,vec4(-0.6754,-5.5238,0.3020,-0.4913))+dot(p3,vec4(4.7103,-5.7324,-4.8600,0.1079))+dot(p4,vec4(4.9504,0.6589,-1.3848,-48.9251))+dot(p5,vec4(-1.9530,2.1934,0.0238,17.9491))) * sh[8];
    return acc;
}

// Directly integrated physical reference for inner-fold green bounce & thin-leaf transmission
void evalReferenceTransport(
    vec3 P, vec3 Nf, float u, float v, float side, float midrib, float secVein, vec3 L,
    out float bounceRefl, out float bounceTrans, out float transDirect
) {
    bounceRefl = 0.0;
    bounceTrans = 0.0;

    vec3 Pgeo, Ngeo;
    float jacP;
    leafSurfaceFrame(u, v, Pgeo, Ngeo, jacP);
    vec3 Nout = (side > 0.0) ? Ngeo : -Ngeo;

    // Direct thin-leaf transmission through the hit sheet: offset cleanly past full local
    // blade + vein + midrib thickness along smooth Nout to avoid self-intersection inside veins!
    float backNoL = max(dot(-Nf, L), 0.0);
    float fullThick = 0.024 + 0.038 * midrib * mix(1.0, 0.30, u) + 0.014 * secVein;
    float visOpp = (backNoL > 0.001) ? softShadow(P - Nout * fullThick, L, 0.022, 1.55, 14.0) : 0.0;
    transDirect = backNoL * visOpp;

    // Concave adaxial inner fold radiosity integral over stratified 7x9 = 63 emitter patches
    // Evaluated against smooth geometric fold normal Ngeo so micro-areole bumps do not bias macro form factors
    if (side > 0.0) {
        const int NU = 7;
        const int NV = 9;
        const float du = 0.92 / float(NU);
        const float dv = 1.92 / float(NV);
        float sumF = 0.0;
        for (int iu = 0; iu < NU; iu++) {
            float uj = 0.04 + (float(iu) + 0.5) * du;
            for (int iv = 0; iv < NV; iv++) {
                float vj = -0.96 + (float(iv) + 0.5) * dv;
                vec3 Q, Nq;
                float jac;
                leafSurfaceFrame(uj, vj, Q, Nq, jac);
                vec3 D = Q - Pgeo;
                float d2 = dot(D, D);
                if (d2 < 0.0016) continue;
                float invD = inversesqrt(d2);
                vec3 w = D * invD;
                float cosI = max(dot(Ngeo, w), 0.0);
                float cosJ = max(dot(Nq, -w), 0.0);
                float Fij = (cosI * cosJ / (PI * (d2 + 0.0085))) * (jac * du * dv);
                if (Fij < 1e-4) continue;
                sumF += Fij;

                float nqL = dot(Nq, L);
                if (nqL > 0.0) {
                    float visQ = hardVisibility(Q + Nq * 0.028, L, 1.55);
                    bounceRefl += Fij * nqL * visQ;
                } else {
                    float visQb = hardVisibility(Q - Nq * 0.036, L, 1.55);
                    bounceTrans += Fij * (-nqL) * visQb;
                }
            }
        }
        // Approximate spatially-varying Neumann 2nd-bounce closure matching the baked reference
        float neumann = 1.0 + 0.39 * sumF;
        bounceRefl *= neumann;
        bounceTrans *= neumann;
    }
}

// -----------------------------------------------------------------------------
// Lighting & Orbit Configuration
// -----------------------------------------------------------------------------
vec3 orbitLampDir(float phi) {
    return normalize(vec3(
        sin(phi) * 0.92,
        0.52 * cos(phi) + 0.18,
        0.38 * cos(phi - 0.85)
    ));
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(.034,.047,.046);
    bgBot = vec3(.005,.009,.012);

    if (uLightMode == 1) {
        keyDir  = orbitLampDir(0.82);
        keyCol  = vec3(3.15);
        fillDir = normalize(vec3(-0.65, 0.55, 0.52));
        fillCol = vec3(0.38);
        bgTop   = vec3(.019);
        bgBot   = vec3(.008);
    } else if (uLightMode == 2) {
        // Bright grazing light across the rolled fold lip (phi = 1.85)
        keyDir  = orbitLampDir(1.85);
        keyCol  = vec3(4.25, 3.98, 3.35);
        fillDir = normalize(vec3(-0.55, 0.60, 0.58));
        fillCol = vec3(.58,.70,.74);
        bgTop   = vec3(0.080, 0.094, 0.088);
        bgBot   = vec3(0.025, 0.030, 0.027);
    } else if (uLightMode == 3) {
        // Dramatic backlit translucency (phi = PI)
        keyDir  = orbitLampDir(PI);
        keyCol  = vec3(5.05, 4.72, 3.72);
        fillDir = normalize(vec3(-0.42, 0.68, 0.60));
        fillCol = vec3(0.25, 0.31, 0.29);
        bgTop   = vec3(0.072, 0.086, 0.078);
        bgBot   = vec3(0.022, 0.027, 0.024);
    } else {
        // Hero seamless 3.0 s rotating lamp across the fold (hero pose at uTime = 1.2)
        float phase = fract((uTime - 1.2) / 3.0);
        float phi = phase * TAU + 0.71;
        keyDir  = (length(uLightDir) > 0.01) ? normalize(uLightDir) : orbitLampDir(phi);
        keyCol  = vec3(3.68, 3.50, 3.02);
        fillDir = normalize(vec3(-0.68, 0.50, 0.54));
        fillCol = vec3(.58,.70,.74);
    }
}

// -----------------------------------------------------------------------------
// Shading & Relightable Transport Evaluation
// -----------------------------------------------------------------------------
vec3 shadeLeaf(vec3 ro, vec3 rd, float t, float part, vec4 attr, float secVein, float pxScale) {
    vec3 P = ro + rd * t;
    // Keep normal tap radius strictly smaller than 0.22 * blade half-thickness to prevent edge bleed
    float eps = clamp(t * pxScale * 0.40, 0.00026, 0.00105);
    vec3 N = leafNormal(P, eps);
    vec3 V = -rd;
    vec3 Nf = faceforward(N, rd, N);

    float midrib = attr.x;
    float side = attr.y;
    float u = attr.z;
    float v = attr.w;
    float q = abs(v);
    float rimMask = smoothstep(0.82, 0.99, q);
    float veinMask = clamp(max(midrib, secVein * 0.65), 0.0, 1.0);

    // Anti-aliased Tier-3 polygonal areole tertiary venation & cellular cuticle micro-relief
    float detailFade = clamp(1.0 - pxScale * t * 75.0, 0.0, 1.0);
    vec2 leafUV = vec2(P.x-leafXMid(u), P.z);
    leafUV.x*=1.+.37*leafUV.x*leafUV.x;
    vec2 areoleUV = vec2(u*118.-abs(leafUV.x)*32.,leafUV.x*96.);
    areoleUV+=.61*vec2(fbm2(leafUV*54.),fbm2(leafUV*54.+38.));
    float a0 = areoleNet(areoleUV);
    float aX = areoleNet(areoleUV + vec2(0.06, 0.0));
    float aY = areoleNet(areoleUV + vec2(0.0, 0.06));
    float tertVein = (1.-smoothstep(.015,.11,a0)) * detailFade * (1.0 - veinMask * 0.75);
    float subCell  = (1.-smoothstep(.015,.09,areoleNet(areoleUV*2.1+3.7))) * detailFade * 0.45 * (1.0 - veinMask);


    float micro = (fbm2(leafUV * 22.0) - 0.5) * detailFade;
    float cutiVar = (fbm2(leafUV * 220.0) - 0.5) * detailFade;

    // Tangent frame for micro-relief & inward-rolled rim normal bevel
    vec3 upRef = (abs(Nf.y) < 0.92) ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 T = normalize(cross(upRef, Nf));
    vec3 B = cross(Nf, T);

    // Sculpted micro-normal perturbation along Tier-3 polygonal areoles + fine cuticle cells
    float dAx = ((1.-smoothstep(.01,.13,aX)) - (1.-smoothstep(.01,.13,a0)));
    float dAy = ((1.-smoothstep(.01,.13,aY)) - (1.-smoothstep(.01,.13,a0)));
    float nGradX = (vnoise(leafUV * 56.0 + vec2(0.03, 0.0)) - vnoise(leafUV * 56.0 - vec2(0.03, 0.0)));
    float nGradY = (vnoise(leafUV * 56.0 + vec2(0.0, 0.03)) - vnoise(leafUV * 56.0 - vec2(0.0, 0.03)));
    Nf = normalize(Nf + (T * (nGradX * 0.038 + dAx * 0.064) + B * (nGradY * 0.038 + dAy * 0.064)) * (detailFade * (1.0 - part)));

    vec2 pores=vec2(vnoise(leafUV*196.),vnoise(leafUV*196.+4.))-.5;
    Nf=normalize(Nf+(T*pores.x+B*pores.y)*.165*detailFade*(1.-part));
    // Smooth involute rolled-margin normal bevel: curls the rim normal subtly inward over the lip
    // so grazing light catches a crisp botanical rim specular highlight
    if (part < 0.5 && rimMask > 0.001) {
        float sgnV = (v >= 0.0) ? 1.0 : -1.0;
        vec3 rimTilt = normalize(vec3(-sgnV * 0.78, 0.62, 0.0));
        float rollAmt = rimMask * rimMask * 0.34 * leafFoldScale();
        Nf = normalize(mix(Nf, (side > 0.0) ? rimTilt : -rimTilt, rollAmt));
    }

    vec3 keyDir, keyCol, fillDir, fillCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, bgTop, bgBot);

    // Tissue age, edge desiccation and small pigment losses
    float mottling=fbm2(leafUV*6.+micro*.28);
    float age=smoothstep(.43,.92,mottling+.24*q*q+.15*u+.28*micro);
    float freckles=smoothstep(.797,.947,fbm2(leafUV*73.)+.1*age+.16*cutiVar+.055*q*q);
    float dry=smoothstep(.89,1.085,q+.22*(mottling-.5)+.14*micro+.065*cutiVar);
    float density=clamp(.68+micro*.52+cutiVar*.39+.24*mottling-.26*age,.32,1.);
    vec3 albedo=mix(vec3(.016,.102,.027),vec3(.125,.264,.024),age);
    if(side<0.) albedo=albedo*1.15+vec3(.021,.035,.025);
    albedo*=density;
    // Minor branches leave their parent obliquely and thin into the reticulum.
    float x=abs(P.x-leafXMid(u));
    float branch=u*10.1+.19*sin(6.*u)+.09*sin(17.*u+sign(v))
            -sign(v)*.19-x*(2.1+1.7*u)-3.65*x*x+.026*sin(31.*x+18.*u)*sin(25.*x);
    float interval=fract(branch+.5);
    float fork=abs(fract(16.*x+interval*1.95+.13*sin(56.*x+12.*u)+.16*micro)-.5);
    float minor=exp(-fork*fork*780.)*(1.-smoothstep(.04,.64,interval))*smoothstep(.028,.115,x);
    float vnMix=clamp(midrib*.95+minor*.36+secVein*.8+tertVein*.19+subCell*.14,0.,1.);
    albedo=mix(albedo,vec3(.30,.39,.081)*density,vnMix);
    albedo=mix(albedo,vec3(.32,.167,.021),dry*.86);
    albedo=mix(albedo,vec3(.066,.022,.006),freckles*.88);
    if(part>.5)albedo=mix(vec3(.27,.36,.07),vec3(.16,.059,.019),smoothstep(.8,1.15,-P.z));
    // Glossy waxy interveinal cuticle vs slightly satin veins, plus crisp specular along rolled rim
    float rough = (side > 0.0)
        ? mix(mix(0.36, 0.47, veinMask), 0.29, rimMask * 0.58) + cutiVar * 0.025
        : mix(0.56, 0.66, veinMask);
    if (part > 0.5) rough = 0.48;
    float F0 = (side > 0.0) ? mix(0.044, 0.058, rimMask * 0.5) : 0.025;

    // 3-tier optical vein thickness & Beer-Lambert thin-leaf transmittance (strictly rho + tau < 1)
    float veinOptical = clamp(midrib * 1.15 + secVein * 0.65 + minor*.21+tertVein * 0.18 + rimMask * 0.28, 0.0, 1.35);
    vec3 tau = mix(vec3(.086,.31,.013),vec3(.32,.39,.017),age)*density*(1.-.84*freckles)*(1.-dry*.68) * exp(-veinOptical * vec3(1.75, 1.35, 2.40));
    if (part > 0.5) tau *= 0.05;

    // Direct self-shadowed illumination (GGX specular + energy-conserving Lambertian diffuse)
    float sh = softShadow(P + Nf * 0.013, keyDir, 0.018, 1.75, 16.0);
    float NoL = max(dot(Nf, keyDir), 0.0);
    float NoV = max(dot(Nf, V), 1e-4);
    vec3 H = (keyDir+V)/max(length(keyDir+V),1.e-6);
    float NoH = max(dot(Nf, H), 0.0);
    float VoH = max(dot(V, H), 0.0);

    float a2 = rough * rough;
    a2 = a2 * a2;
    float denom = NoH * NoH * (a2 - 1.0) + 1.0;
    float D = a2 / (PI * denom * denom + 1e-5);
    float F = F0 + (1.0 - F0) * pow(max(1.0 - VoH, 0.0), 5.0);
    float kG = (rough + 1.0);
    kG = kG * kG * 0.125;
    float G = (NoV / (NoV * (1.0 - kG) + kG)) * (NoL / (NoL * (1.0 - kG) + kG));

    vec3 spec = vec3(D * F * G / (4.0 * NoV * NoL + 1e-4)) * NoL * keyCol * sh;
    vec3 diff = (albedo / PI) * (1.0 - F) * NoL * keyCol * sh;

    // Subtle studio rim / waxy cuticle sheen (catches the rolled leaf rim cleanly)
    vec3 R = reflect(-V, Nf);
    float skyF = F0 + (1.0 - F0) * pow(max(1.0 - NoV, 0.0), 5.0);
    vec3 envSpec = mix(vec3(0.022, 0.030, 0.026), vec3(0.28, 0.32, 0.28), smoothstep(-0.1, 0.65, R.y))
                 * skyF * ((side > 0.0) ? mix(0.68, 1.05, rimMask) : 0.22);

    // Restrained studio ambient so deep fold shadow reads dramatically in direct-only mode
    float creaseOpen = smoothstep(0.0, 0.80, q) * 0.62 + 0.38;
    float ao = (side > 0.0) ? mix(0.24, 1.0, creaseOpen) : 0.90;
    vec3 fill = (albedo / PI) * max(dot(Nf, fillDir), 0.0) * fillCol * ao;
    vec3 amb  = albedo * mix(vec3(0.018, 0.024, 0.020), vec3(0.054, 0.064, 0.056), Nf.y * 0.5 + 0.5) * ao;

    vec3 directTotal = amb + fill + diff + spec + envSpec;

    // Indirect chlorophyll-green crease bounce + thin-leaf front/back transmission
    float bounceRefl = 0.0;
    float bounceTrans = 0.0;
    float transDirect = 0.0;

    if (uTransportMode == 3) {
        // Mode 3: Directly integrated physical reference
        evalReferenceTransport(P, Nf, u, v, side, midrib, secVein, keyDir, bounceRefl, bounceTrans, transDirect);
    } else if (uTransportMode != 1) {
        // Modes 0 & 2: Relightable SH-2 transfer reconstruction (front/back separated;
        // grazing-safe band-2 smoothing is baked directly into BounceRefl/BounceTrans weights
        // so VisBack/VisFront stay unattenuated and exact!)
        float shL[9];
        evalSH2Basis(keyDir, shL);

        vec4 p0, p1, p2, p3, p4, p5;
        buildPolyBasis24(u, v, p0, p1, p2, p3, p4, p5);

        float foldCoupling = leafFoldScale() * leafFoldScale();
        float backNoL = max(dot(-Nf, keyDir), 0.0);
        if (side > 0.0 && part < 0.5) {
            bounceRefl  = max(evalSH2_BounceRefl(p0, p1, p2, p3, p4, p5, shL), 0.0) * foldCoupling;
            bounceTrans = max(evalSH2_BounceTrans(p0, p1, p2, p3, p4, p5, shL), 0.0) * foldCoupling;
            float visB = clamp(evalSH2_VisBack(p0, p1, p2, p3, p4, p5, shL), 0.0, 1.0);
            transDirect = mix(visB, 1.0, clamp(uOpen, 0.0, 1.0)) * backNoL;
        } else if (part < 0.5) {
            float visF = clamp(evalSH2_VisFront(p0, p1, p2, p3, p4, p5, shL), 0.0, 1.0);
            transDirect = mix(visF, 1.0, clamp(uOpen, 0.0, 1.0)) * backNoL;
        }
    }

    // Chlorophyll-green crease interreflection: rich emerald G^2 enrichment deepest inside the fold valley
    float valleyBoost = 1.0 + 0.36 * exp(-(v * v) * 6.5);
    vec3 srcReflSpec  = vec3(0.072, 0.440, 0.036);
    vec3 srcTransSpec = vec3(0.155, 0.465, 0.040);
    vec3 bounceCol = (albedo / PI) * (bounceRefl * srcReflSpec + bounceTrans * srcTransSpec) * keyCol * (1.78 * valleyBoost);

    // Thin-leaf forward-biased Beer-Lambert transmission (vivid yellow-green glow with crisp silhouetted veins)
    float forwardPhase = 0.56 + 0.64 * pow(max(dot(V, -keyDir), 0.0), 2.5);
    vec3 transCol = (tau / PI) * transDirect * keyCol * forwardPhase * 0.96;

    vec3 indirectTotal = bounceCol + transCol;

    vec3 col;
    if (uTransportMode == 1) {
        col = directTotal;
    } else if (uTransportMode == 2) {
        vec3 anchor = albedo * (0.015 + 0.022 * pow(max(1.0 - NoV, 0.0), 2.5));
        col = anchor + indirectTotal * 1.75;
    } else {
        col = directTotal + indirectTotal;
    }

    if (uLightMode == 1) {
        // Strict neutral grayscale (R == G == B) showing sculpted veins, rolled rim & self-shadowing
        float clayDiff = (0.34 / PI) * NoL * keyCol.r * sh;
        float clayFill = (0.34 / PI) * max(dot(Nf, fillDir), 0.0) * fillCol.r * ao;
        float claySpec = (D * F * G / (4.0 * NoV * NoL + 1e-4)) * NoL * keyCol.r * sh * 0.38;
        float clayBounce = (0.34 / PI) * (bounceRefl * 0.36 + bounceTrans * 0.20) * keyCol.r * 2.3;
        float clayAmb  = 0.036 * (0.55 + 0.45 * Nf.y) * ao;
        float lum = clayAmb + clayFill + clayDiff + claySpec + clayBounce;
        return vec3(lum*(.87+.24*vnMix+.19*density-.23*freckles));
    }

    return col;
}

// -----------------------------------------------------------------------------
// Main Raymarch & Display
// -----------------------------------------------------------------------------
vec3 sampleLeaf(vec2 offset) {
    vec2 res = (uResolution.x > 1.0 && uResolution.y > 1.0) ? uResolution : vec2(1200.0, 900.0);
    vec2 uv = (gl_FragCoord.xy + offset - 0.5 * res) / res.y;

    // Matched deterministic framing: Hero 3/4 oblique view + ~2.5x Macro crease close-up
    vec3 camPos = (uCamMode == 1) ? vec3(-.27, 1.17, .64) : vec3(-.74, 2.95, 1.43);
    vec3 camTar = (uCamMode == 1) ? vec3( 0.04, 0.135, 0.15) : vec3( 0.00, .156, -.068);
    float fov   = (uCamMode == 1) ? 26.0 : 30.0;

    if (length(uCamPos) > 0.01) {
        camPos = uCamPos;
        camTar = uCamTarget;
    }

    vec3 ww = length(camTar-camPos)>.0001 ? normalize(camTar-camPos) : vec3(0.,-1.,0.);
    vec3 up = (abs(ww.y) > 0.98) ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
    vec3 uu = normalize(cross(ww, up));
    vec3 vv = cross(uu, ww);
    float fl = 0.5 / tan(radians(fov) * 0.5);
    if(length(uCamPos)<=.01){float a=-.66; uv=mat2(cos(a),sin(a),-sin(a),cos(a))*uv;}
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fl);
    float pxScale = 1.0 / (res.y * fl);

    vec3 keyDir, keyCol, fillDir, fillCol, bgTop, bgBot;
    getLighting(keyDir, keyCol, fillDir, fillCol, bgTop, bgBot);
    float bgGrad = smoothstep(-0.55, 0.55, uv.y);
    vec3 col=mix(bgBot,bgTop,bgGrad)*(.66+.64*fbm2(uv*3.5)-.47*dot(uv,uv));
    col+=vec3(.021,.026,.017)*exp(-5.*dot(uv+.26,uv+.26));

    // Tight AABB pre-intersection rejects background rays in O(1)
    vec2 box = boxIntersect(camPos, rd, vec3(-0.64, -0.27, -1.24), vec3(0.64, 0.98, 0.88));
    if (box.y > max(box.x, 0.0)) {
        float t = max(box.x, 0.001);
        float tMax = box.y;
        float prevT = t;
        float d = 1e5;
        bool found = false;

        // Safe conservative stepping: minStep (0.00010) < 0.5 * hitEps (0.00023)
        for (int i = 0; i < 340; i++) {
            d = leafDistOnly(camPos + rd * t);
            if (d < 0.00023) { found = true; break; }
            prevT = t;
            t += clamp(d * 0.50, 0.00010, 0.042);
            if (t > tMax) break;
        }
        if (found) {
            if (d < 0.0) {
                float lo = prevT, hi = t;
                for (int j = 0; j < 6; j++) {
                    float mid = 0.5 * (lo + hi);
                    if (leafDistOnly(camPos + rd * mid) < 0.0) hi = mid; else lo = mid;
                }
                t = 0.5 * (lo + hi);
            }
            vec4 attr;
            float secVein;
            vec2 hit = leafSDF(camPos + rd * t, attr, secVein);
            col = shadeLeaf(camPos, rd, t, hit.y, attr, secVein, pxScale);
        }
    }

    col = aces(max(col, 0.0));
    col = pow(max(col, 0.0), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }
    return clamp(col,0.,1.);
}
void main(){
    fragColor=vec4(.5*(sampleLeaf(vec2(.24,.19))+sampleLeaf(vec2(-.24,-.19))),1.);
}
