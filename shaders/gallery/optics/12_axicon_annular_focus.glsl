#version 300 es
// Original study and sources: glsl-studies/credit.md, optics/12.
// SDF primitives and tetrahedral gradient after Inigo Quilez. ACES fit by K. Narkowicz.
// Axicon annular focus: plano-conical crown-glass axicon producing a Bessel
// line-focus waist and an expanding hollow annular ring on a sliding target card.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TAU = 6.28318530718;
const float FAR = 18.0;

// Optical bench & axicon geometry constants
const float AXIS_Y = 0.80;
const float AX_REAR_X = -0.60;
const float AX_BASE_X = -0.49;
const float AX_APEX_X = -0.32;
const float AX_RADIUS = 0.35;
const float TAN_ALPHA = (AX_APEX_X - AX_BASE_X) / AX_RADIUS; // ~0.4857 (alpha ~25.9 deg)
const float IOR_GLASS = 1.52;
// Exact Snell deflection for axial ray exiting cone into air:
// alpha ~25.9 deg -> n*sin(alpha)=0.664 -> theta2=41.6 deg -> beta=15.7 deg
const float TAN_BETA = 0.28120693;
const float SCALE_S = 1.0 - TAN_ALPHA * TAN_BETA;
const float BEAM_W0 = 0.072;

