#version 300 es
// Anatomically sculpted human maxillary central incisor crown specimen on a
// dark studio stand. Demonstrates horizontal enamel growth ridges (perikymata),
// glossy wet enamel clearcoat, translucent bluish-amber incisal edge halo over
// subtle dentin mamelons, and warm yellow subsurface dentin core.
// uOpen (0..1) reveals a clean sagittal cutaway of enamel, dentin, and pulp.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;

// Material IDs
const float MAT_ENAMEL     = 1.0;
const float MAT_ROOT       = 2.0;
const float MAT_CUT_ENAMEL = 3.0;
const float MAT_CUT_DENTIN = 4.0;
const float MAT_PULP       = 5.0;
const float MAT_STAND_BASE = 6.0;
const float MAT_STAND_RING = 7.0;

// ---------- Safe Math & Noise ----------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
float safePow(float x, float e) { return pow(max(x, 0.0), e); }
vec3 safeNorm(vec3 v) { return v * inversesqrt(max(dot(v, v), 1e-12)); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float hash31(vec3 p) {
    uvec3 k = uvec3(ivec3(floor(p)));
    uint v = (k.x * 2246822519u) ^ (k.y * 3266489917u) ^ (k.z * 668265263u);
    v = (v ^ (v >> 13u)) * 2246822519u;
    return float(v >> 8u) / 16777216.0;
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), u.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float s = 0.0, a = 0.54;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.04 + vec2(11.3, -7.8);
        a *= 0.48;
    }
    return s;
}

// Hoskins hash, Quilez quadratic blends and tetrahedral normal,
// Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md and credit.md
// #shader-skin-lib-06-tooth-enamel-perikymata-and-dentin
float phase;
float bell(float x){return exp(-x*x);}
vec3 toToothSpace(vec3 p){return p-vec3(0,.395,0);}
float cejHeight(vec3 q){
    float x=q.x/.29;
    return -.036+.118*x*x-.022*x+.005*sin(25.*q.x);
}
float edge(float x){
    return .94-.009*x-.017*x*x-.039*smoothstep(.62,1.08,x)-.036*smoothstep(.84,1.12,-x)
       -.015*bell((x+.34)/.105)-.021*bell((x-.27)/.14)+.004*sin(10.*x);
}
// Continuous cervical flare. Labial and lingual contours have independent
// heights of contour. Three labial lobes merge towards the root.
float section(vec3 q,float inset){
    float y=q.y,t=sat((y+.05)/.99);
    float w=.22+.089*smoothstep(-.36,.16,y)+.091*smoothstep(-.10,.65,y)
          -.018*smoothstep(.67,.97,y);
    float x=(q.x+.024*t*t)/w;
    float lobe=bell((x+.36-.06*t)/.113)+.87*bell((x-.27-.064*t)/.14);
    float face=.195+.123*smoothstep(-.37,.21,y)-.157*t*t
              -(.010*lobe+.023*x*x+.003*sin(x*14.+t*6.))*smoothstep(.03,.53,t);
    float back=-.205-.085*smoothstep(-.4,.095,y)+.347*t
              -.07*bell((t-.23)/.15)+.038*bell(x/.59)*bell((t-.57)/.23);
    float d=smax(.044,.5*(face-back),.035);
    float z=(q.z-face+d)/max(.02,d-inset);
    x*=w/(w-inset);
    float k=2.+.68*smoothstep(-.1,.77,y);
    float a=abs(x)*(1.+.12*smoothstep(0.,1.,-z)*t);
    float b=abs(z);
    float norm=safePow(safePow(a,k)+safePow(b,k),1./k);
    float radial=(norm-1.)*max(.02,smin(w,d,.036)-inset);
    float h=y-cejHeight(q);
    radial-=.005*smoothstep(-.008,.02,h);
    return smax(radial,max(-.27-y,y-edge(x)),.061+.036*smoothstep(0.,1.,x));
}
float toothOuterSDF(vec3 q){return section(q,0.);}
float dentinCoreSDF(vec3 q){
    float t=sat(q.y+.05);
    float x=(q.x+.024*t*t)/.391;
    float cap=.827-.057*x*x-.036*bell((x+.33)/.13)-.055*bell((x-.24)/.14)-.023*x;
    float thick=.003+.079*smoothstep(0.,.63,q.y-cejHeight(q));
    // Thin chisel section needs a smaller inset along the labiolingual axis.
    thick*=1.-.39*smoothstep(.61,.85,t);
    return smax(section(q,thick),q.y-cap,.024);
}
float pulpChamberSDF(vec3 q){
    float u=smoothstep(-.33,.26,q.y);
    float v=smoothstep(.08,.64,q.y);
    vec2 r=vec2(.04+.093*u,.046+.037*u-.059*v);
    float z=q.z-.104*v-.008;
    return smax((length(vec2(q.x,z)/r)-1.)*r.y,q.y-.511-.045*bell((abs(q.x)-.083)/.03),.044);
}
float cutawayPlaneX(){return mix(.436,0.,smoothstep(0.,1.,uOpen));}
vec2 standSDF(vec3 p){
    float r=length(p.xz),y=p.y;
    float foot=smax(r-.519,abs(y-.047)-.047,.023);
    float stepD=smax(r-.474,abs(y-.109)-.021,.009);
    float socket=smax(r-.309,abs(y-.164)-.041,.013);
    float band=smax(r-.315,abs(y-.154)-.009,.004);
    float base=min(foot,min(stepD,socket));
    return band<base?vec2(band,MAT_STAND_RING):vec2(base,MAT_STAND_BASE);
}
// Distance-only Scene SDF
float mapDist(vec3 p) {
    // Cheap bounding box early-out
    vec3 bp = abs(p - vec3(0.0, 0.80, 0.0)) - vec3(0.66, 0.86, 0.66);
    float boxLB = length(max(bp, 0.0)) + min(max(bp.x, max(bp.y, bp.z)), 0.0);
    if (boxLB > 0.25) return boxLB;

    vec2 st = standSDF(p);

    vec3 q = toToothSpace(p);
    float dTooth = toothOuterSDF(q);

    // Apply sagittal cutaway when uOpen > 0.01
    if (uOpen > 0.01) {
        float cutX = cutawayPlaneX();
        float dCutPlane = q.x - cutX;
        dTooth = smax(dTooth, dCutPlane, 0.004);
        // Carve recessed 3D pulp chamber cavity on the exposed sagittal plane
        float dPulp = pulpChamberSDF(q);
        dTooth = smax(dTooth, -dPulp, 0.006);
    }

    return min(st.x, dTooth * 0.82);
}

