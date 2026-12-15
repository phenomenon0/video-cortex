#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-09-hemp-rope-end
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

precision highp int;
// Three-strand hawser. Counter-twisted yarns, compressed whipping,
// graded unlay and loose bast. References retained from the study:
// Costello (1997), Hearle et al. (1969), Marschner et al. (2003).
uniform int uLightMode,uCamMode;
uniform vec2  uResolution;
uniform float uTime;
uniform float uWindStrength;
uniform vec3 uWindDirection; // rope-local; zero selects broadside flow
uniform vec3 uWindAnchorWorld, uWindWaveVector;
uniform highp uint uWindID;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}
float cell(float n){
    uint x=uint(int(n))*747796405u+2891336453u;
    x=(x^(x>>16u))*2246822519u;
    return float((x^(x>>13u))>>8u)/16777216.;
}
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n = i.x + i.y * 57.0 + i.z * 113.0;
    return mix(
        mix(mix(cell(n + 0.0),   cell(n + 1.0),   f.x),
            mix(cell(n + 57.0),  cell(n + 58.0),  f.x), f.y),
        mix(mix(cell(n + 113.0), cell(n + 114.0), f.x),
            mix(cell(n + 170.0), cell(n + 171.0), f.x), f.y), f.z);
}

float unlayIntegral(float x, float a, float w) {
    float t = (x - a) / w;
    if (t <= 0.0) return 0.0;
    if (t >= 1.0) return w * (0.5 + (t - 1.0));
    return w * (t * t * t - 0.5 * t * t * t * t);
}

// Inlined subset of common/wind.glsl for standalone shader hosts.
float windSpringHarmonic(float phase, float n) {
    float ratio = n / 3.35;
    float realPart = 1. - ratio * ratio;
    float loss = 2. * .24 * ratio;
    return (realPart * cos(n * phase) + loss * sin(n * phase))
           / (realPart * realPart + loss * loss);
}

// Returns dimensionless bend, axial roll (radians) and dimensionless edge flex.
vec3 windResponse(float seconds, float period, float intensity, float flutterPhase) {
    float strength = clamp(intensity, 0., 1.);
    if (strength == 0. || period <= 0.) return vec3(0.);
    float phase = 6.28318530718 * (mod(seconds, period) / period);
    float gust = .5 - .5 * cos(phase);
    gust *= gust;
    gust *= gust;
    // sin(phase/2)^8, expanded into four harmonics. Each harmonic gets
    // its own amplitude and phase lag, so the stalk recoils on release.
    float bend = (35. - 56.*windSpringHarmonic(phase,1.) + 28.*windSpringHarmonic(phase,2.)
                  - 8.*windSpringHarmonic(phase,3.) + windSpringHarmonic(phase,4.)) / 128.;
    float load = strength * gust;
    float flutter = smoothstep(.18, .76, load);
    return vec3(strength * bend,
                    .16 * load + .43 * flutter * sin(8.*phase + flutterPhase - .55),
                    flutter * sin(8.*phase + flutterPhase - 1.18));
}

// Deterministic [0,1) variate. Keep the same persistent ID through reordering/LOD.
float windTrait(highp uint id, highp uint stream) {
    highp uint x = id * 747796405u + stream * 2891336453u + 1u;
    x ^= x >> 16u;
    x *= 2246822519u;
    x ^= x >> 13u;
    x *= 3266489917u;
    x ^= x >> 16u;
    return float(x >> 8u) / 16777216.;
}

// waveVector points downwind, in gust cycles per world unit. Its reciprocal
// magnitude is the distance between fronts. Use the same field for all leaves.
// One period contains one main gust. The envelope repeats after three gusts.
vec3 windInstanceSample(float seconds, float period, float intensity,
                        vec3 restAnchorWorld, vec3 waveVector, highp uint persistentID) {
    if (period <= 0. || intensity <= 0.) return vec3(0.);
    float cycles = mod(seconds, 3. * period) / period - dot(restAnchorWorld, waveVector);
    float envelope = .84 + .16*cos(2.09439510239 * cycles);
    float lag = .035 * (windTrait(persistentID, 0u) - .5);
    float flutterPhase = 6.28318530718 * windTrait(persistentID, 1u);
    vec3 response = windResponse((cycles-lag)*period, period,
                                 clamp(intensity, 0., 1.) * envelope, flutterPhase);
    response.x *= mix(.82, 1.18, windTrait(persistentID, 2u));
    response.yz *= mix(.75, 1.25, windTrait(persistentID, 3u));
    return response;
}

