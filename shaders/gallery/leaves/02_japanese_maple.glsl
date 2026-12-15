#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-02-japanese-maple
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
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

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Acer palmatum. Coordinates are relative to the insertion of the petiole.
float phase,pixel;
vec2 relief;
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float field(vec2 p){
 mat2 m=mat2(1.71,1.24,-1.24,1.71);
 return .5*vnoise(p)+.27*vnoise(m*p)+.15*vnoise(m*m*p)+.08*vnoise(m*m*m*p);
}
const vec4 growth[7]=vec4[7](
 vec4(.01,.974,.128,.035),vec4(.625,.887,.122,.014),vec4(-.61,.914,.124,-.036),
 vec4(1.27,.747,.108,.057),vec4(-1.26,.794,.115,-.032),
 vec4(1.99,.467,.077,.047),vec4(-1.95,.515,.082,-.036));
float heightAt(vec2 p){
 float r=length(p),a=r<.000001?0.:atan(p.x,p.y);
 float flex=.102*sin(phase-.85*r)+.034*sin(2.*phase-1.5*r);
 float twist=p.x*(.135*sin(phase+.63)+.06*cos(2.*phase-r));
 float fold=-.022*cos(10.*a-.57*sin(2.*a)*r)*smoothstep(.02,.29,r)*(1.-smoothstep(.5,1.,r));
 return .125*r-.235*r*r*r+flex*r*r+twist+fold
       +r*(.031*sin(3.*a+2.*r)+.013*cos(16.*r+4.*a)+.005*sin(35.*r+7.*a));
}
// One leaf-wide sequence of branch intervals per flank, warped in growth space.
void evalMapleLobes(vec2 p,out float dPlan,out float veinMask,out float vHeight,out float tipMask,out float camber){
 float r=length(p);
 relief=vec2(0);
 dPlan=length(p-vec2(0,.028))-.061;
 veinMask=0.; vHeight=0.; tipMask=0.;camber=heightAt(p);
 float jitter=(field(p*29.)-.5);
 for(int i=0;i<7;i++){
  vec4 g=growth[i];
  vec2 q=rot(g.x)*p;
  if(abs(q.x)>.22||q.y<-.02)continue;
  float s=clamp(q.y/g.y,0.,1.);
  float x=q.x-g.w*s*s-.009*sin(s*7.+g.x)*s;
  float v=abs(x);
  float span=g.z*pow(max(0.,sin(PI*pow(s,.76))),.86)*(1.-.57*smoothstep(.5,.95,s));
  span*=.917+.047*sin(s*14.+g.x*7.)+.045*jitter;
  float side=sign(x);
  float u=q.y-v*(.53+.34*s+1.27*v+.107*sin(27.*q.y+side+g.x))+.004*jitter;
  float k=u*14.7+side*.22+g.x*3.7+.155*sin(22.*u+g.x*4.+side)+.035*jitter;
  float f=fract(k);
  float tooth=max(0.,1.-max((.81-f)/.77,(f-.81)/.19));
  tooth=max(tooth,.58*max(0.,1.-abs(f-.34)*3.7));
  float serr=smoothstep(.006,.044,.305*q.y-span-abs(g.w*s*s))*(1.-smoothstep(.72,.98,s));
  span+=serr*(.021*tooth+.004*sin(90.*q.y+side));
  float d=max(v-span,max(-q.y,q.y-g.y));
  dPlan=smin(dPlan,d,.028);
  tipMask=max(tipMask,smoothstep(.44,1.,s)*(1.-smoothstep(.0,.034,d)));
  float mw=mix(.0052,.00072,s);
  float rib=smoothstep(-.009,.004,q.y)*bell(v/max(mw,pixel*.48))*min(1.,mw/(pixel*.48));
  float branch=bell((fract(k-.31)-.5)/max(.027,pixel*14.))*min(1.,.027/(pixel*14.));
  branch*=smoothstep(.065,.22,u)*(1.-smoothstep(.84,1.,s))*(1.-smoothstep(.255,.345,v/max(.001,q.y)));
  float tributary=bell((fract(k+v*26.+.09*sin(60.*u)+.15*jitter)-.5)/max(.038,pixel*22.));
  tributary*=smoothstep(.01,.045,v)*(1.-smoothstep(.24,.34,v/max(.001,q.y)))*smoothstep(.1,.24,u);
  branch*=1.-.45*smoothstep(.015,.12,v);
  veinMask=max(veinMask,max(rib,max(.52*branch,.084*tributary)));
  relief+=rot(-g.x)*vec2(.31*rib*x/max(mw,pixel)+.07*branch*side,.105*branch*(fract(k-.31)-.5)/max(.027,pixel*14.));
  vHeight=max(vHeight,.0017*rib*(1.-s)+.00033*branch);
 }
 veinMask=max(veinMask,1.-smoothstep(.005,.015,r));
}
vec3 stem(float s){return vec3(.132*s*s-.035*s,-.075*s*s-.04*sin(PI*s),-.68*s);}
float radius(float s){return .009+.004*sq(1.-s)+.005*smoothstep(.91,1.,s);}
float petioleSDF(vec3 p){
 float s=clamp(-p.z/.68,0.,1.);
 return length(p-stem(s))-radius(s);
}
vec2 leafSDF(vec3 p,out vec4 attr){
 float d,m,h,t,c;
 evalMapleLobes(p.xz,d,m,h,t,c);
 attr=vec4(m,sign(p.y-c),.003+2.*h,t);
 float b=max(d,abs(p.y-c)-.0015-h),a=petioleSDF(p);
 return vec2(min(a,b),float(a<b));
}
vec3 leafNormal(vec3 p,float e){
 vec2 a=vec2(e,0);
 return normalize(vec3(heightAt(p.xz-a)-heightAt(p.xz+a),2.*e,heightAt(p.xz-a.yx)-heightAt(p.xz+a.yx)));
}
// Interveinal areoles. Offset the nearest two growth centres independently.
float mesh(vec2 p){
 vec2 cell=floor(p),f=p-cell;
 float a=10.,b=10.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 g=vec2(i,j);
  vec2 d=g+.08+.84*vec2(hash21(cell+g),hash21(cell+g+17.))-f;
  float l=dot(d,d);
  b=min(b,max(l,a));a=min(l,a);
 }
 return sqrt(b)-sqrt(a);
}
vec3 light;
vec3 shadeLeaf(vec3 ro,vec3 rd,float t,float part,vec4 attr,float pxScale){
 vec3 p=ro+rd*t;
 vec2 q=p.xz;
 vec3 n=leafNormal(p,.001);
 float s=clamp(-p.z/.68,0.,1.);
 if(part>.5){
  vec3 tangent=vec3(.264*s-.035,-.15*s-.04*PI*cos(PI*s),-.68);
  s=clamp(s+dot(p-stem(s),tangent)/dot(tangent,tangent),0.,1.);
  n=normalize(p-stem(s));
 }
 else n=normalize(n+vec3(relief.x,0.,relief.y));
 if(dot(n,rd)>0.)n=-n;
 if(uDebugMode==1)return .5+.5*n;
 if(uDebugMode==2)return part>.5?vec3(.85,.55,.2):(attr.y>0.?vec3(.82,.22,.25):vec3(.25,.45,.85));
 if(uDebugMode==3)return vec3(attr.x,attr.w,attr.z*45.);
 float grain=field(q*156.)-.5;
 float clouds=field(q*7.)-.5;
 vec2 warped=q+.008*vec2(field(q*51.),field(q*47.+9.));
 float tissue=mesh(warped*59.);
 float web=bell(tissue/max(.069,pixel*68.))*min(1.,.069/(pixel*68.));
 float pigment=clamp(.21+.39*attr.w+clouds*.95+.45*(field(q*42.)-.5)+.27*grain+.145*q.x+.08*web,0.,1.);
 vec3 body=mix(vec3(.14,.002,.009),vec3(.86,.033,.005),pigment);
 body=mix(body,vec3(1.1,.195,.012),smoothstep(.48,.98,pigment));
 body*=.92+.28*grain+.205*web;
 body=mix(body,vec3(.85,.18,.028),attr.x*.81);
 if(part>.5)body=mix(vec3(.37,.014,.015),vec3(.65,.095,.024),s);
 n=normalize(n+.16*vec3(grain,0,field(q*173.+3.)-.5));
 float l=dot(n,light);
 float back=max(-l,0.);
 float sun=.18+1.27*smoothstep(.28,.67,field(q*2.1+1.3));
 float shine=pow(max(0.,dot(n,normalize(light-rd))),32.);
 vec3 sky=normalize(vec3(.02,.88,.47));
 float sheen=pow(max(0.,dot(n,normalize(sky-rd))),46.);
 float scatter=part>.5?.54:2.05;
 return body*(.11+.19*max(0.,dot(n,sky))+sun*(1.17*max(l,0.)+back*scatter*exp(-attr.z*76.)))+
        vec3(.84,.88,1.)*(.078*shine*sun+.041*sheen*(1.-.75*attr.x));
}
vec3 grove(vec2 uv){
 vec2 p=uv+vec2(.28,-.31);
 float sky=field(uv*3.+8.);
 vec3 bg=mix(vec3(.005,.011,.014),vec3(.065,.126,.089),smoothstep(.25,.82,sky));
 bg+=vec3(.115,.091,.029)*exp(-5.*dot(p,p));
 for(int i=0;i<32;i++){
  float f=float(i);
  vec2 pos=vec2(hash21(vec2(f,19.)),hash21(vec2(f,33.)))-.5;
  float k=hash21(vec2(f,11.));
  bg+=vec3(.086,.096,.054)*k*k*(1.-smoothstep(.03,.089,length(uv-pos*vec2(1.5,1.1))));
 }
 return bg*.59*max(.15,1.-.94*dot(uv,uv));
}
vec3 render(vec3 ro,vec3 rd,vec3 bg,float scale){
 // Closest point between the viewing ray and the curved petiole.
 vec3 axis=vec3(0,0,-.68);
 vec3 a=axis-rd*dot(axis,rd);
 float s=clamp(dot(ro,a)/max(dot(a,a),.00001),0.,1.);
 for(int i=0;i<4;i++){
  vec3 v=stem(s)-ro,b=vec3(.264*s-.035,-.15*s-.04*PI*cos(PI*s),-.68);
  b-=rd*dot(b,rd);
  s=clamp(s-dot(v,b)/max(.00001,dot(b,b)),0.,1.);
 }
 vec3 v=stem(s)-ro;
 float st=dot(v,rd),dist=length(v-rd*st);
 pixel=max(.0001,scale*st);
 if(st>0.&&dist<radius(s)+pixel){
  float h=sqrt(max(.000001,sq(radius(s))-dist*dist));
  bg=mix(bg,shadeLeaf(ro,rd,st-h,1.,vec4(0,1,.025,0),scale),1.-smoothstep(-.55*pixel,.55*pixel,dist-radius(s)));
 }
 float t=-ro.y/(abs(rd.y)<.00001?.00001:rd.y);
 if(abs(rd.y)<.72){
  // At low incidence the projected sheet can fold back over itself.
  float nearT=max(.001,-dot(ro,rd)-1.1);
  t=nearT;
  for(int j=0;j<200;j++){

   vec3 z=ro+t*rd;
   float gap=abs(z.y-heightAt(z.xz))-.0015;
   if(gap<.002){
    pixel=max(.0001,t*scale)/max(.22,abs(dot(rd,leafNormal(z,.002))));
    float d,m,h,tip,c;
    evalMapleLobes(z.xz,d,m,h,tip,c);
    if(d<.0003&&gap<.0003){
     if(dist<radius(s)&&st<t)return bg;
     return shadeLeaf(ro,rd,t,0.,vec4(m,sign(z.y-c),.003+2.*h,tip),scale);
    }
    gap=max(gap,d*.36);
   }
   t+=max(.0001,gap*.55);
   if(t>nearT+2.2)break;
  }
  return bg;
 }
 if(t<0.||length(ro+rd*t)>1.4)return bg;
 for(int i=0;i<9;i++){
  vec3 p=ro+t*rd;
  t+=clamp((heightAt(p.xz)-p.y)/rd.y,-.28,.28)*.88;
 }
 vec3 p=ro+rd*t;
 float d,m,h,tip,c;
 pixel=max(.0001,t*scale);
 evalMapleLobes(p.xz,d,m,h,tip,c);
 if(d>pixel||t<0.||(dist<radius(s)&&st<t-.012))return bg;
 return mix(bg,shadeLeaf(ro,rd,t,0.,vec4(m,-sign(rd.y),.003+2.*h,tip),scale),1.-smoothstep(-pixel*.64,pixel*.64,d));
}
void main(){
 phase=2.*PI*fract(uTime/3.);
 vec2 res=uResolution.x>1.?uResolution:vec2(960,720);
 vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
 vec3 ro=vec3(.93,2.63,-1.14),target=vec3(.104,0.,.025);
 float fov=30.8;
 if(uCamMode==1){target=vec3(.02,0.,.16);fov=13.;}
 if(length(uCamPos)>.001){ro=uCamPos;target=uCamTarget;}
 if(uCamFov>1.)fov=uCamFov;
 vec3 w=normalize(target-ro),u=normalize(cross(w,abs(w.y)>.98?vec3(0,0,1):vec3(0,1,0)));
 float fl=.5/tan(radians(fov)*.5);
 vec3 rd=normalize(w*fl+uv.x*u+uv.y*cross(u,w));
 light=normalize(vec3(-.84,-.53,.27));
 if(uLightPreset==1)light=normalize(vec3(-.15,-.65,-.74));
 if(uLightPreset==2||uLightMode==2)light=normalize(vec3(.92,.24,.3));
 if(uLightPreset==3||uLightMode==3)light=normalize(vec3(.45,-.78,.42));
 if(uLightPreset==4&&length(uLightDir)>.01)light=normalize(uLightDir);
 if(uLightMode==1)light=normalize(vec3(.52,.8,.28));
 ro.z+=.12;
 vec3 anchor=stem(1.);
 mat2 sway=rot(.087*sin(phase)+.021*sin(2.*phase+.5));
 ro.xz=anchor.xz+sway*(ro.xz-anchor.xz);
 rd.xz=sway*rd.xz;light.xz=sway*light.xz;
 vec3 col=render(ro,rd,grove(uv),1./(res.y*fl));
 if(uDebugMode==0)col=pow(aces(max(col,0.)*(uExposure>.001?uExposure:1.)),vec3(1./2.2));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