// Material classification at hit point (called once per pixel)
float classifyMat(vec3 p) {
    vec2 st = standSDF(p);
    vec3 q = toToothSpace(p);
    float dOuter = toothOuterSDF(q);
    float dTooth = dOuter;
    float dCutPlane = -10.0;
    float dPulp = 10.0;

    if (uOpen > 0.01) {
        float cutX = cutawayPlaneX();
        dCutPlane = q.x - cutX;
        dTooth = smax(dOuter, dCutPlane, 0.004);
        dPulp = pulpChamberSDF(q);
        dTooth = smax(dTooth, -dPulp, 0.006);
    }

    if (st.x < dTooth * 0.82 + 0.001) return st.y;

    if (uOpen > 0.01) {
        // Inside recessed pulp chamber wall?
        if (-dPulp > max(dOuter, dCutPlane) - 0.004) return MAT_PULP;
        // On sagittal cut face?
        if (dCutPlane > dOuter - 0.004) {
            float dDent = dentinCoreSDF(q);
            float cejY = cejHeight(q);
            return (dDent > 0.0 && q.y > cejY) ? MAT_CUT_ENAMEL : MAT_CUT_DENTIN;
        }
    }

    float cejY = cejHeight(q);
    return (q.y >= cejY) ? MAT_ENAMEL : MAT_ROOT;
}

// ---------- Raymarch, Normal, Soft Shadow, AO ----------
vec3 calcNormal(vec3 p) {
    const float e = 0.00063;
    vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

float traceScene(vec3 ro, vec3 rd, float tMax) {
    float t = 0.004,prev=t;
    for (int i = 0; i < 168; i++) {
        float d = mapDist(ro + rd * t);
        if (d < 0.00015) {
            if(d<0.)for(int j=0;j<5;j++){
                float mid=.5*(prev+t);
                if(mapDist(ro+rd*mid)>0.)prev=mid;else t=mid;
            }
            return t;
        }
        prev=t;
        t += max(0.00006, d * 0.69);
        if (t > tMax) break;
    }
    return -1.0;
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax) {
    float res = 1.0;
    float t = 0.014;
    for (int i = 0; i < 36; i++) {
        float h = mapDist(ro + rd * t);
        res = min(res, clamp(6.0 * h / max(t, 0.01), 0.04, 1.0));
        if (res < 0.045) break;
        t += clamp(h * 0.85, 0.010, 0.16);
        if (t > tMax) break;
    }
    return res;
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 4; i++) {
        float h = 0.016 * float(i * i);
        float d = mapDist(p + n * h);
        occ += max(0.0, h - d) * sca;
        sca *= 0.65;
    }
    return clamp(1.0 - 2.7 * occ, 0.16, 1.0);
}

