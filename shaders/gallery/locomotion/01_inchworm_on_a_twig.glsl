#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.283185307;
float px;
vec3 L;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float mask(float d){return 1.-smoothstep(-px*.64,px*.64,d);}
vec2 rot(vec2 p,float a){return mat2(cos(a),sin(a),-sin(a),cos(a))*p;}
float hash(vec2 p){
 uvec2 h=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint a=h.x^h.y;a=(a^(a>>16))*2246822519u;a=(a^(a>>13))*3266489917u;
 return float(a^(a>>16))*(1./4294967296.);
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.81,1.04,-1.04,1.81);
 return .52*noise(p)+.27*noise(m*p)+.14*noise(m*m*p)+.07*noise(m*m*m*p);
}
vec3 woods(vec2 p,float t){
 p+=vec2(.024*cos(t),.012*sin(t));
 float a=fb(p*2.2+13.4),b=fb(p*3.4+6.);
 vec3 col=mix(vec3(.006,.019,.018),vec3(.087,.17,.056),smoothstep(.27,.78,a));
 col*=.25+2.*b*b;
 col+=vec3(.36,.41,.18)*smoothstep(.47,.85,b)*smoothstep(-.4,.5,p.y-p.x*.42);
 for(int i=0;i<27;i++){
 float f=float(i);vec2 c=vec2(hash(vec2(f,1)),hash(vec2(f,2)))-.5;
 float r=.035+.155*hash(vec2(f,3));
 float d=length((p-c*vec2(1.63,1.2))*vec2(1.,1.08))/r;
 if(d>1.65)continue;
 float k=.14+.5*hash(vec2(f,4));
 col+=vec3(.47,.51,.26)*(.11+.89*sq(hash(vec2(f,5))))*smoothstep(.32,.78,noise(c*7.))*(1.-smoothstep(1.-k,1.+k,d))*(.7+.35*bell((d-.83)/k));
 }
 return col*vec3(.38,.48,.60);
}
float seg(vec2 p,vec2 a,vec2 b,float r,float s){
 vec2 v=b-a;float h=sat(dot(p-a,v)/dot(v,v));return length(p-a-h*v)-mix(r,s,h);
}
float track,period;
vec2 ring(float x){float a=T*(x+track)/period;return vec2(sin(a),cos(a))*period/T;}
float surface(float x){
 vec2 q=ring(x);
 return .015*(fb(q*15.)-.5)+.006*(fb(q*91.)-.5)-.004*cos(T*(x+track)/period);
}
vec3 twig(vec3 bg,vec2 p,float shade){
 if(p.y>.026||p.y<-.245)return bg;
 vec2 q=ring(p.x);
 float top=surface(p.x);
 float radius=.097+.03*(noise(q*9.+3.)-.5);
 float y=(p.y-top)/radius+1.;
 if(abs(y)>1.09)return bg;
 float v=asin(clamp(y,-1.,1.))*radius;
 float x=fract((p.x+track)/period);
 vec2 uv=vec2(x*period,v);
 float g=fb(q*18.+vec2(14.,27.)*v);
 uv.y+=.008*g+.002*noise(q*77.+v*112.);
 vec2 st=vec2((x-.5)*period,uv.y);
 float seam=smoothstep(.18,.26,abs(x-.5));
 vec2 freq=vec2(26.,235.);
 float k=0.;
 if(seam<1.)k=fb(st*freq);
 if(seam>0.)k=mix(k,fb(vec2(uv.x-step(.5,x)*period,uv.y)*freq),seam);
 float f=noise(q*610.+v*vec2(520.,-429.));
 float h=fb(q*98.+v*vec2(92.,-154.));
 float moss=smoothstep(.51,.71,g*.6+h*.4+.09*(f-.5));
 float lit=max(0.,L.y*y+L.z*sqrt(max(0.,1.-y*y))+1.25*(k-.5)+.51*(f-.5)+.58*(h-.5));
 vec3 bark=mix(vec3(.032,.011,.007),vec3(.32,.162,.074),smoothstep(.21,.82,k));
 bark=mix(bark,vec3(.33,.4,.23),moss);
 bark*=(.16+1.6*h*h+f*.42)*(.14+1.13*lit)*(1.-.93*shade);
 return mix(bg,bark,mask((abs(y)-1.)*radius-.009*(h-.5)));
}
vec3 limbs(vec3 c,vec2 p,float anchor,float lift,bool front){
 if(abs(p.x)>.14||p.y>.09||p.y<-.02)return c;
 for(int i=0;i<3;i++){
 if(!front&&i==2)break;
 float j=float(i),x=front?-.039+j*.036:-.039+j*.076;
 float z=lift*(.82+.18*cos(j*4.));
 vec2 a=vec2(x,.061+lift),b=vec2(x+(front?.006*(j-1.):- .012),.026+z);
 vec2 d=vec2(x+(front?.019+.006*j:-.024),.003+z);
 d.x+=lift*(front?.48:.32)*(1.-.2*j);
 d.y=surface(anchor+d.x)-.003+z;
 b.x+=.006*sin(5.*j+lift*65.);
 float r=front?.012:.024;
 if(!front)b.x+=.01*(j-.5)+.22*lift;
 float s=min(seg(p,a,b,r,r*.76),seg(p,b,d,r*.76,front?.0035:.012));
 vec3 skin=mix(vec3(.067,.033,.009),vec3(.41,.51,.092),smoothstep(.006,.045,p.y-z));
 skin*=.41+.61*sat(-s/r)+.25*bell((s+.003)/.001);
 if(!front){
 float cuff=p.y-d.y;
 float roll=.82+.11*sin(536.*cuff+3.*noise(p*122.))+.14*noise(p*521.);
 skin=mix(vec3(.062,.022,.004),vec3(.34,.435,.042)*roll,smoothstep(-.004,.011,cuff));
 skin*=.27+.85*sat(-s/r)+.24*bell((s+.004)/.002);
 }
 skin*=.64+.36*smoothstep(.0,.005,abs(length(p-b)-r*.64));
 c=mix(c,skin,mask(s));
 }
 return c;
}
vec3 capsuleHead(vec3 c,vec2 p){
 p=rot(p,.35-.48*uOpen);
 float jaw=seg(p,vec2(.016,-.027),vec2(.023,-.046),.016,.005);
 float feel=seg(p,vec2(.028,-.022),vec2(.052,-.038),.005,.001);
 c=mix(c,vec3(.091,.041,.008)*(.65+.43*sin(p.x*782.)),mask(min(jaw,feel)));
 p.x+=.22*min(0.,p.y);
 
 vec2 v=p/vec2(.043,.048);
 v.x+=.14*v.y+.08*v.y*v.y;
 float d=length(v)+.066*bell((v.x-.48)/.19)*smoothstep(.2,.95,v.y);
 if(d>1.14)return c;
 float z=sqrt(max(.0,1.-d*d));
 float n=fb(p*157.);
 float l=max(.0,dot(L,vec3(v,z)));
 vec3 b=mix(vec3(.119,.088,.009),vec3(.47,.61,.078),n);
 b*=.15+l+.24*z;
 float cheek=v.x+.28*v.y;
 float cheekEdge=cheek-.55+.095*(n-.5);
 b*=1.-.58*smoothstep(.0,.12,cheekEdge);
 b+=vec3(.26,.3,.08)*bell(cheekEdge/.037)*smoothstep(-.9,.32,v.y);
 b*=1.-.42*bell((v.y+.76+.24*v.x)/.082);
 b+=vec3(.27,.28,.145)*bell((v.y-.42-.38*v.x)/.04)*bell((v.x+.55)/.25);
 b*=1.-.45*bell((v.x-.44+.16*v.y+.1*(n-.5))/.047)*smoothstep(-.21,.55,v.y);
 b+=vec3(.52,.48,.2)*bell((d-.94)/.09)*smoothstep(-.4,.83,v.y);
 b*=.78+.38*noise(p*667.);
 b+=vec3(.78,.88,.42)*bell(length(v-vec2(-.26,.55))/.14);
 b*=1.-.68*smoothstep(.51,.84,v.x-.46*v.y+.24*(n-.5));
 for(int i=0;i<6;i++){
 float a=float(i)*.97;
 vec2 e=v-vec2(.28,-.44)-vec2(.14*cos(a),.132*sin(a));
 b=mix(b,vec3(.013,.007,.002)+.61*bell(length(e-vec2(-.015,.024))/.016),mask((length(e)-.047)*.046));
 }
 return mix(c,b,mask((d-1.)*.046));
}
vec3 cuticle(vec3 c,float s,float off,float dist,vec2 tangent){
 if(dist>.066)return c;
 vec2 uv=vec2(s,off);
 float n=fb(uv*92.),f=noise(uv*657.);
 float u=s*12.+.045*sin(31.*s)+.12*off+.07*(n-.5);
 float a=fract(u)-.5;
 float crease=bell((abs(a)-.5)/.085);
 float wrinkle=sin(T*(u*4.+.25*n+off*3.));
 float r=.043+.004*sin(s*5.)-.005*crease-.003*bell((s-.994)/.024)+.001*wrinkle+.002*(n-.5)-.006*bell(s/.09);
 
 float y=clamp(off/r,-1.,1.);
 float z=sqrt(max(0.,1.-sq(dist/r)));
 vec2 up=vec2(-tangent.y,tangent.x);
 vec3 N=normalize(vec3(up*y+tangent*(min(s,0.)/r)+tangent*(.13*sin(T*u)+.055*wrinkle+.15*(f-.5)),z+.001));
 float line=y+3.2*min(0.,s)+.13+.095*(n-.5)+.03*sin(36.*s);
 vec3 al=mix(vec3(.106,.25,.011),vec3(.52,.71,.051),sat(.49+y*.28+.9*(n-.5)));
 al=mix(al,vec3(.86,.91,.397),.76*bell(line/.105)+.34*bell((line-.69)/.057));
 al*=1.-.29*bell((line+.19)/.1);
 float spir=length(vec2(a*.079,(line+.095)*r));
 al=mix(al,vec3(.071,.034,.006),mask(spir-.0021)*smoothstep(.09,.2,s));
 float l=dot(N,L);
 float transmission=uLightMode==3?1.:.12;
 vec3 skin=al*(.17+max(0.,l)*1.03+.14*z)*(1.-.22*crease)*(.77+.45*f+.048*wrinkle);
 skin+=vec3(.57,.69,.055)*transmission*(.12+sq(1.-.86*z))*(.55+.65*n);
 skin*=1.-.49*bell((s-1.)/.027);
 skin*=.86+.14*smoothstep(.0,.35,abs(a))+.07*noise(uv*vec2(540.,108.));
 skin+=vec3(.39,.36,.10)*bell((y-.87)/.13)*(.22+.78*n);
 skin+=vec3(.66,.69,.135)*sq(1.-z)*(.12+.88*max(l,0.));
 skin+=vec3(.46,.54,.31)*pow(max(.0,dot(N,normalize(L+vec3(0,0,1)))),38.)*(.28+.73*f);
 float pore=length(vec2((a-.178)*.08,(y-.54)*r));
 skin*=1.-.54*bell(pore/.00165);
 skin+=vec3(.44,.5,.26)*bell((pore-.0021)/.00084);
 float bristle=abs((fract(s*12.+.045*sin(31.*s))-.3)*.08+.42*(dist-.044));
 c=mix(c,vec3(.83,.78,.37),.49*mask(bristle-.00032)*bell((dist-r)/.011)*smoothstep(.7,.9,y));
 return mix(c,skin,mask(dist-r));
}
void main(){
 vec2 screen=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float phase=fract(uTime/3.),t=T*phase,stepTime=fract(phase*2.+.7);
 // Two alternating holds per stride. Endpoint speed vanishes at transfer.
 float bend=.5-.5*cos(T*stepTime);
 float amp=.13+1.47*bend;
 float zoom=uCamMode==1?.412:1.;
 px=zoom/uResolution.y;
 L=normalize(uLightMode==2?vec3(-1,.2,.09):uLightMode==3?vec3(-.32,.57,-1.):vec3(-.52,.87,.34));
 vec3 c=woods(screen*zoom,t);
 float span=0.; const float base=.856370336,shortest=.391645864;
 const int M=24;
 const float ds=.86/float(M);
 for(int i=0;i<M/2;i++){
 float b=sin(T*(float(i)+.5)/float(M));
 span+=cos(amp*b);
 }
 span*=2.*ds;
 float stride=base-shortest;
 float back=(stepTime<.5?base-span:stride),mid=back+.5*span;
 float lift=.045*sq(sin(T*stepTime));
 float rear=stepTime<.5?lift:0.,fore=lift-rear;
 vec2 p=rot(screen*zoom,-.148)+vec2(mid,.154+.077*bend+.004*sin(t));
 if(uCamMode==1)p+=vec2(.5*span+.005,-.050-.034*bend);
 period=2.*stride;track=stride*floor(phase*2.+.7);
 // Slight branch deflection follows load transfer. All contacts share this frame.
 p.y+=.005*sq(sin(T*stepTime))+.002*sin(t);
 float grip=min(length(p-vec2(back,rear)),length(p-vec2(back+span,fore)));
 float shadow=max(bell(grip/.095),.47*bell((p.x-mid)/(.52*span))*(1.-bend));
 shadow=max(shadow,.77*bell((p.x-back-.079)/.136)*bell((p.y+rear)/.051));
 shadow=max(shadow,.81*bell((p.x-back-span-.051)/.104)*bell((p.y+fore)/.042));
 c=twig(c,p,shadow);
 // Outside the swept envelopes only the branch and canopy contribute.
 if(p.x>back-.143 && p.x<back+span+.18 && p.y>-.022 && p.y<.208+.27*amp){
 vec2 start=vec2(back,.066+rear),end=vec2(back+span,.066+fore);
 c=limbs(c,p-vec2(back,0),back,rear,false);
 c=limbs(c,p-vec2(end.x,0),end.x,fore,true);
 vec2 prev=start-vec2(.064,.010);
 float best=10.,s=0.,off=0.;
 vec2 tangent=vec2(1,0);
 float nearest=0.;
 vec2 winning=vec2(0),delta=vec2(0);
 float shear=.115*bend*(.63+.37*sin(t));
 // Arc length steps with a slight lean toward the planted thorax.
 
 for(int i=-1;i<=M;i++){
 float a=amp*sin(T*(float(i)+.5)/float(M));
 vec2 next=i<0?start:i==M?end+vec2(.068,-.007+.046*uOpen+fore*.43):prev+ds*vec2(cos(a),sin(a))+vec2(0,(fore-rear)/float(M));
 if(i>=0&&i<M)next.x+=shear*ds*sin(a);
 vec2 v=next-prev;
 float h=sat(dot(p-prev,v)/dot(v,v));
 vec2 e=p-prev-v*h;
 if(dot(e,e)<best){
 best=dot(e,e);
 nearest=float(i)+h;
 winning=v;delta=e;
 }
 prev=next;
 }
 if(best<.00436){
 float angle=amp*sin(T*clamp(nearest/float(M),0.,1.));
 tangent=normalize(winning);
 s=nearest<0.?.068*(nearest+1.):nearest>float(M)?.928+.075*(nearest-float(M)):.068+nearest*ds;
 if(nearest>=0.&&nearest<=float(M)){
 vec2 smoothT=normalize(vec2(cos(angle)+shear*sin(angle),sin(angle)+(fore-rear)/.86));
 tangent=normalize(mix(tangent,smoothT,.89));
 }
 off=dot(delta,vec2(-tangent.y,tangent.x));
 s+=dot(delta,tangent);
 c=cuticle(c,s,off,sqrt(best),tangent);
 }
 c=capsuleHead(c,p-prev-vec2(.026,.004));
 }
 c*=1.12-.61*dot(screen,screen);
 c=max(c,vec3(.002));
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.45455))+.014*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
