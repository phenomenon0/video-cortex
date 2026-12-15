#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-14-rose-petals
// Garden rose | projection of nested, cupped laminae
// ACES fit by Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
float sat(float x){ return clamp(x,0.0,1.0); }
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
mat2 turn(float a){ float c=cos(a),s=sin(a); return mat2(c,s,-s,c); }
float sq(float x){return x*x;}
float phase,px;
vec3 L;
vec3 garden(vec2 p){
 float g=fbm(p*2.7);
 vec3 c=mix(vec3(.004,.009,.009),vec3(.055,.12,.055),smoothstep(.32,.86,g));
 for(int j=0;j<20;j++){
 float i=float(j);
 vec2 q=p-(hash(vec2(i,3.))-.5)*vec2(3.,0.)-(hash(vec2(i,6.))-.5)*vec2(0.,2.4);
 c+=vec3(.19,.22,.09)*smoothstep(.0,.9,g)*(1.-smoothstep(.035,.20,length(q)));
 }
 return c*vec3(.57,.51,.64)*(.3+.7*smoothstep(.5,1.3,length(p)));
}
// Local angular coordinate, projected distance to margin and fold height
vec3 sheet(vec2 p,float i,float k,float seed,float a){
 float r=length(p);
 float x=atan(p.y,p.x+.000001)-a;
 x=mod(x+3.141593,6.283186)-3.141593;
 float u=x/(1.16+.47*k+.25*seed);
 float w=sin(7.*u+i)+.43*sin(15.*u+3.*i)+.16*sin(31.*u+i);
 float growth=sin(3.*u+i*7.)+.52*sin(8.*u+i);
 float rim=1.-.41*u*u-(.24+.29*k)*u-.13*sq(u*u)+.082*growth+.038*w+.005*sin(54.*u+2.*i)+.0018*sin(115.*u+i);
 float d=r-rim;
 float curl=.09+.065*sin(4.*u+i)+.025*seed;
 float bend=exp(-sq((d+curl*.79)/(.029+curl*.6)));
 float z=.34*r+.15*u*u+.034*w*r*r+.13*growth*r
       -.48*sqrt(max(.001,.018-d))+1.25*curl*bend
       +.008*sin(27.*u+4.*d+i)*r+.004*sin(61.*u+i)*r*r;
 return vec3(u,d,z);
}
void main(){
 phase=6.2831853*fract(uTime/3.);
 px=2.0/max(1.,min(uResolution.x*.75,uResolution.y));
 if(uCamMode==1) px*=.42;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=vec2(-.065,.04);
 vec3 c=garden(p);
 L=normalize(vec3(-.7+.47*sin(phase),.65+.27*cos(phase),.67));
 if(uLightMode==2)L=normalize(vec3(1.,.25,.12));
 if(uLightMode==3)L=normalize(vec3(.45,.7,-.59));
 vec2 sway=vec2(.074*sin(phase)+.014*sin(2.*phase),.024*cos(phase));
 // Soft-focus compound foliage behind the flower.
 for(int j=0;j<4;j++){
   float a=j==0?.62:j==1?2.50:j==2?3.86:-.44;
   vec2 t=turn(-a-.03*sin(phase+a))*(p-.52*sway);
   float u=t.x/(1.45+.13*sin(7.*a));
   float v=t.y-.12*sin(3.*u+a);
   float width=.295*max(0.,sin(3.14159*sat((u-.25)/.75)))*(1.-.32*u);
   float m=1.-smoothstep(-.07,.07,abs(v)-width+.24*max(0.,u-1.)+max(0.,.25-u));
   float ridge=exp(-sq(v/.022))+.39*sin(37.*(u-.48*abs(v))+a)*exp(-abs(v)*5.);
   vec3 leaf=vec3(.038,.078,.043)*(.85+.43*tanh(19.*v)+.47*ridge+.32*(fbm(t*12.)-.5));
   c=mix(c,leaf*smoothstep(.38,1.06,u),m);
 }
 p-=sway;
 vec3 background=c;
 float coverage=0.;
 for(int j=-1;j<36;j++){
 float i=float(j),seed=hash(vec2(i,5.)),k=smoothstep(0.,16.,i);
 float size=.918*exp(-.062*i-.0014*i*i)*(1.+.128*sin(1.72*i));
 if(j==-1)size=.89;
 vec2 q=p-vec2(-.105,.19)*(1.-size)+vec2(-.052,.133)*k-vec2(0.,-.009)-sway*.45*(1.-size);
 q.y/=.88+.032*cos(phase);
 q=turn(-.074*sin(phase-.42))*q/size;
 if(length(q)>1.65)continue;
 float a=2.4*i+.32*sin(i*1.7)+.37-.48*k*i+.019*sin(phase+i)*(1.-k);
 if(j==-1)a=1.83+.017*sin(phase);
 vec3 s=sheet(q,i,k,seed,a);
 float d=s.y;
 if(d>.5)continue;
 float e=max(.0008,px*.48/size);
 vec2 h=vec2(e,0.);
 vec3 dx=sheet(q+h,i,k,seed,a)-sheet(q-h,i,k,seed,a);
 vec3 dy=sheet(q+h.yx,i,k,seed,a)-sheet(q-h.yx,i,k,seed,a);
 float aa=clamp(length(vec2(dx.y,dy.y))*px/(3.*e*size),.0002,.2);
 float shadow=exp(-max(0.,d)*6.)*(1.-smoothstep(.32,.5,d));
 c*=1.-vec3(.84,.97,.94)*shadow*smoothstep(-aa,aa,d);
 if(d>aa)continue;
 vec3 n=normalize(vec3(-dx.z,-dy.z,2.*e));
 float key=sat(.18+.82*dot(n,L));
 float edge=exp(-abs(d)*24.);
 float v=s.x+.034*sin(5.*s.x+2.*d+i)+.015*d*sin(18.*s.x+i);
 float vein=fbm(vec2(v*165.,d*13.)+i)-.5;
 float cells=(noise2(q*283.)-.5)*(1.-smoothstep(.0016,.005,px/size));
 float velvet=pow(1.-n.z,3.)*(.17+.83*key);
 float light=(.075+1.23*key*key+.32*key+.16*max(0.,-dot(n,L)))*(.17+.83*smoothstep(-.5,.03,d));
 float blush=sat(.22+.35*seed+.19*edge+.2*vein-.29*k+.18*sin(6.*v+i));
 vec3 pigment=mix(vec3(.45,.003,.018),vec3(1.,.146,.17),blush);
 vec3 flesh=pigment*(light+.23*edge)+vec3(.33,.12,.11)*velvet+vec3(.25,.1,.065)*edge*key;
 flesh*=1.+(.21*cells+.19*vein)*(1.-smoothstep(.002,.025,px/size));
 if(uLightMode==3)flesh+=vec3(.82,.108,.046)*(.2+.8*edge)*sat(-dot(n,L));
 float mask=1.-smoothstep(-aa,aa,d);
 coverage+=mask*(1.-coverage);
 c=mix(c,flesh,mask);
 }
 c=mix(background,c,coverage);
 c+=vec3(.0018,.0013,.0022);
 c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
 c=pow(max(c,vec3(.0001)),vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 fragColor=vec4(c,1.);
}
