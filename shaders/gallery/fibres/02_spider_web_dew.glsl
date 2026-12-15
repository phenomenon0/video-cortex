#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-02-spider-web-dew
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;

// =============================================================================
// 02 · spiderWebDew — Dew droplets on a tensioned orb-weaver spider web
// =============================================================================
// Physical & literature grounding:
//   - Architecture: 21 tensioned radial dragline spokes + sagging parabolic
//     viscid capture spiral turns on a gently wind-bowed orb plane, carrying
//     prolate dew beads attached directly to evaluated strand positions with
//     Plateau-Rayleigh inspired spacing and size variation.
//   - Primary references:
//     * Zheng et al. (2010), "Directional water collection on wetted spider
//       silk", Nature 463 — spindle-knots & prolate droplet attachment.
//     * Vollrath & Porter (2006), "Spider silk as archetypal protein elastomer",
//       Soft Matter 2 — radial dragline vs compliant capture spiral mechanics.
//     * Marschner et al. (2003), ACM TOG — anisotropic cylindrical silk R/TT.
//     * Hecht (2017), "Optics" — Snell refraction (water n = 1.333) & Fresnel.
//
// Documented entry points:
//   float webSurfaceZ(vec2 xy)
//   vec3  spokePoint(int i, float r, float seed)
//   vec3  catenaryPoint(int sec, int ring, float u, float seed, out vec3 tanDir)
//   bool  intersectDroplet(vec3 ro, vec3 rd, vec3 c, vec3 axis, float rEq, float rAx,
//                          out float tHit, out vec3 nHit)
//   vec3  shadeDroplet(vec3 p, vec3 N, vec3 V, LightRig rig)
//   vec3  shadeSilk(vec3 T, vec3 V, LightRig rig, bool isRadial)
//
// Supported uniform controls:
//   uResolution, uTime, uCamPos, uCamTarget, uCamFov,
//   uLightPreset (0=Hero, 1=Front/Key, 2=Grazing, 3=Backlit, 4=Custom),
//   uLightDir, uInternalLight (point-lamp accent), uExposure, uLightMask,
//   uSeed, uDebugMode (0=Beauty, 1=Tangent/Normal, 2=Component ID, 3=Coverage/Optical)
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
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


uniform int uCamMode, uLightMode;
const int NUM_SPOKES=21;
const float pitch=.091;
float phase, wind;
vec3 hub;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

bool intersectDroplet(vec3 ro, vec3 rd, vec3 c, vec3 axis, float rEq, float rAx,
                      out float tHit, out vec3 nHit) {
    vec3 oc = ro - c;
    vec3 u = axis;
    vec3 v = normalize(abs(u.y) < 0.9 ? cross(u, vec3(0.0, 1.0, 0.0)) : cross(u, vec3(1.0, 0.0, 0.0)));
    vec3 w = cross(u, v);

    vec3 oL = vec3(dot(oc, u) / rAx, dot(oc, v) / rEq, dot(oc, w) / rEq);
    vec3 dL = vec3(dot(rd, u) / rAx, dot(rd, v) / rEq, dot(rd, w) / rEq);

    float A = dot(dL, dL);
    float B = dot(oL, dL);
    vec3 nearPoint=oL-dL*(B/A);
    float disc = A*(1.-dot(nearPoint,nearPoint));
    if (disc < 0.0) return false;
    float t = (-B - sqrt(disc)) / A;
    if (t < 0.01) return false;

    tHit = t;
    vec3 pL = nearPoint - dL * (sqrt(disc)/A);
    vec3 nL = vec3(pL.x / rAx, pL.y / rEq, pL.z / rEq);
    nHit = normalize(u * nL.x + v * nL.y + w * nL.z);
    return true;
}

struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    int preset=uLightMode>=2?uLightMode:uLightPreset; LightRig rig; int mask=length(uCamPos)<.001 && uLightMask==0?7:uLightMask;
    float mKey  = ((mask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((mask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((mask & 4) != 0) ? 1.0 : 0.0;
    float accent = clamp(uInternalLight, 0.0, 2.0);

    if (preset == 1) {
        rig.keyDir  = normalize(vec3(0.40, 0.55, 0.73));
        rig.keyCol  = vec3(1.00, 0.96, 0.90) * 3.4 * mKey;
        rig.fillDir = normalize(vec3(-0.65, 0.30, 0.60));
        rig.fillCol = vec3(0.45, 0.62, 0.85) * 0.45 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (preset == 2) {
        rig.keyDir  = normalize(vec3(0.95, 0.22, 0.20));
        rig.keyCol  = vec3(1.00, 0.90, 0.75) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-0.55, 0.35, 0.55));
        rig.fillCol = vec3(0.38, 0.55, 0.78) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(-0.85, 0.15, -0.45));
        rig.rimCol  = vec3(0.82, 0.92, 1.00) * 0.45 * mRim;
    } else if (preset == 3) {
        rig.keyDir  = normalize(vec3(-0.22, 0.32, -0.92));
        rig.keyCol  = vec3(1.00, 0.94, 0.82) * (3.4 + 1.2 * accent) * mKey;
        rig.fillDir = normalize(vec3(0.30, 0.40, 0.85));
        rig.fillCol = vec3(0.45, 0.60, 0.82) * 0.28 * mFill;
        rig.rimDir  = normalize(vec3(0.38, 0.28, -0.88));
        rig.rimCol  = vec3(0.90, 0.96, 1.00) * (1.4 + 0.7 * accent) * mRim;
    } else if (preset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.45, 0.5, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.95, 0.88) * 3.6 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.35, 0.55));
        rig.fillCol = vec3(0.44, 0.60, 0.84) * 0.38 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.6, 0.30, -0.85));
        rig.rimCol  = vec3(0.95, 0.97, 1.00) * (1.2 * accent) * mRim;
    } else {
        rig.keyDir  = normalize(vec3(0.55, 0.48, 0.68));
        rig.keyCol  = vec3(1.00, 0.93, 0.82) * 3.4 * mKey;
        rig.fillDir = normalize(vec3(-0.68, 0.32, 0.58));
        rig.fillCol = vec3(0.42, 0.62, 0.86) * 0.40 * mFill;
        rig.rimDir  = normalize(vec3(-0.35, 0.38, -0.85));
        rig.rimCol  = vec3(0.94, 0.97, 1.00) * (2.4 + 1.0 * accent) * mRim;
    }
    return rig;
}

float gaussLobe(float x, float b) {
    return exp(-0.5 * x * x / (b * b)) / (b * 2.5066283);
}

vec3 shadeSilkLight(vec3 T, vec3 V, vec3 L, vec3 lCol, bool isRadial) {
    if (dot(lCol, lCol) < 1e-6) return vec3(0.0);
    float sI = clamp(dot(L, T), -1.0, 1.0);
    float sR = clamp(dot(V, T), -1.0, 1.0);
    float th = 0.5 * (asin(sI) + asin(sR));
    float td = 0.5 * (asin(sI) - asin(sR));
    vec3 Lp = L - T * sI;
    vec3 Vp = V - T * sR;
    float cphi = clamp(dot(Lp, Vp) * inversesqrt(max(dot(Lp, Lp) * dot(Vp, Vp), 1e-8)), -1.0, 1.0);
    float chalf = sqrt(0.5 + 0.5 * cphi);
    float shalf = sqrt(0.5 - 0.5 * cphi);
    float cd = max(cos(td), 0.25);
    float cI = sqrt(max(1.0 - sI * sI, 0.0));
    float norm = cI / (cd * cd);

    float F = 0.048 + 0.952 * pow(1.0 - cd * chalf, 5.0);
    float beta = isRadial ? 0.085 : 0.115;
    vec3 silkTint = isRadial ? vec3(0.95, 0.97, 1.00) : vec3(0.96, 0.95, 0.91);

    vec3 R  = vec3(F * 0.38 * chalf * gaussLobe(th, beta)) * norm;
    vec3 TT = (1.0 - F) * (1.0 - F) * silkTint * 0.48 * (exp(-6.0 * chalf * chalf) + pow(shalf, 12.0)) * gaussLobe(th, 0.7 * beta + 0.025) * norm;
    vec3 diff = silkTint * 0.06 * cI;
    return (R + TT + diff) * lCol;
}

