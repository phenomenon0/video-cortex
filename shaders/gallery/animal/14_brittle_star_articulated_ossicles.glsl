#version 300 es
// Brittle star articulated ossicles (Ophiuroidea)
// Dorsal dissection. Hash after David Hoskins, SDFs and normals after Inigo Quilez.
// Filmic fit after Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-14-brittle-star-articulated-ossicles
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

// Material IDs
const float MAT_SLAB     = 0.0;
const float MAT_OSSICLE  = 1.0; // Internal porous calcite vertebral ossicle (two-scale stereom)
const float MAT_MUSCLE   = 2.0; // Segmented fusiform intervertebral flexor muscle cushions
const float MAT_DORSAL   = 3.0; // Granular imbricating fan-shaped dorsal arm shields
const float MAT_LATERAL  = 4.0; // Sculpted crescent lateral arm plates
const float MAT_SPINE    = 5.0; // Fluted serrated translucent lateral arm spines

// -----------------------------------------------------------------------------
// Hash & Procedural Noise (David Hoskins hash without sine)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 m = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * noise3(p);
        p = m * p * 2.03 + vec3(11.7, 23.1, 7.9);
        a *= 0.5;
    }
    return v;
}

// Two-scale echinoderm trabecular calcite stereom porosity (3x3x3 cellular Voronoi)
float stereomCell(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    float dMin = 1.5;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec3 g = vec3(float(x), float(y), float(z));
                vec3 cell = i + g;
                vec3 o = vec3(
                    hash13(cell + vec3(1.3, 4.7, 2.1)),
                    hash13(cell + vec3(8.2, 2.9, 5.4)),
                    hash13(cell + vec3(3.7, 9.1, 6.8))
                );
                vec3 r = g + 0.16 + 0.68 * o - f;
                dMin = min(dMin, dot(r, r));
            }
        }
    }
    return sqrt(dMin);
}

