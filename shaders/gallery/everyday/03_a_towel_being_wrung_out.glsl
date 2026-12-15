#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.28318530718;
float phase,squeeze,px;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash(vec2 v){
 uvec2 i=uvec2(ivec2(v));
 uint h=i.x*1597334677u+i.y*3812015801u;
 h=(h^(h>>16))*2246822519u;h=(h^(h>>13))*3266489917u;
 return float(h^(h>>16))*2.3283064e-10;
}
float noise2(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float axis(float x){return .196+.136*x+.102*x*x-.095*(1.-squeeze)+.017*sin(4.*x+T*phase);}
float twist(float x){return x*(1.28+2.66*squeeze)+.21*sin(x*3.2+.7)+.23*sin(T*phase);}
float sizeAt(float x){return (.485-.119*squeeze)* (1.+.13*x*x+.047*sin(5.*x));}
// a is the material angle before wringing
float radius(float x,float a,float r){
 float b=a+.106*sin(3.*a+2.*x)+.081*sin(7.*x+a);
 float w=.5+.5*cos(5.*b+.67*sin(2.*a-x));
 float v=.5+.5*cos(9.*a-3.*x+.9*sin(4.*a+x));
 return r*(.977+.096*sin(2.*a+.6*x)+.055*sin(3.*a-2.*x)-(.26+.055*squeeze)*w*w*w-.102*v*v*v+.018*sin(17.*a+5.*x));
}
float field(float x,vec2 yz,float t,float r){
 return length(yz)-radius(x,atan(yz.x,yz.y)-t,r);
}
vec3 point(float x,float a){
 float b=a+twist(x);
 return vec3(x,vec2(axis(x),0.)+radius(x,a,sizeAt(x))*vec2(sin(b),cos(b)));
}
vec3 sky(vec2 p){
 float pane=smoothstep(.23,.91,-p.x+.18*p.y);
 vec3 c=mix(vec3(.009,.021,.029),vec3(.24,.35,.37),pane*(.63+.37*p.y));
 c+=vec3(.38,.21,.084)*exp(-4.*sq(p.x-1.02)-2.*sq(p.y-.53));
 c*=.74+.44*noise2(p*3.);
 for(int i=0;i<9;i++){
 float j=float(i);
 vec2 center=vec2(hash(vec2(j,3))*2.8-1.4,hash(vec2(j,55))*2.-1.);
 float d=length(p-center)-.03-.115*hash(vec2(j,1));
 c+=mix(vec3(.034,.065,.081),vec3(.12,.075,.032),step(.55,center.x))*(1.-smoothstep(-.075,.066,d));
 }
 return c;
}
vec3 cotton(float x,float a,vec3 p){
 vec3 U=point(x+.001,a)-point(x-.001,a);
 vec3 V=point(x,a+.002)-point(x,a-.002);
 vec3 N=normalize(cross(U,V));
 // Map the woven band in the rest frame.
 vec2 uv=vec2(x,.426*atan(sin(a),cos(a)));
 float fleck=noise2(uv*28.);
 vec2 f=uv*156.+1.7*vec2(fleck,noise2(uv*43.));
 float nap=noise2(f),pile=noise2(f*2.3);
 vec2 yarn=uv*vec2(103.,123.)+vec2(fleck,nap)*.39;
 vec2 cell=fract(yarn)-.5;
 float loop=exp(-52.*sq(length(cell*vec2(1.,.8))-.29));
 float grain=mix(hash(floor(f*2.5)),loop,.65);
 float band=abs(.426*atan(sin(a-.48),cos(a-.48)));
 float stripe=1.-smoothstep(.039,.043,band);
 float trim=1.-smoothstep(.11,.117,band);
 float warp=sin(uv.x*815.+2.*fleck);
 float weft=sin(a*379.+warp*.71);
 stripe*=.78+.18*warp+.12*weft;
 stripe+=.84*(1.-smoothstep(.009,.013,abs(band-.096)));
 stripe+=1.-smoothstep(.004,.008,abs(band-.065));
 vec3 dye=mix(vec3(.025,.175,.205),vec3(.92,.746,.495),stripe);
 float wet=sat(.32+.42*squeeze-.78*(p.y-axis(x))+1.04*(noise2(uv*8.)-.5)+.38*(fleck-.5)-uOpen);
 dye*=mix(1.44,.46,wet);
 float ao=smoothstep(.48,1.04,length(p.yz-vec2(axis(x),0.))/sizeAt(x));
 vec3 L=normalize(vec3(-.55,.83,.47));
 if(uLightMode==2)L=normalize(vec3(1,.24,.14));
 if(uLightMode==3)L=normalize(vec3(-.32,.7,-.84));
 vec3 n=normalize(N+.64*vec3(nap-.5,pile-.5,grain-.5));
 float key=max(0.,dot(n,L));
 vec3 c=dye*(vec3(.105,.17,.218)+vec3(1.34,1.27,1.07)*key+vec3(.16,.078,.032)*max(-n.y,0.));
 c*= (.16+.84*ao)*(.38+.37*nap+.34*pile+.42*grain+.39*fleck);
 c*=mix(.76+.46*loop,.83+.2*weft+.1*warp,trim);
 c+=vec3(.73,.88,.96)*wet*pow(max(dot(n,normalize(L+vec3(0,0,1))),0.),44.)*.37*ao;
 c+=vec3(.98,.72,.43)*pow(max(0.,1.-abs(N.z)),3.)*max(0.,dot(n,normalize(vec3(.7,.5,-.5))))*ao;
 // Amber edge light caught in elevated terry loops.
 vec3 rim=normalize(vec3(.56,.84,-.24));
 float scatter=max(0.,dot(n,rim))*(.19+.81*sq(1.-abs(N.z)));
 c+=vec3(1.,.57,.24)*scatter*ao*(.07+.45*grain*grain)*(uLightMode==3?2.4:.84);
 return c;
}
float bottom(float x){
 float t=twist(x),r=sizeAt(x),y=0.;
 for(int i=-8;i<=8;i++){
 float b=-1.5708+float(i)*.103;
 y=min(y,sin(b)*radius(x,b-t,r));
 }
 return axis(x)+y;
}
void water(inout vec3 c,vec2 p){
 // Jitter + radius is less than one cell. Only the nearest two can contribute.
 int first=int(floor(p.x/.155+7.5));
 for(int i=first;i<=first+1;i++){
 if(i<0||i>=16)continue;
 float j=float(i),x=(j-7.5)*.155+.101*(hash(vec2(33,j))-.5);
 float dx=p.x-x;
 if(abs(dx)>.048)continue;
 float h=hash(vec2(j,12));
 float age=fract(phase-.005-.407*h);
 float r=(.012+.025*hash(vec2(j,81)))*smoothstep(0.,.20,age)*(1.-uOpen);
 if(r<.0001||age>.52)continue;
 float y;
 float fall=max(0.,age-.215);
 // Freeze the launch height once the fluid thread parts.
 if(fall>.04){
 float saved=phase;
 phase-=fall-.04;
 squeeze=.5-.5*cos(T*phase);
 y=bottom(x)-.003;
 phase=saved;
 squeeze=.5-.5*cos(T*phase);
 }else y=bottom(x)-.003;
 float l=r*(2.4+1.3*sin(j*32.))*smoothstep(.015,.24,age);
 float drop=l+44.*fall*fall;
 float dy=p.y-y+drop;
 float stretch=1.+.37*smoothstep(.12,.225,age)*(1.-smoothstep(.24,.32,age));
 vec2 q=vec2(dx,dy/stretch)/r;
 q.x+=.13*sin(27.*x+q.y*1.73)*smoothstep(.0,1.6,q.y)*(1.-smoothstep(.02,.085,fall));
 float d=length(q)-1.;
 float v=clamp(dy/max(drop,.001),0.,1.);
 float neck=.22+.64*sq(2.*v-1.)-fall*9.-smoothstep(.036,.052,fall);
 float dn=length(vec2(dx,dy-clamp(dy,0.,drop+.035)))/r-neck;
 float blend=max(.0,.38-abs(dn-d));
 d=min(d,dn)-blend*blend/.152e1;
 float blur=px+.0017*sq(sin(j*24.));
 float alpha=(1.-smoothstep(-blur,blur,d*r))*smoothstep(.0,blur,r);
 if(alpha<=0.)continue;
 // Window and floor as seen through the inverted lens of a bead
 float edge=1.+d;
 float lens=q.y+(.12+.27*sin(x*6.))*q.x-.46*edge*edge+.22*sin(7.*x)+.08*sin(8.*q.x+j);
 vec3 reflected=mix(vec3(.15,.31,.35),vec3(.46,.28,.12),smoothstep(-.4,1.,x));
 vec3 glass=mix(vec3(.007,.011,.013),reflected*.51,smoothstep(-.42,-.16,lens));
 glass*=.22+1.36*smoothstep(-.19,.85,q.x);
 glass+=reflected*.38*exp(-42.*sq(lens+.25))*sat(1.-edge);
 glass+=vec3(.93,1.,1.)*exp(-410.*(sq(q.x+.16)+sq(q.y-.61)));
 glass+=vec3(.18,.36,.43)*exp(-64.*sq(edge-.76))*sat(-q.y*2.);
 glass+=vec3(1.25,1.1,.84)*exp(-165.*sq(edge-.79))*sat(-q.y*2.)*smoothstep(-.21,.41,q.x);
 glass+=vec3(3.)*exp(-84.*(sq(q.x+.43)+sq(q.y-.46)));
 glass+=vec3(.59,.87,1.)*exp(-137.*sq(d+.105))*sat(-q.x+.28);
 glass+=vec3(.71,.51,.24)*exp(-190.*sq(d+.09))*sat(q.x-.28);
 glass+=vec3(.12,.31,.32)*exp(-29.*sq(d+.15))*smoothstep(.88,1.4,q.y);
 c=mix(c,glass,alpha);
 }
}
void main(){
 phase=fract(uTime/3.);squeeze=.5-.5*cos(T*phase);
 px=(uCamMode==1?.8:2.)/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=vec2(-.26,-.136);
 vec2 fuzz=vec2(noise2(p*295.),noise2(p*397.+23.))-.5;
 p+=fuzz*.004;
 float x=p.x,t=twist(x),r=sizeAt(x),y=p.y-axis(x);
 vec3 c;
 bool hit=false;
 float z=1.15*r,stepZ=.025*r;
 if(abs(y)<z){
 // Bound the chord by the largest possible crest.
 z=sqrt(max(0.,z*z-y*y));
 
 for(int i=0;i<76;i++){
 float d=field(x,vec2(y,z),t,r);
 if(d<0.){hit=true;break;}
 // |dr/da| < 5.2 r. Along the ray |da/dz| = |y| / rho^2.
 float rho2=y*y+z*z;
 float safe=d*rho2/(rho2+5.2*r*abs(y));
 stepZ=max(.025*r,.81*safe);
 z-=stepZ;
 if(z<-.87*r)break;
 }
 }
 if(hit){
 float dz=stepZ;
 for(int i=0;i<8;i++){
 dz*=.5;if(field(x,vec2(y,z+dz),t,r)<0.)z+=dz;
 }
 c=cotton(x,atan(y,z)-t,vec3(x,p.y,z));
 }else{
 c=sky(p);
 if(p.y<axis(x)-.43*r&&uOpen<1.)water(c,p-fuzz*.004);
 }
 if(uLightMode==3&&!hit)c*=3.;
 c*=1.-.15*dot(p,p);
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
