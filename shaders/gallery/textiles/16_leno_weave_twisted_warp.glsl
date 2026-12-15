#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-16-leno-weave-twisted-warp
// Leno weave (gauze weave) — paired ground and copper-terracotta douping warps
// twisting around each other between spaced indigo weft picks to lock an open,
// slip-resistant architectural mesh suspended above a dark walnut studio bench.
// uOpen (0..1): opens twist throat clearance and elevates the tensioned gauze.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const float PITCH_X=.27, PITCH_Z=.26;
float lift,px;
float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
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
    float s = 0.0;
    float a = 0.52;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = rot2(0.55) * p * 2.02 + vec2(13.1, -9.4);
        a *= 0.48;
    }
    return s;
}

// Smooth seamless 3.0s loop parameters
float loopPhase() { return fract(uTime / 3.0); }


// Straight bars carry a shallow suspended span. Inverse material coordinates
// keep both the picks and the crossovers on the same sagging datum.
float sag(float z){ return lift-.054*max(0.,1.-sq(z/1.30)); }
struct YarnHit { float d; int matId; float arc; float angle; vec3 tangent; float idSeed; };
float ply(float arc,int id,float a){
    return arc*(id==3?109.:(id==2?-137.:137.))+3.*a+.36*sin(24.*arc)+.23*cos(45.*arc);
}
void strand(inout YarnHit best,vec3 delta,vec3 axis,vec3 ref,float r,float arc,int id,float seed){
    vec3 t=normalize(axis);
    delta-=dot(delta,t)*t;
    float d=length(delta);
    if(d-r*1.13>best.d)return;
    vec3 side=normalize(cross(ref,t));
    float a=atan(dot(delta,cross(t,side)),dot(delta,side)+1.e-8);
    arc+=seed*2.;
    float phase=ply(arc,id,a);
    float grit=cos(19.*a+arc*(id==2?-398.:398.)+sin(arc*58.));
    r*=1.+.013*grit/(1.+sq(px*420.));
    float lobe=abs(sin(.5*phase));
    r*=.985+.032*sin(arc*41.+seed*13.)+.019*cos(arc*86.)+.103*(lobe-.60);
    if(d-r<best.d)best=YarnHit(d-r,id,arc,a,t,seed);
}
float parity(float i){return 1.-2.*mod(i,2.);}
vec2 path(float z,float dir){
    float c=cos(PI*z/PITCH_Z);
    return vec2(dir*(.051+.009*sat(uOpen))*c,.067*c*c-.0215);
}
YarnHit mapHero(vec3 p){
    vec3 q=p-vec3(0,sag(p.z),0);
    float freeSpan=1.-smoothstep(1.06,1.30,abs(p.z));
    q.x+=freeSpan*(.0036*sin(6.*p.z+3.*p.x)+.003*sin(15.5*p.x-2.*p.z));
    q.z+=freeSpan*(.005*sin(9.*p.z+p.x*2.)+.0022*sin(10.*p.x-3.*p.z));
    q.y+=freeSpan*(.006*sin(p.x*4.+p.z*6.)+.002*cos(14.*q.z-5.*p.x));
    YarnHit h=YarnHit(1.,0,0.,0.,vec3(1,0,0),0.);
    float x=abs(q.x),z=abs(q.z);
    float dz=z-1.30;
    float bar=length(vec2(q.y,dz));
    float rod=max(bar-.026,x-1.71);
    float groove=.004*exp(-sq((abs(x-1.635)-.035)/.004));
    rod=min(rod,length(vec2(x-1.704,bar))-.03);
    float stem=length(vec2(x-1.635,dz));
    float post=max(stem-.046,abs(p.y-lift*.5)-lift*.5);
    post=min(post,length(vec2(stem-.048,p.y-.043))-.009);
    float foot=max(stem-.082,abs(p.y-.014)-.009)-.005;
    float boss=max(bar-.054+groove,abs(x-1.635)-.047)-.007;
    h.d=min(min(rod,boss),min(post,foot));h.matId=4;
    h.arc=p.x;h.angle=atan(q.y,dz+.000001);
    float i=clamp(floor(q.x/PITCH_X+.5),-5.,5.);
    float dx=q.x-i*PITCH_X;
    if(abs(dx)<.134 && dz<.135){
        float chir=parity(i);
        if(dz<=0.){
            for(int k=0;k<2;k++){
                float s=k==0?-1.:1.;
                float w=q.z;
                vec2 c,d;
                for(int j=0;j<3;j++){
                    float angle=PI*w/PITCH_Z;
                    float b=PI/PITCH_Z;
                    float width=chir*(.051+.009*sat(uOpen));
                    float co=cos(angle),si=sin(angle);
                    c=s*vec2(width*co,.067*co*co-.0215);
                    d=-s*b*vec2(width*si,.134*co*si);
                    vec2 dd=-s*b*b*vec2(width*co,.134*(co*co-si*si));
                    vec2 offset=vec2(dx,q.y)-c;
                    float denom=max(.65,1.+dot(d,d)-dot(dd,offset));
                    if(j<2)w=clamp(w+clamp((dot(offset,d)+q.z-w)/denom,-.03,.03),-1.30,1.30);
                }
                strand(h,vec3(dx-c.x,q.y-c.y,q.z-w),vec3(d,1),vec3(0,1,0),.0215,1.245*w-.0035*sin(TAU*w/PITCH_Z),k+1,hash12(vec2(i,3.+s)));
            }
        }else{
            vec2 v=path(1.30,chir);
            float a=atan(dz/.046,dot(v,vec2(dx,q.y))/dot(v,v));
            vec3 diff=vec3(vec2(dx,q.y)-v*cos(a),(dz-.046*sin(a))*sign(q.z));
            strand(h,diff,vec3(-v*sin(a),sign(q.z)*.046*cos(a)),vec3(1,0,0),.0215,.062*a,a<1.571?2:1,hash12(vec2(i,2)));
        }
    }else h.d=min(h.d,length(max(vec3(abs(dx)-.085,dz-.071,abs(q.y)-.070),0.)));
    float j=clamp(floor(q.z/PITCH_Z+.5),-4.,4.);
    float dy=q.z-j*PITCH_Z;
    float ex=x-1.412;
    float edge=sign(q.x);
    float mid=j+.5*parity(j)*edge;
    if(ex<=0. || abs(mid)>4.){
        float tail=max(0.,ex-.068);
        float l=min(x,1.48)*edge;
        // A flattened oval under the two clamping warps, round in free span.
        float clampForce=exp(-sq(dx/.094));
        float r=.027;
        dy*=1.-.056*clampForce;
        float seat=q.y*(1.+.116*clampForce);
        strand(h,vec3(0,seat,(tail>0.?sign(dy+.000001)*length(vec2(dy,tail)):dy)),vec3(1,0,0),vec3(0,1,0),r,l,3,hash12(vec2(j,52)));
    }else{
        float u=q.z-mid*PITCH_Z;
        vec2 v=vec2(ex,sign(u)*max(abs(u)-.064,0.));
        vec2 n=v/max(length(v),.000001);
        strand(h,vec3(edge*(ex-.066*n.x),q.y,v.y-.066*n.y),vec3(-edge*n.y,0,n.x),vec3(0,1,0),.026,.066*atan(n.y,n.x)+clamp(u,-.064,.064),3,.5);
    }
    h.d*=.68;
    return h;
}
float mapDist(vec3 p){return mapHero(p).d;}
// Unit-sign tetrahedral SDF normal (Inigo Quilez)
vec3 calcNormal(vec3 p) {
    const float e = 0.00056;
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * mapDist(p + k.xyy * e) +
        k.yyx * mapDist(p + k.yyx * e) +
        k.yxy * mapDist(p + k.yxy * e) +
        k.xxx * mapDist(p + k.xxx * e)
    );
}

