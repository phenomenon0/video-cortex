#version 300 es
// Thermal 08 | Incandescent coiled tungsten filament. See credit.md and THIRD_PARTY_NOTICES.md.
// Hoskins hash, Quilez distance primitives and tetrahedral normal, Narkowicz filmic curve.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
const float TWO_PI = 6.28318530718;

// Material IDs
const int MAT_BENCH = 0;
const int MAT_PLINTH = 1;
const int MAT_BRASS = 2;
const int MAT_STEM = 3;
const int MAT_LEAD = 4;
const int MAT_FILAMENT = 5;

// -----------------------------------------------------------------------------
// Noise & utility helpers
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * noise2(p);
        p = m * p * 2.03;
        a *= 0.5;
    }
    return s;
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// -----------------------------------------------------------------------------
// SDF primitives
// -----------------------------------------------------------------------------
float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - r;
}

float sdCappedCylinder(vec3 p, float h, float r) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdTorus(vec3 p, vec2 t) {
    vec2 q = vec2(length(p.xz) - t.x, p.y);
    return length(q) - t.y;
}


float sq(float a){ return a*a; }
float drive;
const vec3 ARCH_CENTER=vec3(0,1.39,0);
const float ARCH_RADIUS=.39;
const float coil=.031, wire=.0053, turns=32.;
// The arclength per radian varies from inner to outer edge of the bend.
float sdCoiledFilament(vec3 p,out float s){
    vec3 q=p-ARCH_CENTER;
    float a=atan(max(0.,q.y),q.x+1e-9);
    float r=length(vec2(q.x,max(q.y,0.)));
    vec2 v=vec2(r-ARCH_RADIUS,q.z);
    s=a/PI;
    float bound=length(vec2(length(v)-coil,min(q.y,0.)))-wire;
    if(bound>.018)return bound;
    float psi=atan(v.y,v.x+1e-9);
    float delta=mod(psi-2.*turns*a+PI,TWO_PI)-PI;
    float pitch=r/(2.*turns);
    float along=delta*pitch*coil/length(vec2(coil,pitch));
    float angle=a+delta/(2.*turns);
    s=clamp(angle/PI,0.,1.);
    float d=length(vec3(length(v)-coil,along,min(q.y,0.)))-wire;
    if(angle<0.||angle>PI)d=length(vec3(abs(q.x)-ARCH_RADIUS-coil,q.yz))-wire;
    return d*.76;
}
// Brass E26 screw base + dark porcelain/bronze studio plinth
float sdBaseAssembly(vec3 p, out int matId) {
    // 1. Dark porcelain/bronze studio socket plinth (y = 0.0 .. 0.13)
    float rPlinth = 0.47 - 0.04 * smoothstep(0.02, 0.12, p.y);
    float dPlinth = sdCappedCylinder(p - vec3(0.0, 0.065, 0.0), 0.065, rPlinth) - 0.012;
    // Recessed lip at top of plinth
    float dLip = sdTorus(p - vec3(0.0, 0.13, 0.0), vec2(0.39, 0.022));
    dPlinth = smin(dPlinth, dLip, 0.015);

    // 2. Vintage threaded brass E26 screw shell (y = 0.13 .. 0.63)
    float rXZ = length(p.xz);
    float ang = atan(p.z, p.x+1e-9);

    // Smooth helical Edison screw thread ridges between y = 0.16 and y = 0.52
    float threadMask = smoothstep(0.15, 0.19, p.y) * (1.-smoothstep(.49,.54,p.y));
    float threadWave = sin(p.y * 62.0 + ang);
    float rBrass = 0.338 + 0.021 * threadWave * threadMask;
    // Slight flare at the rolled upper brass collar (y = 0.54 .. 0.63)
    rBrass += 0.024 * smoothstep(0.52, 0.60, p.y);

    float dBrassShell = max(rXZ - rBrass, max(0.13 - p.y, p.y - 0.625));
    // Rolled bead ring at top of brass neck where glass meets metal
    float dCollarBead = sdTorus(p - vec3(0.0, 0.615, 0.0), vec2(0.358, 0.020));
    // Subtle decorative knurled ring at base of brass shell
    float dLowerRing = sdTorus(p - vec3(0.0, 0.155, 0.0), vec2(0.355, 0.018));
    float dBrass = smin(dBrassShell * 0.56, dCollarBead, 0.012);
    dBrass = smin(dBrass, dLowerRing, 0.012);

    if (dPlinth < dBrass) {
        matId = MAT_PLINTH;
        return dPlinth;
    } else {
        matId = MAT_BRASS;
        return dBrass;
    }
}