// -----------------------------------------------------------------------------
// Math & SDF Utilities
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float sdBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderX(vec3 p, float r, float halfLen, float bev) {
    vec2 d = vec2(length(p.yz) - r + bev, abs(p.x) - halfLen + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

float sdCylinderY(vec3 p, float r, float halfH, float bev) {
    vec2 d = vec2(length(p.xz) - r + bev, abs(p.y) - halfH + bev);
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - bev;
}

// Smooth screen carriage position along the optical rail (3.0s seamless loop)
float getScreenX() {
    float phase = fract(uTime / 3.0);
    return 0.82 + 0.36 * sin(TAU * phase);
}

// Exact SDF for the plano-conical crown-glass axicon lens (aligned along +X)
float sdAxiconGlass(vec3 p) {
    vec3 q = p - vec3(0.0, AXIS_Y, 0.0);
    float rho = length(q.yz);
    // Plane normal for cone wall: (cosA, sinA) in (x, rho) where x + rho*tanA <= AX_APEX_X
    float cosA = 1.0 / sqrt(1.0 - TAN_ALPHA * TAN_ALPHA);
    float sinA = TAN_ALPHA * cosA;
    float dCone = ((q.x - AX_APEX_X) * cosA + rho * sinA);
    float dRear = AX_REAR_X - q.x;
    float dRim = rho - AX_RADIUS;
    // Slight smooth bevel on rim and apex tip so specular highlights catch cleanly
    float dBase = max(max(dRear, dRim), dCone);
    // Rounding radius 0.005 on edges
    vec3 w = max(vec3(dRear, dRim, dCone) + 0.004, 0.0);
    return length(w) + min(max(dRear + 0.004, max(dRim + 0.004, dCone + 0.004)), 0.0) - 0.004;
}

// Material IDs:
// 1 = Fused-silica axicon glass
// 2 = Black-anodized machined aluminum (rail, mounts, collimator barrel, screen frame)
// 3 = Brushed brass (knurled collars, thumbscrews, aperture ring)
// 4 = Brushed stainless steel (optical posts, rail T-slot)
// 5 = Matte ceramic laser viewing card (target screen face with reticle + annular beam)
// 6 = Collimator exit sapphire lens (emissive source window)
vec2 opU(vec2 a, vec2 b) { return (a.x < b.x) ? a : b; }

// Rounded annular section with radiused inner and outer shoulders.
float sleeve(float x,float r,float ri,float ro,float halfL,float b){
    vec2 d=abs(vec2(x,r-.5*(ri+ro)))-vec2(halfL,.5*(ro-ri))+b;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-b;
}
float socket(vec2 q){
    q=abs(q);
    return max(q.x,dot(q,vec2(.5,.8660254)));
}
vec2 mapHero(vec3 p){
    float sx=getScreenX();
    vec3 q=p-vec3(0,AXIS_Y,0);
    float r=length(q.yz);
    vec3 rail=p-vec3(.015,.072,0);
    float bed=sdBox(rail,vec3(1.605,.072,.218),.009);
    bed=max(bed,-sdBox(vec3(rail.xy,abs(p.z)-.219),vec3(1.62,.011,.019),.003));
    bed=max(bed,-sdBox(rail-vec3(0,.071,0),vec3(1.62,.024,.062),.005));
    vec2 h=vec2(bed,7.);
    h=opU(h,vec2(sdBox(rail-vec3(0,.053,0),vec3(1.58,.006,.056),.002),4.));
    // Each saddle wraps over the rail, with sliding cheeks and an index tab.
    float x=p.x+1.25;
    if(abs(p.x+.56)<abs(x))x=p.x+.56;
    if(abs(p.x-sx)<abs(x))x=p.x-sx;
    vec3 c=vec3(x,p.y,abs(p.z));
    float saddle=sdBox(c-vec3(0,.184,0),vec3(.143,.040,.254),.009);
    saddle=min(saddle,sdBox(c-vec3(0,.146,.236),vec3(.143,.057,.018),.006));
    h=opU(h,vec2(saddle,2.));
    vec3 screw=vec3(x-(p.x>.1?-.078:0.),p.y-.168,p.z-.276);
    float a=atan(screw.y,screw.x+1.e-7);
    float head=sdCylinderX(screw.zxy,.041+.0017*cos(32.*a),.022,.005);
    h=opU(h,vec2(max(head,-max(socket(screw.xy)-.014,.010-screw.z)),3.));
    h=opU(h,vec2(sdBox(vec3(p.x-sx,p.y-.112,p.z-.257),vec3(.023,.022,.003),.002),8.));
    // Column shoulders and fitted saddles under the two cylinders.
    bool lens=p.x>-.89;
    float dx=lens?p.x+.56:p.x+1.25;
    float end=lens?.337:.573;
    vec3 post=vec3(dx,p.y,p.z);
    h=opU(h,vec2(sdCylinderY(post-vec3(0,.252,0),.095,.028,.006),2.));
    h=opU(h,vec2(sdCylinderY(post-vec3(0,.286,0),.077,.006,.002),3.));
    h=opU(h,vec2(sdCylinderY(post-vec3(0,.5*(.292+end),0),.057,.5*(end-.292),.002),4.));
    float shoe=sdBox(post-vec3(0,end+.05,0),vec3(lens?.064:.105,.05,.093),.008);
    h=opU(h,vec2(max(shoe,(lens?.435+.002*cos(84.*atan(q.z,q.y+1.e-7))*cos(dx*178.)*(1.-smoothstep(.038,.054,abs(dx))):.178)-r),2.));
    // Barrel with stepped fins and a bored front ferrule.
    float b=q.x+1.25;
    float barrel=sdCylinderX(vec3(b,q.yz),.178,.268,.009);
    float fin=b-.034*clamp(round((b+.134)/.034),-3.,0.)+.134;
    barrel=min(barrel,sleeve(fin,r,.17,.198,.010,.004));
    barrel=min(barrel,sleeve(b-.179,r,.17,.19,.037,.005));
    h=opU(h,vec2(barrel,2.));
    h=opU(h,vec2(sleeve(b-.234,r,.174,.182,.007,.002),4.));
    h=opU(h,vec2(sleeve(b-.286,r,.115,.164,.018,.003),3.));
    h=opU(h,vec2(sdCylinderX(vec3(b-.272,q.yz),.114,.004,.002),6.));
    // Rear stop, glass pocket and front retaining thread envelope.
    h=opU(h,vec2(sdAxiconGlass(p),1.));
    float u=p.x+.56;
    float phi=atan(q.z,q.y+1.e-7);
    float kn=.002*cos(phi*84.)*cos(u*178.)*(1.-smoothstep(.038,.054,abs(u)));
    float cell=sleeve(u,r,.384,.435+kn,.084,.009);
    cell=min(cell,sleeve(u+.062,r,.322,.395,.022,.003));
    cell=min(cell,sleeve(u-.015,r,.351,.392,.055,.001));
    float nut=sleeve(u-.082,r,.350,.384,.012,.003);
    nut=min(nut,sleeve(u-.0878,r,.338,.38,.0122,.001));
    nut=max(nut,-sdBox(vec3(u-.1,abs(q.y)-.363,q.z),vec3(.009,.013,.011),.002));
    if(uOpen>.0){
        vec2 cut=rot2(-.54)*q.yz;
        float w=.96*clamp(uOpen,0.,1.);
        float edge=sin(w)*cut.x-cos(w)*abs(cut.y);
        nut=max(nut,edge);cell=max(cell,edge);
    }
    h=opU(h,vec2(cell,2.));
    h=opU(h,vec2(nut,3.));
    // sx denotes the actual active plane. The screen is captured by a lip.
    vec3 v=q-vec3(sx,0,0);
    float frame=sdBox(v-vec3(.031,0,0),vec3(.046,.535,.535),.019);
    // A single exterior distance avoids coincident front and insert faces.
    frame=max(frame,-sdBox(v+vec3(.025,0,0),vec3(.025,.474,.474),.006));
    h=opU(h,vec2(frame,(max(abs(v.y),abs(v.z))<.468 && v.x<.002)?5.:2.));
    vec3 bolt=vec3(v.x+.02,abs(v.yz)-.504);
    h=opU(h,vec2(max(sdCylinderX(bolt,.018,.005,.002),-max(socket(bolt.yz)-.008,bolt.x)),4.));
    h=opU(h,vec2(sdBox(vec3(v.x-.031,p.y-.2445,p.z),vec3(.082,.0205,.191),.005),2.));
    return h;
}

vec2 mapScene(vec3 p) {
    vec2 hero = mapHero(p);
    // Optical table bench at y = 0
    float dFloor = p.y;
    if (dFloor < hero.x) {
        return vec2(dFloor, 0.0);
    }
    return hero;
}

vec3 calcNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0008;
    return normalize(
        k.xyy * mapScene(p + k.xyy * e).x +
        k.yyx * mapScene(p + k.yyx * e).x +
        k.yxy * mapScene(p + k.yxy * e).x +
        k.xxx * mapScene(p + k.xxx * e).x
    );
}

vec3 calcGlassNormal(vec3 p) {
    const vec2 k = vec2(1.0, -1.0);
    const float e = 0.0007;
    return normalize(
        k.xyy * sdAxiconGlass(p + k.xyy * e) +
        k.yyx * sdAxiconGlass(p + k.yyx * e) +
        k.yxy * sdAxiconGlass(p + k.yxy * e) +
        k.xxx * sdAxiconGlass(p + k.xxx * e)
    );
}

// -----------------------------------------------------------------------------
// Physical Axicon Laser Field Evaluation
// -----------------------------------------------------------------------------
// Transport a source annulus through the exit surface x = apex - tan(alpha)*r0.
// Signed radius at downstream distance z is S*r0 - z*tan(beta).
// Fold both branches about the axis and apply the cylindrical area Jacobian.
float branch(float d,float rho){
    float src=max(d/SCALE_S,0.);
    return src*exp(-2.*sq(src/BEAM_W0))/(SCALE_S*sqrt(sq(rho)+.000064));
}
float field(float z,float rho){
    float shift=z*TAN_BETA;
    return branch(shift+rho,rho)+branch(shift-rho,rho);
}
float evalAxiconField(vec3 p,float sx){
    if(p.x<-.974 || p.x>sx)return 0.;
    float r=length(p.yz-vec2(AXIS_Y,0));
    float z=p.x-AX_APEX_X;
    if(z< -r*TAN_ALPHA)return .54*exp(-2.*sq(r/BEAM_W0));
    float waist=exp(-sq((z-.115)/.137))*smoothstep(-.01,.055,z);
    return field(z,r)+waist*9.*exp(-sq(r/.009));
}
float evalScreenAnnulus(vec2 yz,float sx){
    float r=length(yz);
    float z=sx-AX_APEX_X;
    float d=r-z*TAN_BETA+.5*BEAM_W0*SCALE_S;
    return field(z,r)*10.+.12*exp(-sq(d/.071));
}

// Studio Lighting & Environment (4 Light Modes)
// -----------------------------------------------------------------------------
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 rimDir, out vec3 rimCol, out float envGain) {
    if (mode == 2) {
        // Grazing: low raking side light emphasizing rail, knurling, and glass bevel
        keyDir = normalize(vec3(0.45, 0.28, 0.85));
        keyCol = vec3(2.8, 2.55, 2.25);
        rimDir = normalize(vec3(-0.82, 0.35, -0.45));
        rimCol = vec3(0.75, 0.95, 1.25);
        envGain = 0.65;
    } else if (mode == 3) {
        // Backlit: strong rim from behind the bench outlining the transparent cone
        keyDir = normalize(vec3(-0.35, 0.42, -0.84));
        keyCol = vec3(3.1, 3.0, 2.85);
        rimDir = normalize(vec3(0.55, 0.50, 0.66));
        rimCol = vec3(0.55, 0.72, 0.88);
        envGain = 0.85;
    } else if (mode == 1) {
        // Neutral grayscale inspection lighting
        keyDir = normalize(vec3(-0.48, 0.72, 0.50));
        keyCol = vec3(2.2);
        rimDir = normalize(vec3(0.70, 0.45, -0.55));
        rimCol = vec3(1.1);
        envGain = 0.95;
    } else {
        // Hero studio optical-lab lighting
        keyDir = normalize(vec3(-0.42, 0.76, 0.49));
        keyCol = vec3(2.35, 2.30, 2.22);
        rimDir = normalize(vec3(0.72, 0.44, -0.53));
        rimCol = vec3(0.95, 1.18, 1.42);
        envGain = 0.92;
    }
}

