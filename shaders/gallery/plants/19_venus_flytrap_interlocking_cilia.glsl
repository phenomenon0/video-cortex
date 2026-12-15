#version 300 es
// Hash without Sine adapted from David Hoskins. See THIRD_PARTY_NOTICES.md.
// Quadratic smin, capsule primitives, tetrahedral SDF normals, and soft shadow
// clearance-to-travel adapted from Inigo Quilez.
// ACES Filmic tone mapping curve adapted from Krzysztof Narkowicz.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-19-venus-flytrap-interlocking-cilia
//
// Venus Flytrap Interlocking Cilia (Dionaea muscipula)
// ===================================================
// Snap-buckling bilobed carnivorous leaf trap on a winged petiole against defocused
// wetland foliage. Opposite marginal cilia carry a nominal half-pitch (+0.5)
// angular phase offset so opposing curved teeth weave cleanly past one another without
// intersecting as the lobes snap-buckle from convex-cocked to a concave cage bowl,
// enclosing six tapered mechanosensory trigger hairs on the ruby-crimson lamina.
//
// Standard Uniforms (renders a complete hero frame with uResolution alone):
//   uResolution - viewport dimensions in pixels
//   uTime       - elapsed seconds (3.0 s snap-and-recock loop; hero sampled at t = 1.2)
//   uOpen       - 0.0 = animated snap cycle; 1.0 = wide convex-cocked open state
//   uLightMode  - 0 = Hero, 1 = Neutral Grayscale (R==G==B), 2 = Grazing, 3 = Backlit SSS
//   uCamMode    - 0 = Hero 3/4 view, 1 = ~2.5x Macro interlocking cilia & cavity view

precision highp float;
precision highp int;

uniform vec2  uResolution;
uniform float uTime;
uniform float uOpen;
uniform int   uLightMode;
uniform int   uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// --- Utility & Procedural Noise (Hoskins Hash without Sine) ---

float sat(float x) {
    return clamp(x, 0.0, 1.0);
}

vec3 sat(vec3 x) {
    return clamp(x, 0.0, 1.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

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

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = p * 2.07 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return v;
}

// Organic cellular dots / moss tufts
float cellBumps(vec2 p) {
    vec2 n = floor(p);
    vec2 f = p - n;
    float dMin = 8.0;
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 g = vec2(float(i), float(j));
            vec2 o = vec2(hash12(n + g), hash12(n + g + vec2(37.1, 91.7)));
            vec2 r = g + (0.15 + 0.70 * o) - f;
            dMin = min(dMin, dot(r, r));
        }
    }
    return sat(1.0 - sqrt(dMin));
}

// --- SDF Primitives & Smooth Booleans (Inigo Quilez) ---

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdCapsule(vec3 p, vec3 a, vec3 b, float r) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = sat(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    return length(pa - ba * h) - r;
}

float sdTaperedCapsule(vec3 p, vec3 a, vec3 b, float r1, float r2, out float hOut) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = sat(dot(pa, ba) / max(dot(ba, ba), 1e-6));
    hOut = h;
    return length(pa - ba * h) - mix(r1, r2, h);
}

// --- Trap Kinematics & Anatomy Constants ---

const float LOBE_LZ     = 0.54;
const float LOBE_W0     = 0.428;
const int   CILIA_HALF  = 7;     // 15 cilia per lobe (-7 .. +7)
const float CILIA_SPAN  = 1.08;  // Half-angle span along rim leaving clean apex & basal notches
const float CILIA_DPHI  = (2.0 * CILIA_SPAN) / 14.0;

float openAng,buckle,ciliaTilt;
void pose(){
    float t=3.*fract(uTime/3.);
    float c=(.12*smoothstep(.25,1.12,t)+.88*smoothstep(.996,1.378,t))
            *(1.-smoothstep(1.75,2.98,t))*(1.-sat(uOpen));
    openAng=mix(.96,.122,c);
    buckle=mix(-.32,1.,smoothstep(.1,.83,c));
    ciliaTilt=mix(.54,.79,c);
}
float blade(float u,float z,float w,float bend){
    float x=sat(u/w);
    return -.274*bend*x*max(0.,1.-z*z-x*x);
}