// Internal glass stem press & central arbor
float sdGlassStem(vec3 p) {
    // Flared lower glass trumpet rising from brass collar
    float yNorm = clamp((p.y - 0.60) / 0.34, 0.0, 1.0);
    float rFlare = mix(0.21, 0.068, smoothstep(0.0, 0.75, yNorm));
    // Flattened stem pinch near y = 0.85..0.98
    float pinchMask = smoothstep(0.72, 0.92, p.y);
    vec3 qPinch = p;
    qPinch.z *= mix(1.0, 1.85, pinchMask);
    float dTrumpet = max(length(qPinch.xz) - rFlare, max(0.60 - p.y, p.y - 0.96)) * 0.65;

    // Central glass arbor rod up to the anchor button
    float dRod = sdCapsule(p, vec3(0.0, 0.92, 0.0), vec3(0.0, 1.18, 0.0), 0.028);
    // Glass anchor bead at top of arbor
    float dBead = length(p - vec3(0.0, 1.19, 0.0)) - 0.048;

    return smin(smin(dTrumpet, dRod, 0.025), dBead, 0.020);
}


float sdLeadWires(vec3 p){
    vec3 q=vec3(abs(p.x),p.yz);
    vec3 knee=vec3(.421,1.116,0);
    vec3 end=vec3(.421,1.39,0);
    float d=sdCapsule(q,vec3(.042,.876,0),knee,.0105);
    d=smin(d,sdCapsule(q,knee,end,.0105),.012);
    d=min(d,sdCappedCylinder(q-end+vec3(0,.018,0),.016,.015)-.003);
    d=min(d,sdCapsule(q,vec3(.042,.68,0),vec3(.042,.876,0),.007));
    // Suspended ring tangent to the winding at the crown.
    float rod=sdCapsule(p,vec3(0,1.2,0),vec3(0,1.740,0),.004);
    float eye=length(vec2(length(p.yz-vec2(1.78,0))-.040,p.x))-.0038;
    return min(d,min(rod,eye));
}
// Hero solid SDF (everything except bench and clear outer glass envelope)
float mapHeroDetail(vec3 p, out int matId, out float filS) {
    int baseMat;
    float d = sdBaseAssembly(p, baseMat);
    matId = baseMat;
    filS = 0.5;

    // Bounding sphere quick-skip for upper interior hardware
    if (p.y > 0.52) {
        float dStem = sdGlassStem(p);
        if (dStem < d) {
            d = dStem;
            matId = MAT_STEM;
        }

        float dLeads = sdLeadWires(p);
        if (dLeads < d) {
            d = dLeads;
            matId = MAT_LEAD;
        }

        float sTmp;
        float dFil = sdCoiledFilament(p, sTmp);
        if (dFil < d) {
            d = dFil;
            matId = MAT_FILAMENT;
            filS = sTmp;
        }
    }
    return d;
}

float mapHero(vec3 p) {
    int m;
    float s;
    return mapHeroDetail(p, m, s);
}

float mapScene(vec3 p) {
    return min(p.y, mapHero(p));
}

// -----------------------------------------------------------------------------
// Vintage Edison ST64 Clear Glass Bulb Envelope SDF
// -----------------------------------------------------------------------------

float sdGlassBulb(vec3 p){
    float r=length(p.xz);
    float neck=.35+.434*smoothstep(.68,1.59,p.y);
    float body=p.y<1.59?max((r-neck),.605-p.y):length(vec2(r,p.y-1.59))-.784;
    float pip=sdCapsule(p,vec3(0,2.36,0),vec3(0,2.424,0),.015);
    return smin(body,pip,.062)*.78;
}
// Unit-weight tetrahedral normals (Zero-bug rule #1)
// -----------------------------------------------------------------------------
vec3 calcNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * e) +
        k.yyx * mapScene(p + k.yyx * e) +
        k.yxy * mapScene(p + k.yxy * e) +
        k.xxx * mapScene(p + k.xxx * e)
    );
}

vec3 calcGlassNormal(vec3 p) {
    const float e = 0.0012;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * sdGlassBulb(p + k.xyy * e) +
        k.yyx * sdGlassBulb(p + k.yyx * e) +
        k.yxy * sdGlassBulb(p + k.yxy * e) +
        k.xxx * sdGlassBulb(p + k.xxx * e)
    );
}

// -----------------------------------------------------------------------------
// Hero-only soft shadow (Zero-bug rule #3: no ph, bias 0.014, tMin 0.025, step max(h,0.015))
// -----------------------------------------------------------------------------
float softShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t);
        if (h < 0.0008) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.02 + 0.045 * float(i);
        float d = mapScene(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.72;
    }
    return clamp(1.0 - 2.6 * occ, 0.15, 1.0);
}