int preset,mask;
float phase,roll,footprint;
vec2 flow;
vec2 circle(float a){return vec2(sin(a),cos(a));}
vec2 axis(float x){
    float b=max(x+.56,0.);
    return vec2(.151*x-.023-.055*b*b,.04*sin(x*2.))+
         flow*b*b*(.041*sin(phase-1.8*b)+.012*sin(2.*phase-3.*b));
}
float yarnEndX(int s,int y,float seed){
    return .41+.21*hash11(float(s*3+y)*5.37+seed*11.7+2.1);
}
vec2 strand(int s,float x){
    float t=max(x+.12,0.);
    float a=float(s)*TAU/3.+6.15*(x-unlayIntegral(x,-.14,.42))+.75+roll;
    return circle(a)*(.102+.29*t*t+.012*sin(12.*t+float(s)*4.)*t);
}
float cinch(float x){return .78+.22*smoothstep(.092,.19,abs(x+.67));}
vec3 yarnCenterRaw(int s,int y,float x,float seed,out float r){
    float id=float(s*3+y);
    vec3 h=hash31(id*6.13+seed*13.1+4.7);
    float a=float(y)*TAU/3.-12.3*(x-unlayIntegral(x,.035,.41))+float(s)*.9+roll;
    float b=max(x-.08-.10*h.x,0.);
    vec2 off=circle(a)*(.042+b*b*(.24+.24*h.y))+
        b*b*(.055*circle(16.*x+id*3.)+flow*.055*sin(2.*phase+id-6.*x)-vec2(.035,0));
    float e=yarnEndX(s,y,seed);
    r=cinch(x)*(.057-.012*smoothstep(-.13,.26,x))*(1.-smoothstep(e-.26,e,x))*
      (1.+.044*sin(29.*x+id)+.026*sin(63.*x-id));
    return vec3(x,axis(x)+cinch(x)*(strand(s,x)+off));
}
vec3 yarnPos(int s,int y,float x,float seed,out vec3 t,out float r){
    float z;
    vec3 p=yarnCenterRaw(s,y,x,seed,r);
    t=normalize(yarnCenterRaw(s,y,x+.002,seed,z)-p);
    return p;
}
float field(vec3 p,out int id){
    float x=p.x,d=2.;
    id=0;
    vec2 q=p.yz-axis(x);
    float bound=length(q)-.216-.95*max(x+.14,0.)*max(x+.14,0.);
    if(bound>.22)return bound;
    for(int s=0;s<3;s++){
        for(int y=0;y<3;y++){
            float e=yarnEndX(s,y,uSeed),r;
            vec3 c=yarnCenterRaw(s,y,min(x,e),uSeed,r);
            float h=length(p-c)-r;
            if(h<d){d=h;id=1+s*3+y;}
        }
    }
    // A compacted underlayer fills the valleys beneath the whipping.
    float wrap=x+.67-.003*(atan(q.y,q.x+1e-7)+roll);
    float bed=max(length(q)-.163,abs(x+.67)-.076);
    if(bed<d){d=bed;id=10;}
    float w=clamp(floor(wrap/.01884956+.5),-4.,4.);
    float ring=length(vec2(wrap-.01884956*w,length(q)-.171))-.010;
    if(ring<d){d=ring;id=10;}
    return d;
}
float ropeSDFOnly(vec3 p){int i;return field(p,i);}
float ropeSDF(vec3 p,out int id,out vec3 t,out float u){
    float d=field(p,id),r;
    t=vec3(1,0,0);u=p.x;
    if(id>0 && id<10)yarnPos((id-1)/3,(id-1)%3,p.x,uSeed,t,r);
    if(id==10){vec2 q=p.yz-axis(p.x);t=normalize(vec3(.003,-q.y,q.x));}
    return d;
}
vec3 ropeNormal(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00055;
    return normalize(k.xyy*ropeSDFOnly(p+k.xyy*e)+k.yyx*ropeSDFOnly(p+k.yyx*e)+
       k.yxy*ropeSDFOnly(p+k.yxy*e)+k.xxx*ropeSDFOnly(p+k.xxx*e)+1.e-9);
}
struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float rimBoost = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        // Front / Key
        rig.keyDir  = normalize(vec3(0.38, 0.58, 0.72));
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.1 * mKey;
        rig.fillDir = normalize(vec3(-0.70, 0.30, 0.55));
        rig.fillCol = vec3(0.50, 0.62, 0.80) * 0.50 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        // Grazing / Raking (carves deep helical twist valleys & shadows)
        rig.keyDir  = normalize(vec3(0.92, 0.26, 0.28));
        rig.keyCol  = vec3(1.00, 0.90, 0.76) * 3.6 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.50));
        rig.fillCol = vec3(0.40, 0.52, 0.74) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(-0.88, 0.22, -0.40));
        rig.rimCol  = vec3(0.85, 0.90, 1.00) * 0.35 * mRim;
    } else if (preset == 3) {
        // Backlit (dense rope core goes dark silhouette; frayed whiskers ignite golden)
        rig.keyDir  = normalize(vec3(0.15, 0.32, -0.93));
        rig.keyCol  = vec3(1.00, 0.92, 0.78) * (3.4 + 1.5 * rimBoost) * mKey;
        rig.fillDir = normalize(vec3(-0.35, 0.35, 0.85));
        rig.fillCol = vec3(0.45, 0.56, 0.76) * 0.24 * mFill;
        rig.rimDir  = normalize(vec3(-0.45, 0.28, -0.85));
        rig.rimCol  = vec3(0.98, 0.92, 0.82) * (1.4 + 0.8 * rimBoost) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.4, 0.55, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 3.2 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.35, 0.55));
        rig.fillCol = vec3(0.46, 0.58, 0.78) * 0.38 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.30, -0.88));
        rig.rimCol  = vec3(0.95, 0.92, 0.86) * (1.1 * rimBoost) * mRim;
    } else {
        // Hero: warm side-top key + cool fill + golden rim catching frayed broom
        rig.keyDir  = normalize(vec3(0.48, 0.62, 0.62));
        rig.keyCol  = vec3(1.00, 0.94, 0.85) * 3.0 * mKey;
        rig.fillDir = normalize(vec3(-0.72, 0.26, 0.56));
        rig.fillCol = vec3(0.44, 0.58, 0.80) * 0.44 * mFill;
        rig.rimDir  = normalize(vec3(0.28, 0.36, -0.89));
        rig.rimCol  = vec3(1.00, 0.92, 0.78) * (2.2 + 1.1 * rimBoost) * mRim;
    }
    return rig;
}