// Evaluate one half-trap lobe (side = +1.0 right, -1.0 left), its 15 phase-offset cilia,
// and its 3 inner trigger hairs.
// matCode: 2 = lobe (blends outer green / rim / inner crimson via auxData), 4 = cilia, 5 = trigger hairs
float sdTrapHalf(
    vec3 tp,
    float side,
    float openAng,
    float buckle,
    float ciliaTilt,
    out int matCode,
    out vec4 auxData // x: dOuter, y: uNorm, z: zNorm, w: nRel (lobe) or param 0..1 (cilia/hair)
) {
    // Midrib bows slightly downward at center for organic boat-keel silhouette
    float znMid = clamp(tp.z / LOBE_LZ, -1.2, 1.2);
    float midSag = -0.050 * (1.0 - znMid * znMid);

    // Mirror X into lobe-local positive side (+1 right, -1 left)
    vec3 q = vec3(tp.x * side, tp.y - midSag, tp.z);

    float sa = sin(openAng);
    float ca = cos(openAng);
    float u = q.x * sa + q.y * ca;
    float n = -q.x * ca + q.y * sa;
    float z = q.z;

    float zn = clamp(z / LOBE_LZ, -1.0, 1.0);
    float wMax = max(LOBE_W0 * (1.0 + 0.07 * zn), 0.05);

    // Smooth D-shaped elliptical boundary in (u, z) anchored cleanly inside midrib
    float x=max(0.,u)/wMax;
    float dOuter=(length(vec2(x,z/LOBE_LZ))-1.)*.454;
    float un=sat(x*inversesqrt(max(.001,1.-zn*zn)));
    float nSurf=blade(u,zn,wMax,buckle);
    float ripple=.0028*sin(zn*17.+side+5.*x)+.0016*sin(zn*31.-7.*x);
    nSurf+=ripple*smoothstep(.03,.19,x)*(1.-smoothstep(-.09,-.005,dOuter));
    float phiApprox=atan(z/LOBE_LZ,max(u,.02)/wMax);
    float phaseOffset=side<0. ? .5 : 0.;
    float rim=(dOuter+.015)/.018;
    float lip=exp(-rim*rim)*smoothstep(.01,.08,u);
    float nRel=n-nSurf;
    float thick=.008+.007*lip+.003*(1.-un);
    float dLobe=length(max(vec2(dOuter+.006,abs(nRel)-thick+.006),0.))-.006;
    dLobe=max(dLobe,-u-.002);

    // --- Interlocking Marginal Cilia (half-pitch phase offset, parabolic taper) ---
    float fIdx = (phiApprox / CILIA_DPHI) - phaseOffset;
    int iCenter = int(clamp(round(fIdx), float(-CILIA_HALF), float(CILIA_HALF)));

    float dCilia = 1e5;
    float bestCiliaT = 0.0;

    for (int k = -1; k <= 1; k++) {
        int idx = clamp(iCenter + k, -CILIA_HALF, CILIA_HALF);
        float seed=float(idx)*19.3+side*7.1;
        float jitter=hash11(seed)-.5;
        float phi = (float(idx)+phaseOffset+.062*sin(float(idx)*2.1)+.054*jitter)*CILIA_DPHI;
        if (abs(phi) > CILIA_SPAN + 0.09) continue;

        float cP = cos(phi);
        float sP = sin(phi);
        float zBase = LOBE_LZ * sP;
        float wBase = LOBE_W0 * (1.0 + 0.07 * sP);
        float uBase = wBase * cP;

        vec2 rimN2 = normalize(vec2(cP / max(wBase, 0.1), sP / LOBE_LZ));
        vec3 basePos = vec3(uBase, 0.0, zBase);
        float tilt=ciliaTilt+.095*jitter;
        vec3 fwd=vec3(rimN2.x*cos(tilt),sin(tilt),rimN2.y*cos(tilt));
        vec3 bendDir=vec3(-rimN2.x*sin(tilt),cos(tilt),-rimN2.y*sin(tilt));
        float lenScale=1.-.41*phi*phi;
        float cLen=(.306+.046*(hash11(seed+3.)-.5))*lenScale;
        // Closest point on a parabolic spine, including its embedded foot.
        vec3 dp=vec3(u,n,z)-basePos;
        float bow=(.083+jitter*.034)*lenScale;
        float ax=dot(dp,fwd),by=dot(dp,bendDir);
        float v=clamp(ax/cLen,-.04,1.);
        for(int j=0;j<2;j++){
            float slope=2.*bow*v;
            v=clamp(v-((cLen*v-ax)*cLen+(bow*v*v-by)*slope)/
                    (cLen*cLen+slope*slope),-.04,1.);
        }
        float radius=.001+.009*(1.-v)+.010*exp(-max(v,0.)*15.);
        float dOne=length(dp-fwd*(v*cLen)-bendDir*(bow*v*v))-radius;
        if(dOne<dCilia){dCilia=dOne;bestCiliaT=max(0.,v);}
    }

    // Smooth organic fillet blending the flared root into the scalloped nectar rim
    float dLobeCilia = smin(dLobe, dCilia, 0.012);

    // --- 3 Mechanosensory Trigger Hairs on Inner Crimson Face ---
    float dHairs = 1e5;
    float bestHairT = 0.0;
    for (int j = 0; j < 3; j++) {
        vec2 hz = (j == 0) ? vec2(0.18, -0.145) :
                  (j == 1) ? vec2(0.18,  0.145) :
                             vec2(0.285, 0.000);
        float hZn = clamp(hz.y / LOBE_LZ, -0.95, 0.95);
        float hW=LOBE_W0*(1.+.07*hZn);
        float hNSurf=blade(hz.x,hZn,hW,buckle);
        vec3 hBase=vec3(hz.x,hNSurf+.008,hz.y);
        float localSlope=-buckle*.274/hW*(1.-hZn*hZn-3.*hz.x*hz.x/(hW*hW));
        vec3 hDir = normalize(vec3(-localSlope, 1.0, (j == 2 ? 0.0 : (j == 0 ? -0.07 : 0.07))));
        vec3 hTip = hBase + hDir * 0.081;

        float hParam;
        float dShaft = sdTaperedCapsule(vec3(u, n, z), hBase, hTip, 0.0048, 0.00095, hParam);
        float dPapilla = length(vec3(u, n, z) - hBase) - 0.008;
        float dOneHair = smin(dShaft, dPapilla, 0.004);
        if (dOneHair < dHairs) {
            dHairs = dOneHair;
            bestHairT = hParam;
        }
    }

    float dFinal = min(dLobeCilia, dHairs);
    auxData = vec4(dOuter, un, zn, nRel);

    if (dHairs < dLobeCilia - 0.0005) {
        matCode = 5;
        auxData.w = bestHairT;
    } else if (dCilia < dLobe - 0.002) {
        matCode = 4;
        auxData.w = bestCiliaT;
    } else {
        matCode = 2; // Smoothly blends inner crimson vs outer green in shading via nRel & dOuter
    }

    return dFinal;
}