vec3 studioEnv(vec3 d, float rough, int mode) {
    vec3 base = mix(vec3(0.055, 0.068, 0.082), vec3(0.18, 0.22, 0.27), smoothstep(-0.15, 0.75, d.y));
    float blur = 0.06 + rough * 0.65;

    // Overhead softbox bank
    vec2 uv = d.xz / max(0.18, d.y);
    float above = smoothstep(0.05, 0.25, d.y);
    float softbox1 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x + 0.35) - 0.85, abs(uv.y - 0.25) - 0.55));
    float strip1 = 1.0 - smoothstep(-blur, blur, max(abs(uv.x - 1.15) - 0.22, abs(uv.y + 0.15) - 1.40));

    // Side window reflection for crisp cylindrical/conical highlights
    // At the environment pole the surface normal has no azimuth.
    float az = dot(d.xz, d.xz) > 1e-12 ? atan(d.z, d.x) : 0.0;
    float sideWin = exp(-sq((az - 1.25) / (0.14 + rough * 0.48))) * smoothstep(-0.1, 0.15, d.y) * (1.-smoothstep(.35,.75,d.y));
    float backWin = exp(-sq((az + 1.85) / (0.20 + rough * 0.55))) * smoothstep(-0.05, 0.15, d.y) * (1.-smoothstep(.25,.65,d.y));

    vec3 env = base*.4;
    env+=vec3(.85,.94,1.1)*exp(-sq((d.z-.84)/(.052+.24*rough)))*smoothstep(-.89,-.1,d.y);
    env+=vec3(.79,1.4,2.2)*exp(-sq((d.y-.11)/(.027+.18*rough)));
    env+=vec3(2.4,1.95,1.6)*exp(-sq((d.x+.76)/(.04+.19*rough)))*smoothstep(.1,.3,d.y);
    env += above * (vec3(1.55, 1.50, 1.42) * softbox1 + vec3(1.15, 1.42, 1.72) * strip1);
    env += vec3(1.45, 1.55, 1.65) * sideWin + vec3(0.95, 1.10, 1.30) * backWin;

    if (mode == 2) {
        env *= 0.65;
        env += vec3(1.8, 1.65, 1.45) * exp(-sq((az - 1.05) / (0.10 + rough * 0.3))) * smoothstep(-0.05, 0.22, d.y) * (1.-smoothstep(.15,.5,d.y));
    } else if (mode == 3) {
        env += vec3(2.2, 2.15, 2.05) * exp(-sq((az + 1.95) / (0.25 + rough * 0.45))) * smoothstep(-0.1, 0.25, d.y);
    } else if (mode == 1) {
        float g = dot(env, vec3(0.2126, 0.7152, 0.0722));
        env = vec3(g);
    }
    return env;
}