// -----------------------------------------------------------------------------
float traceScene(vec3 ro, vec3 rd, float tMax) {
    float t = 0.0;
    for (int i = 0; i < 128; i++) {
        vec3 p = ro + rd * t;
        float h = mapScene(p);
        if (h < 0.00016) return t;
        t += h;
        if (t > tMax) break;
    }
    return -1.0;
}

float traceGlass(vec3 ro, vec3 rd, float tStart, float tMax) {
    float t = tStart;
    for (int i = 0; i < 96; i++) {
        vec3 p = ro + rd * t;
        float h = sdGlassBulb(p);
        if (abs(h) < 0.00016) return t;
        t += abs(h) * 0.85;
        if (t > tMax) break;
    }
    return -1.0;
}

// -----------------------------------------------------------------------------
// ACES Filmic Tone Mapping (Zero-bug rule #4: hero lum 10-248, 0% black/clipped)
// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    // Gentle highlight shoulder so incandescent core stays luminous white-gold without flat clipping
    x = x / (1.0 + x * 0.045);
    vec3 mapped = (x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14);
    // Keep strictly within [0.0, 0.94] linear so sRGB stays cleanly below 248 (0% clipped)
    return clamp(mapped * 0.935, 0.0, 0.94);
}

// -----------------------------------------------------------------------------
vec3 key;
vec3 studio(vec3 d,float blur){
    vec3 light=vec3(.016,.021,.032)*(.6+.55*d.y);
    vec3 axis=normalize(cross(key,vec3(0,1,0)));
    float x=dot(axis,d),y=dot(d,cross(axis,key));
    float panel=(1.-smoothstep(.086,.10+blur,abs(x)))*(1.-smoothstep(.52,.56+blur,abs(y)))*max(dot(d,key),0.);
    float edge=exp(-sq((x-.15)/(.012+blur)))*smoothstep(.69,.91,dot(d,key));
    light+=vec3(.88,.94,1.)*(panel*2.1+edge*1.6);
    light+=vec3(.52,.71,1.)*exp(-sq((d.z+.40)/(.058+blur)))*smoothstep(.38,.86,d.x)*3.;
    light+=vec3(1.,.78,.53)*exp(-sq((d.z+.72)/(.11+blur)))*smoothstep(.25,.63,-d.x)*1.4;
    light+=vec3(.88,.91,1.)*smoothstep(.81,.99,d.y)*.65;
    return light;
}
vec3 source(float s){
    float ends=min(s,1.-s);
    float h=drive*(1.-.64*exp(-ends*17.))*(1.-.22*exp(-sq((s-.5)*27.)));
    return vec3(3.8*h*h,1.46*h*h*h*h,.62*h*h*h*h*h*h);
}
vec3 positionOnArc(float s){
    return ARCH_CENTER+ARCH_RADIUS*vec3(cos(PI*s),sin(PI*s),0.);
}
vec3 glow(vec3 ro,vec3 ray){
    vec3 c=vec3(0);
    for(int i=0;i<40;i++){
        float s=(float(i)+.5)/40.;
        vec3 v=positionOnArc(s)-ro;
        float r=length(cross(v,ray));
        c+=source(s)*(.020*exp(-sq(r/.052))+.0019*exp(-r*5.8));
    }
    return c;
}
vec3 heatLight(vec3 p,vec3 n,vec3 r){
    vec3 c=vec3(0);
    for(int i=0;i<16;i++){
        float s=(float(i)+.5)/16.;
        vec3 v=positionOnArc(s)-p;
        float d=dot(v,v);
        vec3 l=v*inversesqrt(d+.000001);
        float spec=pow(max(0.,dot(l,r)),32.);
        c+=source(s)*(.0025*max(dot(n,l),0.)+.021*spec)/(d+.044);
    }
    return c;
}
vec3 shade(vec3 p,vec3 ray,vec3 bg){
    int id;float s;
    float d=mapHeroDetail(p,id,s);
    bool floorHit=p.y<d+.0005;
    vec3 n=floorHit?vec3(0,1,0):calcNormal(p);
    float ao=calcAO(p,n);
    vec3 r=reflect(ray,n);
    float facing=clamp(dot(-ray,n),0.,1.);
    if(uLightMode==1){
        float sh=softShadow(p+n*.014,key,4.,11.);
        if(floorHit)return mix(vec3(.022+.087*sh)*ao,bg,smoothstep(1.,5.,length(p.xz)));
        return vec3((.07+.39*max(dot(n,key),0.)*sh+.05*(1.-facing))*ao);
    }
    if(floorHit){
        float rad=length(p.xz);
        float grain=noise2(p.xz*vec2(35,390));
        float shadow=softShadow(p+n*.014,key,4.,8.);
        float pool=smoothstep(.4,.82,rad)*exp(-.86*rad);
        vec3 c=vec3(.018,.024,.034)*(.5+shadow)*(.73+.47*grain);
        c+=source(.36)*pool*(.041+.022*grain);
        c+=vec3(.06,.046,.025)*exp(-sq(p.x*3.)-sq(p.z*.87))*(.3+grain);
        return mix(c*smoothstep(.438,.61,rad),bg,smoothstep(1.2,5.,rad));
    }
    vec3 hot=heatLight(p,n,r);
    if(id==MAT_FILAMENT){
        vec3 q=p-ARCH_CENTER;
        float outer=dot(n,normalize(q-positionOnArc(s)+ARCH_CENTER+vec3(.00001)));
        float back=smoothstep(-.022,.022,q.z);
        return source(s)*(.19+.81*back)*(.62+.38*facing)*(.85+.15*outer)+.095*studio(r,.23)*ao;
    }
    if(id==MAT_STEM){
        float f=.065+.8*pow(1.-facing,3.);
        vec3 internal=reflect(ray,normalize(n*vec3(.91,1.12,.92)));
        float seal=1.-smoothstep(.003,.009,abs(abs(p.x)-.042));
        return bg*.64+studio(r,.035)*f+hot*(.26+f)+studio(internal,.015)*.062+seal*vec3(.09,.051,.023)*(1.-smoothstep(.86,.89,p.y));
    }
    float a=atan(p.z,p.x+1e-7);
    float grain=noise2(vec2(a*23.,p.y*369.))-.5;
    float age=fbm2(vec2(a*5.,p.y*47.));
    float marks=noise2(vec2(a*127.,p.y*177.))-.5;
    n=normalize(n+vec3(.026*marks,.043*grain,.02*marks));
    r=reflect(ray,n);
    vec3 env=studio(r,.066+.13*age);
    if(id==MAT_LEAD)return (studio(r,.29)*.31+hot*.55+vec3(.042))*ao;
    if(id==MAT_PLINTH)return (.046*env+.11*hot+vec3(.013,.012,.014))*(1.+.19*marks)*ao;
    vec3 brass=mix(vec3(.38,.14,.04),vec3(.88,.54,.20),age);
    float cavity=smoothstep(.312,.358,length(p.xz));
    return brass*(env*.63+hot+.056)*(.37+.63*cavity)*(1.+.42*grain+.24*marks)*ao;
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 ro=macro?vec3(.88,1.84,1.52):vec3(1.37,1.71,5.45);
    vec3 target=macro?vec3(0,1.535,0):vec3(0,1.21,0);
    vec3 w=normalize(target-ro),u=normalize(cross(w,vec3(0,1,0))),v=cross(u,w);
    vec3 ray=normalize(w*(macro?2.13:1.96)+uv.x*u+uv.y*v);
    vec3 bg=mix(vec3(.006,.008,.014),vec3(.032,.048,.074),exp(-sq((uv.x+.31)*1.82)-sq((uv.y-.1)*2.66)));
    float t=traceScene(ro,ray,21.);
    vec3 c=bg;
    if(t>0.)c=shade(ro+t*ray,ray,bg);
    float tg=traceGlass(ro,ray,.05,t>0.?t:12.);
    if(tg>0.){
        vec3 p=ro+tg*ray;
        vec3 n=calcGlassNormal(p);
        float edge=1.-clamp(dot(n,-ray),0.,1.);
        float f=.042+.91*pow(edge,5.);
        vec3 refl=studio(reflect(ray,n),.009);
        c=c*(1.-.76*f)+refl*f+vec3(.054,.083,.10)*pow(edge,3.);
        c+=source(.32)*(.001+.042*pow(edge,4.))*exp(-sq((p.y-1.49)*1.75));
    }
    if(uLightMode!=1)c+=glow(ro,ray);
    else c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(acesToneMap(max(c,vec3(.004))),vec3(1./2.2));
}
void main(){
    key=normalize(uLightMode==2?vec3(-1,.1,.1):uLightMode==3?vec3(-.45,.32,-1):vec3(-.91,.49,.28));
    float phase=TWO_PI*fract(uTime/3.);
    drive=(.21+.79*(.5-.5*cos(phase+.42)))*mix(1.,.45,clamp(uOpen,0.,1.));
    if(uLightMode==1)drive=0.;
    vec2 p=gl_FragCoord.xy-.5*uResolution;
    float h=min(uResolution.y,uResolution.x*.87);
    vec2 o=vec2(.125,.375),b=vec2(.375,-.125);
    fragColor=vec4(.25*(render((p-o)/h)+render((p+o)/h)+render((p-b)/h)+render((p+b)/h)),1.);
}
