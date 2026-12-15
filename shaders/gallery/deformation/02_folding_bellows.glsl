#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-02-folding-bellows
// Folding bellows
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
uniform int uLightMode,uCamMode;
// Filmic mapping after Krzysztof Narkowicz.
const float PI=3.14159265, TAU=6.2831853;
float halfPitch,H,press;
float sq(float x){return x*x;}
float hash(vec2 p){
    uvec2 v=floatBitsToUint(p+312.78);
    uint k=v.x*1597334677u+v.y*3812015801u;
    k=(k^(k>>16))*2246822519u;
    return float(k^(k>>13))/4294967296.;
}
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float bevel(float a,float b,float w){
    vec2 q=vec2(a,b)+w;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-w;
}
vec2 joinPart(vec2 m,float d,float id){return d<m.x?vec2(d,id):m;}
vec2 scene(vec3 p){
    float r=length(p.yz),x=abs(p.x)-H;
    float bound=max(r-.52,x-.246);
    if(bound>.08)return vec2(bound,0);
    vec2 m=vec2(2.,0.);
    if(x<.06){
        // Fold the cross section from one root weld to the next.
        float u=halfPitch-abs(mod(min(x,0.),2.*halfPitch)-halfPitch);
        float t=clamp((r-.282)/.152,0.,1.);
        float a=2.*TAU*t;
        float dx=u-halfPitch*t-press*sin(a);
        float slope=(halfPitch+2.*TAU*press*cos(a))/.152;
        float skin=length(vec2(dx,r-.282-.152*t))-.004*sqrt(1.+slope*slope);
        skin=max(skin,x)*.66;
        float seam=min(length(vec2(u,r-.282)),length(vec2(u-halfPitch,r-.434)))-.008;
        m=vec2(skin,1.);
        m=joinPart(m,max(x-.006,seam),2.);
    }else m.x=x;
    if(x<-.065)return joinPart(m,-x,0.);
    float neck=bevel(abs(r-.257)-.029,abs(x-.06)-.06,.004);
    m=joinPart(m,neck,3.);
    float rim=bevel(abs(r-.374)-.146,abs(x-.174)-.072,.010);
    vec2 v=abs(p.yz);
    float hole=sqrt(max(0.,dot(v,v)+sq(.419)-.838*max(v.x,dot(v,vec2(.5,.8660254)))));
    rim=max(rim,max(.046-hole,.70710678*(.046+abs(x-.174)-.063-hole)));
    float seat=bevel(abs(r-.299)-.035,.231-x,.003);
    rim=max(rim,-seat);
    // Narrow tool relief on the circumference.
    rim=max(rim,.004-length(vec2(x-.147,r-.521)));
    m=joinPart(m,rim,4.);
    return joinPart(m,bevel(abs(r-.299)-.029,abs(x-.241)-.010,.003),5.);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(.00043,0.);
    return normalize(vec3(scene(p+k.xyy).x-scene(p-k.xyy).x,scene(p+k.yxy).x-scene(p-k.yxy).x,scene(p+k.yyx).x-scene(p-k.yyx).x));
}
float card(vec3 r,vec3 d,float w,float h,float b){
    d=normalize(d);
    vec3 t=normalize(cross(d,vec3(0,1,0)));
    vec2 q=abs(vec2(dot(r,t),dot(r,cross(t,d))))-vec2(w,h)*dot(r,d);
    return 1.-smoothstep(-b,b,max(q.x,q.y));
}
vec3 studio(vec3 r,vec3 p,float b){
    r=normalize(r+.28*p);
    if(uLightMode==2)r.xz=mat2(.6,.8,-.8,.6)*r.xz;
    if(uLightMode==3)r.z=-r.z;
    vec3 c=mix(vec3(.036,.044,.057),vec3(.18,.22,.27),smoothstep(-.45,.85,r.y));
    c+=vec3(2.6,2.45,2.1)*card(r,vec3(-.48,1,.42),1.25,.32,b);
    c+=vec3(1.7,2.25,3.)*card(r,vec3(.4,.46,-1),1.5,.14,b);
    c+=vec3(1.4,1.18,.94)*card(r,vec3(.95,.18,.56),.12,.85,b);
    c+=vec3(.62,.75,.9)*card(r,vec3(-1,.13,-.6),.24,.75,b);
    // Low reflector caught in the turned end face, with a dark flag below.
    c+=vec3(.93,.97,1.04)*card(r,vec3(.92,-.115,-1.),.46,.104,b*.81);
    return c;
}
vec3 shade(vec3 p,vec3 rd,float id){
    vec3 n=normalAt(p);
    float r=length(p.yz),x=abs(p.x)-H;
    float angle=atan(p.z,p.y+.000001);
    float axial=abs(n.x);
    vec2 uv=vec2(angle*.4,id<2.5?r:x);
    if(id>2.5 && axial>.86)uv.y=r;
    float lathe=grain(uv*vec2(6.,580.))-.5;
    float brush=grain(uv*vec2(70.,230.))-.5;
    float grit=grain(uv*440.)-.5;
    vec3 metal=vec3(.52,.575,.62);
    float rough=.19;
    if(id<2.5){
        float tint=smoothstep(.385,.434,r);
        metal=mix(vec3(.39,.445,.52),vec3(.72,.455,.21),tint);
        metal=mix(metal,vec3(.255,.19,.31),.83*exp(-sq((r-.423)/.006)));
        rough=.123;
        if(id==2.)metal=vec3(.75,.64,.47);
    }
    if(id==5.)metal=vec3(.96,.385,.151);
    vec3 tangent=vec3(0,-p.z,p.y)/r;
    n=normalize(n+cross(n,tangent)*(.065*lathe+.024*brush)+.012*tangent*grit);
    vec3 refl=reflect(rd,n);
    float vis=1.,ao=1.;
    for(int j=1;j<=5;j++){
        float s=.009*float(j*j);
        float occ=scene(p+n*s).x/s;
        ao-=.15*max(0.,.83-occ);
        vis=min(vis,smoothstep(.0,.48,scene(p+.002*n+refl*s).x/s));
    }
    float nv=clamp(-dot(rd,n),0.,1.);
    vec3 f=mix(metal,vec3(.98),pow(1.-nv,5.));
    vec3 env=studio(refl,p,rough);
    vec3 bounce=vec3(.08,.092,.115)*(.7+.45*n.y);
    if(id<2.5)bounce+=vec3(.134,.117,.102)*smoothstep(.3,.44,r)*(.7+.45*n.y);
    if(r<.242)env*=.29+.5*smoothstep(.15,.246,x);
    vec3 c=f*(env*mix(.085,1.,vis)+bounce)*ao;
    c*=1.+.24*lathe+.14*brush+.11*grit;
    return c*(.16+.84*smoothstep(-.54,-.19,p.y));
}
vec3 floorAt(vec3 p){
    vec2 q=p.xz;
    float edge=abs(q.x)-H-.174;
    float contact=length(vec2(max(0.,abs(edge)-.063),q.y));
    float ambient=exp(-4.*max(0.,edge-.065)-3.5*sq(q.y));
    float sh=exp(-5.*max(0.,abs(q.x-.22)-H-.17)-3.*sq(q.y+.32));
    float textureValue=.75+.25*grain(q*6.)+.24*grain(q*37.)+.16*grain(q*315.);
    vec3 base=vec3(.058,.08,.101)*textureValue*(.28+.83*exp(-.32*dot(q,q)));
    return base*(1.-.79*ambient)*(1.-.66*sh)*(1.-.92*exp(-18.*contact));
}
vec3 render(vec2 delta){
    vec2 uv=(2.*(gl_FragCoord.xy+delta)-uResolution)/min(uResolution.y,uResolution.x*.75);
    vec3 at=vec3(.06,-.035,0),eye=vec3(2.95,1.82,4.35);
    float focal=5.12;
    if(uCamMode==1){at=vec3(H-.09,.145,.21);eye=at+vec3(1.19,.72,2.09);focal=5.6;}
    vec3 f=normalize(at-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize(f*focal+uv.x*right+uv.y*cross(right,f));
    float floorT=(-.52-eye.y)/rd.y;
    float t=length(eye)-H-.83;
    for(int i=0;i<176;i++){
        vec3 p=eye+t*rd;
        vec2 m=scene(p);
        if(m.x<.00019 && m.y>0.)return shade(p,rd,m.y);
        t+=max(.00007,m.x*.95);
        if(t>floorT||t>length(eye)+1.6)break;
    }
    return floorAt(eye+floorT*rd);
}
void main(){
    float u=.5+.5*cos(TAU*fract(uTime/3.));
    halfPitch=.047+.030*u;
    H=12.*halfPitch;
    press=.001*sqrt(59.25-u*(34.+17.3*u));
    vec3 c=.25*(render(vec2(-.375,.125))+render(vec2(.375,-.125))
               +render(vec2(-.125,-.375))+render(vec2(.125,.375)));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    c=pow(max(c,0.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