// -----------------------------------------------------------------------------
// Raymarching, Soft Shadows & AO
// -----------------------------------------------------------------------------
vec2 traceScene(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    float tPrev = 0.0;
    for (int i = 0; i < 140; i++) {
        vec2 h = mapScene(ro + rd * t);
        if (h.x < 0.00035) {
            if (h.x < 0.0 && i > 0) {
                // Binary bisection refinement
                float a = tPrev, b = t;
                for (int k = 0; k < 4; k++) {
                    float m = 0.5 * (a + b);
                    if (mapScene(ro + rd * m).x < 0.0) b = m; else a = m;
                }
                t = 0.5 * (a + b);
                h = mapScene(ro + rd * t);
            }
            return vec2(t, h.y);
        }
        tPrev = t;
        t += clamp(h.x * 0.78, 0.00014, 0.35);
        if (t > maxT) break;
    }
    return vec2(maxT, -1.0);
}

// Safe soft shadow without ph zebra banding (per prompt.md H.4)
float calcShadow(vec3 p, vec3 ldir) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 36; i++) {
        vec2 h = mapHero(p + ldir * t);
        if (h.y == 1.0) {
            // Transparent glass casts a soft partial caustic shadow
            res = min(res, 0.64 + 0.36 * clamp(h.x * 4.5 / t, 0.0, 1.0));
            t += clamp(abs(h.x) * 0.75, 0.025, 0.22);
        } else {
            res = min(res, clamp(6.0 * h.x / t, 0.0, 1.0));
            if (res < 0.02) break;
            t += max(h.x * 0.85, 0.015);
        }
        if (t > 3.5) break;
    }
    return clamp(res, 0.04, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float ao = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.024 * float(i * i);
        float d = mapScene(p + n * h).x;
        ao -= clamp((h - d) / h, 0.0, 1.0) * (0.20 / float(i));
    }
    return clamp(ao, 0.22, 1.0);
}