// Curved midrib continues into the cupped, winged petiole.
float mapScene(vec3 p,out int matId,out vec4 auxOut){
    float z=clamp(p.z,-.54,.54);
    float keel=length(vec3(p.x,p.y+.05*(1.-z*z/.2916),p.z-z))-(.022-.013*z);
    float t=max(0.,-p.z-.54);
    float w=.023+.189*smoothstep(.015,.64,t);
    float f=p.x/w;
    float h=p.y+.99*t+.22*t*t-.012*min(f*f,1.)*smoothstep(0.,.47,t);
    float stalk=length(vec3(max(abs(p.x)-w,0.),h*.62,max(p.z+.54,0.)))-.013-.009*exp(-f*f*12.);
    float dPet=smin(keel,stalk,.022);
    int mr,ml;vec4 ar,al;
    float a=sdTrapHalf(p,1.,openAng,buckle,ciliaTilt,mr,ar);
    float b=sdTrapHalf(p,-1.,openAng,buckle,ciliaTilt,ml,al);
    matId=a<b?mr:ml;auxOut=a<b?ar:al;
    if(dPet<min(a,b)){matId=1;auxOut=vec4(p.x,p.z,f,h);}
    return smin(dPet,min(a,b),.014);
}

float mapDist(vec3 p) {
    int m;
    vec4 a;
    return mapScene(p, m, a);
}

