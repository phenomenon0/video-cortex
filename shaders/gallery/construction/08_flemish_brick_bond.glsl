#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-08-flemish-brick-bond
// Flemish bond | stepped solid wall with raked lime mortar.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime;
uniform float uOpen;
uniform int uCamMode;
uniform int uLightMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265359;
const float GROUND=0.0;
float pixelSize;

struct Hit {float d; int id;};
struct Finish {vec3 pigment; float roughness; float metallic; float relief;};
Hit nearer(Hit a, Hit b){if(a.d<b.d)return a;return b;}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.11369,.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float grainNoise(vec2 p){return .58*noise(p)+.29*noise(p*2.13+7.)+.13*noise(p*4.43-3.);}
float box3(vec3 p,vec3 c,vec3 h,float r){
    vec3 q=abs(p-c)-h+r;
    return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-r;
}
// 56.25 mm grid. Four units per stretcher, two per header,
// one per queen closer. Ten mm joints, 75 mm course pitch.
const float U=.225,C=.30,A=-2.475;
float width(int r){return 22.-3.*floor(float(r)*.5);}
Hit course(vec3 p,int row){
    float y=(float(row)+.5)*C, w=width(row), B=A+w*U;
    float x=clamp((p.x-A)/U,.001,w-.001);
    float start=3.*float(row%2);
    float a=start+6.*floor((x-start)/6.);
    float size=4.;
    if(x<start){a=x<2.?0.:2.;size=x<2.?2.:1.;}
    else if(mod(w-start,6.)==1. && x>=w-3.){
        a=x<w-2.?w-3.:w-2.;size=x<w-2.?1.:2.;
    }else if(x>=a+4.){a+=4.;size=2.;}
    bool through=size<4.;
    float side=through?0.:(p.z>0.?1.:-1.);
    float seed=hash(vec2(a+side*.31,float(row)+13.));
    vec3 b=vec3(.5*size*U-.020,.130,through?.43:.205);
    vec3 q=p-vec3(A+(a+.5*size)*U,y,side*U);
    // Small mould distortions and broken edges, bounded inside the joint.
    vec2 uv=vec2(p.x+.74*p.z,p.y-.67*p.z)+seed*17.;
    float lump=noise(uv*10.)-.5;
    q.z+=.015*(seed-.5)+.016*lump;
    q.y+=.013*lump+.005*(seed-.5);
    q.x+=.012*lump;
    float bevel=.009+.009*seed;
    vec3 dist=abs(q)-b;
    float edge=max(min(dist.x,dist.y),min(dist.z,max(dist.x,dist.y)));
    if(edge>-.055){
        float scar=noise(uv*34.);
        bevel+=smoothstep(-.055,-.018,edge)*(.005*scar+.018*smoothstep(.7,.97,scar+.32*lump));
    }
    float brick=box3(q,vec3(0),b,bevel);
    // Continuous bedding below the foot and across each course, raked back
    // from the exposed sides and the upper faces of the steps.
    vec2 rake=vec2(p.x+.84*p.z,p.y-.42*p.z);
    float skim=.046+.007*(noise(rake*29.)-.5)+.006*(noise(rake*8.)-.5);
    float low=row==0?0.:float(row)*C-.056;
    float high=y+.15-skim;
    float mortar=box3(p,vec3(.5*(A+B),.5*(low+high),0),
                 vec3(.5*w*U-skim,.5*(high-low),.45-skim),.005);
    return nearer(Hit(brick,(through?101:1)+int(seed*99.)),Hit(mortar,200));
}
Hit model(vec3 p){
    int r=clamp(int(floor(p.y/C)),0,7);
    Hit h=course(p,r);
    for(int i=0;i<8;i++){
        if(i==r)continue;
        vec3 v=max(vec3(max(A-p.x,p.x-A-width(i)*U),
                     abs(p.y-(float(i)+.5)*C)-.207,abs(p.z)-.445),0.);
        if(dot(v,v)<h.d*h.d)h=nearer(h,course(p,i));
    }
    return h;
}
// Relief in object space. Fine sand, dragged clay laminae and open pores.
Finish material(vec2 uv,int id){
    float seed=float(id%100)*.01;
    vec2 s=uv+seed*29.;
    float mottling=grainNoise(s*6.3);
    float grit=noise(s*163.);
    float sand=noise(s*315.+2.);
    float body=grainNoise(s*33.+mottling);
    if(id==200){
        float aggregate=.45*body+.36*grit+.19*sand;
        return Finish(vec3(.43,.37,.295)*(.38+1.23*aggregate),.96,0.,aggregate);
    }
    float drag=noise(vec2(s.x*12.,s.y*94.+4.*mottling+body*1.7));
    float pits=smoothstep(.64,.82,.53*noise(s*71.)+.29*grit+.18*body);
    float fleck=smoothstep(.77,.96,sand+.13*(grit-.5));
    float heat=.39*seed+.61*mottling;
    vec3 clay=mix(vec3(.205,.034,.018),vec3(.52,.125,.05),heat);
    if(id>100)clay=mix(clay,vec3(.048,.029,.032),smoothstep(.08,.84,heat)*.94);
    float bloom=smoothstep(.62,.85,.52*mottling+.28*body+.20*grit);
    clay=mix(clay,vec3(.61,.39,.25),.66*bloom);
    clay*=max(.16,1.+.64*(body-.5)+.43*(grit-.5)+.24*(drag-.5)+.28*(sand-.5)-.68*pits);
    return Finish(clay+vec3(.076,.058,.047)*fleck,.85,0.,
                  .55*body+.19*drag+.22*grit+.12*sand-.23*pits);
}
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-2.55,-.10,-.58)-margin-ro)/safeDir,b=(vec3(2.55,2.5,.58)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=max(.0007,pixelSize*.12);
    vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*model(p+k.xyy*e).d+k.yyx*model(p+k.yyx*e).d+
                     k.yxy*model(p+k.yxy*e).d+k.xxx*model(p+k.xxx*e).d);
}
float shadow(vec3 p,vec3 l){
    float start,end;
    if(!interval(p,l,.95,start,end))return 1.;
    float t=max(.008,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t).d;
        if(d<.001)return 0.;
        visible=min(visible,5.5*d/max(.009,t));
        t+=clamp(d*.9,.009,.48);
    }
    return smoothstep(.0,1.,visible);
}
float occlusion(vec3 p,vec3 n){
    float blocked=0.,w=1.;
    for(int i=1;i<=4;i++){
        float d=.038*float(i*i);
        blocked+=w*max(0.,(d-model(p+n*d).d)/d);
        w*=.54;
    }
    return clamp(1.-.43*blocked,.28,1.);
}
vec3 render(vec2 coord){
    float phase=6.28318530718*fract(uTime/3.);
    float az=.425+.305*sin(phase-2.5),el=.42+.145*cos(phase-2.5);
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=vec3(cos(az),0,-sin(az)),up=cross(eye,right);
    vec2 uv=(coord-uResolution*.5)*pixelSize;
    vec3 target=uCamMode==1?vec3(.36,1.73,.26):vec3(-.035,1.14,0.);
    vec3 ro=target+eye*9.+right*uv.x+up*uv.y,rd=-eye;
    float floorT=-ro.y/rd.y,lo,hi;
    bool found=false;
    Hit hit=Hit(1.,0);
    float t=0.;
    if(interval(ro,rd,0.,lo,hi)){
        t=lo;
        for(int i=0;i<160;i++){
            if(t>min(floorT,hi))break;
            hit=model(ro+t*rd);
            if(hit.d<.00042){found=true;break;}
            t+=.64*hit.d;
        }
    }
    vec3 p=ro+rd*(found?t:floorT);
    vec3 light=normalize(vec3(-.85,1.,.69));
    if(uLightMode==2)light=normalize(vec3(1.,.46,.16));
    if(uLightMode==3)light=normalize(vec3(.37,.88,-.8));
    if(!found){
        vec2 q=p.xz;
        float stone=grainNoise(q*1.8)*.62+grainNoise(q*19.)*.38;
        float dust=noise(q*131.);
        float contact=length(max(abs(q)-vec2(2.46,.43),0.));
        float pool=exp(-.082*dot(q+vec2(1.,-.6),q+vec2(1.,-.6)));
        float lit=shadow(p+vec3(0,.003,0),light);
        return vec3(.113,.128,.14)*(.40+.99*stone+.21*dust)*(.26+.84*pool)
               *(.24+.76*lit)*(.14+.86*smoothstep(0.,.11,contact));
    }
    vec3 n=surfaceNormal(p);
    float ao=occlusion(p,n);
    float vis=shadow(p+n*.003,light);
    vec3 Uaxis=abs(n.x)>.72?vec3(0,0,1):vec3(1,0,0);
    vec3 Vaxis=abs(n.y)>.70?vec3(0,0,1):vec3(0,1,0);
    vec2 st=vec2(dot(p,Uaxis),dot(p,Vaxis));
    Finish f=material(st,hit.id);
    float d=max(.0016,pixelSize*.56);
    vec2 grad=vec2(material(st+vec2(d,0),hit.id).relief-f.relief,
                   material(st+vec2(0,d),hit.id).relief-f.relief);
    vec3 slope=(grad.x*Uaxis+grad.y*Vaxis)*(.00325/d);
    vec3 ns=normalize(n-slope+n*dot(n,slope));
    float nl=max(dot(ns,light),0.);
    vec3 amb=vec3(.19,.215,.27)*(.93+.52*ns.y)
             +vec3(.21,.146,.093)*max(0.,ns.x-.3*ns.y);
    vec3 key=vec3(1.49,1.34,1.18)*vis*nl;
    float spec=pow(max(0.,dot(ns,normalize(eye+light))),12.);
    return f.pigment*(amb*ao*ao+key*mix(.46,1.,ao))+
           .014*spec*key+.0035*ao;
}
void main(){
    pixelSize=max(5.78/uResolution.x,4.10/uResolution.y)*(uCamMode==1?.39:1.);
    vec2 j=vec2(.24,-.19);
    vec3 c=.5*(render(gl_FragCoord.xy+j)+render(gl_FragCoord.xy-j));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(.454545)),1.);
}
