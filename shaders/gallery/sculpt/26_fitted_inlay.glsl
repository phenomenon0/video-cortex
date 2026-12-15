#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
// Shared constants, hashes, noise, Voronoi, and signed distance functions.
// Every lib/NN_*.glsl file depends on this one and on nothing else unless it
// says so in its header.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
vec2  hash22(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3  hash32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec3  hash33(vec3 q) { q = fract(q * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yxx) * q.zyx); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; } return s; }
float fbm(vec3 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec3(3.1, 1.7, 5.3); a *= .5; } return s; }

mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Box and capped cylinder formulas by Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
float sdBox(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float sdCylinder(vec3 p, float r, float h) { vec2 d = vec2(length(p.xz) - r, abs(p.y) - h); return min(max(d.x, d.y), 0.) + length(max(d, 0.)); }

// 2D Voronoi with exact border distance. Returns (distance to cell border, F1, cell id).
vec3 voronoi2(vec2 x, float jitter) {
    vec2 n = floor(x), f = x - n, mg = vec2(0), mr = vec2(0);
    float md = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0) continue;
        vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        vec2 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec2 c0 = mg + .5 - f;
    for (int j = -2; j <= 2; j++) {
        float dy = max(abs(c0.y + float(j)) - hj, 0.), dy2 = dy * dy;
        if (dy2 >= t2) continue;
        for (int i = -2; i <= 2; i++) {
            if (abs(i) <= 1 && abs(j) <= 1) continue;
            float dx = max(abs(c0.x + float(i)) - hj, 0.);
            if (dx * dx + dy2 >= t2) continue;
            vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
            }
        }
    }
    return vec3(me, rmr, hash12(n + mg));
}

// 3D Voronoi with exact border distance. Returns (distance to cell wall, F1, cell id).
vec3 voronoi3(vec3 x, float jitter) {
    vec3 n = floor(x), f = x - n, mg = vec3(0), mr = vec3(0);
    float md = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec3 g = vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0 && k == 0) continue;
        vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        vec3 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec3 c0 = mg + .5 - f;
    for (int k = -2; k <= 2; k++) {
        float dz = max(abs(c0.z + float(k)) - hj, 0.), dz2 = dz * dz;
        if (dz2 >= t2) continue;
        for (int j = -2; j <= 2; j++) {
            float dy = max(abs(c0.y + float(j)) - hj, 0.), dyz2 = dz2 + dy * dy;
            if (dyz2 >= t2) continue;
            for (int i = -2; i <= 2; i++) {
                if (abs(i) <= 1 && abs(j) <= 1 && abs(k) <= 1) continue;
                float dx = max(abs(c0.x + float(i)) - hj, 0.);
                if (dx * dx + dyz2 >= t2) continue;
                vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
                vec3 dr = r - mr;
                float dr2 = dot(dr, dr);
                if (dr2 > 1e-5) {
                    float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                    if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
                }
            }
        }
    }
    return vec3(me, rmr, hash13(n + mg));
}

// ------------------------------------------------------------------ shaping
float sat(float x) { return clamp(x, 0., 1.); }
float linstep(float a, float b, float x) { return clamp((x - a) / (b - a), 0., 1.); }
float fallstep(float lo, float hi, float x) { return 1. - smoothstep(lo, hi, x); }      // 1 below lo, 0 above hi
float bias(float x, float b) { return x / ((1. / b - 2.) * (1. - x) + 1.); }             // Schlick; b = .5 is identity
float gain(float x, float g) { return x < .5 ? .5 * bias(2. * x, g) : 1. - .5 * bias(2. - 2. * x, g); }

// ------------------------------------------------------------------ noise with analytic gradient
// Quintic value noise. Each sample returns the value followed by its spatial derivatives.
vec3 noisePlaneSample(vec4 corners, vec2 weight, vec2 slope) {
    // Corners run left-to-right in the lower row, then left-to-right in the upper row.
    vec2 rows = mix(corners.xz, corners.yw, weight.x);
    float value = mix(rows.x, rows.y, weight.y);
    vec2 rowDifferences = corners.yw - corners.xz;
    float dx = mix(rowDifferences.x, rowDifferences.y, weight.y) * slope.x;
    return vec3(value, dx, (rows.y - rows.x) * slope.y);
}

