#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-03-english-oak
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;

// =============================================================================
// 03 · english_oak — Quercus robur lobed blade with strong midrib & laterals
// =============================================================================
// Botanical structure:
//   - Obovate overall outline (narrow auriculate base, widest at ~65% length,
//     broad rounded apex) with 5 asymmetric pairs of rounded lobes & sinuses.
//   - Strong, slightly sinuous midrib tapering smoothly from a short sturdy
//     petiole to the apex, prominently raised on the underside.
//   - Craspedodromous lateral veins branching obliquely from the midrib and
//     curving directly into the center of each corresponding lobe, plus subtle
//     tertiary vein network at macro scale.
//   - Leathery undulating blade with matte-satin deep oak green top and paler
//     glaucous-matte underside.
//
// Documented entry points:
//   void  evalOakBlade(vec2 p, out float dPlan, out float veinMask, out float vHeight, out float uNorm)
//   vec2  leafSDF(vec3 p, out vec4 attr)
//   vec3  leafNormal(vec3 p, float eps)
//   vec3  shadeLeaf(vec3 ro, vec3 rd, float t, float part, vec4 attr, float pxScale)
//   void  main()
// =============================================================================

uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uExposure;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI = 3.14159265359;

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdSegment(vec2 p, vec2 a, vec2 b, out float tSeg) {
    vec2 pa = p - a, ba = b - a;
    tSeg = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
    return length(pa - ba * tSeg);
}

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}

// Coordinates in the leaf frame. Rotation pivots at the end of the stalk.
float phase;
vec3 frame(vec3 v);
float sq(float a){return a*a;}
float rib(float z){return .038*sin(3.9*(z+.72))-.012*sin(7.*(z+.72));}
float growth(float z){return clamp((z+.72)/1.58,0.,1.);}
float surface(vec2 p){
    float u=growth(p.y),x=p.x-rib(p.y);
    return .107*sin(3.55*u)+.105*u*u*sin(phase-1.6*u)
        +.31*sqrt(x*x+.00016)+x*(.11*sin(7.*p.y)+.16*u*sin(phase-2.*u))
        +x*x*(.42*sin(14.*p.y+4.*x)-.34);
}
// Lateral origin, lobe centre (outward, axial) and terminal radius.
vec4 bud(int i,bool right){
    if(i==0)return right?vec4(-.69,.104,-.69,.075):vec4(-.68,.089,-.704,.068);
    if(i==1)return right?vec4(-.607,.209,-.515,.087):vec4(-.572,.213,-.461,.103);
    if(i==2)return right?vec4(-.431,.28,-.252,.116):vec4(-.362,.299,-.176,.109);
    if(i==3)return right?vec4(-.224,.343,.034,.111):vec4(-.143,.313,.101,.126);
    if(i==4)return right?vec4(.021,.33,.324,.114):vec4(.081,.304,.388,.113);
    return right?vec4(.282,.206,.594,.112):vec4(.353,.18,.638,.099);
}
void evalOakBlade(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float uNorm){
    uNorm=growth(p.y);
    float x=p.x-rib(p.y);
    vec2 q=vec2(abs(x),p.y);
    float t;
    dPlan=sdSegment(q,vec2(0,-.606),vec2(0,.72),t)-.114-.093*sin(PI*t);
    dPlan=smin(dPlan,length(q-vec2(0,.732))-.127,.05);
    float w=mix(.015,.001,uNorm);
    veinMask=exp(-sq(x/w));
    vHeight=veinMask*w;
    for(int i=0;i<6;i++){
        vec4 b=bud(i,x>=0.);
        vec2 axis=b.yz-vec2(0,b.x);
        vec2 r=q-vec2(0,b.x);
        float f=clamp(dot(r,axis)/dot(axis,axis),0.,1.28);
        float bend=(.013+.009*sin(float(i)*4.))*sin(PI*f*.82);
        vec2 off=r-axis*min(f,1.);
        float d=length(off)-b.w*(.78+.22*smoothstep(.45,1.,f));
        dPlan=smin(dPlan,d,.075);
        float l=length(axis);
        float h=(axis.x*r.y-axis.y*r.x)/l-bend;
        float k=clamp(f*l/(l+b.w),0.,1.);
        float radius=mix(i==0?.004:.007,.0008,k);
        float v=exp(-sq(h/radius))*(1.-smoothstep(.91,1.02,k))*smoothstep(-.01,.01,r.x);
        veinMask=max(veinMask,v*.92);
        vHeight=-smin(-vHeight,-v*radius,max(.000001,.0015*min(v,veinMask)));
    }
    dPlan+=.007*(vnoise(p*26.)-.5)+.003*(vnoise(p*90.)-.5);
}
float petioleSDF(vec3 p){
    float z=clamp(p.z,-.875,-.685);
    float f=clamp((-.72-z)/.155,0.,1.);
    return length(p-vec3(rib(z),surface(vec2(rib(z),z))-.036*f*f,z))
        -mix(.010,.016,smoothstep(.685,.735,-z))-.007*smoothstep(.73,1.,f);
}
vec2 leafSDF(vec3 p,out vec4 attr){
    float d,m,h,u;
    evalOakBlade(p.xz,d,m,h,u);
    float y=p.y-surface(p.xz);
    float thick=.0024+h*(y>0.?.5:1.1);
    float blade=max(d,abs(y)-thick);
    float stem=petioleSDF(p);
    attr=vec4(m,sign(y),.0048+1.38*h,u);
    return vec2(.54*smin(blade,stem,.006),float(stem<blade));
}
vec3 leafNormal(vec3 p,float eps){
    vec4 a;
    vec2 e=vec2(eps,-eps);
    return normalize(e.xyy*leafSDF(p+e.xyy,a).x+e.yyx*leafSDF(p+e.yyx,a).x+
        e.yxy*leafSDF(p+e.yxy,a).x+e.xxx*leafSDF(p+e.xxx,a).x);
}
vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