// Raymarch hero specimen with bisection on sign change
// Thin, partly detached fibre arcs within the outer nap of each yarn.
// Integrate coverage on the primary ray, including rays that miss the core.
vec4 nap;
void accumulate(YarnHit h,float stepLen){
    if(h.matId>3 || h.d>.0058 || h.d<.00025)return;
    float u=h.arc;
    float phi=h.angle;
    float rad=h.d/.0058;
    float a=phi+(h.matId==2?-13.:13.)*u;
    float mass=0.;
    for(int k=0;k<3;k++){
        float f=float(k);
        float seed=f*7.59+23.*h.idSeed;
        float w=(11.+f*4.)*a+2.6*sin(u*79.+seed)+seed;
        float fil=abs(sin(w+rad*1.55));
        float height=.49+.28*sin(u*(94.+f*31.)+seed+2.*phi)+.23*cos(7.*phi-158.*u+seed);
        float thick=.16+px*265.;
        mass+=exp(-sq(fil/thick)-sq((rad-.72*height*height)/(.085+px*41.)))/thick;
    }
    vec3 tint=h.matId==1?vec3(.72,.58,.39):h.matId==2?vec3(.46,.176,.077):vec3(.17,.25,.38);
    float alpha=min(.32,mass*stepLen*12.*(1.-rad));
    nap+=(1.-nap.a)*alpha*vec4(tint,1.);
}
float traceHero(vec3 ro, vec3 rd, float tMax) {
    float t=max(0.,(ro.y-lift-.11)/(-rd.y));
    float tPrev = t;
    const float hitEps = 0.00014;
    for (int i = 0; i < 110; i++) {
        if (t > tMax || ro.y+rd.y*t<0.) break;
        vec3 p = ro + rd * t;
        YarnHit hit=mapHero(p);
        float d=hit.d;
        accumulate(hit,d*.78);
        if (d < hitEps) {
            if (d < 0.0) {
                float a = tPrev, b = t;
                for (int j = 0; j < 5; j++) {
                    float m = 0.5 * (a + b);
                    if (mapDist(ro + rd * m) < 0.0) b = m;
                    else a = m;
                }
                return 0.5 * (a + b);
            }
            return t;
        }
        tPrev = t;
        t += max(d * 0.78, 0.000055);
    }
    return -1.0;
}