vec3 shadeSilk(vec3 T, vec3 V, LightRig rig, bool isRadial) {
    return shadeSilkLight(T, V, rig.keyDir,  rig.keyCol,  isRadial)
         + shadeSilkLight(T, V, rig.fillDir, rig.fillCol, isRadial)
         + shadeSilkLight(T, V, rig.rimDir,  rig.rimCol,  isRadial);
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// The tilted orb is locally a shallow cone. Every spoke runs from
// the moving hub to a fixed outer frame at radius 2.55.
const mat3 basis=mat3(.8,0,.6, 0,1,0, -.6,0,.8);
float sq(float a){return a*a;}
float webSurfaceZ(vec2 xy){return hub.z*(1.-length(xy-hub.xy)/2.55);}
float angleAt(int i,float seed){
    return (float((i+21)%21)+.28+.53*(hash11(float((i+21)%21)+seed+1.7)-.5))*TAU/21.;
}
vec3 spokePoint(int i,float r,float seed){
    float a=angleAt(i,seed);
    return hub+r*(vec3(cos(a),sin(a),0)-hub/2.55);
}
float radiusAt(int i,int k,float seed){
    int n=k*21+i;
    return pitch*(1.36+float(n)/21.+.26*(hash11(float(n)+seed+7.4)-.5)+.27*sin(float(n)*.37));
}
vec3 bow(vec3 a,vec3 b,float h){
    vec3 t=normalize(b-a);
    vec3 load=vec3(0,-.036-.038*h,.032*wind+.012*sin(phase*2.+a.x*3.));
    return length(b-a)*(load-t*dot(t,load));
}
vec3 curve(vec3 a,vec3 b,vec3 s,float u,out vec3 T){
    T=normalize(b-a+4.*(1.-2.*u)*s);
    return mix(a,b,u)+4.*u*(1.-u)*s;
}
vec3 catenaryPoint(int i,int k,float u,float seed,out vec3 T){
    vec3 a=spokePoint(i,radiusAt(i,k,seed),seed), b=spokePoint(i+1,radiusAt(i+1,k,seed),seed);
    return curve(a,b,bow(a,b,hash11(float(i+k*21)+seed+.37)),u,T);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    float j=i.x+59.*i.y;
    return mix(mix(hash11(j+.2),hash11(j+1.2),f.x),mix(hash11(j+59.2),hash11(j+60.2),f.x),f.y);
}
vec3 grove(vec3 d){
    vec2 q=d.xy/(.6+abs(d.z));
    float n=noise2(q*vec2(9,5)+4.)+.47*noise2(q*vec2(31,18))+.22*noise2(q*61.);
    float trees=.23*sin(14.*q.x+2.*q.y)+.19*sin(27.*q.x-q.y);
    float sky=smoothstep(.08,.24,d.y+.28*(n-.83)+.32*trees);
    sky*=.44+.56*smoothstep(.05,.23,abs(sin(11.*q.x+q.y)));
    return mix(vec3(.009,.023,.018)*(.25+n*n),vec3(.41,.7,.93)*(.42+n),sky)
        +vec3(1,.56,.21)*exp(-22.*sq(d.y-.22)-6.*sq(d.x+.36))*n*n*.55;
}
vec3 sampleBackdrop(vec3 d){
    vec2 p=d.xy/(.32+abs(d.z))*3.;
    float sun=exp(-2.7*sq(p.x+.68)-3.*sq(p.y-.53));
    float n=noise2(p*2.1+4.)+.53*noise2(p*4.9)+.19*noise2(p*10.);
    vec3 col=mix(vec3(.004,.012,.019),vec3(.023,.064,.047),n*n*.58)+sun*vec3(.094,.053,.012)*sq(n);
    for(int i=0;i<104;i++){
        float j=float(i);
        vec2 c=vec2(hash11(j+3.8)*2.8-1.4, hash11(j+112.3)*2.-.85);
        float r=.017+.168*hash11(j+40.2);
        float x=length(p-c)/r;
        float w=.092+.76*hash11(j+28.9);
        col+=mix(vec3(.028,.054,.05),vec3(.24,.14,.04),sun)*sq(hash11(j+82.2))*
           (1.-smoothstep(1.-w,1.+w,x))*(.58+.45*x);
    }
    return col;
}
vec3 shadeDroplet(vec3 p,vec3 N,vec3 V,LightRig rig){
    float nv=clamp(dot(N,V),0.,1.);
    vec3 inner=refract(-V,N,.7502);
    vec3 exitN=normalize(N-2.*dot(N,inner)*inner);
    vec3 through=refract(inner,-exitN,1.333);
    float F=.021+.979*pow(1.-nv,5.);
    vec3 r=reflect(-V,N);
    vec3 col=mix(grove(through)*(.055+.59*nv),grove(r),F);
    for(int i=0;i<3;i++){
        vec3 L=i==0?rig.keyDir:i==1?rig.fillDir:rig.rimDir;
        vec3 C=i==0?rig.keyCol:i==1?rig.fillCol:rig.rimCol;
        float l=dot(L,r);
        col+=C*(5.*exp(208.*(l-1.))+.18*exp(13.*(l-1.))+
              .66*exp(24.*(dot(L,through)-1.)));
    }
    return col;
}
vec3 eye,ray,axis,center;
float pixel,nearest,opacity,kind,dropR,dropA;
vec3 tangent;
vec3 rejectRay(vec3 v){return v-ray*dot(v,ray);}
void strand(vec3 a,vec3 b,vec3 sag,float id,bool radial,float span){
    vec3 d=rejectRay(b-a), f=rejectRay(a-eye),s=rejectRay(sag);
    float u=clamp(-dot(f,d)/max(dot(d,d),1.e-10),0.,1.);
    if(length(f+u*d)>length(s)+.05)return;
    for(int j=0;j<3;j++){
        vec3 g=d+4.*(1.-2.*u)*s;
        u=clamp(u-dot(g,f+d*u+4.*u*(1.-u)*s)/max(dot(g,g),1.e-10),0.,1.);
    }
    vec3 T;
    vec3 p=curve(a,b,sag,u,T);
    float dist=length(rejectRay(p-eye));
    float width=radial?.00031:.000216;
    float blur=pixel+.0062*abs(p.z+.75*p.x-.59);
    float cov=(1.-smoothstep(max(0.,width-.57*blur),width+.85*blur,dist))*min(1.,2.*width/blur);
    if(cov>opacity){opacity=cov;tangent=T;kind=radial?.18:.45;}
    if(radial||span==0.||dist>.045)return;
    // Evaluate material spacing in the unstressed frame.
    float count=max(1.,floor(span/(.027+.064*sq(hash11(id+.68)))));
    // Local collection sites have drained their small neighbors.
    bool pool=id==104.||id==125.||id==145.||id==82.||id==126.;
    if(pool)count=2.;
    float stepLen=span/count;
    for(int j=-1;j<=1;j++){
        float cell=floor(u*count)+float(j);
        if(cell<0.||cell>=count)continue;
        float h=id*13.+cell+.418+uSeed;
        float t=(cell+.5+.25*(hash11(h)-.5))/count;
        float r=min(.019,stepLen*( .029+.209*pow(hash11(h+2.3),3.4)));
        if(pool && cell==mod(id,2.))r=min(.026,.214*stepLen);
        vec3 q=curve(a,b,sag,t,T);
        q.y-=.15*r;
        float ax=r*1.095;
        vec3 delta=rejectRay(q-eye);
        vec3 dir=rejectRay(T);
        float rho=sqrt(max(0.,dot(delta,delta)-(sq(ax/r)-1.)*sq(dot(delta,dir))/(1.+(sq(ax/r)-1.)*dot(dir,dir))))-r;
        if(rho<nearest){
            nearest=rho;axis=T;center=q;dropR=r;dropA=ax;
        }
    }
}
void main(){
    phase=TAU*fract(uTime/3.);
    wind=.81*sin(phase)+.19*sin(2.*phase-.8);
    hub=vec3(.049*sin(phase-.5),.019*cos(phase),.08+.155*wind);
    vec3 ro=length(uCamPos)>.001?uCamPos:vec3(.15,.1,2.35);
    vec3 fw=normalize(uCamTarget-ro),rt=normalize(cross(fw,vec3(0,1,0))),up=cross(rt,fw);
    float scale=2.*tan(.5*radians(uCamFov>1.?uCamFov:36.))/(uCamMode==1?2.26:1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 rd=normalize(fw+scale*(rt*uv.x+up*uv.y));
    eye=(ro-vec3(-.46,.215,-.21))*basis;
    ray=rd*basis;
    float t=-eye.z/(abs(ray.z)<.001?.001:ray.z);
    for(int j=0;j<4;j++){
        vec3 p=eye+ray*t;
        t+=(webSurfaceZ(p.xy)-p.z)/(abs(ray.z)<.001?.001:ray.z);
    }
    vec2 rel=(eye+t*ray-hub).xy;
    float radius=length(rel);
    int sec=int(floor(atan(rel.y,rel.x+1.e-8)*21./TAU-.28));
    sec=(sec+21)%21;
    if(atan(sin(atan(rel.y,rel.x+1.e-8)-angleAt(sec,uSeed)),cos(atan(rel.y,rel.x+1.e-8)-angleAt(sec,uSeed)))<0.)sec=(sec+20)%21;
    else if(sin(atan(rel.y,rel.x+1.e-8)-angleAt(sec+1,uSeed))>0.)sec=(sec+1)%21;
    pixel=max(.00001,t*scale/uResolution.y);
    nearest=100.;opacity=0.;kind=0.;tangent=vec3(0);
    if(t>0. && radius<2.64){
        for(int j=-1;j<=1;j++){
            int i=(sec+j+21)%21;
            strand(hub,spokePoint(i,2.55,uSeed),vec3(0),0.,true,2.55);
            if(radius<.103){
                for(int w=0;w<5;w++){
                    float n=float(w*21+i);
                    float ra=.014+.014*(n/21.+.48*hash11(n+.39));
                    float rb=.014+.014*((n+1.)/21.+.48*hash11(n+1.39));
                    strand(spokePoint(i,ra,uSeed),spokePoint(i+1,rb,uSeed),vec3(0),n,false,0.);
                }
            }
            int ring=int(round(radius/pitch-1.36-float(i)/21.));
            for(int m=-2;m<=2;m++){
                int k=ring+m;
                if(k<0||k>23)continue;
                vec3 a=spokePoint(i,radiusAt(i,k,uSeed),uSeed),b=spokePoint(i+1,radiusAt(i+1,k,uSeed),uSeed);
                float id=float(i+k*21);
                strand(a,b,bow(a,b,hash11(id+uSeed+.37)),id,false,length((b-a)+hub*((radiusAt(i+1,k,uSeed)-radiusAt(i,k,uSeed))/2.55)));
            }
        }
    }
    LightRig rig=getLightRig();
    vec3 col=sampleBackdrop(rd)*(.87-.45*dot(uv,uv)/(1.+dot(uv,uv)));
    vec3 normal=basis*tangent;
    if(opacity>0.)col=mix(col,shadeSilk(normal,-rd,rig,kind<.3)*(.34+.68*noise2(rel*13.))+vec3(.018,.035,.043),opacity);
    float alpha=0.;
    if(nearest<pixel+.019){
        float hit;vec3 N;
        float blur=pixel+.0062*abs(center.z+.75*center.x-.59);
        alpha=(1.-smoothstep(-.65*blur,.65*blur,nearest))*min(1.,sq(2.*dropR/blur));
        bool inside=intersectDroplet(eye,ray,center,axis,dropR,dropA,hit,N);
        if(!inside)
            N=normalize(rejectRay(eye-center));
        normal=basis*N;kind=.82;
        vec3 water=shadeDroplet(ro+rd*t,normal,-rd,rig);
        // Refracted ray against the short silk core crossing the bead.
        if(inside){
            vec3 path=refract(ray,N,.7502);
            vec3 side=cross(axis,path);
            float offset=abs(dot((eye-center)+hit*ray-vec3(0,.15*dropR,0),side))/max(.001,length(side));
            float thread=1.-smoothstep(.00008,.00032+.76*blur,offset);
            water=mix(water,.038+.48*water,thread*min(.85,.00065/blur));
        }
        float focus=smoothstep(.001,.007,blur-pixel);
        float resolved=smoothstep(.65,4.,dropR/blur);
        water=mix(vec3(.133,.165,.177),water,(.1+.9*resolved)*(1.-.81*focus));
        col=mix(col,water,alpha);
    }
    col=pow(acesToneMap(col*(uExposure>.05?uExposure:1.)),vec3(1./2.2));
    if(uDebugMode==1)col=mix(vec3(.04),normal*.5+.5,max(alpha,opacity));
    if(uDebugMode==2)col=mix(vec3(.04),.5+.45*cos(TAU*(kind+vec3(0,.33,.67))),max(alpha,opacity));
    if(uDebugMode==3)col=vec3(opacity,alpha*.85,alpha*.95+opacity*.4);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