void getLighting(out vec3 keyDir, out vec3 keyCol, out vec3 fillDir, out vec3 fillCol, out vec3 backDir, out vec3 backCol, out vec3 bgTop, out vec3 bgBot) {
    bgTop = vec3(0.11, 0.125, 0.115);
    bgBot = vec3(0.044, 0.050, 0.046);
    if (uLightPreset == 1) {
        keyDir  = normalize(vec3(-0.15, -0.65, -0.74));
        keyCol  = vec3(3.5, 3.25, 2.65);
        fillDir = normalize(vec3(0.4, 0.8, 0.45));
        fillCol = vec3(0.42, 0.50, 0.55);
        backDir = keyDir;
        backCol = keyCol * 1.25;
    } else if (uLightPreset == 2) {
        keyDir  = normalize(vec3(0.92, 0.24, 0.30));
        keyCol  = vec3(2.9, 2.7, 2.35);
        fillDir = normalize(vec3(-0.6, 0.55, -0.55));
        fillCol = vec3(0.32, 0.38, 0.44);
        backDir = normalize(vec3(-0.7, -0.25, -0.65));
        backCol = vec3(0.7, 0.65, 0.5);
    } else if (uLightPreset == 3) {
        keyDir  = normalize(vec3(0.45, -0.78, 0.42));
        keyCol  = vec3(2.4, 2.3, 2.05);
        fillDir = normalize(vec3(-0.5, 0.6, -0.4));
        fillCol = vec3(0.55, 0.62, 0.68);
        backDir = normalize(vec3(-0.2, 0.85, -0.45));
        backCol = vec3(1.1, 1.05, 0.85);
    } else if (uLightPreset == 4 && length(uLightDir) > 0.01) {
        keyDir  = normalize(uLightDir);
        keyCol  = vec3(2.5, 2.4, 2.15);
        fillDir = normalize(vec3(-0.5, 0.65, 0.55));
        fillCol = vec3(0.45, 0.52, 0.58);
        backDir = -keyDir;
        backCol = vec3(0.9, 0.85, 0.7);
    } else {
        keyDir  = normalize(vec3(0.58, 0.76, 0.28));
        keyCol  = vec3(2.55, 2.42, 2.18);
        fillDir = normalize(vec3(-0.70, 0.50, 0.50));
        fillCol = vec3(0.48, 0.55, 0.60);
        backDir = normalize(vec3(-0.25, -0.55, -0.79));
        backCol = vec3(1.45, 1.38, 1.05);
    }
}

