#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float noise2(vec2 p){
 vec2 i=floor(p),f=p-i;
 f=f*f*(3.-2.*f);
 vec4 h=fract(sin(dot(i,vec2(41.,289.))+vec4(0,41,289,330))*43758.54);
 return mix(mix(h.x,h.y,f.x),mix(h.z,h.w,f.x),f.y)-.5;
}
const mat2 M=mat2(1.64,1.24,-1.24,1.64);
float fog(vec2 p){
 float a=.8,v=0.;
 for(int i=0;i<5;i++){v+=a*noise2(p);p=M*p+7.1;a*=.56;}
 return v;
}
vec2 twist(vec2 p,float d,float k){
 p.x-=d;
 // Rational half-angle rotation preserves radius even on long strands.
 float a=-k/(1.+dot(p,p)*17.);
 float b=a*a;
 float h=a*(.5-b*.00833333),g=1.-b*.1;
 p=((g*g-h*h)*p+(2.*h*g)*vec2(-p.y,p.x))/(g*g+h*h);
 p.x+=d;
 return p;
}
vec3 film(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 float t=6.2831853*fract(uTime/3.);
 float merge=smoothstep(-.65,.88,cos(t-4.55));
 float d=.58*(1.-merge);
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 vec2 p=rot(-t+2.12)*uv;
 if(uCamMode==1)p=p*.4+vec2(d,.04);
 vec2 drift=vec2(cos(t),sin(t));
 vec2 q=p+.059*vec2(fog(p*3.+drift*.35),fog(p*3.1-drift*.31+12.));
 // Satellite eddies carried on the outer shear layer
 vec2 a=vec2(.76,.49)+.075*drift;
 vec2 b=vec2(-.54,-.56)-.06*drift.yx;
 q=a+.31*twist((q-a)/.31,0.,1.94);
 q=b+.37*twist((q-b)/.37,0.,2.14);
 vec2 eye=q-vec2((2.*smoothstep(-.115,.115,q.x)-1.)*d,0.);
 float r=length(vec2(abs(q.x)-d,q.y));
 vec2 z=q;
 float k=2.*(1.22-.43*merge+.13*sin(t));
 mat2 orbit=rot(k/(1.+68.*d*d)*(1.-merge));
 // Coincident vortices commute. Integrate their common angle once.
 if(d==0.){
   float x=-k/(1.+17.*dot(z,z));
   vec2 angles=vec2(x,x*.5);
   vec2 sq=angles*angles;
   vec2 halfAngles=atan(angles*(.5-sq*.00833333)/(1.-sq*.1));
   z=rot(dot(halfAngles,vec2(10.,20.)))*z;
 }
 else for(int i=0;i<5;i++){
   z=twist(z,d,k*.5);
   z=twist(z,-d,k);
   z=orbit*twist(z,d,k*.5);
 }
 z=rot(-.45*sin(t)-.85)*z;
 float n=fog(z*3.2);
 float m=fog(z*11.+n*.64);
 float h=noise2(z*44.+m)+.52*noise2(z*97.+m);
 float mica=noise2(q*265.+h);
 float l=n+.4*m+.19*h;
 float gold=smoothstep(-.14,.17,z.y+.25*z.x+.32*n);
 float body=exp(-1.12*r*r)*(1.-exp(-145.*r*r));
 float vein=exp(-22.*abs(l-.08));
 float ridge=.55*m+.45*h;
 vec2 grad=vec2(dFdx(l),dFdy(l));
 vec2 slope=rot(t-2.12)*eye*(6.*exp(-26.*r*r));
 vec3 N=normalize(vec3(-grad*1.2-slope,1));
 vec3 L=normalize(uLightMode==2?vec3(-1,.3,.09):vec3(-.55,.75,.83));
 float key=exp(-.74*dot(uv+vec2(.28,-.39),uv+vec2(.28,-.39)));
 float light=(.34+.78*max(dot(N,L),0.))*(.56+.93*key);
 float spec=pow(max(dot(N,normalize(L+vec3(0,0,1))),0.),21.);
 vec3 tint=mix(vec3(.024,.41,.5),vec3(.96,.34,.055),gold);
 tint=mix(tint,mix(vec3(.43,.04,.14),vec3(.14,.52,.55),gold),clamp(uOpen,0.,1.));
 float milk=smoothstep(.02,.49,l);
 vec3 dye=mix(tint,vec3(1.,.91,.72),milk*.64);
 vec3 color=vec3(.021,.034,.05)+body*(dye*(.32+milk+vein*.47)*exp2(2.6*l+ridge)*light+spec*.24);
 float flakes=smoothstep(.29,.48,mica)*smoothstep(-.16,.32,h+m);
 color+=body*flakes*(.25+1.7*spec)*mix(vec3(.48,.9,1.),vec3(1.,.73,.29),gold);
 if(uLightMode==3)color*=.48+1.32*exp(-3.*dot(p,p));
 color=film(color)+vec3(.008,.014,.022);
 if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
 fragColor=vec4(color,1);
}
