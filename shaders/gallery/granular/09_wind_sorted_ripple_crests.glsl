#version 300 es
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

// -----------------------------------------------------------------------------
// Hash & Procedural Noise Utilities
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash32(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Wind-sorted ripple crests | preserved sediment block
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-granular-lib-09-wind-sorted-ripple-crests
// Hoskins hashes, Quilez distance blend & tetrahedral gradient, Narkowicz filmic fit.
float sq(float x){return x*x;}
float noise2(vec2 p){return valueNoise(p)-.5;}
float field(vec2 p){
    mat2 m=mat2(1.7,1.22,-1.22,1.7);
    return noise2(p)+.48*noise2(m*p+3.1)+.23*noise2(m*m*p);
}
float openAmt;
vec2 wind(vec2 p){return mat2(.946,-.324,.324,.946)*p;}
float edge(vec2 p){
    vec2 d=abs(p)-vec2(1.13,.91);
    return min(max(d.x,d.y),0.)+length(max(d,0.))-.03;
}
// Signed fractional turns at crest terminations. Fade amplitude at each core.
vec2 bed(vec2 p){
    vec2 q=wind(p);
    vec2 a=(q-vec2(.16,.14))*vec2(1.6,1.);
    vec2 b=(q+vec2(.57,.46))*vec2(1.5,1.);
    float turn=(atan(a.y,a.x+1e-7)-atan(b.y,b.x+1e-7))/TAU;
    float core=smoothstep(.0,.32,min(length(a),length(b)));
    float meander=field(q*vec2(1.15,1.8)+3.6);
    float t=q.x*2.96+turn+.45*meander+.17*sin(4.9*q.y+2.*q.x)+.39;
    float f=fract(t+.36)-.36;
    float lee=.307;
    float u=mix(f/(1.-lee),-f/lee,step(0.,f));
    // Round the crest and the concave toe independently.
    float opposite=-f/lee;
    float crest=u-.25*sq(max(0.,.34-abs(f/(1.-lee)-opposite)))/.34;
    float toe=(f-1.)/(1.-lee);
    float h=1.+max(crest,toe)+.25*sq(max(0.,.72-abs(crest-toe)))/.72;
    float height=(.044+.006*openAmt)*(.96+.29*noise2(q*3.3+7.));
    return vec2(.217+.055*field(q*1.23+4.)+height*mix(.44,h,core),h*core);
}
float loadAt(vec2 p,float h){
    vec2 q=wind(p);
    float s=field(q*vec2(9.,5.))+.48*noise2(p*46.);
    return smoothstep(.58-.09*openAmt,.96,h+.42*s);
}
// The upper envelope of partially buried grains, sampled across cell boundaries.
vec4 gravel(vec2 p,float density){
    vec2 g=p*94.;
    vec4 win=vec4(-1.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 c=floor(g)+vec2(i,j);
        vec2 v=g-c-.05-.90*hash22(c);
        vec3 seed=hash32(c+9.);
        float radius=.28+.27*seed.z;
        v.x+=.73*v.y*(seed.y-.5);
        v.y*=.85+.38*seed.x;
        v=mix(v,sign(v)*max(abs(v),vec2(.69*max(abs(v.x),abs(v.y)))),.42);
        float cap=radius-dot(v,v)/radius-2.35*max(0.,seed.x-density+.137);
        if(cap>win.x)win=vec4(cap,seed);
    }
    return win;
}
float dist(vec3 p){
    float e=edge(p.xz);
    if(e>.05)return max(e,-p.y);
    vec2 bh=bed(p.xz);
    float top=p.y-bh.x;
    if(abs(top)<.012 && e<.0){
        float relief=max(0.,gravel(p.xz,loadAt(p.xz,bh.y)).x);
        top-=.0052*relief*smoothstep(0.,.012,-e);
    }
    float rim=max(e,top);
    return max(-p.y,max(rim,(e+top+.009)*.707))+.002*sq(max(0.,1.-abs(e-top)/.008));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00049;
    return normalize(k.xyy*dist(p+k.xyy*e)+k.yyx*dist(p+k.yyx*e)+
                     k.yxy*dist(p+k.yxy*e)+k.xxx*dist(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.012;
    for(int i=0;i<44;i++){
        vec3 q=p+l*t;
        if(q.y>.36)break;
        float d=dist(q);
        v=min(v,.5+5.*d/t);
        if(v<.001)break;
        t+=max(.01,.74*d);
    }
    return clamp(v,0.,1.);
}
vec3 film(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
vec3 sampleBed(vec2 uv,vec3 l){
    bool macro=uCamMode==1;
    vec3 ta=macro?vec3(.08,.25,.14):vec3(0.,.16,0.);
    vec3 ro=ta+(macro?vec3(.44,.89,.92):vec3(2.12,3.25,4.32));
    vec3 w=normalize(ta-ro),r=normalize(cross(w,vec3(0,1,0)));
    vec3 rd=normalize((macro?2.41:2.26)*w+r*uv.x+cross(r,w)*uv.y);
    float t=(.36-ro.y)/rd.y, floorT=-ro.y/rd.y;
    bool hit=false;
    for(int i=0;i<180;i++){
        if(t>=floorT)break;
        float d=dist(ro+t*rd);
        if(d<.00006){hit=true;break;}
        t+=.49*d;
    }
    vec3 p=ro+rd*(hit?t:floorT);
    float e=edge(p.xz);
    if(!hit){
        float ao=1.-.86*exp(-max(e,0.)*12.);
        float tex=field(p.xz*2.)+.25*field(p.xz*36.);
        return vec3(.037,.049,.062)*ao*(.68+.39*tex+.52*shadow(p,l))*exp(-.17*dot(p.xz,p.xz));
    }
    vec3 n=normalAt(p);
    vec2 q=wind(p.xz);
    vec2 bh=bed(p.xz);
    float top=smoothstep(-.006,-.001,p.y-bh.x);
    float load=loadAt(p.xz,bh.y)*top;
    vec2 st=top>.5?p.xz:vec2(p.x+p.z,p.y);
    vec4 grain=gravel(p.xz,load);
    vec3 seed=grain.yzw;
    float mask=smoothstep(-.035,.05,grain.x)*top*smoothstep(0.,.012,-e);
    // Subgrain cavities and facets at the quartz scale.
    vec2 cell=st*416.+1.25*vec2(noise2(st*126.),noise2(st*139.+3.));
    float d1=5.,d2=5.,tint=0.;
    vec2 face=vec2(0.);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=floor(cell)+vec2(i,j);
        vec2 v=cell-k-.05-.9*hash22(k);
        float d=dot(v,v);
        if(d<d1){d2=d1;d1=d;face=v;tint=hash12(k+6.);}
        else d2=min(d2,d);
    }
    float sand=.58*(tint-.5)+.24*(smoothstep(.0,.19,d2-d1)-.6)+.32*noise2(st*178.);
    sand*=macro?1.:.72;
    float shadowGrain=max(0.,gravel(p.xz+l.xz*.004,load).x);
    float contact=1.-top*(1.-mask)*.72*smoothstep(.0,.38,shadowGrain);
    float layer=p.y+.065*q.x+.023*field(q*3.4)+.008*field(vec2(q.x*6.,p.y*21.));
    float cut=p.y-.103+.033*field(q*1.68)-.024*q.x;
    if(cut<0.)layer=cut-.095*q.x+.014*field(q*3.);
    float seam=valueNoise(vec2(layer*155.,q.y*2.));
    seam*=.51+.66*valueNoise(vec2(layer*48.,q.y));
    seam-=.46*exp(-abs(cut)*225.);
    vec3 color=mix(vec3(.54,.248,.087),vec3(.88,.64,.36),.55+.58*field(q*4.));
    color*=mix(.41+.82*seam,1.,top)*(1.+.92*sand);
    vec3 mineral=mix(vec3(.052,.041,.035),vec3(.36,.162,.062),seed.y*seed.y);
    color=mix(color,mineral,mask);
    color*=contact;
    vec3 gn=normalize(n+vec3(face.x,0.,face.y)*mix(macro?.35:.21,.14,mask));
    float sh=shadow(p+n*.002,l);
    float diff=max(0.,dot(gn,l));
    float shine=pow(max(dot(gn,normalize(l-rd)),0.),52.);
    float oc=mix(.55,1.,smoothstep(0.,.09,p.y))*(.79+.21*bh.y*top);
    return oc*color*vec3(.166,.179,.235)+sh*vec3(1.,.85,.65)*(color*diff*1.72+shine*(.035+.55*mask));
}
void main(){
    openAmt=clamp(uOpen,0.,1.);
    float phase=TAU*fract(uTime/3.)+.08;
    vec3 l=vec3(-1.,.32+.17*cos(phase),-.18+.65*sin(phase));
    if(uLightMode==2)l.y*=.46;
    if(uLightMode==3)l.xz=vec2(.35*l.z,-1.);
    if(uLightMode==1)l.y+=.25;
    l=normalize(l);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 o=vec2(.23,-.26);
    vec3 col=film(.5*(sampleBed((uv+o)/uResolution.y,l)+sampleBed((uv-o)/uResolution.y,l)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