// Distorted vascular areoles
float net(vec2 p){
    vec2 a=floor(p),f=fract(p);
    float m=10.,n=10.;
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 b=vec2(i,j);
        vec2 r=b+.15+.7*vec2(hash21(a+b),hash21(a+b+31.))-f;
        float d=dot(r,r);
        n=min(n,max(m,d));m=min(m,d);
    }
    return sqrt(n)-sqrt(m);
}
// Fine branches leave a parent vein at alternating intervals.
// The broad depression along the parent shapes the sheen between lobes.
vec2 tissue(vec2 p){
    float x=p.x-rib(p.y);
    vec2 q=vec2(abs(x),p.y);
    float twigs=0.,ridge=0.;
    for(int i=1;i<6;i++){
        vec4 b=bud(i,x>=0.);
        vec2 axis=b.yz-vec2(0,b.x);
        vec2 r=q-vec2(0,b.x);
        float l=length(axis),a=dot(r,axis)/l;
        float y=(axis.x*r.y-axis.y*r.x)/l-(.013+.009*sin(float(i)*4.))*sin(PI*clamp(a/l,0.,1.28)*.82);
        float f=a/(l+b.w);
        float amount=smoothstep(.01,.17,f)*(1.-smoothstep(.73,1.05,f));
        ridge=max(ridge,exp(-sq(y/.041))*amount);
        float h=abs(y);
        float b0=(a-h*(.36+.95*h))*(12.+float(i)*.66)+.38*sign(y)+float(i)*.72;
        float id=floor(b0);
        float k=hash21(vec2(id+12.,sign(y)*float(i)+6.));
        float e=fract(b0)-.25-.47*k;
        twigs=max(twigs,exp(-sq(e/(.031-.014*smoothstep(0.,.13,h))))*amount*
                  (1.-smoothstep(.025,.094+.066*k,h)));
    }
    return vec2(twigs,ridge);
}
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
    vec3 p=ro+rd*t;
    vec2 q=p.xz;
    float d,v,h,u;
    evalOakBlade(q,d,v,h,u);
    vec3 N=leafNormal(p,clamp(t*pxScale*.65,.00045,.002));
    N=faceforward(N,rd,N);
    if(uDebugMode==1)return .5*N+.5;
    if(uDebugMode==2)return part>.5?vec3(.85,.55,.20):attr.y>0.?vec3(.16,.68,.28):vec3(.22,.46,.82);
    if(uDebugMode==3)return vec3(v,attr.z*30.,u);
    vec3 L,K,F,C,B,D,A,E;
    getLighting(L,K,F,C,B,D,A,E);
    if(uLightMode==2)L=normalize(vec3(.96,.18,-.3));
    if(uLightMode==3)L=normalize(vec3(-.37,-.83,.48));
    L=frame(L);
    vec2 r=q+.014*vec2(vnoise(q*25.),vnoise(q*24.+8.));
    vec2 vas=tissue(q+.004*vec2(vnoise(q*43.),vnoise(q*47.)));
    float cells=net(r*vec2(21,28));
    float network=exp(-cells*15.)+.46*exp(-net(r*76.)*9.);
    float grain=vnoise(q*220.);
    float age=.5*vnoise(q*6.)+.28*vnoise(r*18.)+.14*vnoise(q*54.)+.08*grain;
    float rim=exp(min(d,0.)*120.);
    float yellow=smoothstep(.32,.93,.74*age+.1+.16*rim-.067*vas.y);
    float burn=smoothstep(.82,1.02,age+.29*rim+.133*vnoise(q*135.));
    vec3 base=mix(vec3(.009,.051,.014),vec3(.154,.226,.024),yellow);
    if(attr.y<0.)base=mix(base,vec3(.14,.23,.077),.52);
    base*=.88+.18*grain+.26*network+.72*vas.x;
    base=mix(base,vec3(.125,.048,.009)*(.45+.67*grain+.46*network),burn);
    base*=1.-.18*vas.y;
    base=mix(base,vec3(.287,.326,.086),smoothstep(.12,.9,v)*.64);
    float stalk=smoothstep(.676,.734,-q.y)*max(part,v);
    vec3 wood=mix(vec3(.30,.31,.071),vec3(.134,.043,.009),smoothstep(.78,.9,-q.y));
    base=mix(base,wood*(.78+.35*vnoise(vec2((q.x-rib(q.y))*450.,q.y*28.))),stalk);
    vec2 e=vec2(.002,0.);
    vec2 grad=vec2(tissue(q+e).y-tissue(q-e).y,tissue(q+e.yx).y-tissue(q-e.yx).y);
    vec2 fine=vec2(vnoise(q*59.),vnoise(q*59.+9.))-.5;
    if(part<.5)N=normalize(N+attr.y*vec3(grad.x,0,grad.y)*1.77+vec3(fine.x,0,fine.y)*.135);
    N=normalize(N+vec3(grain-.5,0,vnoise(q*191.+3.)-.5)*.088);
    float lit=dot(N,L);
    float sun=.22+.78*smoothstep(.23,.67,vnoise(q*2.4+vec2(.11*sin(phase),1.4))+.18*vnoise(q*6.));
    float gloss=pow(max(0.,dot(N,(L-rd)/max(length(L-rd),.0001))),34.)*smoothstep(0.,.35,lit);
    vec3 spec=vec3(.73,.89,1.)*.134*gloss*sun*(1.-.6*v);
    vec3 trans=base*vec3(1.42,1.,.45)*exp(-attr.z*58.)*(.11+2.2*max(-lit,0.));
    return base*(vec3(.16,.184,.21)+sun*K*max(lit,0.)*.53)+trans*sun+spec;
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 frame(vec3 v){
    v.yz=rot(.136*sin(phase)+.038*sin(2.*phase+.4))*v.yz;
    v.xy=rot(.18*sin(phase-.8))*v.xy;
    return v;
}
vec3 canopy(vec2 q){
    float a=.61*vnoise(q*3.+3.)+.26*vnoise(q*7.)+.13*vnoise(q*15.);
    vec3 bg=mix(vec3(.004,.009,.009),vec3(.033,.062,.024),smoothstep(.3,.85,a));
    for(int i=0;i<32;i++){
        float f=float(i);
        vec2 pos=vec2(hash21(vec2(f,3.)),hash21(vec2(f,8.)))-.5;
        pos.x*=1.55;
        float radius=.042+.081*hash21(pos+3.);
        float disk=1.-smoothstep(radius*.53,radius*1.48,length(q-pos));
        bg+=disk*vec3(.18,.195,.109)*sq(max(0.,a-.23));
    }
    return bg*(.81+.68*q.y);
}
vec3 render(vec2 uv,float height){
    vec3 ro=vec3(1.44,2.49,-1.06),target=vec3(.018,.064,.009);
    float fov=27.;
    if(uCamMode==1){target=vec3(.04,.12,.04);fov=10.;}
    if(length(uCamPos)>.001){ro=uCamPos;target=uCamTarget;fov=36.;}
    if(uCamFov>1.)fov=uCamFov;
    vec3 w=normalize(target-ro),a=normalize(cross(w,abs(w.y)>.98?vec3(0,0,1):vec3(0,1,0)));
    float fl=.5/tan(radians(fov)*.5);
    vec3 rd=frame(normalize(w*fl+a*uv.x+cross(a,w)*uv.y));
    vec3 pivot=vec3(rib(-.875),-.033,-.875);
    ro=pivot+frame(ro-pivot);
    vec2 box=boxIntersect(ro,rd,vec3(-.56,-.29,-.92),vec3(.56,.42,.91));
    float t=max(.001,box.x);
    for(int i=0;i<128;i++){
        if(t>box.y)break;
        vec4 attr;
        vec2 hit=leafSDF(ro+t*rd,attr);
        if(hit.x<.00016)return shadeLeaf(ro,rd,t,hit.y,attr,1./(height*fl));
        t+=max(.00006,hit.x);
    }
    return canopy(uv);
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    vec2 res=uResolution.y>1.?uResolution:vec2(960,720);
    vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
    vec2 aa=vec2(.24,-.17)/res.y;
    vec3 c=.5*(render(uv+aa,res.y)+render(uv-aa,res.y));
    if(uDebugMode==0)c=pow(aces(max(c,vec3(0))*(uExposure>.001?uExposure:1.)),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
