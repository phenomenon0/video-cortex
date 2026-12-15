#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Math Helpers
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;


float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}
float hash31(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}
float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);

    float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-06-powder-coat-orange-peel-texture
// David Hoskins hash, Inigo Quilez distance blends and normal,
// Krzysztof Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md.
float sq(float x){return x*x;}
float rect(vec2 p,vec2 b,float r){
    vec2 q=abs(p)-b+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
float rim(vec2 p){
    return min(length(p-.53)-.062,length(vec2(max(p.x,p.y),min(p.x,p.y))-vec2(.5525,-.236))-.076);
}
vec2 strapSpace(vec3 p){return vec2(p.x+p.z,p.x-p.z)*.70710678;}
float strap(vec3 p){
    vec2 st=strapSpace(p);
    // Developed width .226, .032 gauge. Concentric inside and outside bend.
    vec2 q=vec2(st.x-.550,p.y-.138);
    float d=length(min(q,0.))-min(max(q.x,0.),max(q.y,0.));

    float cut=rect(vec2(max(st.x-.860,p.y-.318)+.4,st.y),vec2(.4,.113),.074);
    return smax(smax(abs(d-.066)-.016,cut,.009),.062-length(p.xz-.53),.008);
}
float shell(vec3 p){
    vec2 xz=p.xz+.13;

    vec3 box=vec3(abs(xz)-.39,p.y-.94);
    float body=length(max(box,0.))+min(max(box.x,max(box.y,box.z)),0.)-.10;
    // Drawn panel, circular partially scored knockout, and shallow top pan.
    float panel=rect(p.xy-vec2(-.115,.569),vec2(.266,.156),.065);
    float stamp=length(vec2(panel,p.z-.347))-.039;
    body=smin(body,stamp,.024);
    vec2 k=p.zy-vec2(-.119,.558);
    float r=length(k);
    body=smin(body,smax(r-.21,p.x-.386,.034),.031);
    float bridge=abs(k.y+.37*k.x);
    float score=max(abs(r-.153)-.005,.018-bridge);
    body=smax(body,-length(vec2(max(score,0.),p.x-.388))+.010,.004);
    float lid=rect(xz,vec2(.336),.081);
    body=smin(body,smax(lid,p.y-1.062,.031),.026);
    float foot=rect(p.xz-.035,vec2(.655),.09);
    float base=smax(foot,abs(p.y-.028)-.028,.015);
    body=smin(max(body,.028-p.y),base,.070);
    float cavity=length(max(box,0.))+min(max(box.x,max(box.y,box.z)),0.)-.064;
    body=smax(body,-cavity,.021);
    return smax(body,-rim(p.xz),.011);
}
float scene(vec3 p){
    float d=shell(p);
    d=min(d,strap(p));
    return d;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00035;
    return normalize(k.xyy*scene(p+e*k.xyy)+k.yyx*scene(p+e*k.yyx)+
                     k.yxy*scene(p+e*k.yxy)+k.xxx*scene(p+e*k.xxx));
}
float shade(vec3 p,vec3 l){
    float t=.009,s=1.;
    for(int i=0;i<38;i++){
        float h=scene(p+t*l);
        s=min(s,3.2*h/t);
        if(h<.0002||t>4.5)break;
        t+=max(h,.006);
    }
    return smoothstep(0.,1.,s);
}
float occlusion(vec3 p,vec3 n){
    float a=0.;
    for(int i=1;i<=5;i++){
        float t=.009*float(i*i);
        vec3 q=p+n*t;
        a+=clamp(1.-min(scene(q),q.y)/t,0.,1.)*.18;
    }
    return 1.-a;
}
// Overlapping melt pools. Tilt the sampling axes between length scales.
const mat3 spin=mat3(.36,.48,-.8,-.8,.6,0.,.48,.64,.6);
// Compact radial kernels on a skew lattice, differentiated analytically.
vec4 pool(vec3 id,vec3 v){
    float a=max(.51-dot(v,v),0.);
    float h=hash31(id)-.5;
    return h*a*a*a*vec4(-8.*v,a);
}
vec4 flow(vec3 p){
    vec3 i=floor(p+dot(p,vec3(1./3.)));
    vec3 v=p-i+dot(i,vec3(1./6.));
    vec3 side=step(v.yzx,v),back=1.-side.zxy;
    vec3 b=min(side,back),c=max(side,back);
    return 14.*(pool(i,v)+pool(i+b,v-b+1./6.)+pool(i+c,v-c+1./3.)+pool(i+1.,v-.5));
}
vec3 slopes(vec3 p,float fp){
    vec4 a=flow(spin*p*22.);
    vec4 b=flow(spin*spin*p*53.);
    vec4 c=flow(p*118.);
    vec4 d=flow(spin*p*227.);
    float fine=1.-smoothstep(.001,.006,fp);
    vec3 g=a.xyz*spin*.017+b.xyz*spin*spin*.030+c.xyz*.018*fine+d.xyz*spin*.012*fine*fine;
    return g*(1.+uOpen)+uOpen*.048*b.xyz*spin*spin*b.w/sqrt(sq(b.w)+.005);
}
float fracture(vec3 p){
    vec2 uv=strapSpace(p);
    float f=length(vec3((uv.x-.455)*1.6,uv.y*.53,p.y-.992+.28*uv.y))-.026;
    f=min(f,length(vec3(uv.x-.467,(uv.y+.062)*.68,p.y-.962))-.009);
    f=min(f,length((p-vec3(.689,.051,.316))*vec3(1.,1.,.39))-.011);
    return f+.021*(vnoise(p*64.)-.5)+.010*(vnoise(p*196.)-.5)+.005*(vnoise(p*420.)-.5);
}
float sweep,lift;
vec3 key;
vec3 booth(vec3 p,vec3 r,float blur){
    vec3 v=normalize(r+.52*(p-vec3(0,.52,0)));
    float x=dot(v,vec3(.79,.0,.613))-.34*sweep-.09*v.y;
    float front=exp(-sq(x/(.061+blur))-.85*sq((v.y+.25-.14*lift)/.66))*smoothstep(.15,.5,v.z);
    float side=exp(-sq((v.z+.45+.15*lift)/(.084+blur))-sq((v.y-.045)/.67))*smoothstep(.3,.7,v.x);
    float roof=exp(-sq((v.x+.28-.16*sweep)/(.065+blur))-sq((v.z+.68)/.59))*smoothstep(.04,.29,v.y);
    float edge=exp(-sq((v.y-.66)/.19)-sq((v.x+.69)/.42));
    vec3 env=vec3(.049,.063,.082)*(.8+.6*v.y);
    env+=vec3(3.3,3.48,3.65)*front*(uLightMode==3?.19:1.);
    env+=vec3(2.7,3.39,4.)*side*(uLightMode==2?2.:1.);
    env+=vec3(1.7,1.85,2.0)*roof*(uLightMode==3?2.:1.);
    env+=vec3(2.3,2.14,1.94)*edge;
    env+=vec3(2.7,2.57,2.21)*exp(-sq((v.z-.48)/.105)-sq((v.x-.46)/.34))*smoothstep(.18,.5,v.y);
    return env;
}
vec3 render(vec2 xy){
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(.255,.885,.255):vec3(.018,.416,.018);
    vec3 ro=target+(macro?vec3(1.03,.49,1.25):vec3(2.90,1.94,3.62));
    vec3 f=normalize(target-ro),right=normalize(cross(f,vec3(0,1,0)));
    float focal=macro?3.19:2.51;
    vec2 uv=(xy-.5*uResolution)/uResolution.y;
    vec3 rd=normalize(f*focal+right*uv.x+cross(right,f)*uv.y);
    float floorT=-ro.y/rd.y;
    vec3 a=(vec3(-.64,0,-.64)-ro)/rd,b=(vec3(.70,1.08,.70)-ro)/rd;
    vec3 near=min(a,b),far=max(a,b);
    float t=max(near.x,max(near.y,near.z)),stop=min(far.x,min(far.y,far.z));
    bool hit=false;
    for(int i=0;i<150;i++){
        if(t>stop)break;
        float h=scene(ro+rd*t);
        if(h<.00007){hit=true;break;}
        t+=.86*h;
    }
    vec3 p=ro+rd*(hit?t:floorT);
    vec3 n=hit?normalAt(p):vec3(0,1,0);
    float ao=occlusion(p,n);
    float sh=shade(p+n*.003,key);
    if(!hit){
        float grain=.52*vnoise(p*9.)+.31*vnoise(p*47.)+.17*vnoise(p*215.);
        float pool=exp(-.49*sq(length(p.xz-vec2(-.76,.14))));
        float contact=smoothstep(.0,.09,scene(p));
        return vec3(.0014,.0016,.002)+vec3(.060,.071,.089)*(.8+.4*grain)*(.36+1.18*pool)*(.32+.68*sh)*(.39+.61*contact)*ao;
    }
    bool yellow=strap(p)<.0001;
    float fp=t/(focal*uResolution.y*max(.15,-dot(n,rd)));
    vec3 slope=slopes(p,fp);
    float chip=fracture(p);
    float metal=1.-smoothstep(-.002,.0001,chip);
    float coat=smoothstep(.001,.003,chip);
    vec3 grain=vec3(1,0,-1)*(vnoise(p*vec3(317,53,317))-.5);
    slope=slope*coat+.13*grain*metal;
    // Shallow fractured film lip. Keep steel grain independent of the resin.
    if(abs(chip)<.006){
        vec2 h=vec2(.0006,0.);
        vec3 lip=vec3(fracture(p+h.xyy)-chip,fracture(p+h.yxy)-chip,fracture(p+h.yyx)-chip);
        slope+=lip*230.*exp(-sq((chip-.001)/.002));
    }
    vec3 N=normalize(n-slope+n*dot(n,slope));
    float nv=clamp(-dot(rd,N),0.,1.);
    vec3 r=reflect(rd,N);
    float bead=exp(-sq(rim(p.xz)/.018))*(1.-smoothstep(.1,.13,p.y));
    vec3 paint=yellow?vec3(.84,.406,.008):vec3(.007,.143,.166);
    vec3 diffuse=mix(vec3(.17,.156,.126),paint*(1.-.18*bead),coat);
    float sun=max(0.,dot(N,key))*sh;
    float fill=max(0.,dot(N,normalize(vec3(.91,.25,-.35))));
    vec3 light=vec3(.105,.13,.15)*(.85+.48*N.y)+vec3(1.08,1.01,.92)*sun
              +vec3(.15,.21,.27)*fill;
    vec3 F=mix(mix(vec3(.044),vec3(.54,.55,.57),metal),vec3(.93),pow(1.-nv,5.));
    vec3 spec=booth(p,r,.035+.061*uOpen+.043*metal);
    float visible=1.;
    for(int i=1;i<=4;i++){
        float d=.024*float(i*i);
        visible=min(visible,smoothstep(-.04,.2,scene(p+n*.003+r*d)/d));
    }
    spec=mix(vec3(.033,.071,.078),spec,visible);
    return vec3(.0012)+(diffuse*light*(1.-metal)+spec*F*(.38+.62*max(metal,coat)))*ao*ao;
}
void main(){
    float phase=2.*PI*fract(uTime/3.);
    sweep=sin(phase-2.35);
    lift=cos(phase-2.35);
    key=normalize(vec3(-.48+.24*sweep,.89,1.0));
    if(uLightMode==2)key=normalize(vec3(1,.14,.13));
    if(uLightMode==3)key=normalize(vec3(-.38,.54,-1));
    vec2 off=vec2(.235,-.207);
    vec3 c=.5*(render(gl_FragCoord.xy+off)+render(gl_FragCoord.xy-off));
    c=.94*acesToneMap(c);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