vec3 noised(vec2 p) {
    vec2 base = floor(p);
    vec2 t = p - base;
    vec2 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec2 bell = t * (1. - t);
    vec4 samples = vec4(hash12(base), hash12(base + vec2(1, 0)),
                        hash12(base + vec2(0, 1)), hash12(base + vec2(1, 1)));
    return noisePlaneSample(samples, weight, 30. * bell * bell);
}

vec4 noised(vec3 p) {
    vec3 base = floor(p);
    vec3 t = p - base;
    vec3 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec3 bell = t * (1. - t);
    vec3 slope = 30. * bell * bell;
    vec4 bottom = vec4(hash13(base), hash13(base + vec3(1, 0, 0)),
                       hash13(base + vec3(0, 1, 0)), hash13(base + vec3(1, 1, 0)));
    vec4 top = vec4(hash13(base + vec3(0, 0, 1)), hash13(base + vec3(1, 0, 1)),
                    hash13(base + vec3(0, 1, 1)), hash13(base + vec3(1, 1, 1)));
    vec3 lower = noisePlaneSample(bottom, weight.xy, slope.xy);
    vec3 upper = noisePlaneSample(top, weight.xy, slope.xy);
    return vec4(mix(lower, upper, weight.z), (upper.x - lower.x) * slope.z);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-26-fitted-inlay
// 26 · Inlay — two independently queryable solids from one closed outline.
// z is signed distance above a selected face, outline < 0 in the design.
// bedDepth locates the seat; top is the insert height relative to the
// uncut face (negative/recessed, zero/flush, positive/proud). clearance
// is the PER-SIDE fit allowance. Positive islands in the design are holes.
// For an assembly use d and material (0 host, 1 insert). For an exploded
// view or separate fabrication evaluate host and insert independently.
// Seat strictly within the stock and restrict the chart to the working face.
struct FittedInlay {
    float d;
    float host;
    float insert;
    int material;
};
FittedInlay fittedInlay(float stock, float outline, float z, float bedDepth, float top,
                        float clearance) {
    if (bedDepth <= 0.) return FittedInlay(stock, stock, 1e20, 0);
    float cavity = max(outline, -z - bedDepth);
    float host = max(stock, -cavity);
    if (top <= -bedDepth) return FittedInlay(host, host, 1e20, 0);
    float side = outline + max(clearance, 0.);
    float insert = max(side, max(z - top, -z - bedDepth));
    // The shared bottom (and zero-clearance side) is an internal interface.
    // Construct the exterior by trimming stock only in the actual void,
    // then union the protruding portion. min(host,insert) alone leaves a
    // spurious zero sheet where both solids meet.
    float voidField = max(cavity, min(top - z, -side));
    if (clearance <= 0.) voidField = max(cavity, top - z);
    float exterior = min(max(stock, -voidField), insert);
    int material = (side <= 0. && z >= -bedDepth && z <= max(0., top) + 1e-5) ? 1 : 0;
    if (insert < host) material = 1;
    return FittedInlay(exterior, host, insert, material);
}
uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
out vec4 fragColor;
uniform float uTime;
uniform int uLightMode,uCamMode;
float lift,phase;
float panel(vec2 p,vec2 b,float r){
    vec2 q=abs(p)-b+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
// Signed distance to the finite flank, including both end caps.
float diamond(vec2 p,vec2 b){
    vec2 q=abs(p)-vec2(b.x,0.),v=vec2(-b.x,b.y);
    return length(q-v*sat(dot(q,v)/dot(v,v)))*sign(dot(q,b.yx));
}
vec2 fold(vec2 p){
    p=abs(p);
    if(p.y>p.x)p=p.yx;
    return p.y>.41421356*p.x ? rot2(-PI*.25)*p:p;
}
float lancet(vec2 p){
    vec2 q=fold(p)-vec2(.40,0.);
    return max(diamond(q,vec2(.246,.104)),-diamond(q,vec2(.115,.049)));
}
float trim(vec2 p){
    float r=length(p);
    vec2 s=fold(p);
    vec2 q=rot2(-PI*.125)*vec2(s.x,abs(s.y));
    float d=diamond(q-vec2(.414,0),vec2(.172,.035));
    d=min(d,min(abs(r-.686)-.012,abs(r-.101)-.018));
    vec2 c=abs(p)-vec2(.959,.546);
    d=min(d,min(length(c)-.027,abs(diamond(c,vec2(.118,.115)))-.007));
    return min(d,abs(panel(p,vec2(1.163,.744),.142))-.014);
}
float blank(vec3 p){
    float rim=panel(p.xz,vec2(1.30,.88),.112);
    float d=panel(vec2(rim,abs(p.y)-.213)+vec2(.5),vec2(.5),.043);
    // Routed bead around the foot.
    return max(d,.017-length(vec2(rim, p.y+.129)));
}
const float bed=.059, top=.005, gap=.002;
float metalPart(float d,float z){
    vec2 a=vec2(d+gap,max(z-top,-bed-z))+.0026;
    return length(max(a,0.))+min(max(a.x,a.y),0.)-.0026;
}
vec2 scene(vec3 p){
    float stock=blank(p),z=p.y-.213;
    float a=lancet(p.xz), f=trim(p.xz);
    FittedInlay fit=fittedInlay(stock,min(a,f),z,bed,top,gap);
    float ins=min(metalPart(a,z-lift),metalPart(f,z));
    vec2 hit=ins<fit.host?vec2(ins,1.):vec2(fit.host,0.);
    if(uView==2)hit.x=max(hit.x,-p.z);
    return hit;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00018,0);
    vec3 g=vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x);
    return g*inversesqrt(max(1e-14,dot(g,g)));
}
float shadow(vec3 p,vec3 l){
    float t=.003,s=1.;
    for(int i=0;i<54;i++){
        float h=scene(p+t*l).x;
        s=min(s,4.5*h/t);
        if(h<.00012 || t>3. || p.y+t*l.y>.22+lift)break;
        t+=max(.001,h*.87);
    }
    return smoothstep(.0,1.,s);
}
float sq(float x){return x*x;}
vec3 walnut(vec3 p,inout vec3 n){
    float sweep=.10*sin(3.1*p.x+.7*p.z)+.14*(vnoise(p*vec3(1.3,2.,2.7))-.5);
    vec2 yz=vec2(p.y+1.05+.037*sweep,p.z+.16+sweep);
    float r=length(yz)+.022*vnoise(p*vec3(2.,5.,6.))+.003*vnoise(p*vec3(7.,15.,30.));
    float layer=r*31.+.68*vnoise(vec2(r*12.,.2*p.x));
    float edge=pow(.5+.5*cos(TAU*layer),5.);
    vec3 fiber=vec3(p.x,yz.x,yz.y+.12*p.y);
    float streak=vnoise(fiber*vec3(3.,86.,145.));
    vec4 pores=noised(fiber*vec3(56.,345.,435.));
    float pit=smoothstep(.63,.91,pores.x)*(.48+.52*edge);
    float tone=.34*streak+.42*vnoise(vec2(layer*1.3,p.x*.7))+.24*fbm(p*3.)-.16*edge-.23*pit+.14*(vnoise(fiber*vec3(15.,280.,385.))-.5);
    n=normalize(n+vec3(.002,.016,.021)*pores.yzw+vec3(0.,.013,.019)*(streak-.5));
    return mix(vec3(.023,.006,.003),vec3(.265,.091,.035),sat(tone))*(.85+.15*n.y*n.y);
}
vec3 shade(vec3 p,vec3 v,bool floorHit,float metal){
    vec3 g=floorHit?vec3(0,1,0):normalAt(p),n=g;
    float angle=uLightAzimuth+.44*sin(phase);
    vec3 l=normalize(vec3(-.64,1.,-.48));
    if(uLightMode==2)l=normalize(vec3(-1.,.22,.18));
    if(uLightMode==3)l=normalize(vec3(.28,.57,-1.));
    l.xz=rot2(angle)*l.xz;
    float vis=shadow(p+.0008*g,l);
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.006*float(i*i);
        ao-=.17*sat(1.-scene(p+g*t).x/t);
    }
    if(floorHit){
        float d=max(panel(p.xz,vec2(1.30,.88),.112),0.);
        float tooth=vnoise(p.xz*380.);
        return vec3(.037,.052,.062)*(.55+.65*fbm(p.xz*4.)+.31*tooth)*(.36+vis)*(.26+.74*smoothstep(0.,.42,d));
    }
    vec3 color;
    float finish=1.;
    if(metal>.5){
        vec2 q=fold(p.xz);
        float side=lancet(p.xz);
        bool blade=side<.001;
        vec2 b=blade?q:vec2(length(p.xz),p.x);
        float grind=vnoise(b*vec2(16.,410.));
        grind=mix(grind,vnoise(vec2(370.*length(p.xz),9.*p.x)),blade?0.:.85);
        float fleck=vnoise(p.xz*295.);
        float line=blade?exp(-sq((side+.016)/.002)):0.;
        finish=(.57+.44*grind+.26*fleck-.64*line);
        vec2 radial=p.xz/max(length(p.xz),.001);
        vec2 tang=vec2(-radial.y,radial.x);
        n=normalize(n+vec3(tang.x,0,tang.y)*(.075*(grind-.5)+.026*(fleck-.5)));
        color=vec3(.91,.483,.122);
    }else color=walnut(p,n);
    vec3 ray=reflect(-v,n);
    vec3 card=ray+.48*p;
    card.xz=rot2(-angle)*card.xz;
    float soft=exp(-sq((card.x+.54+.35*card.z)/(.29-.10*metal)));
    float strip=exp(-sq((card.x-.39+.42*card.z)/(.22-.12*metal)));
    vec3 room=vec3(.085,.101,.125)*(.7+.45*ray.y)+
        (vec3(2.15,1.97,1.74)*soft+vec3(1.45,1.64,1.9)*strip)*smoothstep(.12,.6,ray.y)
        +vec3(.92,.56,.33)*exp(-sq((ray.y-.13)/.19));
    float fres=pow(1.-sat(dot(n,v)),5.);
    vec3 spec=mix(mix(vec3(.022),color,metal),vec3(1),fres);
    vec3 diffuse=color*(.21+.16*n.y+.96*vis*sat(dot(n,l)))*(1.-.90*metal);
    if(uView==2 && abs(p.z)<.0005) diffuse+=color*.52;
    return (diffuse+room*spec*finish*(.45+.55*vis)*(.54+.46*metal))*ao;
}
vec3 draw(vec2 xy){
    vec2 uv=(2.*xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.79,3.68,3.12),target=vec3(-.045,-.032,0);
    float lens=.268;
    if(uView==1)eye=vec3(1.2,1.42,4.84);
    if(uView==2)eye=vec3(1.35,1.55,-4.72);
    if(uView==3||uCamMode==1){target=vec3(.24,.22,.18);lens=.097;}
    vec3 f=normalize(target-eye),r=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f+lens*(uv.x*r+uv.y*cross(r,f)));
    float end=(-.213-eye.y)/min(ray.y,-.0001);
    float t=(.219+lift-eye.y)/min(ray.y,-.0001);
    vec2 hit=vec2(1.);
    for(int i=0;i<180;i++){
        if(t>end)break;
        hit=scene(eye+ray*t);
        if(hit.x<.000075)break;
        t+=hit.x*.92;
    }
    bool ground=t>end||hit.x>=.000075;
    vec3 p=eye+ray*(ground?end:t);
    return shade(p,-ray,ground,hit.y)/(1.+.13*dot(uv,uv));
}
void main(){
    phase=TAU*fract(uTime/3.);
    lift=.194*smoothstep(-.61,1.,cos(phase));
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=rot2(float(i)*PI*.5)*vec2(.125,.375);
        c+=.25*draw(gl_FragCoord.xy+offset);
    }
    // ACES approximation by Krzysztof Narkowicz.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
