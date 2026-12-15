#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-05-lotus
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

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

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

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

vec2 boxIntersect(vec3 ro, vec3 rd, vec3 bmin, vec3 bmax) {
    vec3 inv = 1.0 / (rd + vec3(lessThan(abs(rd), vec3(1e-7))) * 1e-7);
    vec3 t0 = (bmin - ro) * inv;
    vec3 t1 = (bmax - ro) * inv;
    vec3 tsm = min(t0, t1);
    vec3 tbg = max(t0, t1);
    return vec2(max(max(tsm.x, tsm.y), tsm.z), min(min(tbg.x, tbg.y), tbg.z));
}

precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen;
const float water=-.68;
float phase;
vec3 hub;
mat3 frame;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
vec3 aces(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

// Nelumbo nucifera. A flexible petiole carries the shield above water.
// Position and slope both ease out toward the submerged end.
vec2 bend(float s){
    return vec2(.24,-.03)*sq(1.-s)+hub.xz*s*s;
}
vec3 toLeafLocal(vec3 p){return frame*(p-hub);}
float petioleSDF(vec3 p){
    float s=clamp((p.y-water)/(hub.y-water),0.,1.);
    vec3 q=p-vec3(bend(s).x,min(p.y,hub.y-.021),bend(s).y);
    return length(q)-.017-.006*s-.013*bell((1.-s)*13.);
}
float flow(float a,float r){
    return a+.043*sin(2.*a+.6)+.018*sin(5.*a-1.3)+.011*cos(8.*a+2.*r)
           +.018*sin(4.*a-5.*r)+.004*cos(7.*a+14.*r);
}
float border(float a){
    return .793+.047*sin(a-.7)+.033*cos(2.*a+.1)+.018*cos(5.*a+1.)
        +.011*sin(9.*a-.4)+.005*sin(17.*a)+.0025*cos(31.*a+2.*sin(6.*a));
}
float angle(vec2 p){return atan(p.y,p.x+1.e-8);}
// The thin tissue between ribs arches up. Free margin twists with a
// phase lag relative to the stalk, increasing toward the unsupported edge.
vec2 blade(vec2 p){
    float r=length(p), a=angle(p), x=min(r/.8,1.15);
    float u=flow(a,r)*21.;
    float h=.185*x*x+.038*x-.085*x*x*x*x;
    h+=smoothstep(.16,1.13,x)*(.074*sin(3.*a+.8)+.041*cos(5.*a-.7)+.027*sin(8.*a+1.1)
      +.031*sin(2.*a+phase-2.4*x)+.013*cos(11.*a+x*5.));
    h+=smoothstep(.68,1.14,x)*(.018*sin(16.*a+.8*sin(5.*a))+.008*sin(28.*a+phase));
    h-=.010*smoothstep(.02,.52,r)*(1.-.55*smoothstep(.47,.77,r))*exp(1.35*(cos(u)-1.));
    h+=.008*bell(r/.041)-.003*bell(r/.013);
    return vec2(r-border(a),h);
}
void evalLotusBlade(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float rNorm,out float hubMask){
    float a=angle(p),r=length(p);
    dPlan=r-border(a); rNorm=clamp(r/border(a),0.,1.);
    float k=flow(a,r)*21./TAU;
    float id=floor(k+.5);
    float rand=hash21(vec2(mod(id,21.),4.));
    float fork=smoothstep(.39+.16*rand,.79+.07*rand,r);
    float d=abs(k-id)*r*TAU/21.;
    float width=mix(.0047,.00145,rNorm);
    float v=bell((d-fork*r*.074)/width);
    hubMask=1.-smoothstep(.031,.049,r+.003*sin(7.*a));
    veinMask=max(v,hubMask);
    vHeight=width*veinMask;
}
vec2 surface(vec3 p,out vec4 attr){
    vec3 q=toLeafLocal(p);
    float stem=max(petioleSDF(p),q.y-.0005);
    vec2 b=blade(q.xz);
    float y=q.y-b.y;
    float thickness=.00165+.003*bell(length(q.xz)*7.);
    float disk=max(b.x,abs(y)-thickness);
    attr=vec4(0.,sign(y),2.*thickness,0.);
    return vec2(smin(disk,stem,.009),step(stem,disk));
}
vec2 leafSDF(vec3 p,out vec4 attr){
    vec2 d=surface(p,attr);
    float edge,height,r;
    evalLotusBlade(toLeafLocal(p).xz,edge,attr.x,height,r,attr.w);
    return d;
}
vec3 leafNormal(vec3 p,float eps){
    vec4 a;
    const vec2 e=vec2(1.,-1.);
    return normalize(e.xyy*surface(p+e.xyy*eps,a).x+e.yyx*surface(p+e.yyx*eps,a).x+
      e.yxy*surface(p+e.yxy*eps,a).x+e.xxx*surface(p+e.xxx*eps,a).x);
}
vec3 sun(){
    if(uLightPreset==4 && length(uLightDir)>.01)return normalize(uLightDir);
    if(uLightPreset==1||uLightMode==3)return normalize(vec3(-.15,-.55,-.82));
    if(uLightPreset==3)return normalize(vec3(.45,-.78,.42));
    if(uLightPreset==2||uLightMode==2)return normalize(vec3(.92,.24,.30));
    return normalize(vec3(-.83,.52,-.38));
}
float shade(vec3 p,vec3 l){
    float v=1.,t=.016;
    vec4 a;
    for(int i=0;i<26;i++){
        float d=surface(p+l*t,a).x;
        v=min(v,12.*d/t);
        if(v<.01||t>1.35)break;
        t+=max(.012,.68*d);
    }
    return clamp(v,0.,1.);
}
// Rounded distance to secondary areole boundaries.
float net(vec2 p){
    vec2 g=floor(p), f=p-g;
    float m=9.,n=9.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 o=vec2(i,j);
        vec2 d=o+.1+.8*vec2(hash21(g+o),hash21(g+o+18.))-f;
        float h=dot(d,d);
        n=min(n,max(m,h));m=min(m,h);
    }
    return sqrt(n)-sqrt(m);
}
float canopy(vec2 p){
    return smoothstep(.26,.66,.68*vnoise(p*2.2+4.)+.32*vnoise(p*5.2));
}
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
    vec3 p=ro+t*rd,q=toLeafLocal(p),L=sun(),V=-rd;
    vec3 N=leafNormal(p,.00052);
    N=faceforward(N,rd,N);
    if(uDebugMode==1)return .5+.5*N;
    if(uDebugMode==2)return part>.5?vec3(.85,.55,.20):(attr.y>0.?vec3(.15,.72,.55):vec3(.22,.46,.85));
    if(uDebugMode==3)return vec3(attr.x,attr.z*30.,attr.w);
    float light=shade(p+.006*N,L)*(.12+.88*canopy(p.xz-.6*L.xz));
    float nl=dot(N,L);
    if(part>.5){
        float s=clamp((p.y-water)/(hub.y-water),0.,1.);
        vec2 uv=vec2(angle(p.xz-bend(s)),p.y);
        return vec3(.145,.225,.052)*(.14+.43*max(0.,dot(N,normalize(vec3(-.7,.2,.7))))+1.7*light*max(nl,0.)+.22*max(-nl,0.))*
          (.76+.44*vnoise(uv*vec2(9.,7.)))*smoothstep(-.03,.08,p.y-water);
    }
    vec2 uv=q.xz;
    float r=length(uv),edge=border(angle(uv))-r;
    float grain=vnoise(uv*397.);
    vec2 w=uv+.009*vec2(vnoise(uv*31.),vnoise(uv*29.+3.));
    float cells=net(w*39.);
    // Small oblique side branches originate at each rib and dissolve
    // into the finer network before the next rib.
    float a=angle(uv);
    float sector=flow(a,r)*21./TAU;
    float tangent=fract(sector+.5)-.5;
    float lateral=abs(tangent)*r*TAU/21.;
    float branch=r-.63*lateral-.011*vnoise(uv*24.)+.008*sin(9.*a+18.*r);
    float twig=bell((fract(14.*branch+.32*sin(33.*r+4.*a))-.5)/.042)
      *smoothstep(.075,.32,r)*(1.-smoothstep(.38,.64,r))*(1.-smoothstep(.2,.49,abs(tangent)));
    float fine=net(w*130.);
    float mottle=.54*vnoise(w*6.)+.28*vnoise(w*19.)+.18*vnoise(w*63.);
    float vein=attr.x;
    float veinlets=.17*twig+.12*bell(cells/.10)+.058*bell(fine/.21);
    vec3 green=mix(vec3(.006,.064,.055),vec3(.074,.204,.048),smoothstep(.22,.84,mottle));
    green*=.89+.17*grain+.16*smoothstep(.02,.25,cells);
    if(attr.y<0.)green=mix(green,vec3(.21,.32,.16),.55);
    float rim=1.-smoothstep(.0004,.004+.008*sq(vnoise(uv*60.)),edge);
    vec3 pigment=mix(green,vec3(.22,.33,.092),min(1.,.52*vein+.43*attr.w+veinlets));
    pigment=mix(pigment,vec3(.43,.32,.05),rim*.67);
    float hubRing=bell((r-.029+.0015*sin(9.*angle(uv)))/.004);
    pigment=mix(pigment,vec3(.32,.38,.099)*(.68+.45*grain+.21*vnoise(uv*109.)-.2*hubRing),attr.w);
    pigment*=1.-.26*bell(r/.012);
    pigment*=.93+.13*smoothstep(.02,.35,fine);
    float wax=pow(max(dot(N,normalize(L+V+1.e-6)),0.),17.);
    vec3 diffuse=pigment*(vec3(.19,.28,.34)+vec3(2.3,2.13,1.49)*max(nl,0.)*light);
    vec3 transmitted=vec3(.27,.53,.069)*max(-nl,0.)*(.38+.74*light)*(max(.04,1.-.71*vein-veinlets))*(.48+mottle);
    return diffuse+transmitted+vec3(.58,.81,1.)*(.085*wax*light+.038*pow(1.-clamp(dot(N,V),0.,1.),3.))*(.8+.31*grain);
}
vec3 pond(vec3 p){
    vec2 uv=p.xz;
    float d=length(uv-vec2(.24,-.03));
    float rip=sin(89.*d-phase)*exp(-6.*d);
    float ripple=vnoise(uv*vec2(3.,10.)+.16*vec2(sin(phase),cos(phase)))+.14*rip;
    float sky=canopy(uv*.67+vec2(.5,.089*ripple));
    float shadow=smoothstep(.56,1.,length(uv-hub.xz+sun().xz*.76));
    vec3 c=mix(vec3(.003,.009,.009),vec3(.016,.037,.041),sky*sky*(.28+.72*shadow)*(.27+ripple));
    c+=vec3(.038,.051,.039)*smoothstep(.59,1.,ripple)*sky*shadow;
    // Project the reflected stem onto the water plane along the view ray.
    vec3 eye=length(uCamPos)>.001?uCamPos:vec3(0.,1.32,2.58);
    float s=clamp((uv.y+.03)*(eye.y-water)/max(.1,eye.z-uv.y)/(hub.y-water),0.,1.);
    vec2 reflected=mix(uv,eye.xz,-s*(hub.y-water)/max(.01,eye.y-water));
    float drift=s*(.16*(ripple-.5)+.038*sin(90.*uv.y+phase));
    float stalk=1.-smoothstep(.012,.026+s*.035,length(reflected-bend(s)+vec2(drift,0.)));
    c=mix(c,vec3(.015,.024,.005),stalk*.7);
    c*=1.+.32*rip;
    c+=vec3(.041,.063,.056)*bell((d-.023)/.004)*smoothstep(-.017,.02,uv.x-.24);
    return c;
}
vec3 sampleLotus(vec2 pixel){
    phase=TAU*fract(uTime/3.);
    hub=vec3(.062*sin(phase),.11-.006*sq(sin(phase)),.024*cos(phase));
    frame=mat3(1.);
    for(int i=0;i<3;i++){
        frame[i].xy=turn(-.305+.085*sin(phase+.35))*frame[i].xy;
        frame[i].yz=turn(-.125-.068*cos(phase))*frame[i].yz;
    }
    vec2 res=max(uResolution,vec2(1.));
    vec2 uv=(pixel-.5*res)/res.y;
    vec3 ro=vec3(0,1.32,2.58),target=vec3(-.015,.005,0.);
    float fov=30.8;
    if(uCamMode==1){target=hub+vec3(.107,.038,.09);fov=11.;}
    if(length(uCamPos)>.001){ro=uCamPos;target=uCamTarget;}
    if(uCamFov>1.)fov=uCamFov;
    vec3 F=normalize(target-ro),R=normalize(cross(F,abs(F.y)>.98?vec3(0,0,1):vec3(0,1,0)));
    float fl=.5/tan(radians(fov*.5));
    vec3 rd=normalize(F*fl+R*uv.x+cross(R,F)*uv.y);
    float tw=(water-ro.y)/(rd.y+1.e-8);
    vec3 col=tw>0.?pond(ro+rd*tw):vec3(.016,.038,.04);
    vec2 box=boxIntersect(ro,rd,vec3(-1.,water,-1.),vec3(1.,1.,1.));
    float t=max(.001,box.x);
    vec4 a;
    float best=1.,nearT=t;
    for(int i=0;i<320;i++){
        if(t>box.y)break;
        vec2 h=surface(ro+rd*t,a);
        if(h.x<best){nearT=t;best=h.x;}
        // A nearly tangent ray can linger above one of the fine folds.
        if(h.x<.00038 || (i==319 && best<.0015)){
            t=nearT;
            h=leafSDF(ro+rd*t,a);
            col=shadeLeaf(ro,rd,t,h.y,a,1./(res.y*fl));
            break;
        }
        t+=.51*h.x;
    }
    if(uDebugMode==0)col=pow(aces(col*(uExposure>.001?uExposure:1.)*(1.-.36*dot(uv,uv))),vec3(1./2.2));
    if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
    return col;
}
void main(){
    vec3 c=vec3(0.);
    vec2 offset=vec2(.125,.375);
    for(int j=0;j<4;j++){
        c+=sampleLotus(gl_FragCoord.xy+offset);
        offset=vec2(-offset.y,offset.x);
    }
    fragColor=vec4(c*.25,1.);
}