// Unit-sign tetrahedral SDF normals (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Clearance-to-travel soft shadow (Inigo Quilez), no ph banding
float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.005;
    for (int i = 0; i < 42; i++) {
        float h = mapDist(ro + rd * t);
        if (h < 0.0008) return 0.0;
        res = min(res, k * h / t);
        t += max(h * 0.74, 0.0015);
        if (t > tMax) break;
    }
    return sat(res);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.018 + 0.055 * float(i);
        float d = mapDist(p + h * n);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 2.1 * occ);
}

// Conservative raymarcher with 5-step binary bisection on overshoot
float raymarch(vec3 ro, vec3 rd, float tMax, out int matId, out vec4 auxOut) {
    float t = 1.65;
    matId = -1;
    auxOut = vec4(0.0);

    float prevT = t;

    for (int i = 0; i < 224; i++) {
        vec3 p = ro + rd * t;
        int m;
        vec4 a;
        float d = mapScene(p, m, a);

        if (d < 0.0) {
            float lo = prevT;
            float hi = t;
            for (int b = 0; b < 5; b++) {
                float mid = 0.5 * (lo + hi);
                float dm = mapDist(ro + rd * mid);
                if (dm < 0.0) hi = mid;
                else lo = mid;
            }
            float tHit = 0.5 * (lo + hi);
            mapScene(ro + rd * tHit, matId, auxOut);
            return tHit;
        }

        if (d < 0.00042) {
            matId = m;
            auxOut = a;
            return t;
        }

        prevT = t;
        t += d*.54;
    }
    return -1.0;
}

// ACES Filmic (Krzysztof Narkowicz)
vec3 acesFilm(vec3 x) {
    float a = 2.51;
    float b = 0.03;
    float c = 2.43;
    float d = 0.59;
    float e = 0.14;
    return sat((x * (a * x + b)) / (x * (c * x + d) + e));
}

