#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-08-graded-index-rod-lens
// Graded-index rod lens
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
// Hash adapted from David Hoskins, filmic curve by Krzysztof Narkowicz.
// See THIRD_PARTY_NOTICES.md.
out vec4 fragColor;
float pixel;
float grain(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.11369,.13787));
 a+=dot(a,a.yzx+19.19);
 return fract((a.x+a.y)*a.z);
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);
 f=f*f*(3.-2.*f);
 return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),
            mix(grain(i+vec2(0,1)),grain(i+1.),f.x),f.y);
}
const float PI=3.14159265;
const float FAR=24.;
float sq(float x){return x*x;}

float box3(vec3 p,vec3 halfSize,float fillet){
    vec3 q=abs(p)-halfSize+fillet;
    return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-fillet;
}
float extrude(float profile,float cap,float bevel){
    vec2 q=vec2(profile,cap)+bevel;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-bevel;
}
float disk(vec3 p,float r,float h,float b){return extrude(length(p.xz)-r,abs(p.y)-h,b);}
vec2 nearer(vec2 a,vec2 b){return a.x<b.x?a:b;}

struct Finish {vec3 base;float metal;float rough;};
struct View {vec3 eye;vec3 at;float focal;};
const float INDEX=1.55;
const vec3 EXTINCTION=vec3(1.36,.35,.22);
const float R=.253,L=1.,Y=.465,K=3.395;
// Paraxial transfer in (height, reduced angle). Output plane at A + gap*C = 0.
float gap(){return cos(2.*L*K)/(INDEX*K*sin(2.*L*K));}
float detectorX(){return L+gap();}
float tilt(){return .068*sin(2.*PI*fract(uTime/3.));}
float focusY(){return tilt()/sin(2.*L*K);}
View view(){
 if(uCamMode==1)return View(vec3(-.58,1.15,2.48),vec3(.875,Y,0),4.93);
 return View(vec3(-2.93,2.42,4.69),vec3(.163,.395,0),5.72);
}
float volume(vec3 p){return disk(vec3(p.y-Y,p.x,p.z),R,L,.009);}
float hexagon(vec2 p){p=abs(p);return max(p.x,dot(p,vec2(.5,.8660254)));}
vec2 scene(vec3 p){
 vec2 m=vec2(volume(p),1);
 vec3 q=vec3(abs(p.x)-.712,p.y,abs(p.z));
 float foot=box3(q-vec3(0,.037,0),vec3(.153,.037,.442),.013);
 float r=length(q.yz-vec2(Y,0));
 float shoe=max(box3(q-vec3(0,.195,0),vec3(.109,.121,.274),.015),R+.018-r);
 float liner=max(max(box3(q-vec3(0,.253,0),vec3(.111,.062,.228),.005),R-r),r-R-.018);
 m=nearer(m,vec2(min(foot,shoe),2));
 m=nearer(m,vec2(liner,4));
 vec3 v=q-vec3(0,.096,.356);
 float bolt=max(disk(v,.048,.022,.005),-max(hexagon(v.xz)-.021,.004-v.y));
 m=nearer(m,vec2(bolt,5));
 vec3 a=p-vec3(detectorX(),Y,0);
 float frame=box3(a-vec3(.054,0,0),vec3(.043,.352,.329),.021);
 float base=box3(vec3(a.x-.053,p.y-.0565,a.z),vec3(.121,.0565,.359),.015);
 m=nearer(m,vec2(min(frame,base),2));
 m=nearer(m,vec2(box3(a-vec3(.0055,0,0),vec3(.0055,.312,.289),.005),3));
 return m;
}
vec3 key(){return normalize(uLightMode==2?vec3(-4.,1.,.5):uLightMode==3?vec3(1.,2.,-4.):vec3(-2.,4.,1.));}
float gain(){return uLightMode==1?.085:1.;}
Finish material(vec3 p,float id){
 if(id==2.)return Finish(vec3(.057,.082,.11),.83,.27);
 if(id==4.)return Finish(vec3(.56,.295,.095),.91,.17);
 if(id==5.)return Finish(vec3(.49,.54,.57),.92,.18);
 vec2 uv=vec2(p.z,p.y-Y);
 vec2 g=abs(mod(uv+.0275,.055)-.0275);
 float grid=1.-smoothstep(.0007,.003,min(g.x,g.y));
 float axes=1.-smoothstep(.001,.004,min(abs(uv.x),abs(uv.y)));
 float ring=1.-smoothstep(.001,.004,abs(length(uv)-.22));
 float ink=max(grid*.34,max(axes,ring)*.81);
 return Finish(vec3(.235,.31,.34)*(1.-ink),.06,.48);
}
// Show the meridional section directly so the cylindrical sidewall does
// not magnify the teaching rays or displace their exit points.
vec3 pathLight(vec3 o,vec3 d,float stop){
 float t=-o.z/d.z;
 vec3 p=o+d*t;
 if(p.x < -L-.018 || p.x>detectorX()+.01 || t>stop+.008)return vec3(0);
 float phase=K*clamp(p.x+L,0.,2.*L);
 float a=cos(phase),b=sin(phase),light=0.,haze=0.;
 float w=sqrt(.00255*.00255+.20*pixel*pixel);
 for(int j=-2;j<=2;j++){
   float h=.078*float(j);
   float slope=K*(tilt()*a-h*b)*(p.x>L?INDEX:1.);
   float y=h*a+tilt()*b+slope*max(0.,p.x-L);
   float dist=(p.y-Y-y)*inversesqrt(1.+slope*slope);
   light+=exp(-sq(dist/w))*.00255/w;
   haze+=.125*exp(-sq(dist/.011))+.016*exp(-sq(dist/.043));
 }
 float edge=smoothstep(-L-.006,-L+.003,p.x)*(1.-smoothstep(detectorX()-.002,detectorX()+.003,p.x));
 float strength=1.-.29*smoothstep(L-.002,L+.002,p.x);
 return gain()*edge*strength*(vec3(1.85,.57,.078)*light+vec3(1.28,.239,.022)*haze);
}
vec3 sky(vec3 d,vec3 p,float rough){
    vec3 c=mix(vec3(.012,.023,.04),vec3(.24,.36,.52),smoothstep(-.20,.8,d.y));
    // Finite-distance strip and window banks give flat faces a changing reflection.
    vec3 a=normalize(d+vec3(.07*p.x,.025*p.y,.08*p.z));
    vec2 uv=a.xz/max(.15,a.y);
    float blur=.085+rough*.89;
    float panel=1.-smoothstep(-blur,blur,max(abs(uv.x+.55)-.63,abs(uv.y+.33)-.83));
    float strip=1.-smoothstep(-blur,blur,max(abs(uv.x-1.32)-.17,abs(uv.y-.27)-1.55));
    float flag=1.-smoothstep(-blur,blur,max(abs(uv.y-1.7)-.23,abs(uv.x)-1.75));
    float above=smoothstep(.05,.25,a.y);
    float azimuth=atan(a.z,a.x+1.e-8);
    float band=abs(a.y-.63-.08*a.x);
    c+=vec3(3.,4.,5.)*(1.-smoothstep(.022,.05+rough*.5,band))*smoothstep(-.7,.45,a.z);
    c+=vec3(.28,.44,.63)*exp(-sq((a.y+.79)/(.018+rough*.27)));
    float vertical=exp(-sq((azimuth+.95)/(.095+rough*.54)))*
                   smoothstep(-.65,-.15,a.y)*(1.-smoothstep(.39,.78,a.y));
    float window=exp(-sq((azimuth-2.45)/(.20+rough*.6)))*
                 smoothstep(-.26,-.03,a.y)*(1.-smoothstep(.48,.8,a.y));
    c+=vec3(1.95,2.08,2.19)*vertical+vec3(1.36,1.14,.90)*window;
    return c*(1.-.79*flag*above)+above*(vec3(1.45,1.48,1.57)*panel+vec3(.88,1.07,1.35)*strip);
}
vec3 surfaceNormal(vec3 p){
    const vec2 e=vec2(.0012,0);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
vec2 trace(vec3 o,vec3 d,float limit){
    float t=.002;
    for(int j=0;j<190;j++){
        vec2 m=scene(o+t*d);
        if(m.x<.00024)return vec2(t,m.y);
        t+=max(.00010,m.x*.85);
        if(t>limit)break;
    }
    return vec2(limit,-1);
}
float shadow(vec3 p,vec3 l){
    float t=.018,visibility=1.;
    for(int j=0;j<33;j++){
        vec2 m=scene(p+l*t);
        if(m.y==1.){
            // The translucent penumbra changes continuously across the edge.
            visibility=min(visibility,.69+.31*clamp(m.x*4.4/t,0.,1.));
            t+=clamp(abs(m.x)*.79,.045,.25);
        }else{
            visibility=min(visibility,clamp(4.1*m.x/t,.055,1.));
            if(visibility<.065)break;
            t+=clamp(m.x*.85,.013,.23);
        }
        if(t>2.35)break;
    }
    return visibility;
}
float microfacet(vec3 n,vec3 eye,vec3 light,float roughness){
    vec3 halfVector=normalize(eye+light);
    float ndl=max(dot(n,light),0.),ndv=max(dot(n,eye),.01);
    float nh=max(dot(n,halfVector),0.);
    float width=max(.015,pow(roughness,4.));
    float distribution=width/(PI*sq(nh*nh*(width-1.)+1.));
    return min(3.,distribution*ndl/(4.*(ndl+.16)*(ndv+.16)));
}
vec3 opaque(vec3 p,vec3 n,vec3 rd,float id){
    Finish m=material(p,id);
    vec3 l=key();
    float shade=shadow(p+.003*n,l);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.038*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.15/float(j));
    }
    vec3 reflection=reflect(rd,n);
    vec3 env=sky(reflection,p,m.rough);
    if(m.metal>.35) {
        for(int j=1;j<4;j++){
            float s=.08*float(j*j);
            env*=mix(.72,1.,smoothstep(.003,.5,scene(p+n*.007+s*reflection).x/s));
        }
    }
    float cosI=clamp(-dot(rd,n),0.,1.);
    vec3 F=mix(mix(vec3(.032),m.base,m.metal),vec3(.95),pow(1.-cosI,5.));
    vec3 diffuse=m.base*(1.-.87*m.metal)*(.28+.17*max(n.y,0.)+.86*max(dot(n,l),0.)*shade);
    vec3 softbox=vec3(.63,.59,.54)*microfacet(n,-rd,l,m.rough)*shade;
    vec3 side=normalize(vec3(2.7,1.9,-.6)-.20*p);
    softbox+=vec3(.24,.31,.38)*microfacet(n,-rd,side,m.rough);
    vec2 uv=abs(n.x)>.95?p.zy:p.xy+vec2(.54,.86)*p.z;
    float textureGain=.88+.18*noise2(uv*340.)+.13*noise2(uv*vec2(9.,205.));
    vec3 col=textureGain*ao*ao*(diffuse+F*(env*(.52+.48*shade)+softbox));
    if(id==3.){
        float spot=length(vec2(p.y-Y-focusY(),p.z));
        col+=gain()*vec3(1.,.29,.027)*(5.*exp(-sq(spot/.017))+1.2*exp(-spot*24.));
    }
    return col;
}
vec3 boardHit(vec3 o,vec3 d){
    if(d.y>=-.006){vec3 light=sky(d,o,.16);return light*vec3(.34,.52,.64)/(1.+2.6*light);}
    vec3 p=o-d*(o.y/d.y);
    return vec3(.013,.029,.048)*(.47+.73*exp(-sq(p.z))+.4*exp(-sq(p.x-.5)));
}
vec3 behind(vec3 o,vec3 d){
    float floorT=d.y<-.006?clamp(-o.y/d.y,0.,FAR):FAR;
    vec2 h=trace(o,d,floorT);
    if(h.y>1.){vec3 p=o+d*h.x;return opaque(p,surfaceNormal(p),d,h.y);}
    return boardHit(o,d);
}
vec3 boundaryNormal(vec3 p){
    const vec2 e=vec2(.0011,0);
    return normalize(vec3(volume(p+e.xyy)-volume(p-e.xyy),volume(p+e.yxy)-volume(p-e.yxy),volume(p+e.yyx)-volume(p-e.yyx)));
}
float traverse(vec3 o,vec3 d){
    float t=.003;
    for(int i=0;i<105;i++){
        float s=-volume(o+d*t);
        if(s<.00045)break;
        t+=clamp(s*.91,.0006,.45);
        if(t>4.)break;
    }
    return t;
}
vec3 lens(vec3 p,vec3 n,vec3 rd){
    float ior=INDEX;
    float incidence=clamp(dot(-rd,n),0.,1.);
    vec3 v=refract(rd,n,1./ior);
    vec3 o=p-n*.002;
    float depth=traverse(o,v);
    vec3 end=o+v*depth;
    vec3 en=boundaryNormal(end);
    vec3 outDir=refract(v,-en,ior);
    for(int bounce=0;bounce<3;bounce++){
        if(dot(outDir,outDir)>.1)break;
        v=reflect(v,en);o=end-en*.002;
        float back=traverse(o,v);
        depth+=back;end=o+v*back;en=boundaryNormal(end);
        outDir=refract(v,-en,ior);
    }
    vec3 ray=dot(outDir,outDir)<.1?reflect(v,-en):outDir;
    vec3 trans=dot(outDir,outDir)<.1?sky(ray,end,.24)*.37:behind(end+en*.006,ray);
    trans+=vec3(.004,.013,.018)*depth;
    vec3 atten=exp(-EXTINCTION*depth);
    float base=sq((ior-1.)/(ior+1.));
    float f=base+(1.-base)*pow(1.-incidence,5.);
    vec3 reflected=sky(reflect(rd,n),p,.07);
    if(reflect(rd,n).y<-.01)reflected+=boardHit(p,reflect(rd,n));
    reflected+=vec3(.04,.16,.21)*exp(-sq((abs(p.x)-.991)/.008));
    // Narrow strip reflections from the overhead diffuser and the polished rim.
    float h=(p.y-Y)/R;
    float strip=exp(-sq((h-.909-.043*p.x)/.019));
    float edge=exp(-sq((h+.62+.025*p.x)/.012));
    float ends=exp(-sq((abs(p.x)-.992)/.006));
    vec3 c=mix(trans*atten,reflected,clamp(f,.025,.98));
    c+=(vec3(.53,.73,.85)*strip+vec3(.09,.21,.27)*edge)*smoothstep(.02,.45,n.z);
    c+=ends*vec3(.06,.15,.18)*(.5+.5*h);
    return c;
}
vec3 bench(vec3 p){
 vec2 uv=p.xz;
 float ao=1.;
 for(int i=1;i<=4;i++){
   float h=.031*float(i*i);
   ao-=.22*clamp(1.-scene(p+vec3(0,h,0)).x/h,0.,1.);
 }
 float sh=shadow(p+vec3(0,.003,0),key());
 float dust=noise2(uv*205.);
 float pool=exp(-.32*dot(uv+vec2(.7,.3),uv+vec2(.7,.3)));
 float finish=.74+.18*noise2(uv*5.)+.34*dust+.19*noise2(uv*vec2(4.,144.));
 vec3 c=vec3(.028,.049,.079)*finish*(.22+.92*pool);
 vec2 q=mod(uv+.178,.356)-.178;
 float r=length(q);
 float rim=exp(-sq((r-.033)/.005));
 c=c*(.15+.85*smoothstep(.022,.032,r))+vec3(.076,.09,.11)*rim*max(0.,dot(q,vec2(.78,-.6))/.044);
 c+=vec3(.035,.11,.13)*exp(-sq((p.z+.18)/.063))*(1.-smoothstep(.8,1.1,abs(p.x)));
 return mix(vec3(.009,.016,.03),c,smoothstep(-4.,-1.,p.z))*ao*ao*(.22+.78*sh);
}
vec3 render(vec2 offset){
 View c=view();vec3 f=normalize(c.at-c.eye),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
 vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/max(1.,min(uResolution.y,.75*uResolution.x));
 vec3 d=normalize(c.focal*f+x*uv.x+y*uv.y);
 float groundT=-c.eye.y/d.y;
 vec2 h=trace(c.eye,d,groundT);
 vec3 p=c.eye+d*h.x;
 vec3 light=pathLight(c.eye,d,h.y==1.?groundT:h.x);
 if(h.y<0.)return bench(p)+light;
 if(h.y==1.)return lens(p,boundaryNormal(p),d)+light;
 return opaque(p,surfaceNormal(p),d,h.y)+light;
}
void main(){
    pixel=(uCamMode==1?1.2:2.02)/min(uResolution.y,.75*uResolution.x);
    vec3 a=render(vec2(-.24,.18)),b=render(vec2(.24,-.18));
    vec3 v=max(vec3(0),.45*(a+b));
    if(uLightMode==1)v=vec3(dot(v,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(clamp(v*(2.51*v+.03)/(v*(2.43*v+.59)+.14),0.,1.),vec3(.45455)),1.);
}
