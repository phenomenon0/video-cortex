#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
vec3 rnd(vec2 p){
 uvec3 k=uvec3(ivec3(p.xyx))*uvec3(123456791,35671831,917631);
 k=(k^k.yzx)*2246822519u;
 k=(k^k.zxy^(k>>16))*3266489917u;
 return vec3(k^(k>>15))*(1./4294967296.);
}
float noise(vec2 p){
 vec2 a=floor(p),f=p-a; f=f*f*(3.-2.*f);
 return mix(mix(rnd(a).x,rnd(a+vec2(1,0)).x,f.x),mix(rnd(a+vec2(0,1)).x,rnd(a+1.).x,f.x),f.y);
}
float t,px,bend,load,angle,clockTime;
vec3 warm,sky;
float height(float x){return .615+.055*x-bend*x*x+.012*sin(x*10.)+.008*sin(x*17.);}
vec3 forest(vec2 p){
 float haze=noise(p*3.)+.45*noise(p*7.)+.15*noise(p*16.);
 float trunks=noise(vec2(p.x*13.+p.y*.45,p.y*1.2))+.5*noise(vec2(p.x*30.-p.y*1.3,p.y*3.));
 vec3 c=vec3(.024,.059,.078)*(.42+haze*haze)*(.23+trunks*trunks)*(.38+p.y);
 float sun=exp(-11.*dot(p-vec2(1.07,.89),p-vec2(1.07,.89)));
 c+=warm*sun*(.05+.36*sq(haze)*trunks);
 for(int i=0;i<4;i++){
 vec2 q=p*(6.+float(i)*3.)+float(i)*123.;
 vec3 r=rnd(floor(q));
 float d=length(fract(q)-.32-.36*r.xy);
 c+=(warm*sun*.8+sky*.047)*S(.69,.98,r.z)*(1.-S(.14,.31,d));
 }
 return c;
}
vec3 flakes(vec3 c,vec2 p,int start){
 for(int i=start;i<start+5;i++){
 float f=float(i),sc=5.+f*1.33;
 vec2 q=p*sc+vec2(123.*f+.48*sin(angle+f+p.y*2.),clockTime*(2.+f));
 vec2 cell=floor(q);
 cell.y=mod(cell.y,3.*(2.+f));
 vec3 r=rnd(cell);
 vec2 d=fract(q)-.2-.6*r.xy;
 float rad=(.007+.018*r.z*r.z)*(i<2?1.9:1.);
 float a=1.-S(rad*.18,rad+sc*px+.032/(1.+f),length(d));
 c=mix(c,sky+warm*.45,a*r.z*(i<2?.12:.55));
 }
 return c;
}
// Local orthographic shoot, with individual curved, tapered blades.
vec3 shoot(vec3 c,vec2 p,vec2 axis,float id,float scale,float light){
 float L=length(axis);
 vec2 u=axis/L;
 vec2 q=vec2(dot(p,u),dot(p,vec2(-u.y,u.x)));
 float R=.14*scale+.014;
 if(abs(q.y)>R||q.x< -R*.3||q.x>L+R)return c;
 float along=sat(q.x/L);
 q.y-=.052*along*(1.-along);
 float bark=noise(q*vec2(132,560));
 c=mix(c,vec3(.123,.051,.017)*(.3+bark),1.-S(.005,.007,abs(q.y)+max(-q.x,q.x-L)*step(0.,max(-q.x,q.x-L))));
 // Cull by distance to the stem and the swept cone of the terminal tuft.
 if(q.x>L && dot(q-vec2(L,0),q-vec2(L,0))>R*R)return c;
 float frost=noise((q+id)*393.)+.43*noise(q*862.);
 // Stratified roots allow an interval query along the shoot.
 int lo=max(0,int((q.x-R)*112./L));
 int hi=min(112,int((q.x+.022)*112./L)+1);
 for(int j=lo;j<hi;j++){
 float k=float(j);
 vec3 r=rnd(vec2(id,k));
 r.x=(k+r.x)/112.;
 float x=L*r.x;
 float side=r.y>.5?1.:-1.;
 float a=side*(.21+abs(r.y-.5)*2.62)*(1.-.54*S(.56,1.,r.x));
 float len=scale*(.055+.077*r.z);
 float a2=a*a;
 vec2 v=vec2(1.+a2*(-.5+a2*(.04157-.00131*a2)),a*(1.+a2*(-.1666+.00802*a2)));
 vec2 b=q-vec2(x,.009*(r.z-.5));
 float h=dot(b,v)/len;
 if(h<0.||h>1.)continue;
 float y=dot(b,vec2(-v.y,v.x))-side*.015*(r.z-.27)*h*(1.-h)*4.;
 float w=scale*(.0012+.00065*r.z)*(1.-h*h*.91);
 float ice=S(1.,1.29,frost)*S(.4,.82,r.y)*(.33+.49*load);
 w+=.0022*ice;
 float m=1.-S(w-px,w+px,abs(y));
 float spec=sat(.5+.5*y*side/max(w,.0002));
 vec3 green=mix(vec3(.009,.039,.034),vec3(.071,.142,.043),r.z*r.z);
 vec3 blade=green*(.27+spec*1.2)*(.27+h*1.4)*light;
 blade+=sky*.078*sq(spec)*(.35+.65*r.x)+warm*.27*S(.84,1.,r.z)*h*spec;
 blade+=ice*(sky*.72+warm*.4);
 c=mix(c,blade,m);
 }
 return c;
}
void main(){
 t=3.*fract(uTime/3.);angle=t*2.0943951;
 float zoom=uCamMode==1?2.5:1.;
 px=.72/(uResolution.y*zoom);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y/zoom+(uCamMode==1?vec2(.78,.49):vec2(.66667,.5));
 warm=vec3(1.,.64,.32); sky=vec3(.4,.66,1.);
 if(uLightMode==2)warm=vec3(1.6,.47,.13);
 if(uLightMode==3){warm=vec3(1.7,1.47,1.18);sky*=.56;}
 clockTime=t;
 t=mix(t,1.81,uOpen);
 float age=mod(t-1.63,3.);
 load=S(.99,2.96,age);
 bend=-.044+.266*mix(load,exp(-5.*age)*(cos(17.*age)+.29412*sin(17.*age)),1.-S(.78,1.16,age));
 vec3 c=flakes(forest(p),p,0);
 float dy=p.y-height(p.x);
 
 // Snow field
 float mass=t<1.63||t>2.36?load:1.;
 float release=t>2.36?0.:t;
 vec2 grad=vec2(0);
 float dust=0.;
 float field=-10.;
 bool breaking=release>1.54;
 if(mass>.004 && (breaking || (dy>-.21 && dy<.38 && p.x<1.27))){
 int first=breaking?0:max(0,int((p.x-.19)*21.73913));
 int end=breaking?24:min(24,int((p.x+.19)*21.73913)+1);
 for(int i=first;i<end;i++){
 float id=float(i);
 vec3 r=rnd(vec2(id,717));
 float x=.046*id;
 float dt=max(0.,release-1.55-.13*(1.-x)-.089*r.z);
 float fall=(3.8+2.3*r.x)*dt*dt;
 vec2 center=vec2(x+dt*(.06+.41*r.y),height(x)+(-.222+bend)*x*x*S(1.60,1.66,release)+.015+.011*mass+(.043+.036*mass)*r.x-fall);
 vec2 radii=vec2(.048+.061*r.y,.036+.089*r.z);
 vec2 q=(p-center)/radii;
 float d=mass-dot(q,q);
 float w=sat(.5+.5*(d-field)/.55);
 grad=mix(grad,-2.*q/radii,w);
 field=mix(field,d,w)+.55*w*(1.-w);
 if(dt>0.){
 vec2 plume=(p-center-vec2(-.09*dt,fall*.42))/(.06+.33*dt);
 dust+=max(0.,1.-dot(plume,plume))*.37*S(0.,.18,dt)*(1.-S(.24,.58,dt));
 }
 }
 }
 float opacity=S(.005,.15,mass);
 if(abs(dy)<.44 && (field<.39||opacity<1.)){
 if(p.x<1.043&&abs(dy)<.033){
 float grain=noise(vec2(p.x*87.,dy*612.))*.72+.28*noise(vec2(p.x*223.,dy*170.));
 float w=(.023-.017*p.x)*(.88+.24*grain);
 vec3 wood=vec3(.18,.071,.027)*(.18+grain*grain*1.7)*(.68+.38*dy/w);
 c=mix(c,wood,1.-S(w-px,w+px,abs(dy)));
 }
 for(int i=max(0,int((p.x-.49)/.071));i<15 && float(i)*.071<p.x+.20;i++){
 float id=float(i)+22.;
 vec3 r=rnd(vec2(id,32));
 float x=.01+.071*float(i)+.042*r.x;
 float a=(i%2==0?-1.:1.)*(.34+1.02*r.y)-bend*x*1.65;
 if(i==14)a=-bend*1.65;
 vec2 axis=vec2(cos(a),sin(a))*(.11+.16*r.z)*(1.-.27*x);
 c=shoot(c,p-vec2(x,height(x)),axis,id,.82+.24*r.x,.66+.42*r.z);
 }
 }
 if(field> -1.3||dust>0.){
 float slide=max(0.,release-1.68);
 vec2 g=(p+vec2(-slide*.18,min(bend+.5*S(1.62,1.69,release),.222)*p.x*p.x+4.4*slide*slide))*vec2(33,41);
 float n=noise(g)+.49*noise(g*2.6)+.32*noise(g*6.8)+.21*noise(g*16.);
 float grit=noise(g*23.);
 field+=.29*(n-1.);
 vec3 N=normalize(vec3(-grad+vec2(n-1.,grit-.5)*13.,19.*sqrt(max(.01,field))));
 vec3 sunDir=normalize(vec3(uLightMode==2?1.8:.51,.92,uLightMode==3?-.75:.12));
 float lit=sat(dot(N,sunDir)*.85+.15);
 vec3 snow=sky*(.19+.17*N.y+.42*N.z)+warm*(lit*1.45+.04)*(.61+.36*n);
 snow+=vec3(.052,.081,.14);
 snow*=.59+.25*n+.29*grit;
 snow+=warm*sq(1.-N.z)*S(.18,.55,N.x+.54*N.y)*.51;
 snow+=vec3(1.8)*S(.86,.99,grit)*(.2+lit);
 c*=1.-.66*S(-.93,.04,field)*opacity*(1.-S(1.65,1.95,release));
 c=mix(c,snow,S(-26.*px,26.*px,field)*opacity);
 c=mix(c,sky+warm*.53,sat(dust)*(.14+.53*noise(g*.6)+.19*grit));
 }
 // Foreshortened foreground side shoots break the overhang.
 if(abs(dy)<.29 && p.x<1.13 && field<1.55){
 for(int i=0;i<3;i++){
 float id=float(i);
 float x=i==0?.114:i==1?.376:.784;
 vec2 local=p-vec2(x,height(x));
 vec2 axis=i==0?vec2(.112,-.003):i==1?vec2(.086,-.102):vec2(.148,-.045);
 axis.y-=.28*bend*x;

 vec3 nearPine=shoot(c,local,axis,105.+id,.69+.06*id,1.24);
 float buried=S(-.09,.23,field)*opacity;
 float reveal=S(.006,.078,length(local))* (1.-S(.009,.086,local.y+.07*field));
 c=mix(c,nearPine,mix(1.,reveal,buried));
 }
 }
 c=flakes(c,p,5);
 c*=1.-.45*dot(p-.55,p-.55);
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=sqrt(c);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
