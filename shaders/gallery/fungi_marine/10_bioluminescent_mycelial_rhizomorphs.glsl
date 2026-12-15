#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// 10 — Bioluminescent mycelial rhizomorphs | split hardwood, foxfire
// Panellus stipticus / Armillaria study. David Hoskins hash and
// Krzysztof Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi-marine-lib-10-bioluminescent-mycelial-rhizomorphs
float hash12(vec2 p){
 vec3 q=fract(p.xyx*.1031);q+=dot(q,q.yzx+33.33);return fract((q.x+q.y)*q.z);
}
float n(vec2 p){
 vec2 a=floor(p),b=fract(p); b=b*b*(3.-2.*b);
 return mix(mix(hash12(a),hash12(a+vec2(1,0)),b.x),
 mix(hash12(a+vec2(0,1)),hash12(a+1.),b.x),b.y);
}
float f(vec2 p){
 return .51*n(p)+.27*n(p*2.11+31.)+.14*n(p*4.31)+.08*n(p*9.3);
}
vec2 flow(vec2 p){return vec2(n(p),n(p+83.2))-.5;}
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float px;
vec2 q;
float cord=0., tissue=0., scatter=0., contact=0.;
void thread(vec2 a,vec2 b,float r,float tip){
 vec2 d=b-a;
 float t=sat(dot(q-a,d)/dot(d,d));
 float h=length(q-a-t*d),w=mix(r,tip,t);
 float aa=px*1.05;
 float cover=(1.-smoothstep(max(w,.45*px)-aa,max(w,.45*px)+aa,h))*min(1.,w*2.45/px);
 float z=sqrt(sat(1.-sq(h/max(w,.85*px))));
 if(cover>0.){
  float axis=dot(q-a,normalize(d));
  float across=dot(q-a,normalize(vec2(-d.y,d.x)));
  float weave=n(vec2(axis*.069,across*1.14+.7*sin(axis*.081)));
  float bundle=.37+.56*weave+.23*n(q*.71);
  cord=max(cord,cover*(.22+.78*z)*bundle);
 }
 contact=max(contact,min(1.,w*.65)*exp(-max(h-w,0.)/(1.+w*.6)));
 scatter+=min(w*.22,1.)*(.19*exp(-h/(w+6.))+.074*exp(-h/36.));
}
void limb(float x,float y,float X,float Y,float r,float tip){
 vec2 a=vec2(x,y),b=vec2(X,Y),d=b-a;
 thread(a,b,r,tip);
 if(length(q-(a+b)*.5)>length(d)*.5+length(d)*.92+90.)return;
 for(int i=0;i<11;i++){
  vec2 seed=a+float(i)*7.71;
  float t=(float(i)+hash12(seed))*.089;
  vec2 start=a+d*t;
  float signY=mod(float(i),2.)*2.-1.;
  vec2 side=vec2(-d.y,d.x)*signY;
  vec2 end=start+(d*(.1+.42*hash12(seed+1.))+side*(.1+.33*hash12(seed+2.)))*(.5+.75*hash12(seed+3.));
  float w=mix(r,tip,t)*.31;
  thread(start,end,w,.27);
  thread(mix(start,end,.52),end+d*.19,w*.54,.21);
 }
}
void fan(vec2 a,vec2 b,float width){
 vec2 d=b-a; float t=dot(q-a,d)/dot(d,d);
 float v=dot(q-a,normalize(vec2(-d.y,d.x)));
 float h=v/(width*max(.06,t));
 float edge=t+.32*h*h+.56*(f(q*.046)-.5)+.54*(f(vec2(h*5.,t*2.))-.5);
 float m=smoothstep(.0,.18,t)*(1.-smoothstep(.66,1.18,edge))*(1.-smoothstep(.58,1.14,abs(h)));
 float fibres=n(vec2(t*3.,h*58.))*.55+n(vec2(t*8.,h*137.))*.45;
 float felt=f(q*.18);
 float mesh=1.-smoothstep(.035,.16,abs(f(q*.12+vec2(h*8.,0.))-.5));
 tissue+=m*(.09*mesh+.36*felt*felt)+m*(.28+1.47*felt)*(.04+1.65*sq(fibres)*(.2+1.35*n(vec2(t*3.,h*9.))));
 scatter+=m*.24;
}
void colony(){
 limb(-760.,-110.,-440.,-62.,2.,6.);
 limb(-440.,-62.,-256.,-83.,6.,8.);
 limb(-256.,-83.,-110.,-24.,8.,7.);
 limb(-110.,-24.,74.,-49.,7.,6.);
 limb(74.,-49.,224.,30.,6.,5.);
 limb(224.,30.,421.,15.,5.,3.);
 limb(421.,15.,702.,117.,3.,.5);
 limb(-440.,-62.,-338.,65.,4.,3.);
 limb(-338.,65.,-177.,147.,3.,1.);
 limb(-338.,65.,-356.,218.,2.,.4);
 limb(-256.,-83.,-420.,-218.,4.,1.);
 limb(-420.,-218.,-614.,-242.,1.8,.4);
 limb(-110.,-24.,-51.,128.,5.,3.);
 limb(-51.,128.,124.,217.,3.,.8);
 limb(-51.,128.,-109.,260.,2.,.5);
 limb(-110.,-24.,-38.,-173.,4.,2.5);
 limb(-38.,-173.,114.,-257.,2.5,.4);
 limb(-38.,-173.,-133.,-288.,2.,.3);
 limb(74.,-49.,261.,-138.,4.,2.);
 limb(261.,-138.,513.,-182.,2.,.5);
 limb(261.,-138.,339.,-261.,1.4,.4);
 limb(224.,30.,296.,175.,3.5,2.);
 limb(296.,175.,499.,257.,2.,.4);
 limb(421.,15.,572.,-56.,2.,.3);
 fan(vec2(-338,65),vec2(-168,181),99.);
 fan(vec2(-51,128),vec2(163,229),142.);
 fan(vec2(-38,-173),vec2(-165,-280),74.);
 fan(vec2(261,-138),vec2(465,-200),108.);
 fan(vec2(296,175),vec2(409,205),41.);
}
// The split follows the long grain. Exposed layers tear at different depths.
vec4 relief(vec2 p){
 vec2 g=p;
 g.y+=79.*(f(p/vec2(430,267))-.5)+12.*(f(p/vec2(88,45))-.5);
 vec2 s=g+flow(g*.13)*1.54;
 float lip=abs(g.y)-290.+205.*(f(g/vec2(190,106))-.5)+48.*(f(s/vec2(43,8))-.5);
 float bark=smoothstep(-3.,4.,lip);
 float plate=f(s/vec2(157,46));
 float cleft=abs(plate-.48);
 float chip=f(s/vec2(120,14));
 float ridges=f(s/vec2(34,5));
 float fibre=n(s/vec2(13,1.56));
 float rot=f(s/vec2(201,74));
 float pore=smoothstep(.68,.90,n(s/vec2(5.,1.43)))*smoothstep(.43,.72,chip);
 float checks=abs(f(s/vec2(65,110))-.51);
 float torn=bark*(1.-smoothstep(.002,.028,checks))*smoothstep(.36,.56,plate);
 float height=-12.*torn-1.8*pore+.56*n(s*.66)+chip*6.+ridges*2.+.68*fibre+rot*16.
  +smoothstep(.36,.42,chip)*3.+smoothstep(.53,.565,ridges)*.58
  +bark*(21.+15.*plate+8.*f(s/12.))
  -(11.+16.*bark)*exp(-cleft/(.021+.025*bark));
 return vec4(height,lip,fibre,rot);
}
vec3 sampleFace(vec2 coord){
 cord=0.;tissue=0.;scatter=0.;contact=0.;
 px=(uCamMode==1?410.:1000.)/uResolution.y;
 vec2 uv=(coord-.5*uResolution.xy)*px;
 vec2 p=mat2(.964,-.266,.266,.964)*uv;
 if(uCamMode==1)p+=vec2(-72,62);
 vec4 wood=relief(p);
 float lip=wood.y, bark=smoothstep(-3.,4.,lip);
 float fibre=wood.z, rot=wood.w;
 vec2 e=vec2(.68,0.);
 vec2 grad=vec2(relief(p+e).x-relief(p-e).x,relief(p+e.yx).x-relief(p-e.yx).x)/1.36;
 vec3 N=normalize(vec3(-mat2(.964,.266,-.266,.964)*grad,1.));
 vec3 L=normalize(uLightMode==2?vec3(-1,.23,.09):uLightMode==3?vec3(.4,1,-.22):vec3(-.6,.85,.62));
 float key=max(0.,dot(N,L));
 float shadow=1.,ao=1.;
 vec2 dir=mat2(.964,-.266,.266,.964)*normalize(L.xy);
 for(int i=1;i<=9;i++){
  float d=float(i*i)*.86;
  float dh=relief(p+dir*d).x-wood.x;
  shadow=min(shadow,smoothstep(-.46,.47,L.z/max(.2,length(L.xy))-dh/d));
  ao=min(ao,1.-.88*smoothstep(0.,1.75,dh/(4.+d)));
 }
 ao*=.28+.72*smoothstep(3.,16.,wood.x-19.*bark);
 key*=.12+.88*shadow;
 vec3 base=mix(vec3(.045,.015,.009),vec3(.32,.15,.066),smoothstep(.29,.78,rot+.27*(fibre-.5)));
 base*=.58+.74*f(p*.52);
 base*=mix(1.,.29,bark);
 vec3 col=ao*(base*(.085+key*.58)+shadow*vec3(.032,.045,.06)*pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),16.));
 q=p+flow(p/167.)*94.+flow(p/53.)*22.+flow(p/17.)*6.+flow(p/5.)*1.6;
 colony();
 float mask=1.-smoothstep(-12.,0.,lip);
 float phase=6.2831853*fract(uTime/3.);
 float pulse=.5+.5*cos(phase-3.-q.x*.0065-abs(q.y+35.)*.009);
 float energy=(.19+1.28*pulse*pulse*pulse)*mix(1.,2.1,sat(uOpen));
 float mat=sat(cord+tissue)*mask;
 col*=1.-.75*contact*mask;
 col+=vec3(.15,.18,.115)*mat*(.3+key*.52);
 if(uLightMode!=1){
 col+=energy*(vec3(.36,1.,.395)*mat*(.76+.26*n(p*.64))+vec3(.068,.77,.34)*scatter*(.068+ao*.44)*(.23+.77*mask));
 }else col=vec3(dot(col,vec3(.21,.72,.07))*1.8+.23*mat);
 col*=exp(-dot(uv,uv)*.0000011);
 col+=.0038;
 col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
 return pow(col,vec3(.4545));
}
void main(){
 vec2 p=gl_FragCoord.xy;
 vec3 a=sampleFace(p+vec2(-.27,.18));
 vec3 b=sampleFace(p+vec2(.27,-.18));
 fragColor=vec4(.5*(a+b),1.);
}