float ropeShadow(vec3 p, vec3 L) {
    float t = 0.012;
    float res = 1.0;
    for (int i = 0; i < 20; i++) {
        float d = ropeSDFOnly(p + L * t);
        if(d<.0001)return .06;
        res = min(res, 5.0 * d / t);
        t += clamp(d, 0.004, 0.12);
        if (t > 1.0) break;
    }
    return clamp(res, 0.06, 1.0);
}

float ropeAO(vec3 p, vec3 N) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 1; i <= 5; i++) {
        float h = 0.012 * float(i) * float(i);
        float d = ropeSDFOnly(p + N * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.6 * occ, 0.08, 1.0);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float sq(float x){return x*x;}
vec3 shadeBast(vec3 p,vec3 N,vec3 T,vec3 V,int id,float x,LightRig rig,float ao){
    float r=.045;vec3 t;
    vec2 q=p.yz-axis(x);
    if(id!=10)q=p.yz-yarnPos((id-1)/3,(id-1)%3,x,uSeed,t,r).yz;
    float a=atan(q.x,q.y+1.e-8)-roll;
    float u=a-6.*x+.06*sin(26.*x+float(id)+2.*a)+.024*sin(63.*x+a);
    if(id==10)u=x*21.+.036*sin(a*19.+150.*x);
    vec3 coord=vec3(circle(u),x);
    float coarse=vnoise3(coord*vec3(12,12,8));
    float mid=vnoise3(coord*vec3(43,43,19)+.92*coarse);
    float fine=vnoise3(coord*vec3(99,99,89)+1.4*mid);
    float micro=vnoise3(coord*vec3(134,134,165)+2.*fine);
    // Filter the finest bundles where a pixel spans much of the yarn arc.
    float arc=footprint/(max(id==10?.045:r,.005)*max(.16,abs(dot(N,V))));
    float grain=.57*(coarse-.5)+.86*(mid-.5)*(1.-.8*smoothstep(.04,.18,arc))
                +.91*(fine-.5)*(1.-smoothstep(.025,.11,arc))
                +.68*(micro-.5)*(1.-smoothstep(.014,.07,arc));
    grain*=mix(.36,1.,smoothstep(.02,.42,abs(dot(N,V))));
    vec3 dye=mix(vec3(.16,.076,.029),vec3(.51,.342,.175),.7*coarse+.3*hash11(float(id)+.2));
    if(id==10)dye=vec3(.057,.032,.018);
    dye*=exp(1.52*grain);
    vec3 n=normalize(N+cross(T,N)*grain*.94);
    vec3 col=dye*vec3(.16,.17,.21)*ao*ao;
    for(int i=0;i<3;i++){
        vec3 L=i==0?rig.keyDir:i==1?rig.fillDir:rig.rimDir;
        vec3 lc=i==0?rig.keyCol:i==1?rig.fillCol:rig.rimCol;
        float sh=i==1?ao:ropeShadow(p+.004*N,L);
        float light=max(0.,dot(n,L)*.84+.16);
        float sheen=exp(-14.*sq(dot(T,normalize(L+V+1.e-6))));
        float fuzz=sq(1.-abs(dot(N,V)));
        col+=lc*sh*ao*(light*(dye*.31+.015*sheen)+dye*.14*fuzz*max(dot(n,L)+.4,0.));
    }
    return col;
}
vec3 shadeWhisker(vec3 p,vec3 T,vec3 V,LightRig rig,float sh){
    return vec3(.49,.318,.148)*(.073+rig.fillCol*.11+sh*(rig.keyCol*.21+rig.rimCol*.195)*
      (1.-.65*sq(dot(T,rig.keyDir))));
}
void main(){
    phase=TAU*fract(uTime/3.);
    roll=.23*sin(phase+.45);
    flow=length(uWindDirection)>.001?normalize(uWindDirection).yz:vec2(.94,.32);
    vec3 gust=windInstanceSample(uTime,1.,uWindStrength,uWindAnchorWorld,uWindWaveVector,uWindID);
    flow*=1.+1.6*gust.x;
    preset=uLightMode>=2?uLightMode:uLightPreset;
    mask=uLightMask==0 && length(uCamPos)==0.?7:uLightMask;
    LightRig rig=getLightRig();
    vec3 ro=length(uCamPos)<.001?vec3(.22,.28,2.4):uCamPos;
    vec3 target=length(uCamPos)<.001?vec3(.05,0,0):uCamTarget;
    if(uCamMode==1)target+=vec3(.21,-.03,.04);
    vec3 fw=normalize(target-ro),rt=normalize(cross(fw,vec3(0,1,.00001))),up=cross(rt,fw);
    float px=2.*tan(radians(uCamFov>1.?uCamFov:35.)*.5)/uResolution.y*(uCamMode==1?.445:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec3 rd=normalize(fw+px*(uv.x*rt+uv.y*up));
    vec3 col=vec3(.006,.011,.015)+vec3(.017,.028,.034)*exp(-3.*dot(uv/uResolution.y-vec2(.25,.2),uv/uResolution.y-vec2(.25,.2)));
    float depth=100.,ao=1.,dist=max(.001,length(ro)-1.65);
    int id=0;vec3 N=vec3(0);
    for(int j=0;j<132;j++){
        vec3 p=ro+rd*dist;
        float h=ropeSDFOnly(p);
        if(h<.00032){
            vec3 T;float u;
            ropeSDF(p,id,T,u);N=ropeNormal(p);depth=dist;
            ao=ropeAO(p,N);
            footprint=dist*px;
            col=shadeBast(p,N,T,-rd,id,u,rig,ao);
            break;
        }
        dist+=.49*h;
        if(dist>length(ro)+1.65)break;
    }
    // Broken bundles and shorter flyaways. Integrate coverage once per curve.
    float alpha=0.;vec3 fibre=vec3(0);
    for(int j=0;j<840;j++){
        int s=j%3,y=(j/3)%3;
        float k=float(j)+uSeed*21.;
        vec3 h=hash31(k*2.17+.9),b=hash31(k*4.91+5.3);
        bool end=j<345;
        bool lint=j>=540;
        float x=end?yarnEndX(s,y,uSeed)-.18*h.x-.045:mix(-1.,.36,h.x);
        float r;vec3 T;
        vec3 root=yarnPos(s,y,x,uSeed,T,r);
        vec2 radial=circle(h.y*TAU+roll);
        if(!end){
            if(abs(x+.67)<.093)continue;
            vec2 outwards=root.yz-axis(x)-cinch(x)*strand(s,x);
            radial=normalize(outwards+.035*radial);
        }
        root.yz+=radial*r*.93;
        if(lint && h.z<.43)T=-T;
        float len=end?.105+.182*b.x:.046+.137*b.x;
        if(lint)len=.025+.073*b.x;
        if(length(cross(root-ro,rd))>len*1.95+.01)continue;
        vec3 prev=root,dir=vec3(1,0,0);
        float best=10.,z=0.,u=0.;
        for(int i=1;i<=18;i++){
            float f=float(i)/18.;
            vec3 q=root+T*f*len;
            float curl=roll+b.z*TAU;
            q.yz+=len*(.021+.043*h.z)*(circle(curl+f*(6.+6.*b.y))-circle(curl));
            if(lint)q.yz+=len*radial*.41*sin(f*2.65);
            q.yz+=len*f*(radial*(.18+.46*b.y)+f*(circle(roll+h.z*TAU)*.37+flow*.14*sin(2.*phase-5.*x+b.z)-vec2(.105,0.))
                    +.046*(circle(f*5.+b.z*TAU+roll)-circle(b.z*TAU+roll)));
            vec3 v=q-prev,w=prev-ro;
            vec3 dv=v-rd*dot(rd,v);
            float t=clamp(-dot(w,dv)/max(dot(dv,dv),1.e-10),0.,1.);
            vec3 dp=w+t*v;
            float d=length(cross(rd,dp));
            if(d<best){best=d;z=dot(rd,dp);u=f+(t-1.)/18.;dir=v;}
            prev=q;
        }
        if(z>=depth || z<=0.)continue;
        float width=(end?.00031+.00127*b.z:(lint?.00048:.00070))*(1.-.91*u*u);
        float pix=px*z;
        float cov=smoothstep(.0,.085,u)*(1.-smoothstep(max(0.,width-.63*pix),width+.72*pix,best))*min(1.,2.*width/pix);
        if(cov<.001)continue;
        vec3 p=ro+rd*z;
        float sh=ropeShadow(p,rig.keyDir);
        vec3 c=shadeWhisker(p,normalize(dir),-rd,rig,sh)*(.27+1.15*h.y)*(.87+.13*sin(31.*u+53.*b.x));
        fibre+=c*cov*(1.-alpha);
        alpha+=cov*(1.-alpha);
    }
    col=col*(1.-alpha)+fibre;
    col=pow(acesToneMap(col*(uExposure>.05?uExposure:1.)),vec3(1./2.2));
    if(uDebugMode==1)col=.5+.5*N;
    if(uDebugMode==2)col=.5+.45*cos(float(id)*2.3+vec3(0,2,4));
    if(uDebugMode==3)col=vec3(ao,alpha,min(depth/4.,1.));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
