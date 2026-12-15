#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-11-overlapping-blades-of-a-variable-iris
// Overlapping blades of a variable iris
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
// Filmic curve adapted from Krzysztof Narkowicz, ACES Filmic Tone Mapping Curve.
const float T=6.283185307,S=T/9.,P=.955,R=1.58;
float opening,phaseC,beta,drive,px;
vec2 dir(float a){return vec2(cos(a),sin(a));}
mat2 rot(float a){vec2 v=dir(a);return mat2(v,v.yx*vec2(-1,1));}
float angle(vec2 p){return atan(p.y,p.x+1e-8);}
float sq(float x){return x*x;}
float hash(vec2 v){
    uvec2 i=uvec2(ivec2(v));uint h=i.x*1597334677u+i.y*3812015801u;
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))*2.3283064e-10;
}
float grain(vec2 p){
    vec2 u=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(hash(u),hash(u+vec2(1,0)),f.x),mix(hash(u+vec2(0,1)),hash(u+1.),f.x),f.y)-.5;
}
float box(vec2 p,vec2 b){vec2 d=abs(p)-b;return length(max(d,0.))+min(max(d.x,d.y),0.);}
float plate(float d,float z,float halfZ,float bevel){return box(vec2(d+1.,z),vec2(1.,halfZ)-bevel)-bevel;}
float ann(float r,float a,float b){return max(a-r,r-b);}
vec2 pick(vec2 a,float d,float id){return a.x<d?a:vec2(d,id);}
vec2 fold(float r,float a,float s){return r*dir(mod(a+s*.5,s)-s*.5);}
vec2 crank(){return vec2(P,0)+.161*dir(beta-.815);}
vec2 screw(float r,float a){return fold(r,a-1.571,T/3.)-vec2(.951,0);}
vec2 hardware(vec3 p){
    float r=length(p.xy),z=p.z;
    if(r<.76)return vec2(.795-r,0);
    float a=angle(p.xy);
    vec2 m=vec2(plate(ann(r,.813,1.186),z-.081,.081,.018),1);
    m=pick(m,plate(ann(r,1.17,1.193),z-.117,.013,.005),2.);
    m=pick(m,plate(ann(r,.835,1.19),z-.175,.013,.004),3.);
    vec2 seat=screw(r,a);
    float cut=min(-p.y-.715*p.x,-p.y+.715*p.x);
    // Retaining bridge over leaves; cut down to reveal pivot and follower.
    float lid=max(max(ann(r,.805,1.041),cut),.048-length(seat));
    m=pick(m,plate(lid,z-.269,.049,.009),1.);
    m=pick(m,plate(max(ann(r,.824,.834),cut+.009),z-.318,.002,.0015),2.);
    if(length(seat)<.07){
        vec2 uv=rot(.6+sin(floor((a-1.571)/(T/3.)+.5)*4.))*seat;
        float head=plate(length(uv)-.044,z-.265,.049,.006);
        m=pick(m,max(head,-max(box(uv,vec2(.052,.006)),.302-z)),4.);
    }
    vec2 v=fold(r,a,S)-vec2(P,0);
    if((-sin(S*floor(a/S+.5))-.715*abs(cos(S*floor(a/S+.5))))>0.){
        m=pick(m,plate(length(v)-.049,z-.222,.007,.003),3.);
        m=pick(m,plate(length(v)-.034,z-.218,.023,.006),2.);
    }
    vec2 slot=fold(r,a-drive,S)-vec2(1.112,0);
    float groove=length(vec2(max(abs(slot.x)-.016,0.),slot.y))-.027;
    m=pick(m,plate(ann(r,1.159,1.181),z-.1985,.0105,.003),1.);
    m=pick(m,plate(max(ann(r,1.05,1.205-.0025*(1.+cos(180.*(a-drive)))),-groove),z-.25,.041,.008),3.);
    m=pick(m,plate(length(v+vec2(P,0)-crank())-.025,z-.248,.045,.004),2.);
    vec2 arm=rot(-drive-.15)*p.xy;
    m=pick(m,plate(box(arm-vec2(1.306,0),vec2(.125,.051)),z-.25,.033,.012),2.);
    return m;
}
vec3 normal(vec3 p){
    vec2 e=vec2(.00055,0.);
    return normalize(vec3(hardware(p+e.xyy).x-hardware(p-e.xyy).x,
        hardware(p+e.yxy).x-hardware(p-e.yxy).x,hardware(p+e.yyx).x-hardware(p-e.yyx).x)+vec3(0,0,1e-8));
}
vec3 studio(vec3 v,vec2 p){
    vec3 d=normalize(v+vec3(p*.44,0));
    if(uLightMode==2)d.xy=rot(1.72)*d.xy;
    if(uLightMode==3)d.y=-d.y;
    float key=exp(-sq((d.x+.46)/.29)-sq((d.y-.33)/.69));
    float strip=exp(-sq((d.x-.61)/.105));
    float low=exp(-sq((d.z-.04)/.12));
    return vec3(.14,.18,.23)+vec3(2.7,2.8,3.)*key+vec3(2.8,2.3,1.8)*strip+
      vec3(.9,1.,1.2)*low+vec3(1.7)*exp(-sq((d.y+.87)/.08));
}
vec3 metal(vec3 p,vec3 rd,float id){
    float r=length(p.xy),a=angle(p.xy);
    vec3 n=normal(p);
    vec2 radial=p.xy/r;
    float turning=grain(vec2(570.*r,3.*sin(a)))+.48*grain(vec2(1250.*r,32.*cos(a)));
    float fine=grain(p.xy*430.);
    float face=smoothstep(.91,.999,n.z);
    vec3 tint=id==2.?vec3(.69,.341,.085):id==4.?vec3(.38,.42,.45):
              id==3.?vec3(.068,.086,.101):vec3(.039,.054,.071);
    float rib=cos(180.*(a-drive));
    if(id==3. && r>1.194)n=normalize(n+vec3(radial.y,-radial.x,0)*.06*rib);
    n=normalize(n+vec3(radial*(.07*turning*face),0)+vec3(fine,grain(p.xy*300.),0)*.019);
    vec3 env=studio(reflect(rd,n),p.xy);
    float fan=exp(-sq((radial.x*.89+radial.y*.46)/.205))+ .74*exp(-sq((radial.x*.6-radial.y*.8)/.13));
    env=mix(env,env*.38+vec3(1.8,1.94,2.)*fan,face*.86);
    float ao=1.;
    for(int i=1;i<=3;i++){
        float h=.018*float(i*i);
        ao*=.61+.39*clamp(hardware(p+n*h).x/h,0.,1.);
    }
    float edge=smoothstep(.04,.48,abs(n.z))*(1.-smoothstep(.88,1.,abs(n.z)));
    vec3 c=(tint+.105*edge)*(.14+env)*ao*(1.+.32*turning+.15*fine);
    if(id==3. && p.z>.29){
        float line=box(vec2(r-1.168,fold(r,a-drive,S).y),vec2(.015,.003));
        c=mix(c,vec3(.79,.42,.13),1.-smoothstep(-.001,.001,line));
    }
    if(id==1. && p.z>.317){
        float k=mod(a+.5*S/10.,S/10.)-S*.05;
        float mark=box(vec2(k*r,r-.873),vec2(.0027,abs(k-mod(a+S*.5,S)+S*.5)<.01?.026:.011));
        c=mix(c,vec3(.72,.62,.42),1.-smoothstep(-.001,.001,mark));
    }
    return c;
}
// A point is visible on a leaf from its leading circular edge to the next
// leaf's edge. The nine inner arcs meet at the first common crossing.
vec3 interior(vec2 p,vec3 rd){
    float r=length(p),a=angle(p),D=R-opening;
    float t=acos(clamp((R*R-r*r-D*D)/max(.00001,2.*r*D),-1.,1.));
    float sector=floor((a+phaseC-.5*T+t)/S);
    float theta=sector*S;
    vec2 local=rot(-theta)*p;
    vec2 center=D*dir(-phaseC);
    float edge=length(local-center)-R;
    float next=R-length(rot(-S)*local-center);
    if(edge<0. || r<opening){
        vec2 uv=p-rd.xy*.083/rd.z;
        float d=length(uv),b=angle(uv);
        float lines=min(abs(d-.124)-.003,abs(d-.389)-.004);
        lines=min(lines,max(min(abs(uv.x),abs(uv.y))-.002,abs(d-.165)-.095));
        lines=min(lines,max(abs(d-.35)-.014,abs(sin(24.*b))*d/24.-.002));
        vec3 lamp=vec3(1.34,.84,.37)*(1.12-1.01*d+.08*grain(uv*390.));
        if(uLightMode==3)lamp*=2.;
        return mix(lamp,vec3(.061,.037,.018),1.-smoothstep(-.001,.001,lines));
    }
    vec2 uv=rot(-beta)*(local-vec2(P,0));
    float brushing=grain(uv*vec2(18.,520.))+.42*grain(uv*vec2(57.,1000.));
    vec2 h=(uLightMode==2?vec2(.76,.19):uLightMode==3?vec2(.14,.67):vec2(-.47,.23))-p*.48;
    vec2 tangent=dir(theta+beta+1.571);
    float fan=exp(-sq(dot(h,tangent)/.238));
    float rim=1.-smoothstep(.0,.0024,edge);
    float shadow=(1.-.69*exp(-abs(next)*110.))*(1.-.58*smoothstep(.63,.835,r));
    shadow*=1.-.53*exp(-max(0.,.805-length(p+vec2(-.064,.046)))*32.)*smoothstep(-.09,.04,p.y+.715*abs(p.x));
    float hub=length(fold(r,a,S)-vec2(P,0));
    shadow*=1.-.69*exp(-max(hub-.049,0.)*100.);
    shadow*=1.-.68*smoothstep(1.013,1.052,r);
    vec3 c=vec3(.012,.021,.034)+vec3(.101,.139,.181)*fan+vec3(.018,.015,.012)*(1.+dot(tangent,vec2(.42,.85)));
    c*=1.+.19*brushing+.075*grain(uv*387.);
    return shadow*(c+rim*vec3(.11,.14,.15));
}
vec3 render(vec2 offset){
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)*px;
    vec3 rd=normalize(vec3(0,.65,-1));
    vec3 o=vec3(uv.x,uv.y*(-rd.z),uv.y*rd.y)+
        (uCamMode==1?vec3(.38,-.739,.215):vec3(.049,0,.159));
    o+=rd*((.34-o.z)/rd.z);
    float t=0.;
    for(int i=0;i<92;i++){
        vec3 p=o+t*rd;
        if(p.z<0.)break;
        if(p.z<.206 && length(p.xy)<1.05)break;
        vec2 m=hardware(p);
        if(m.x<.00028)return metal(p,rd,m.y);
        t+=max(.0001,.84*m.x);
    }
    vec2 q=o.xy+rd.xy*(.206-o.z)/rd.z;
    if(length(q)<1.05)return interior(q,rd);
    q=o.xy-rd.xy*o.z/rd.z;
    float ao=smoothstep(1.13,1.42,length(q));
    float sh=smoothstep(1.05,1.36,length(q-vec2(.173,-.117)));
    vec2 v=rot(.33)*q;
    float grit=grain(v*320.)+.55*grain(v*vec2(57.,380.))+.35*grain(v*25.);
    float lever=box(rot(-drive-.15)*(q-vec2(.119,-.091))-vec2(1.306,0),vec2(.131,.06));
    sh*=.21+.79*smoothstep(-.056,.082,lever);
    return vec3(.048,.058,.06)*(.43+.57*ao)*(.32+.68*sh)*(1.+.2*grit-.21*q.x+.14*q.y);
}
void main(){
    float cycle=.5+.5*cos(T*fract(uTime/3.)-1.);
    opening=mix(.115,.58,cycle)+clamp(uOpen,0.,1.)*mix(.23,.07,cycle);
    float D=R-opening;
    phaseC=acos((P*P+D*D-sq(R+.065))/(2.*P*D));
    beta=angle(vec2(P,0)-D*dir(-phaseC));
    drive=angle(crank());
    px=max(3.29/uResolution.x,2.46/uResolution.y)*(uCamMode==1?.4:1.);
    vec3 x=.25*(render(vec2(-.375,.125))+render(vec2(.125,.375))+render(vec2(.375,-.125))+render(vec2(-.125,-.375)));
    x=max(x,vec3(.001));
    x=clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(x,vec3(.454545)),1.);
}