float stereomTrabeculae(vec3 u, float seed) {
    float c1 = stereomCell(u * 108.0 + vec3(seed * 4.1, 2.3, 6.7));
    float c2 = stereomCell(u * 202.0 + vec3(seed * 7.3, 9.1, 3.4));
    float p1 = (1.-smoothstep(0.16,0.55,c1));
    float p2 = (1.-smoothstep(0.14,0.42,c2));
    return clamp(p1 * 0.68 + p2 * 0.48, 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// SDF Primitives & Operators (Quilez)
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdEllipsoid(vec3 p, vec3 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

// -----------------------------------------------------------------------------
// Exact Proportional Articulated Arm Parameterization (3.0s seamless loop)
// -----------------------------------------------------------------------------
const int   NUM_SEGS  = 21;
vec4 frames[21]; // xz centre and unit tangent
float phase;
float segScale(float i){return 1.22*exp(-.044*i);}
void pose(){
    phase=TAU*fract(uTime/3.);
    vec2 pivot=vec2(-1.31,0.);
    for(int i=0;i<21;i++){
        float f=float(i);
        float a=.17*cos(f*.41)+(.24+.04*uOpen)*sin(phase-.43*f);
        vec2 t=vec2(cos(a),sin(a));
        vec2 halfLink=.070*segScale(f)*t;
        frames[i]=vec4(pivot+halfLink,t);
        pivot+=2.*halfLink;
    }
}
vec3 local(vec3 p,int i){
    vec4 frame=frames[i];
    vec2 d=(p.xz-frame.xy)/segScale(float(i));
    return vec3(dot(d,frame.zw),p.y/segScale(float(i))-.089,dot(d,vec2(-frame.w,frame.z)));
}
vec4 sdArmSegment(vec3 pWorld,int idx,float openCut,float closest){
    float fi=float(idx), sc=segScale(fi);
    vec3 u=local(pWorld,idx);
    vec3 ua=vec3(u.xy,abs(u.z));
    vec3 bound=max(abs(u-vec3(.068,.025,0))-vec3(.162,.193,.397),0.);
    if(length(bound)*sc>closest)return vec4(1e5);
    float cutCenter = 8.5;
    float cutHalf   = 3.2 + 2.4 * openCut;
    float distCut   = abs(fi - cutCenter);
    bool showDorsal = (distCut > cutHalf);
    bool halfCutSeg = (!showDorsal && distCut > cutHalf - 1.05);

    float dBest = 1e5;
    float matBest = MAT_OSSICLE;
    float aux1 = 0.0;

    // -------------------------------------------------------------------------
    // 1. Sculpted Zygospondylous Calcite Vertebral Ossicle
    //    Sharp butterfly muscle wings, deep sculpted hourglass waist, prominent
    //    dorsal median keel groove, projecting ball-and-peg distal articular condyle,
    //    paired dorsal zygapophysis locking processes, and two-scale trabecular stereom!
    // -------------------------------------------------------------------------
    float waistPinch = 1.0 - 0.42 * exp(-(u.x * u.x) / (0.032 * 0.032));
    float dCore = sdEllipsoid(u, vec3(0.064, 0.074 * waistPinch, 0.082 * waistPinch));

    // Flared proximal & distal butterfly alar muscle-attachment wings (concave inter-wing notches!)
    float dWingD = sdEllipsoid(ua - vec3(0.002,  0.042, 0.046), vec3(0.042, 0.039, 0.039));
    float dWingV = sdEllipsoid(ua - vec3(0.002, -0.040, 0.044), vec3(0.052, 0.030, 0.042));
    // Raised transverse articular collar crests at proximal (-0.046) and distal (+0.046) rims
    float dCollarP = sdEllipsoid(ua - vec3(-0.044, 0.022, 0.032), vec3(0.015, 0.039, 0.036));
    float dCollarD = sdEllipsoid(ua - vec3( 0.044, 0.022, 0.032), vec3(0.015, 0.039, 0.036));
    float dOss = smin(dCore, dWingD, 0.016);
    dOss = smin(dOss, dWingV, 0.016);
    dOss = smin(dOss, dCollarP, 0.014);
    dOss = smin(dOss, dCollarD, 0.014);

    // Crisp central dorsal radial-canal groove framed by paired longitudinal dorsal crests
    float dGroove = length(vec2(u.y - 0.066, u.z)) - 0.025;
    dOss = smax(dOss, -dGroove, 0.007);

    // Prominent distal zygospondylous articular condyle (smooth dense calcite ball-peg!)
    float dCondyle = sdEllipsoid(u - vec3(0.070, 0.006, 0.0), vec3(0.032, 0.030, 0.026));
    // Paired dorsal zygapophysis articular tabs locking over next segment's proximal notch
    float dZyg = sdEllipsoid(ua - vec3(0.066, 0.033, 0.021), vec3(0.022, 0.016, 0.015));
    dOss = smin(dOss, dCondyle, 0.009);
    dOss = smin(dOss, dZyg, 0.007);

    // Deep concave proximal articular fossa socket carved into -x face
    float dFossa = sdEllipsoid(u - vec3(-0.070, 0.01027, 0.0), vec3(0.038, 0.041, 0.035));
    dOss = smax(dOss, -dFossa, 0.008);

    // Deep sculpted hourglass lateral muscle hollows between proximal & distal wing collars
    float dHollow = sdEllipsoid(ua - vec3(0.0, 0.0, 0.088), vec3(0.034, 0.056, 0.038));
    dOss = smax(dOss, -dHollow, 0.010);

    // Pore relief is evaluated only at the visible surface.
    float poreVal = 0.0;
    // Paired attachment depressions and a ventral plate supporting the arm.
    dOss=smax(dOss,.025-length(ua-vec3(.001,.085,.065)),.007);
    float sole=sdEllipsoid(u-vec3(0,-.069,0),vec3(.068,.020,.085));
    dOss=min(dOss,sole);
    float dOssWorld = dOss * sc;
    if (dOssWorld < dBest) {
        dBest = dOssWorld;
        matBest = MAT_OSSICLE;
        aux1 = poreVal;
    }

    // -------------------------------------------------------------------------
    // 2. Segmented Fusiform Intervertebral Flexor Muscle Cushions
    //    Bulging contractile bundles nestled STRICTLY inside the inter-ossicle
    //    fossa pockets with longitudinal myofibrils.
    // -------------------------------------------------------------------------
    if (idx < NUM_SEGS - 1) {
        // Seated cleanly inside the paired dorsal-lateral & ventral-lateral joint pockets
        // centered at the intersegmental gap x ~ +0.068, tapering cleanly into the ossicle fossae!
        vec3 umD = ua - vec3(0.066,  0.031, 0.055);
        vec3 umV = ua - vec3(0.066, -0.022, 0.046);
        float bend=frames[idx].z*frames[idx+1].w-frames[idx].w*frames[idx+1].z;
        float strain=sign(u.z)*bend;
        umD.x=(umD.x+.026*strain)*(1.+.64*strain);
        umD.y*=1.-.48*strain;
        float dMusD = sdEllipsoid(umD, vec3(0.051, 0.024, 0.021));
        float dMusV = sdEllipsoid(umV, vec3(0.032, 0.017, 0.020));
        float dMus = smin(dMusD, dMusV, 0.008);
        // Fine longitudinal contractile myofibril ridges
        float theta=atan(umD.y,umD.z+1e-7);
        float bundle=26.*theta+1.4*sin(umD.x*36.)+1.6*sin(umD.z*310.)+2.*sin(theta*5.+fi);
        float fib=sin(bundle)*.00024;
        dMus += fib;
        float dMusWorld = dMus * sc;
        if (dMusWorld < dBest) {
            dBest = dMusWorld;
            matBest = MAT_MUSCLE;
            aux1 = 0.46 + 0.23*sin(bundle)+.16*sin(3.*bundle+sin(umD.x*75.));
        }
    }

    // -------------------------------------------------------------------------
    // 3. Granular Imbricating Fan-Shaped Dorsal Arm Shield Plate
    // -------------------------------------------------------------------------
    if (showDorsal || halfCutSeg) {
        float fanT = clamp((u.x + 0.072) / 0.152, 0.0, 1.0);
        float archY = 0.079 + 0.019 * fanT - 0.024 * (u.z * u.z) / (0.095 * 0.095);
        float wScale = mix(0.62, 1.08, smoothstep(0.0, 0.85, fanT));
        vec3 up = vec3(u.x - 0.008, u.y - archY, u.z / wScale);
        float dOuter = sdEllipsoid(up, vec3(0.086, 0.022, 0.096));
        float dInner = sdEllipsoid(up - vec3(0.0, -0.014, 0.0), vec3(0.078, 0.021, 0.090));
        float dPlate = smax(dOuter, -dInner, 0.008);

        // Radial calcareous ribs, concentric growth terrace, and fine pearl-granulation!
        float fanAng = atan(u.z, u.x + 0.11);
        float ribs = 0.0020 * cos(fanAng * 20.0) * smoothstep(0.1, 0.9, fanT);
        float growth = 0.0016 * sin(fanT * 28.0);
        float granules = 0.0;
        if (dPlate < 0.022) {
            granules = (noise3(u * 135.0 + vec3(fi * 3.1, 1.7, 5.2)) - 0.5) * 0.0028;
        }
        dPlate += ribs + growth + granules;

        if (halfCutSeg) {
            float sideSign = (fi < cutCenter) ? 1.0 : -1.0;
            float cutPlane = sideSign * (u.x - 0.002) + 0.18 * u.z;
            dPlate = smax(dPlate, cutPlane, 0.005);
        }

        float dPlateWorld = dPlate * sc;
        if (dPlateWorld < dBest) {
            dBest = dPlateWorld;
            matBest = MAT_DORSAL;
            aux1 = fanT;
        }
    }

    // -------------------------------------------------------------------------
    // 4. Sculpted Crescent Lateral Arm Plates with Beaded Spine-Bearing Rim
    // -------------------------------------------------------------------------
    {
        float latTopCut = showDorsal ? 0.076 : 0.018;
        vec3 ul = vec3(u.x - 0.008, u.y + 0.008, ua.z - 0.018);
        float dLatOut = sdEllipsoid(ul, vec3(0.070, 0.084, 0.105));
        float dLatIn  = sdEllipsoid(ul, vec3(0.066, 0.070, 0.085));
        float dLat = smax(dLatOut, -dLatIn, 0.009);
        dLat = smax(dLat, -(ua.z - 0.062), 0.012);
        dLat = smax(dLat, u.y - latTopCut, 0.012);
        dLat = smax(dLat, -u.y - 0.074, 0.012);

        // Raised sculpted distal spine-bearing flange
        float dFlange = sdEllipsoid(
            vec3(u.x - 0.029, u.y + 0.006, ua.z - 0.106),
            vec3(0.021, showDorsal?.071:.042, 0.024)
        );
        dLat = smin(dLat, dFlange, 0.012);
        // Internal buttress from spine flange to the ventrolateral wing.
        float bridge=sdEllipsoid(ua-vec3(.012,-.021,.084),vec3(.044,.036,.035));
        dLat=smin(dLat,bridge,.009);
        // Fine calcareous growth striae + micro-granules on lateral shield
        dLat += 0.0015 * sin(u.y * 92.0 + u.x * 46.0);
        if (dLat < 0.020) {
            dLat += (noise3(u * 120.0 + vec3(fi * 2.3, 4.1, 1.9)) - 0.5) * 0.0022;
        }

        float dLatWorld = dLat * sc;
        if (dLatWorld < dBest) {
            dBest = dLatWorld;
            matBest = MAT_LATERAL;
            aux1 = clamp((u.y + 0.07) / 0.16, 0.0, 1.0);
        }
    }

    // -------------------------------------------------------------------------
    // 5. Articulated Fluted & Serrated Lateral Arm Spines (4 spines per side comb!)
    // -------------------------------------------------------------------------
    if (ua.z > .068 || dBest>.02) {
        for(int j=0;j<4;j++){
            if(!showDorsal && j==3)continue;
            float k=float(j)-1.5;
            float seed=hash13(vec3(fi,k,sign(u.z)));
            float lag=.095*sin(phase-.43*fi+.3*sign(u.z)-.24*k);
            vec3 root=vec3(.029,k*.032-.006,.116-.005*k*k);
            vec3 dir=normalize(vec3(.40+.174*k+lag+.08*(seed-.5),.19+.204*k,.95));
            float len=(.224-.028*k*k)*(.85+.23*seed);
            float t=clamp(dot(ua-root,dir)/len,0.,1.);
            vec3 offset=ua-root-dir*len*t;
            offset.y-=.032*t*(1.-t);
            float angle=atan(offset.y,offset.x+1.e-7);
            float radius=mix(.014,.0029,t)+.001*cos(angle*7.)*(1.-.65*t);
            float tooth=max(0.,sin(44.*t+seed*6.+.5*cos(3.*angle)));
            radius+=.0021*tooth*tooth*tooth*sqrt(t);
            float spine=length(offset)-radius;
            float boss=length(ua-root)-.016;
            float ds=min(spine,boss)*sc;
            if(ds<dBest){dBest=ds; matBest=MAT_SPINE;aux1=t;}
        }
    }
    return vec4(dBest, matBest, aux1, fi);
}

// -----------------------------------------------------------------------------
// Full Hero Arm SDF
// -----------------------------------------------------------------------------
vec4 mapHeroFull(vec3 p) {
    float openCut=clamp(uOpen,0.,1.);
    int iCenter=0;
    for(int k=16;k>0;k/=2){
        int i=min(20,iCenter+k);
        if(frames[i].x<p.x)iCenter=i;
    }
    if(iCenter<20 && p.x>.5*(frames[iCenter].x+frames[iCenter+1].x))iCenter++;
    vec4 best = vec4(1e5, MAT_OSSICLE, 0.0, 0.0);

    for (int k = 0; k < 7; k++) {
        int off = (k == 0) ? 0 : ((k == 1) ? -1 : ((k == 2) ? 1 : ((k == 3) ? -2 : (k==4?2:(k==5?-3:3)))));
        int idx = iCenter + off;
        if (idx < 0 || idx >= NUM_SEGS) continue;
        vec4 s = sdArmSegment(p, idx, openCut,best.x);
        if (s.x < best.x) best = s;
    }
    return best;
}

float mapHero(vec3 p) {
    return mapHeroFull(p).x;
}

float mapScene(vec3 p){return min(p.y,mapHero(p));}
// Unit-Weight Tetrahedral Normals (Quilez)
// -----------------------------------------------------------------------------
vec3 calcNormalHero(vec3 p) {
    const float h = 0.00045;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapHero(p + k.xyy * h) +
        k.yyx * mapHero(p + k.yyx * h) +
        k.yxy * mapHero(p + k.yxy * h) +
        k.xxx * mapHero(p + k.xxx * h)
    );
}

float calcSoftShadow(vec3 ro, vec3 rd, float tMax, float k) {
    float res = 1.0;
    float t = 0.004;
    for (int i = 0; i < 46; i++) {
        float h = mapHero(ro + rd * t);
        res = min(res, k * h / t);
        t += max(h*.8, 0.004);
        if (res < 0.01 || t > tMax) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p,vec3 n){
    float a=0.;
    for(int i=1;i<=5;i++){
        float r=.004*float(i*i);
        a+=clamp(1.-mapScene(p+n*r)/r,0.,1.);
    }
    return exp(-.55*a);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Single Pixel Sample
// -----------------------------------------------------------------------------
vec3 renderSample(vec2 uv) {
    bool macro=uCamMode==1;
    vec3 target=vec3(macro?frames[8].x:-.07,.091,0.);
    target.z=macro?frames[8].y:.035;
    vec3 eye=normalize(macro?vec3(-.4,1.42,.81):vec3(-.54,2.18,1.));
    vec3 side=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=target+eye*1.4+(macro?.39:1.13)*(side*uv.x+cross(eye,side)*uv.y);
    float t=(ro.y-.31)/eye.y;
    float eps=macro?.00014:.00030;
    vec3 p;
    for(int i=0;i<155;i++){
        p=ro-eye*t;
        float d=mapScene(p);
        if(d<eps)break;
        t+=d*.63;
    }
    bool floorHit=p.y<eps*1.5;
    vec4 h=mapHeroFull(p);
    vec3 n=floorHit?vec3(0,1,0):calcNormalHero(p);
    vec3 l=normalize(uLightMode==2?vec3(-1,.23,.14):uLightMode==3?vec3(.23,.46,-1):vec3(-.68,.93,.24));
    float ao=calcAO(p,n);
    float shadow=calcSoftShadow(p+n*.002,l,1.,7.);
    vec3 c;
    float gloss=.19;
    if(floorHit){
        vec3 bed=p+vec3(.004*noise3(p*85.),0,.005*noise3(p*94.));
        float grit=noise3(bed*247.);
        float sediment=fbm3(bed*4.);
        float shell=stereomCell(bed*vec3(56.,1.,63.)+.5);
        float chips=1.-smoothstep(.07,.26,shell);
        c=mix(vec3(.009,.017,.023),vec3(.057,.106,.104),smoothstep(.30,.91,sediment))*(.51+grit);
        c+=vec3(.17,.13,.085)*chips*smoothstep(.39,.76,noise3(bed*31.))*grit;
        n=normalize(n+vec3(grit-.5,0.,noise3(bed*177.)-.5)*.65);
        gloss=.002;
    }else{
        vec3 q=local(p,int(h.w));
        vec3 v=q+vec3(h.w*1.76,2.,4.);
        float m=fbm3(v*30.);
        float g=noise3(v*226.);
        float pigment=fbm3(vec3(h.w*.34,1.,.2))+.6*(m-.5);
        c=mix(vec3(.083,.012,.023),vec3(.76,.16,.046),smoothstep(.31,.66,pigment));
        if(h.y==MAT_DORSAL || h.y==MAT_LATERAL){
            // Raised granules in the pigmented integument.
            float grain=stereomCell(v*126.);
            float dots=1.-smoothstep(.12,.28,grain);
            c=mix(c,vec3(.96,.51,.22),dots*smoothstep(.43,.69,m)*.54);
            n=normalize(n+.21*vec3(g-.5,noise3(v*153.)-.5,m-.5));
            gloss=.18;
        }
        if(h.y==MAT_DORSAL){
            float lip=h.z+.32*(m-.5)-abs(q.z)*2.8+.042*cos(q.z*132.);
            c*=.82+.18*cos(atan(q.z,q.x+.11)*20.);
            c=mix(c,vec3(.86,.59,.31),smoothstep(.77,.84,lip)*smoothstep(.29,.62,pigment+.16));
        }
        if(h.y==MAT_SPINE){
            float x=h.z+.28*(m-.5);
            c=mix(c,vec3(.84,.57,.29),smoothstep(.17,.47,x)+0.);
            c*=1.-.69*(1.-smoothstep(.035,.11,abs(x-.59)));
            c=mix(c,vec3(.96,.81,.53),smoothstep(.68,.94,x));
        }
        if(h.y==MAT_OSSICLE){
            vec3 tangent=normalize(vec3(frames[int(h.w)].zw,0.).xzy);
            vec3 across=cross(tangent,vec3(0,1,0));
            vec3 site=q+vec3(h.w*.423,1.,.27);
            float pore=stereomTrabeculae(site,h.w);
            float dx=stereomTrabeculae(site+vec3(.001,0,0),h.w)-pore;
            float dz=stereomTrabeculae(site+vec3(0,0,.001),h.w)-pore;
            float dy=stereomTrabeculae(site+vec3(0,.001,0),h.w)-pore;
            vec3 slope=dx*tangent+dz*across+vec3(0,dy,0);
            n=normalize(n+1.65*(slope-n*dot(slope,n)));
            c=mix(vec3(.74,.62,.421),vec3(.057,.025,.014),smoothstep(.16,.92,pore)*.92);
            gloss=.028;
        }
        if(h.y==MAT_MUSCLE){
            c=mix(vec3(.115,.009,.019),vec3(.51,.095,.058),h.z);
            c=mix(c,vec3(.68,.38,.22),.53*smoothstep(.014,.046,abs(q.x-.066)+.014*(m-.5)));
            gloss=.26;
        }
        c*=.58+.56*g+.31*m;
    }
    float key=max(.0,dot(n,l)*.80+.20);
    float spec=pow(max(0.,dot(n,normalize(eye+l))),42.);
    float edge=pow(max(0.,1.-dot(eye,n)),3.);
    vec3 lit=c*vec3(.24,.33,.41)*ao*(.5+.5*n.y);
    lit+=(c*key+gloss*spec)*vec3(1.14,1.04,.87)*shadow*sqrt(ao);
    lit+=vec3(.46,.82,1.)*ao*(gloss*edge+.23*c*max(0.,dot(n,normalize(vec3(.9,.15,.4)))));
    lit+=ao*vec3(.19,.31,.36)*c*max(0.,dot(n,normalize(vec3(.24,.42,-.95))));
    return lit+vec3(.002,.004,.006);
}

void main() {
    pose();
    float minRes = min(uResolution.x, uResolution.y);
    vec2 baseUv = (gl_FragCoord.xy - 0.5 * uResolution) / minRes;
    float px = 1.0 / minRes;

    vec3 col = 0.5 * (
        renderSample(baseUv + vec2(-0.28, -0.18) * px) +
        renderSample(baseUv + vec2( 0.28,  0.18) * px)
    );

    col *= 1.06;
    col = acesToneMap(col);
    float vig = 1.0 - 0.14 * dot(baseUv, baseUv);
    col *= clamp(vig, 0.78, 1.0);
    col = pow(max(col, vec3(0.0)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(col, vec3(0.2126, 0.7152, 0.0722));
        col = vec3(g);
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