// GGX Microfacet PBR Specular
float D_GGX(float NoH, float a) {
    float a2 = a * a;
    float d = NoH * NoH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

vec3 F_Schlick(float cosT, vec3 F0) {
    float x = clamp(1.0 - cosT, 0.0, 1.0);
    float x2 = x * x;
    return F0 + (1.0 - F0) * (x2 * x2 * x);
}

vec3 shadePBR(vec3 p, vec3 n, vec3 v, vec3 baseCol, float metal, float rough, float ao, vec3 keyDir, vec3 keyCol, vec3 rimDir, vec3 rimCol, float envGain, int mode) {
    float a = max(rough * rough, 0.02);
    vec3 F0 = mix(vec3(0.04), baseCol, metal);
    float NoV = max(dot(n, v), 0.001);
    float sh = calcShadow(p + n * 0.014, keyDir);

    // Key direct
    vec3 H1 = normalize(v + keyDir);
    float NoL1 = max(dot(n, keyDir), 0.0);
    float NoH1 = max(dot(n, H1), 0.0);
    float VoH1 = max(dot(v, H1), 0.0);
    vec3 F1 = F_Schlick(VoH1, F0);
    float spec1 = D_GGX(NoH1, a) / (4.0 * (NoL1 + 0.14) * (NoV + 0.14));
    vec3 diff1 = (1.0 - F1) * (1.0 - metal) * baseCol / PI;
    vec3 direct = (diff1 + F1 * min(spec1, 4.0)) * keyCol * NoL1 * sh;

    // Rim direct
    vec3 H2 = normalize(v + rimDir);
    float NoL2 = max(dot(n, rimDir), 0.0);
    float NoH2 = max(dot(n, H2), 0.0);
    float VoH2 = max(dot(v, H2), 0.0);
    vec3 F2 = F_Schlick(VoH2, F0);
    float spec2 = D_GGX(NoH2, a) / (4.0 * (NoL2 + 0.14) * (NoV + 0.14));
    vec3 diff2 = (1.0 - F2) * (1.0 - metal) * baseCol / PI;
    direct += (diff2 + F2 * min(spec2, 4.0)) * rimCol * NoL2;

    // IBL ambient
    vec3 R = reflect(-v, n);
    vec3 envS = studioEnv(R, rough, mode);
    vec3 envD = studioEnv(n, 0.85, mode);
    vec3 Fv = F_Schlick(NoV, F0);
    vec3 ibl = ((1.0 - metal) * (1.0 - Fv) * baseCol * envD * 0.55 + Fv * envS * mix(0.85, 0.35, rough)) * envGain * ao;

    return max(vec3(0.0), direct + ibl);
}

// -----------------------------------------------------------------------------
// Bench & Opaque Surface Shading
// -----------------------------------------------------------------------------
vec3 shadeOpaque(vec3 p, vec3 n, vec3 rd, float matId, float sx, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);
    vec3 v = -rd;
    float ao = calcAO(p, n);

    vec3 baseCol = vec3(0.14);
    float metal = 0.0;
    float rough = 0.45;
    vec3 emissive = vec3(0.0);
    vec3 laserCol = (mode == 1) ? vec3(0.32) : vec3(0.002, 0.93, 0.66);

    if (matId < 0.5) {
        vec2 uv=p.xz;
        vec2 cell=mod(uv+.16,.32)-.16;
        float radius=length(cell);
        float fade=exp(-.23*dot(uv,uv));
        float aa=clamp(.002+.003*abs(p.z),.002,.025);
        float rim=exp(-sq((radius-.035)/aa));
        float hole=1.-smoothstep(.029-aa,.029+aa,radius);
        float grain=hash21(floor(uv*262.))-.5;
        float brush=hash21(floor(uv*vec2(6.,360.)))-.5;
        float shadow=calcShadow(p+n*.013,keyDir);
        float contact=.25+.75*smoothstep(.20,.43,max(abs(p.z),abs(p.x)-1.39));
        vec3 board=vec3(.024,.033,.043)*(.24+fade)*(.27+.73*shadow)*contact;
        board*=1.+.23*grain+.13*brush;
        board*=1.+rim*(.3+cell.y*15.)-hole*.68;
        board+=laserCol*.042*exp(-sq((p.x-sx+.18)/.38)-sq(p.z/.55))*contact;
        return board*ao+.0018;
    } else if (matId>6.5 || matId<2.5) {
        baseCol=vec3(.049,.061,.076);
        metal=.77;
        rough=.31;
        if(matId==7. && p.z>.21 && p.y>.083 && abs(p.x)<1.54){
            float tick=abs(mod(p.x+.0125,.025)-.0125);
            float major=1.-step(.01,abs(mod(p.x+.0625,.125)-.0625));
            float mark=(1.-smoothstep(.001,.004,tick))*(1.-smoothstep(.009,.013,abs(p.y-.114)+.007*(1.-major)));
            baseCol=mix(baseCol,vec3(.78),mark);
            metal*=1.-mark;
        }
        if(matId==8.)baseCol=mix(vec3(.66),vec3(.65,.046,.015),1.-smoothstep(.002,.005,abs(p.x-sx)));
    } else if (matId < 3.5) {
        // Brushed precision brass (retaining collar, aperture nose, thumbscrews)
        baseCol=vec3(.82,.418,.106);
        metal = 0.90;
        rough = 0.22;
    } else if (matId < 4.5) {
        // Brushed stainless steel (optical posts, inner rail track)
        baseCol = vec3(0.64, 0.67, 0.71);
        metal = 0.92;
        rough = 0.20;
    } else if (matId < 5.5) {
        // Matte ceramic laser viewing card with calibrated polar reticle + projected annular ring!
        vec2 yz = p.yz - vec2(AXIS_Y, 0.0);
        float rho = length(yz);
        baseCol = vec3(.125,.149,.156);
        metal = 0.02;
        rough = 0.78;

        // Crisp dark reticle on the front face (n.x < -0.5)
        if (n.x < -0.5) {
            // Concentric calibrated rings at r = 0.15, 0.30, 0.45
            float rGrid = min(abs(rho - 0.15), min(abs(rho - 0.30), abs(rho - 0.44)));
            float circleLine = 1.0 - smoothstep(0.0020, 0.0042, rGrid);
            // Crosshairs
            float crossLine = max(
                1.0 - smoothstep(0.0018, 0.0038, abs(yz.x)),
                1.0 - smoothstep(0.0018, 0.0038, abs(yz.y))
            ) * (1.-smoothstep(.43,.45,max(abs(yz.x),abs(yz.y))));
            // Small ruler ticks along axes every 0.05
            float tickY = (1.0 - smoothstep(0.0015, 0.0035, abs(fract(yz.x * 20.0 + 0.5) - 0.5) / 20.0)) * step(abs(yz.y), 0.014);
            float tickZ = (1.0 - smoothstep(0.0015, 0.0035, abs(fract(yz.y * 20.0 + 0.5) - 0.5) / 20.0)) * step(abs(yz.x), 0.014);
            float reticle = clamp(circleLine * 0.75 + crossLine * 0.65 + (tickY + tickZ) * 0.55, 0.0, 1.0);
            baseCol = mix(baseCol, vec3(.019,.031,.038), reticle);

            // Projected glowing annular focus ring!
            float ann = evalScreenAnnulus(yz, sx);
            float emGain = (mode == 1) ? 0.30 : 2.2;
            vec3 coreHot = (mode == 1) ? vec3(0.45) : mix(laserCol, vec3(0.55, 1.0, 0.91), smoothstep(.55,1.09,ann));
            emissive += coreHot * ann * emGain;
        }
    } else {
        // Collimator sapphire exit window
        vec2 yz = p.yz - vec2(AXIS_Y, 0.0);
        float rho = length(yz);
        baseCol = vec3(0.05, 0.10, 0.11);
        metal = 0.1;
        rough = 0.08;
        float g = exp(-2.0 * sq(rho / BEAM_W0));
        emissive += laserCol * g * ((mode == 1) ? 0.35 : 2.8);
    }

    if (mode == 1) {
        float lum = dot(baseCol, vec3(0.2126, 0.7152, 0.0722));
        baseCol = vec3(lum);
    }

    // Finish follows the moving assembly in object space.
    vec3 local=p;
    if(matId!=7. && p.x>sx-.15 && p.x<sx+.15 && p.y>.087 && (p.y>.143 || abs(p.z)>.218))local.x-=sx;
    vec2 st=local.xy+local.z*vec2(.47,.84);
    float grain=hash21(floor(st*248.))-.5;
    float turning=metal<.5?0.:hash21(floor(vec2(mix(local.x,length(p.yz-vec2(AXIS_Y,0)),abs(n.x))*310.,st.y*4.)))-.5;
    baseCol*=1.+.19*grain+.11*turning;
    rough+=.07*grain+.06*turning;
    if(metal>.5)n=normalize(n+vec3(.032*turning,.024*grain,0.));
    vec3 col = shadePBR(p, n, v, baseCol, metal, rough, ao, keyDir, keyCol, rimDir, rimCol, envGain, mode) * ao + emissive;
    if(metal>.5){
        float dist=length(p.yz-vec2(AXIS_Y,0));
        col+=laserCol*(.065*exp(-sq((p.x-sx)/.22)-sq((dist-.39)/.2))+.023*exp(-sq((p.x+.46)/.28)-sq((dist-.34)/.095)))*ao;
    }
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Fused-Silica Axicon Glass Refraction, Internal Reflection & Beam Transmission
// -----------------------------------------------------------------------------
float traverseGlass(vec3 ro, vec3 rd) {
    float t = 0.002;
    for (int i = 0; i < 72; i++) {
        float d = -sdAxiconGlass(ro + rd * t);
        if (d < 0.0004) break;
        t += clamp(d * 0.85, 0.00015, 0.15);
        if (t > 1.2) break;
    }
    return t;
}

vec3 shadeBackground(vec3 ro, vec3 rd, float sx, int mode) {
    vec2 h = traceScene(ro, rd, FAR);
    if (h.y < 0.0) {
        return studioEnv(rd, 0.45, mode) * 0.55;
    }
    vec3 p = ro + rd * h.x;
    vec3 n = calcNormal(p);
    if (h.y == 1.0) {
        return studioEnv(reflect(rd, n), 0.12, mode) * 0.6;
    }
    return shadeOpaque(p, n, rd, h.y, sx, mode);
}

vec3 shadeAxiconGlass(vec3 p, vec3 n, vec3 rd, float sx, int mode) {
    vec3 keyDir, keyCol, rimDir, rimCol;
    float envGain;
    getLighting(mode, keyDir, keyCol, rimDir, rimCol, envGain);

    float cosI = clamp(dot(-rd, n), 0.0, 1.0);
    float f0 = sq((IOR_GLASS - 1.0) / (IOR_GLASS + 1.0));
    float fresnel = f0 + (1.0 - f0) * pow(1.0 - cosI, 5.0);

    // Refract into crown glass
    vec3 vIn = refract(rd, n, 1.0 / IOR_GLASS);
    vec3 oIn = p - n * 0.0025;
    float distIn = traverseGlass(oIn, vIn);
    vec3 pExit = oIn + vIn * distIn;
    vec3 nExit = calcGlassNormal(pExit);
    vec3 vOut = refract(vIn, -nExit, IOR_GLASS);

    // Handle up to 2 total internal reflections (very characteristic of conical axicon walls!)
    float totalPath = distIn;
    for (int b = 0; b < 2; b++) {
        if (dot(vOut, vOut) > 0.05) break;
        vIn = reflect(vIn, nExit);
        oIn = pExit - nExit * 0.0025;
        float stepD = traverseGlass(oIn, vIn);
        totalPath += stepD;
        pExit = oIn + vIn * stepD;
        nExit = calcGlassNormal(pExit);
        vOut = refract(vIn, -nExit, IOR_GLASS);
    }

    vec3 transCol;
    if (dot(vOut, vOut) < 0.05) {
        transCol = studioEnv(reflect(vIn, -nExit), 0.10, mode) * 0.72;
    } else {
        transCol = shadeBackground(pExit + nExit * 0.005, vOut, sx, mode);
    }

    // Subtle optical crown/crown-glass extinction tint (barely perceptible cool blue-green edge tint)
    vec3 glassTint = (mode == 1) ? vec3(0.28) : vec3(0.45, 0.14, 0.18);
    transCol *= exp(-glassTint * totalPath);

    // Smooth internal Rayleigh scattering along the refracted path inside crown glass (zero dotted rim artifacts!)
    float intBeam = 0.0;
    for (int j = 0; j < 18; j++) {
        float f = (float(j) + 0.5) / 18.0;
        vec3 sp = mix(p, pExit, f);
        float spRho = length(sp.yz - vec2(AXIS_Y, 0.0));
        intBeam += exp(-2.0 * sq(spRho / BEAM_W0));
    }
    intBeam *= (distIn / 18.0);
    vec3 laserCol = (mode == 1) ? vec3(0.24) : vec3(0.06, 0.96, 0.84);
    float glowGain = (mode == 1) ? 0.28 : 2.10;
    transCol += laserCol * intBeam * glowGain;

    // Smooth conical apex exit caustic glow (clean radial Gaussian without hard step ringing)
    vec2 yzCone = p.yz - vec2(AXIS_Y, 0.0);
    float coneExitGlow = exp(-2.0 * sq(length(yzCone) / (BEAM_W0 * 1.18))) * smoothstep(AX_BASE_X - 0.02, AX_APEX_X - 0.01, p.x);
    transCol += laserCol * coneExitGlow * ((mode == 1) ? 0.10 : 0.62);

    // Subtle AR-coating cyan-violet micro-sheen & crisp specular highlights on the polished conical face
    vec3 R = reflect(rd, n);
    vec3 reflCol = studioEnv(R, 0.035, mode) * envGain;
    vec3 H1 = normalize(-rd + keyDir);
    vec3 H2 = normalize(-rd + rimDir);
    float sp1 = pow(max(dot(n, H1), 0.0), 210.0) * 1.55;
    float sp2 = pow(max(dot(n, H2), 0.0), 110.0) * 0.80;
    vec3 arTint = (mode == 1) ? vec3(1.0) : mix(vec3(0.86, 0.98, 0.95), vec3(1.0), fresnel);
    reflCol = reflCol * arTint + keyCol * sp1 + rimCol * sp2;

    vec3 col = mix(transCol, reflCol, clamp(fresnel * 1.05 + 0.03, 0.04, 0.86));
    // AR-coated surface viewed nearly edge-on.
    col+=vec3(.045,.122,.185)*exp(-sq(cosI/.18));
    if (mode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

// -----------------------------------------------------------------------------
// Analytical Ray-Box Bound + Volumetric Conical Beam March
// -----------------------------------------------------------------------------
vec2 intersectBox(vec3 ro, vec3 rd, vec3 bMin, vec3 bMax) {
    vec3 invD = 1.0 / (rd + vec3(1e-7));
    vec3 t0 = (bMin - ro) * invD;
    vec3 t1 = (bMax - ro) * invD;
    vec3 tmin = min(t0, t1);
    vec3 tmax = max(t0, t1);
    float tNear = max(max(tmin.x, tmin.y), tmin.z);
    float tFar = min(min(tmax.x, tmax.y), tmax.z);
    return vec2(tNear, tFar);
}

vec3 marchBeamVolume(vec3 ro, vec3 rd, float tSolid, float sx, int mode) {
    vec3 bMin = vec3(-1.02, AXIS_Y - 0.56, -0.56);
    vec3 bMax = vec3(sx + 0.02, AXIS_Y + 0.56, 0.56);
    vec2 boxT = intersectBox(ro, rd, bMin, bMax);
    float tStart = max(boxT.x, 0.02);
    float tEnd = min(boxT.y, tSolid);
    if (tEnd <= tStart) return vec3(0.0);

    const int STEPS = 64;
    float dt = (tEnd - tStart) / float(STEPS);
    float accum = 0.0;
    float accumHot = 0.0;

    for (int i = 0; i < STEPS; i++) {
        float t = tStart + (float(i) + 0.5) * dt;
        vec3 p = ro + rd * t;
        // Skip interior of glass (already integrated with refracted paths)
        if (sdAxiconGlass(p) < 0.002) continue;
        float dens = evalAxiconField(p, sx);
        if (dens > 0.001) {
            accum += dens * dt;
            accumHot += max(dens - 0.95, 0.0) * dt;
        }
    }

    vec3 laserCol = (mode == 1) ? vec3(0.28) : vec3(0.002, 0.95, 0.71);
    vec3 hotCol = (mode == 1) ? vec3(0.36) : vec3(0.25, 1.0, 0.87);
    float gain = (mode == 1) ? 0.17 : 3.75;
    return (laserCol * accum + hotCol * accumHot * 0.55) * gain;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tonemapping (Narkowicz 2015)
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Camera & Pixel Render
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 fragCoord) {
    vec2 uv = (2.0 * fragCoord - uResolution) / max(1.0, min(uResolution.y, uResolution.x * 0.75));
    float sx = getScreenX();

    vec3 ro, ta;
    float focal;
    if (uCamMode == 1) {
        // Macro close-up: framing the conical crown-glass axicon apex, knurled ring, refracted cone skirt, and Bessel focal waist
        float sweep=TAU*fract(uTime/3.);
        ro = vec3(.72+.16*cos(sweep)-.38*sq(max(0.,-sin(sweep))),1.16+.13*sin(sweep),1.28-.115*cos(sweep));
        ta = vec3(-0.415, 0.78, 0.045);
        focal = 2.94;
    } else {
        // Hero 3/4 optical bench view: full collimator -> axicon -> Bessel line waist -> hollow cone -> glowing ring on target card
        ro = vec3(-1.02, 2.21, 3.13);
        ta = vec3(-0.17, 0.63, 0.0);
        focal = 2.62;
    }

    vec3 fw = normalize(ta - ro);
    vec3 ri = normalize(cross(fw, vec3(0.0, 1.0, 0.0)));
    vec3 up = cross(ri, fw);
    vec3 rd = normalize(focal * fw + uv.x * ri + uv.y * up);

    vec2 hit = traceScene(ro, rd, FAR);
    vec3 bg = mix(vec3(0.005, 0.009, 0.017), vec3(0.016, 0.024, 0.04), smoothstep(-0.1, 0.65, rd.y));
    if (uLightMode == 1) bg = vec3(dot(bg, vec3(0.2126, 0.7152, 0.0722)));
    vec3 col;
    float tSolid = hit.x;

    if (hit.y < 0.0) {
        col = bg;
    } else {
        vec3 p = ro + rd * hit.x;
        vec3 n = calcNormal(p);
        if (hit.y == 1.0) {
            col = shadeAxiconGlass(p, n, rd, sx, uLightMode);
        } else {
            col = shadeOpaque(p, n, rd, hit.y, sx, uLightMode);
        }
        // Smooth studio sweep fog so distant bench dissolves cleanly into the backdrop with zero harsh horizon
        if (hit.y < 0.5) {
            float fog = 1.0 - exp(-0.042 * max(hit.x - 2.6, 0.0) * max(hit.x - 2.6, 0.0));
            col = mix(col, bg, clamp(fog, 0.0, 0.96));
        }
    }

    // Add volumetric beam scattering clamped strictly to tSolid
    col += marchBeamVolume(ro, rd, tSolid, sx, uLightMode);

    if (uLightMode == 1) {
        col = vec3(dot(col, vec3(0.2126, 0.7152, 0.0722)));
    }
    return col;
}

void main() {
    // 2x rotated-grid supersampling for razor-sharp glass rims and reticle lines
    vec3 c0 = renderSample(gl_FragCoord.xy + vec2(-0.24, 0.18));
    vec3 c1 = renderSample(gl_FragCoord.xy + vec2( 0.24,-0.18));
    vec3 linear = max(vec3(0.0), 0.5 * (c0 + c1));

    // Gentle exposure & ACES filmic curve
    vec3 mapped = acesFilm(linear * 1.05);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
        srgb = vec3(g);
    }
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
