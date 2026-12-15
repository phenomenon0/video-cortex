#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI     = 3.14159265359;
const float TAU    = 6.28318530718;
const float INV_PI = 0.31830988618;

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities (Hoskins hash-without-sine)
// -----------------------------------------------------------------------------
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

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    const mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 5; i++) {
        v += a * noise2(p);
        p = rot * p * 2.04 + vec2(11.7, 6.3);
        a *= 0.5;
    }
    return v;
}

// Micro-crystalline cleavage grain cell IDs (flat-faceted metallic grains, never pointy cones)
vec3 crystalCell(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    float d1 = 8.0;
    vec2 winCell = vec2(0.0);
    for (int gy = -1; gy <= 1; gy++) {
        for (int gx = -1; gx <= 1; gx++) {
            vec2 g = vec2(float(gx), float(gy));
            vec2 cell = i + g;
            vec2 rnd = hash22(cell + vec2(4.1, 9.7));
            vec2 r = g + 0.14 + 0.72 * rnd - f;
            float d = dot(r, r);
            if (d < d1) {
                d1 = d;
                winCell = cell;
            }
        }
    }
    vec2 orient = hash22(winCell + vec2(19.3, 3.1)) - 0.5;
    float id = hash12(winCell + vec2(7.7, 23.4));
    return vec3(orient, id);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float getPhase() {
    return fract(uTime / 3.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Operations (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdCylinder(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

// -----------------------------------------------------------------------------

// Fatigue fracture beach marks. Original study and attributions:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-13-fatigue-fracture-beach-marks
// ACES fit by Krzysztof Narkowicz.
const float SHAFT_R=.46, FLANGE_R=.755, FLANGE_H=.116;
const vec2 axis=vec2(-.64,.76837491);
const vec2 side=vec2(-.76837491,-.64);
vec3 toLocal(vec3 p){return p;}
float sq(float x){return x*x;}

// Growth measured from the tangent of the root radius at the keyseat.
// Separate the coarse tear profile from the submillimetric surface finish.
vec4 front(vec2 p){
    vec2 d=p-(.346*axis+.058*side);
    float x=-dot(d,axis), y=dot(d,side);
    float f=length(vec2(x,y*mix(.96,.55,smoothstep(.0,.65,x))));
    f+=.039*(fbm2(p*6.)-.5)*smoothstep(.0,.13,f);
    float limit=.566-.06*clamp(uOpen,0.,1.)+.048*(fbm2(p*12.+17.)-.5)+.06*y;
    float torn=smoothstep(-.013,.016,f-limit);
    float lip=smoothstep(.409,.46,length(p))*torn;
    return vec4(f,torn,lip,atan(y,max(.0001,x)));
}
float relief(vec2 p){
    vec4 a=front(p);
    float tear=.006+.031*(fbm2(p*13.)-.5)+.008*(noise2(p*56.)-.5);
    return -.026*sq(a.x-.32)+tear*a.y+.026*a.z;
}
float fracturePlaneY(vec2 p){return .637-.18*p.y+.054*p.x;}
// Material IDs: 1 = bolted mounting flange, 2 = machined shaft exterior, 3 = fatigue fracture face
vec2 mapHeroMat(vec3 pWorld) {
    vec3 p = toLocal(pWorld);

    // 1. Machined Circular Mounting Flange at Base (y = 0.0 .. FLANGE_H)
    vec3 pFlange = p - vec3(0.0, FLANGE_H * 0.5, 0.0);
    float dFlange = sdCylinder(pFlange, FLANGE_R - 0.016, FLANGE_H * 0.5 - 0.016) - 0.016;
    vec2 qBolt = abs(rot2(-.25)*p.xz);
    vec2 boltCenter = vec2(0.446, 0.446);
    float dHoleR = length(qBolt - boltCenter);
    float dBoltCyl = dHoleR - 0.058;
    float dBoltSink = (dHoleR - (0.080 - (FLANGE_H - p.y))) * 0.70710678;
    float dBolts = max(min(dBoltCyl, dBoltSink), -p.y - 0.02);
    dFlange = smax(dFlange, -dBolts, 0.004);
    dFlange = max(dFlange, -p.y);

    // 2. Stepped Shaft Collar & Main Cylindrical Alloy-Steel Drive Shaft
    vec3 pCollar = p - vec3(0.0, 0.165, 0.0);
    float dCollar = sdCylinder(pCollar, SHAFT_R + 0.035, 0.062) - 0.012;

    vec3 pShaft = p - vec3(0.0, 0.54, 0.0);
    float dShaft = sdCylinder(pShaft, SHAFT_R, 0.54);

    float dBody = smin(dFlange, dCollar, 0.016);
    dBody = smin(dBody, dShaft, 0.024);

    // 3. Machined Axial Keyway Slot (bounded strictly above collar at y >= 0.25)
    vec2 keyDir = axis;
    vec2 keyPerp = vec2(-keyDir.y, keyDir.x);
    vec3 pKey = vec3(
        dot(p.xz, keyDir) - (SHAFT_R - 0.034),
        p.y - 0.62,
        dot(p.xz, keyPerp)
    );
    // Round end milled slot, 0.009 root fillet.
    float slot=length(vec2(min(p.y-.332,0.),pKey.z))-.058;
    vec2 ends=vec2(abs(pKey.x)-.071,slot);
    float dKeyway=length(max(ends,0.))+min(max(ends.x,ends.y),0.)-.009;
    dBody = smax(dBody, -dKeyway, 0.005);

    // 4. Angled Fatigue Fracture Surface slicing across the top of the shaft
    float baseY = fracturePlaneY(p.xz);
    float fractDisp = 0.0;
    if (abs(p.y - baseY) < 0.11 && length(p.xz) < SHAFT_R + 0.07) {
        fractDisp = relief(p.xz);
    }
    float dFract = (p.y - (baseY + fractDisp)) * 0.946;

    float dHero = smax(dBody, dFract, 0.0032);
    dHero = max(dHero, -p.y);

    float matId = 2.0;
    if (dFract > dBody - 0.003 && p.y > 0.25) {
        matId = 3.0;
    } else if (p.y < FLANGE_H + 0.022 && length(p.xz) > SHAFT_R + 0.03) {
        matId = 1.0;
    }

    return vec2(dHero, matId);
}

float mapHero(vec3 p) {
    return mapHeroMat(p).x;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// Unit-sign tetrahedral normal (Prompt Rule H.2)
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00055;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * e) +
        k.yyx * mapHero(p + k.yyx * e) +
        k.yxy * mapHero(p + k.yxy * e) +
        k.xxx * mapHero(p + k.xxx * e)
    );
}

// Hero-only soft shadow (Prompt Rule H.4)
float softShadowHero(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        if (res < 0.002 || t > tMax) break;
        t += max(h, 0.015);
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.010 + 0.042 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.2 * occ, 0.10, 1.0);
}

// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------

float oxide;
float skin(vec2 p){
    vec4 a=front(p);
    float r=a.x+.0018*(noise2(p*99.)-.5);
    float w=34.*pow(max(.0001,r),.79);
    float age=noise2(vec2(w,3.95+.38*fbm2(p*8.)));
    float arrest=noise2(vec2(3.3*w,2.6+p.x*1.4));
    float lines=noise2(vec2(12.*w,p.y*8.));
    float ledge=smoothstep(.24,.83,age+.31*(arrest-.5));
    float fan=smoothstep(.025,.08,r)*(1.-smoothstep(.15,.41,r))*(1.-smoothstep(.8,1.55,abs(a.w)));
    float ratchet=noise2(vec2(a.w*3.9+.68*fbm2(p*21.),6.*r));
    oxide=clamp(.49*ledge+.41*arrest+.21*lines+.35*(fbm2(p*14.)-.5)+.33*(1.-smoothstep(.0,.22,r))-.13,.0,1.);
    return .0031*ledge+.0012*arrest+.00026*lines+.004*fan*ratchet+.00165*fbm2(p*42.)+.00078*fbm2(p*112.);
}
vec3 strip(vec3 R,float az,float width,float h,vec3 tint){
    vec3 d=vec3(sin(az),0.,cos(az));
    return tint*smoothstep(.0,.5,dot(d,R))*exp(-sq(dot(R.xz,vec2(d.z,-d.x))/width)-sq((R.y-h)/.58));
}
void main() {
    vec2 uv = (gl_FragCoord.xy - 0.5 * uResolution) / min(uResolution.x, uResolution.y);
    float phase = getPhase();


    vec3 ro, ta;
    float fov;
    if (uCamMode == 1) {
        // macro close-up spanning sweeping velvety beach marks & abrupt granular overload zone
        ro = vec3(0.08, 1.58, .69);
        ta = vec3(-.002, .63, .027);
        fov = 2.04;
    } else {
        // Clean 3/4 establishing view framing the entire bolted flange, keyway notch & fracture face
        ro = vec3(.34, 2.24, 2.12);
        ta = vec3(0.0, .212, .0);
        fov = 1.72;
    }

    vec3 ww = normalize(ta - ro);
    vec3 uu = normalize(cross(ww, vec3(0.0, 1.0, 0.0)));
    vec3 vv = cross(uu, ww);
    vec3 rd = normalize(uu * uv.x + vv * uv.y + ww * fov);

    float t = 0.0;
    float tPrev = 0.0;
    bool hit = false;
    const float hitEps = 0.00021;
    for (int i = 0; i < 160; i++) {
        vec3 p = ro + rd * t;
        float d = mapScene(p);
        if (d < 0.0) {
            float lo = tPrev, hi = t;
            for (int j = 0; j < 5; j++) {
                float mid = 0.5 * (lo + hi);
                if (mapScene(ro + rd * mid) < 0.0) hi = mid;
                else lo = mid;
            }
            t = 0.5 * (lo + hi);
            hit = true;
            break;
        }
        if (d < hitEps) {
            hit = true;
            break;
        }
        tPrev = t;
        t += clamp(d * 0.5, 0.00009, 0.22);
        if (t > 18.0) break;
    }

    vec3 bgCol = vec3(.025);
    float vig = 1.0 - 0.24 * dot(uv, uv);
    vec3 col = bgCol * clamp(vig, 0.58, 1.0);

    if (hit) {
        vec3 p = ro + rd * t;
        vec2 hm = mapHeroMat(p);
        float dHero = hm.x;
        float matId = hm.y;
        bool isBench = (p.y <= dHero + 0.001);

        vec3 N = isBench ? vec3(0.0, 1.0, 0.0) : calcNormalHero(p);
        vec3 V = -rd;


        float phi=TAU*phase;
        float swing=.86*sin(phi+.44);
        vec3 lamp=vec3(swing-.4,1.15,-.28+.45*cos(phi+.44));
        if(uLightMode==2)lamp=vec3(1.4,.22,swing);
        if(uLightMode==3)lamp=vec3(swing,.48,-1.4);
        vec3 L=normalize(lamp);
        float sh=softShadowHero(p+.014*N,L,2.,4.);
        float ao=calcAO(p,N);
        vec2 q=p.xz;
        float rad=length(q);
        float grain=noise2(q*660.);
        if(isBench){
            float g=fbm2(q*9.)+.24*grain;
            col=vec3(.043,.055,.066)*(.6+.65*g)*(.34+.66*sh)*smoothstep(.55,.92,rad);
            col+=.003;
        }else if(matId>2.5){
            vec4 a=front(q);
            float e=.00086;
            vec2 grad=vec2(skin(q+vec2(e,0)),skin(q+vec2(0,e)));
            float h=skin(q);
            grad=(grad-h)/e;
            vec3 facets=crystalCell(q*171.);
            vec2 grit=vec2(grain,noise2(q*621.+54.))-.5;
            vec2 tilt=mix(-grad+.115*grit,.72*facets.xy+.62*grit,a.y);
            vec3 m=normalize(N+vec3(tilt.x,0.,tilt.y));
            vec3 R=reflect(rd,m);
            vec3 steel=mix(vec3(.52,.57,.61),vec3(.131,.119,.106),oxide);
            steel=mix(steel,vec3(.49,.52,.54)*(.67+.63*facets.z),a.y);
            float key=exp((dot(R,L)-1.)*mix(16.,6.,a.y));
            float sky=exp((dot(R,normalize(vec3(.8,.6,-.6)))-1.)*8.);
            col=steel*(.091+.165*max(0.,dot(m,L))*(.5+.5*sh)+vec3(1.,.89,.74)*key*.69*sh+vec3(.48,.57,.66)*sky);
            col*=ao*(.82+.36*grain);
        }else{
            float coord=mix(p.y,rad,smoothstep(.6,.96,N.y));
            float cut=noise2(vec2(coord*440.,q.x*5.+q.y*3.));
            float stain=fbm2(vec2(q.x+q.y,p.y)*14.);
            vec3 R=reflect(rd,normalize(N+vec3(.009*grain,.085*(cut-.5),0.)));
            float b=.105+.096*stain;
            vec3 env=vec3(.036,.045,.056)+.063*max(R.y,0.);
            env+=strip(R,-1.14+swing*.69,b*1.8,.23,vec3(1.4,1.29,1.11));
            env+=strip(R,1.69,b,.06,vec3(.73,.87,1.1));
            env+=strip(R,2.91,b*2.,.49,vec3(.34,.39,.44));
            env+=strip(R,-2.28,b*.56,.05,vec3(.48,.54,.58));
            env+=.16*exp(15.*(dot(R,L)-1.))*sh;
            env+=strip(R,.37,.21,.23,vec3(.086,.093,.1));
            env*=.56+.44*sh;
            col=env*(.39+.42*stain)*(.76+.42*cut)*ao*ao;
            col*=.42+.58*smoothstep(.0,.13,p.y);
            col+=.003;
        }
    }
    if(uLightMode==1) col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(.94*acesToneMap(max(col,.002)),vec3(1./2.2)),1.);
}