// Soft shadows over hero-only SDF (no ph zebra banding)
float calcShadow(vec3 ro, vec3 rd, float kSoft) {
    float res = 1.0;
    float t = 0.009;
    for (int i = 0; i < 48; i++) {
        vec3 p = ro + rd * t;
        if (p.y > lift+.11 || t > 3.6) break;
        float h = mapDist(p);
        if (h < 0.0006) return 0.0;
        res = min(res, kSoft * h / t);
        t += clamp(h, 0.005, 0.14);
    }
    return sat(res);
}

// Ambient occlusion for tight yarn-crossing crevices
float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.005 + 0.010 * float(i);
        float d = mapDist(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return sat(1.0 - 9.3 * occ);
}

// Studio lighting setup across all 4 modes
void getLighting(int mode, out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 rimDir, out vec3 rimCol) {
    if (mode == 1) {
        // Neutral Grayscale
        keyDir  = safeNorm(vec3(-0.55, 0.78, 0.52));
        keyCol  = vec3(1.22);
        fillDir = safeNorm(vec3(0.75, 0.45, -0.35));
        fillCol = vec3(0.32);
        rimDir  = safeNorm(vec3(0.15, 0.35, -0.92));
        rimCol  = vec3(0.28);
    } else if (mode == 2) {
        // Grazing raking warm light
        keyDir  = safeNorm(vec3(-0.92, 0.25, 0.30));
        keyCol  = vec3(1.95, 1.62, 1.22);
        fillDir = safeNorm(vec3(0.65, 0.55, 0.45));
        fillCol = vec3(0.22, 0.28, 0.36);
        rimDir  = safeNorm(vec3(0.35, 0.28, -0.88));
        rimCol  = vec3(0.38, 0.44, 0.52);
    } else if (mode == 3) {
        // Backlit translucent studio glow
        keyDir  = safeNorm(vec3(0.18, 0.42, -0.90));
        keyCol  = vec3(1.85, 1.56, 1.20);
        fillDir = safeNorm(vec3(-0.55, 0.62, 0.55));
        fillCol = vec3(0.24, 0.28, 0.34);
        rimDir  = safeNorm(vec3(-0.25, 0.22, -0.94));
        rimCol  = vec3(0.85, 0.68, 0.46);
    } else {
        // Hero studio lighting
        keyDir  = safeNorm(vec3(-0.65, 0.83, 0.16));
        keyCol  = vec3(1.32, 1.24, 1.12);
        fillDir = safeNorm(vec3(0.78, 0.48, -0.25));
        fillCol = vec3(0.26, 0.32, 0.40);
        rimDir  = safeNorm(vec3(0.25, 0.34, -0.90));
        rimCol  = vec3(0.45, 0.40, 0.34);
    }
}