// Defocused sedges and sun flecks beyond the leaf.
vec3 bog(vec2 q){
    float l=fbm2(q*4.+8.);
    vec3 c=mix(vec3(.003,.009,.008),vec3(.029,.064,.032),smoothstep(.25,.79,l));
    for(int i=0;i<19;i++){
        float k=float(i);
        float x=hash11(k+7.)*2.-1.;
        float d=abs(q.x-x+(hash11(k+10.)-.5)*q.y*1.8+.36*q.y*q.y);
        c+=vec3(.019,.035,.006)*exp(-d*d*540.)*sat(.24-q.y);
        vec2 v=q-vec2(x,hash11(k+71.)-.5);
        c+=vec3(.062,.069,.027)*(.3+hash11(k+17.))*(1.-smoothstep(.012,.074,length(v)))*l;
    }
    return c;
}
vec3 photo(vec2 uv){
    vec3 target=vec3(0,.254,.045);
    vec3 eye=normalize(vec3(-1.06,.96,1.02));
    float frame=1.175;
    if(uCamMode==1){target=vec3(-.02,.407,.07);frame=.55;eye=normalize(vec3(-1.1,.71,.48));}
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 up=cross(eye,right);
    vec3 ro=target+eye*3.2;
    vec3 rd=normalize(-eye*3.2+frame*(uv.x*right+uv.y*up));
    int m;vec4 a;
    float t=raymarch(ro,rd,4.65,m,a);
    if(t<0.)return bog(uv*frame*.83);
    vec3 p=ro+t*rd,N=calcNormal(p),V=-rd;
    // Leaf coordinates follow the turning chord, including the marginal filaments.
    float side=sign(p.x);
    float sag=.05*(1.-sat(p.z*p.z/.2916));
    float radial=abs(p.x)*sin(openAng)+(p.y+sag)*cos(openAng);
    vec2 st=vec2(radial,p.z)+vec2(0.,side*1.3);
    if(m==1)st=p.xz;
    if(m==5)st=vec2(a.w*.26,p.z);
    float var=fbm2(st*19.);
    float fine=noise2D(st*364.);
    float tissue=noise2D(st*vec2(84,164));
    float grain=cellBumps(st*188.+var*1.7);
    float speck=cellBumps(st*122.+var*2.2);
    float rim=smoothstep(-.084,-.015,a.x);
    float red=smoothstep(.0,.006,a.w)*(1.-smoothstep(-.107,-.023,a.x+.084*(var-.5)+.011*(tissue-.5)))*smoothstep(.01,.09,a.y);
    float branch=p.z/(.68+radial)+.027*var+.004*tissue;
    float veins=noise2D(vec2(radial*9.,branch*72.));
    float fork=noise2D(vec2(radial*15.,branch*138.+radial*42.));
    float bundle=smoothstep(.61,.91,veins)+.52*smoothstep(.62,.93,fork)*smoothstep(.32,.74,veins);
    vec3 base=mix(vec3(.015,.058,.003),vec3(.35,.435,.043),sat(.63*var+.57*rim+.215*bundle-.087));
    vec3 ruby=mix(vec3(.054,.001,.005),vec3(.57,.033,.038),sat(.86*var+.24*tissue+.12*bundle));
    ruby*=1.-.39*smoothstep(.54,.97,speck);
    base=mix(base,ruby,red);
    if(m==4){
        vec3 foot=mix(vec3(.015,.058,.003),vec3(.35,.435,.043),sat(.63*var+.57*rim+.215*bundle-.087));
        base=mix(foot,vec3(.325,.069,.012),smoothstep(.02,.86,a.w+.15*(var-.5)));
    }
    if(m==5)base=mix(vec3(.22,.025,.018),vec3(.027,.003,.002),smoothstep(0.,.48,a.w));
    if(m==1)base=mix(vec3(.013,.056,.005),vec3(.142,.27,.023),.27+.53*noise2D(st*vec2(119,9))+.23*var);
    base*=.71+.25*tissue+.19*fine+.15*grain;
    vec3 micro=vec3(grain-.55,fine-.5,tissue-.5);
    N=normalize(N+micro*(m==2?.154:.11));
    if(uLightMode==1)base=vec3(.24);
    vec3 L=normalize(vec3(-.22,.94,-.75));
    if(uLightMode==2)L=normalize(vec3(-.22,.18,1.));
    if(uLightMode==3)L=normalize(-eye+vec3(.18,.11,.0));
    float sh=calcSoftShadow(p+N*.003,L,1.4,5.);
    float ao=calcAO(p,N);
    float nl=dot(L,N);
    float fres=pow(1.-sat(dot(V,N)),3.);
    float glint=pow(sat(dot(normalize(V+L+vec3(.001)),N)),80.);
    vec3 col=base*(vec3(.102,.15,.167)*(.76+.42*N.y)*ao*ao+
        vec3(1.32,1.18,.89)*(.19+.81*sh)*sat(.26+.74*nl));
    col+=base*vec3(1.3,1.,.42)*sat(-nl)*ao*(uLightMode==3?1.59:.81);
    col+=vec3(.84,.93,1.)*(.041*fres*ao+glint*sh*.192);
    vec3 H=normalize(V+normalize(vec3(.55,.95,.33)));
    col+=vec3(.86,.94,1.)*pow(sat(dot(N,H)),112.)*ao*.127;
    return col;
}
void main(){
    pose();
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 aa=vec2(.22,-.26)/uResolution.y;
    vec3 c=.5*(photo(uv-aa)+photo(uv+aa));
    c=pow(acesFilm(c*max(.35,1.-.39*dot(uv,uv))),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1);
}