float grain(vec2 uv){return vnoise2(uv)-.5;}
vec3 enamel(vec3 q,vec3 n,float px){
    float h=q.y-cejHeight(q);
    float y=mix(h,q.y-.27*q.x*q.x,smoothstep(.0,.77,q.y));
    float g=y*(118.-49.*y)+.48*grain(vec2(y*29.,2.5*q.x))+1.51*grain(vec2(q.x*6.,y*9.))+.39*grain(vec2(28.*q.x,36.*y));
    float m=smoothstep(.0,.05,h)*(1.-smoothstep(.47,.9,q.y));
    // Raised growth fronts are most apparent where the surface is unworn.
    m*=smoothstep(.14,.55,fbm2(vec2(q.x*13.,y*17.)));
    float wave=sin(6.283185*g)+.32*sin(12.56637*g+.7);
    float slope=.055*m*wave*(.7+grain(vec2(q.x*21.,g*.55))+.75*grain(vec2(q.x*33.,g*.17)))*(1.-smoothstep(.2,.53,px*(118.-98.*y)));
    vec2 uv=vec2(q.x+.38*q.z,q.y);
    vec3 grad=vec3(.046*grain(uv*vec2(84,24)),-slope+.029*grain(uv*vec2(47,100)),0.);
    grad.xy+=.016*vec2(grain(uv*244.),grain(uv*242.+3.));
    return normalize(n+grad-n*dot(n,grad));
}
vec3 studio(vec3 r,float b){
    float a=atan(r.x,r.z+1.e-7);
    float box=bell((a+1.04)/(.27+b))*bell((r.y-.31)/(.62+b));
    float panel=bell((a+.39)/(.111+b))*bell((r.y-.461)/(.235+b));
    float strip=bell((a-1.75)/(.13+b))*bell((r.y-.23)/(.79+b));
    return vec3(.023,.038,.059)+box*vec3(11.,11.,12.)+panel*vec3(15.,16.,17.)+strip*vec3(5.,7.,9.)
        +vec3(2.,2.4,3.)*smoothstep(.77-b,1.,r.y);
}
vec3 shadeObject(vec3 p,vec3 n,vec3 v,float id,float px){
    vec3 q=toToothSpace(p);
    vec3 l=normalize(vec3(-.88,.7,.52));
    if(uLightMode==2)l=normalize(vec3(-1.,.21,.08));
    if(uLightMode==3)l=normalize(vec3(.32,.51,-1.));
    float ao=calcAO(p,n);
    float shadow=calcSoftShadow(p+.003*n,l,2.);
    vec3 N=n, col=vec3(0.);
    float weight=.04,blur=.18;
    float g=fbm2(q.xy*vec2(21.,10.))-.5;
    vec3 through=vec3(0.);
    if(id==MAT_ENAMEL){
        N=enamel(q,n,px);
        vec3 ray=refract(-v,n,.619);
        // Refracted ray probes distinguish warm dentin-backed enamel
        // from free enamel beyond the scalloped core.
        float core=1.;
        for(int j=1;j<=6;j++){
            vec3 probe=q+ray*(.038*float(j));
            core=min(core,max(dentinCoreSDF(probe),probe.x-cutawayPlaneX()));
        }
        float veil=smoothstep(-.013,.037,core+.028*g);
        float halo=bell((edge((q.x+.024)/.39)-q.y-.016)/.022);
        float depth=max(0.,dentinCoreSDF(q));
        col=mix(vec3(.84,.825,.76),vec3(.91,.58,.255),exp(-depth*vec3(16.,20.,24.)));
        col=mix(col,vec3(.183,.30,.428),veil*.88);
        col=mix(col,vec3(.88,.78,.52),halo*.76);
        col*=1.+.22*g+.095*grain(q.xy*vec2(87.,22.));
        through=(.036+.25*veil)*(uLightMode==3?2.1:.26)*vec3(1.,.68,.35);
        weight=.056;blur=.011;
    }else if(id==MAT_ROOT){
        col=vec3(.56,.386,.218)*(1.+.22*g+.10*grain(q.xy*170.));
        N=normalize(n+.033*vec3(grain(q.xy*111.),grain(q.xy*169.),0));
    }else if(id==MAT_CUT_DENTIN){
        float f=smoothstep(.0,.16,pulpChamberSDF(q));
        col=mix(vec3(.55,.21,.054),vec3(.97,.659,.289),f)*(1.+.14*grain(vec2(q.y*245.+q.z*17.,q.z*14.)));
    }else if(id==MAT_CUT_ENAMEL){
        col=vec3(.77,.834,.883)*(1.+.11*grain(vec2(q.y*166.+q.z*102.,q.z*17.)));
    }else if(id==MAT_PULP){
        col=vec3(.59,.089,.079)*(.9+.45*grain(q.yz*52.));
    }else{
        float brush=grain(vec2(34.*length(p.xz),540.*p.y)+p.xz*5.);
        vec3 metal=id==MAT_STAND_RING?vec3(.53,.318,.159):vec3(.045,.068,.089);
        vec3 r=reflect(-v,n);
        vec3 env=studio(r,.31)*.21+vec3(.23);
        env*=1.-.78*smoothstep(.6,.99,r.y)*bell(length(p.xz)/.32);
        return metal*(env+.24*shadow*max(dot(n,l),0.))*ao*(1.+.32*brush);
    }
    float nd=dot(N,l);
    float f=weight+(.48-weight)*safePow(1.-sat(dot(N,v)),5.);
    vec3 fill=vec3(.053,.075,.109)+vec3(.23,.265,.32)*max(dot(N,normalize(vec3(1.,.32,-.51))),0.);
    vec3 diffuse=col*(fill+vec3(.86,.8,.74)*shadow*sat((nd+.27)/1.27));
    if(id==MAT_CUT_DENTIN||id==MAT_CUT_ENAMEL){
        diffuse+=col*vec3(.24,.2,.16);
        weight=.012;
    }
    if(id==MAT_PULP){diffuse+=col*.13;weight=.009;}
    vec3 spec=studio(reflect(-v,N),blur)*f*(.64+.36*shadow);
    return ao*(diffuse+through+spec);
}
vec3 renderSample(vec2 offset){
    bool macro=uCamMode==1;
    float angle=.27+.34*cos(phase)+.74*sat(uOpen);
    vec3 target=macro?vec3(-.078,1.071,.21):vec3(0,.605,0);
    vec3 eye=target+vec3(3.45*sin(angle),.63+.17*sin(phase),3.45*cos(angle));
    vec3 fwd=normalize(target-eye),right=normalize(cross(fwd,vec3(0,1,0))),up=cross(right,fwd);
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)/uResolution.y;
    float size=macro?.67:1.75;
    vec3 rd=normalize(3.49*fwd+size*(uv.x*right+uv.y*up));
    float floorT=rd.y<-.001?min(FAR,-eye.y/rd.y):FAR;
    float t=traceScene(eye,rd,floorT);
    if(t>0.){
        vec3 p=eye+t*rd;
        return shadeObject(p,calcNormal(p),-rd,classifyMat(p),size/uResolution.y);
    }
    vec3 bg=vec3(.005,.01,.021)+vec3(.029,.054,.079)*bell(length(uv+vec2(.24,.03))/.61);
    if(floorT<FAR){
        vec3 lamp=uLightMode==3?vec3(.32,.51,-1.):vec3(-.88,.7,.52);
        vec3 p=eye+rd*floorT;
        float d=length(p.xz);
        vec2 axis=normalize(lamp.xz);
        vec2 uvS=vec2(-dot(axis,p.xz),dot(vec2(axis.y,-axis.x),p.xz));
        float castShadow=bell((uvS.x-.78)/.92)*bell(uvS.y/(.37+.27*max(0.,uvS.x)));
        float sh=(1.-.84*castShadow)*smoothstep(.475,.65,d);
        vec3 floorColor=vec3(.041,.058,.074)*(.16+.84*sh)*smoothstep(.45,.72,d);
        bg=mix(bg,floorColor,1.-smoothstep(.8,3.5,d));
    }
    return bg;
}
// ACES Filmic Tone Mapping
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(vec3(
        (x.r * (a * x.r + b)) / max(x.r * (c * x.r + d) + e, 1e-5),
        (x.g * (a * x.g + b)) / max(x.g * (c * x.g + d) + e, 1e-5),
        (x.b * (a * x.b + b)) / max(x.b * (c * x.b + d) + e, 1e-5)
    ), 0.0, 1.0);
}

void main() {
    phase=2.*PI*fract(uTime/3.);
    // 2x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-0.24,  0.18));
    vec3 c1 = renderSample(vec2( 0.24, -0.18));
    vec3 lin = 0.5 * (c0 + c1);

    // Subtle studio vignette
    vec2 q = gl_FragCoord.xy / max(uResolution, vec2(1.0)) - 0.5;
    lin *= (1.0 - 0.16 * dot(q, q));

    vec3 mapped = acesToneMap(lin * 0.88);
    vec3 srgb = pow(max(mapped, vec3(0.0)), vec3(1.0 / 2.2));
    if(uLightMode==1) srgb=vec3(dot(srgb,vec3(.299,.587,.114)));
    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