// Dark oiled walnut weaver's worktable receiving crisp leno lattice shadows
vec3 shadeBench(vec3 p, vec3 rd, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    // Subtle oiled dark walnut wood grain with fine porous streaks
    vec2 w=rot2(.17)*p.xz;
    float flow=w.y+.024*sin(2.5*w.x+1.6*w.y)+.028*vnoise(w*vec2(1.,3.));
    vec2 grain=vec2(w.x,flow);
    float broad=vnoise(grain*vec2(1.6,16.));
    float fine=vnoise(grain*vec2(6.,102.));
    float pore=smoothstep(.62,.91,vnoise(grain*vec2(29.,245.)));
    float rings=.5+.5*sin(flow*147.+2.8*broad);
    vec3 woodBase=mix(vec3(.018,.012,.011),vec3(.067,.038,.024),.58*broad+.25*fine+.17*rings);
    woodBase*=1.-.34*pore;
    // Crisp cast shadow of the open leno mesh onto the table
    float sh = calcShadow(p + vec3(0.0, 0.008, 0.0), keyDir, mode == 2 ? 3.4 : 3.6);
    // Soft ambient shadow directly under the gauze swath
    float underSwath = exp(-sq(max(abs(p.x) - 1.35, 0.0) * 1.8) - sq(max(abs(p.z) - 1.22, 0.0) * 1.8));
    float tableAO = 1.0 - 0.24 * underSwath;

    vec3 n = safeNorm(vec3((fine - 0.5) * 0.04, 1.0, (rings - 0.5) * 0.03));
    vec3 v = -rd;
    float ndl = max(dot(n, keyDir), 0.0);
    float ndf = max(dot(n, fillDir), 0.0);

    vec3 amb = (mode == 1) ? vec3(0.14) : vec3(0.11, 0.115, 0.125);
    // In backlit mode, softly illuminate the studio backdrop table from behind
    vec3 backGlow = vec3(0.0);
    if (mode == 3) {
        float pool = exp(-sq(p.x * 0.55) - sq((p.z + 1.2) * 0.45));
        backGlow = vec3(0.32, 0.26, 0.20) * pool * (0.25 + 0.75 * sh);
    }

    vec3 diff = woodBase * (amb * tableAO + keyCol * ndl * (0.28 + 0.72 * sh) + fillCol * ndf * 0.55 + backGlow);

    // Soft satin oil sheen on bench
    vec3 hKey = safeNorm(keyDir + v);
    float spec = pow(max(dot(n, hKey), 0.0), 28.0) * (0.045 + 0.10 * (1.0 - rings)) * sh;
    float fres = 0.02 + 0.06 * pow(max(1.0 - max(dot(n, v), 0.0), 1e-5), 4.0);
    vec3 envRefl = (mode == 1) ? vec3(0.18) : vec3(0.16, 0.17, 0.19);

    vec3 col = diff + keyCol * spec + envRefl * fres * tableAO;

    // Gentle studio cyclorama vignette fade into warm charcoal horizon
    float distFade = smoothstep(2.6, 8.8, length(p.xz));
    vec3 horizon = (mode == 1) ? vec3(0.09) : vec3(0.055, 0.052, 0.056);
    col = mix(col, horizon, distFade * 0.72);
    return col*(.52+.56*exp(-dot(p.xz+.45,p.xz+.45)*.65));
}

// Shade yarns (3-ply twisted flax/cotton/silk) and turned brass rods
vec3 shadeHero(vec3 p, vec3 n, vec3 rd, YarnHit hit, int mode) {
    vec3 keyDir, keyCol, fillDir, fillCol, rimDir, rimCol;
    getLighting(mode, keyDir, keyCol, fillDir, fillCol, rimDir, rimCol);

    vec3 v = -rd;
    float sh = calcShadow(p + n * 0.003, keyDir, 4.0);
    if(uCamMode==1)sh=.5*sh+.5*calcShadow(p+n*.003,normalize(keyDir+vec3(.11,0,-.16)),4.0);
    float ao = calcAO(p, n);

    // Turned antique burnished brass loom lease rods with patinated lathe rings
    if (hit.matId == 4) {
        float lathe=vnoise(vec2(hit.arc*204.,hit.angle*3.));
        float brush=fbm2(p.xz*140.+p.y*51.);
        vec3 R=reflect(rd,normalize(n+.041*vec3(lathe-.5,brush-.5,.25-brush)));
        float top=smoothstep(-.25,.9,R.y);
        float band=exp(-sq((R.y-.55)/.135))+.55*exp(-sq((R.y+.28)/.095));
        float window=exp(-sq((R.x+.33)/.41)-sq((R.z+.8)/.26));
        vec3 metal=vec3(.62,.351,.115)*(.58+.38*brush+.32*lathe);
        float patina=smoothstep(.67,.91,brush);
        metal=mix(metal,vec3(.072,.077,.046),patina);
        float strip=exp(-sq((R.x-.46)/.18))+.45*exp(-sq((R.x+.65)/.36));
        return metal*(.105+.26*top+1.06*band+1.7*window+.52*strip)*ao*(.45+.55*sh);
    }

    // Yarn material properties:
    // matId 1: Ground warp — warm unbleached raw flax-ecru
    // matId 2: Douping (crossing) warp — rich burnt copper-terracotta
    // matId 3: Weft pick — deep woad-indigo linen
    float twistSign = (hit.matId == 2) ? -1.0 : 1.0;
    float phase=ply(hit.arc,hit.matId,hit.angle);
    float plyLobe=abs(sin(.5*phase));
    float plyCleft=smoothstep(.01,.48,plyLobe);
    float longitudinal=hit.arc*twistSign;
    float track=hit.angle+longitudinal*18.;
    float wobble=vnoise(vec2(hit.arc*40.,sin(track)*6.));
    vec2 yarn; yarn.x=hit.arc*27.;
    float theta=track+.066*wobble+.036*sin(longitudinal*93.);
    yarn.y=20.*sin(theta);
    vec2 other=vec2(yarn.x,20.*cos(theta)+41.);
    float weight=sq(cos(theta));
    float fib1=mix(vnoise(other),vnoise(yarn),weight);
    float fib2=mix(vnoise(other*vec2(2.5,2.74)),vnoise(yarn*vec2(2.5,2.74)),weight);
    float microGrain=mix(vnoise(other*vec2(6.,4.7)),vnoise(yarn*vec2(6.,4.7)),weight);
    float atten=1./(1.+sq(px*625.));
    microGrain=mix(.5,microGrain,atten);
    fib2=mix(.5,fib2,sqrt(atten));
    float staple=.55*fib1+.31*fib2+.14*microGrain;
    float dyeVar = 0.92 + 0.16 * hit.idSeed;

    vec3 albedo;
    vec3 sssTint;
    float sheenAmt;
    if (hit.matId == 1) {
        albedo   = vec3(0.57, 0.45, 0.30) * dyeVar;
        sssTint  = vec3(0.90, 0.74, 0.50);
        sheenAmt = 0.36;
    } else if (hit.matId == 2) {
        albedo   = vec3(0.41, 0.085, 0.035) * dyeVar;
        sssTint  = vec3(0.95, 0.38, 0.14);
        sheenAmt = 0.44;
    } else {
        albedo   = vec3(0.034, 0.084, 0.158) * dyeVar;
        sssTint  = vec3(0.24, 0.40, 0.62);
        sheenAmt = 0.34;
    }

    // Contact pinch darkening right where leno warps clamp tightly onto weft picks & each other
    float nearPick = exp(-sq(fract(p.z / PITCH_Z + 0.5) - 0.5) * 14.0);
    float nearCross = exp(-sq(fract(p.z / PITCH_Z) - 0.5) * 16.0);
    float nearCol = exp(-sq(fract(p.x / PITCH_X + 0.5) - 0.5) * 14.0);
    float contactAO = 1.0 - 0.18 * nearCol * max(nearPick, nearCross * (hit.matId != 3 ? 1.0 : 0.0)) * (1.0 - sat(n.y));
    ao *= contactAO;

    // Crisp self-occlusion inside the 3-ply cleft + high-contrast spun fibre strands
    float grooveAO = mix(0.56, 1.04, plyCleft);
    float fibreMod = 0.19 + 1.51 * staple + 0.65 * (microGrain - 0.5);
    albedo *= grooveAO * fibreMod;

    if (mode == 1) {
        float lumVal = (hit.matId == 1) ? 0.68 : ((hit.matId == 2) ? 0.34 : 0.14);
        albedo = vec3(lumVal * dyeVar * grooveAO * fibreMod);
        sssTint = vec3(0.55);
    }

    // Perturb normal crisply across spun staple fibrils for unmistakable thread texture
    vec3 tDir = safeNorm(hit.tangent);
    vec3 bDir = safeNorm(cross(n, tDir));
    float fibSlope = (fib2-.5)*2.;
    vec3 nMicro = safeNorm(n + bDir * (fibSlope * 0.24 + (microGrain - 0.5) * 0.14)
                             + tDir * ((fib2 - 0.5) * 0.10));

    // Oren-Nayar-like wrapped diffuse for matte spun natural fibre
    float ndlRaw = dot(nMicro, keyDir);
    float wrapDiff = sat((ndlRaw + 0.24) / 1.24);
    float ndf = max(dot(nMicro, fillDir), 0.0);
    float ndr = max(dot(nMicro, rimDir), 0.0);

    // Anisotropic Kajiya-Kay fibre highlight aligned to spun yarn tangent
    vec3 hKey = safeNorm(keyDir + v);
    float th = dot(normalize(tDir+.46*twistSign*bDir), hKey);
    float sinTH = sqrt(max(1.0 - th * th, 1e-5));
    float kkSpec = pow(sinTH, 24.0) * max(dot(nMicro, keyDir), 0.0) * sh * (0.35 + 0.65 * staple) * plyCleft;

    // Grazing fuzzy wool/flax staple halo
    float cosV = sat(dot(n, v));
    float fuzzRim = pow(max(1.0 - cosV, 1e-5), 2.5);
    float fuzzBreakup=.72+.52*fib2;
    float backScatter = sat(dot(-v, keyDir) * 0.5 + 0.5);

    vec3 amb = (mode == 1)
        ? vec3(0.11 + 0.07 * n.y)
        : mix(vec3(0.050, 0.044, 0.042), vec3(0.125, 0.132, 0.148), 0.5 + 0.5 * n.y);

    vec3 direct = keyCol * wrapDiff * (0.10 + 0.90 * sh)
                + fillCol * ndf * 0.56
                + rimCol * ndr * 0.40;

    vec3 col = albedo * (amb + direct) * ao*(.37+.63*ao);
    col += mix(albedo, vec3(1.0, 0.96, 0.90), 0.38) * keyCol * kkSpec * sheenAmt * ao;

    // Fuzzy grazing fibre halo & backlit translucency
    float fuzzStrength = (mode == 3) ? 0.92 : 0.34;
    vec3 fuzzCol = (mode == 1) ? vec3(0.55) : mix(albedo * 1.45, sssTint, 0.50);
    col += fuzzCol * fuzzRim * fuzzBreakup * (0.24 + 0.76 * sh + (mode == 3 ? 0.68 * backScatter : 0.0)) * fuzzStrength * keyCol * 0.52;

    if (mode == 3) {
        float sss = pow(sat(dot(v, -keyDir) + 0.35), 2.3) * (0.35 + 0.65 * fuzzRim);
        col += sssTint * sss * keyCol * 0.45;
    }

    return col;
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

vec3 renderSample(vec2 subOff) {
    float ph = loopPhase();
    float a=TAU*ph;
    lift=.176+.078*sat(uOpen);
    vec3 at=vec3(0,lift-.05,0);
    float yaw=.22+.128*sin(a);
    float tilt=.90+.113*cos(a);
    vec3 view=vec3(sin(yaw)*cos(tilt),sin(tilt),cos(yaw)*cos(tilt));
    vec3 right=normalize(cross(vec3(0,1,0),view)),up=cross(view,right);
    px=(uCamMode==1?.71:4.46)/min(uResolution.x,uResolution.y*1.33333);
    vec2 uv=(gl_FragCoord.xy+subOff-uResolution*.5)*px;
    vec3 eye=at+view*5.+uv.x*right+uv.y*up;
    vec3 rd=-view;
    float groundT = rd.y < -0.002 ? min(FAR, -eye.y / rd.y) : FAR;
    nap=vec4(0);
    float t = traceHero(eye, rd, groundT);

    if (t < 0.0) {
        if (groundT < FAR) {
            return nap.rgb+(1.-nap.a)*shadeBench(eye + rd * groundT, rd, uLightMode);
        }
        vec3 bg = (uLightMode == 1) ? vec3(0.09) : vec3(0.055, 0.052, 0.058);
        return bg * (0.85 + 0.30 * sat(rd.y + 0.2));
    }

    vec3 p = eye + rd * t;
    vec3 n = calcNormal(p);
    YarnHit hit = mapHero(p);
    return nap.rgb+(1.-nap.a)*shadeHero(p, n, rd, hit, uLightMode);
}

void main() {
    // 4x rotated-grid supersampling
    vec3 c0 = renderSample(vec2(-.375,  .125));
    vec3 c1 = renderSample(vec2(.375,-.125));
    vec3 c2 = renderSample(vec2(.125,.375));
    vec3 c3 = renderSample(vec2(-.125,-.375));
    vec3 lin = .25*(c0+c1+c2+c3);

    vec3 mapped = acesToneMap(lin * 1.05);
    vec3 srgb = pow(max(mapped, vec3(1e-6)), vec3(1.0 / 2.2));

    if (uLightMode == 1) {
        float g = dot(srgb, vec3(0.299, 0.587, 0.114));
        srgb = vec3(g);
    }

    fragColor = vec4(clamp(srgb, 0.0, 1.0), 1.0);
}
