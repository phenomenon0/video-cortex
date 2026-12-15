#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float ga(float a){return exp(-a*a);}
float hash(vec2 p){
 vec3 a=fract(p.xyx*vec3(.1031,.1030,.0973));
 a+=dot(a,a.yzx+33.33);return fract((a.x+a.y)*a.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){return .52*n(p)+.27*n(p*2.15)+.14*n(p*4.6)+.07*n(p*10.);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
float phase,grip,pull;
vec2 center,top;
vec2 path(float s){
 if(s<0.){
 float t=s+1.;
 return vec2(mix(-1.85,top.x,t),mix(.68,top.y,t*t*(3.-2.*t))-.252*sq(sin(3.14159*t))+.069*sin(t*tau+phase)*sq(sin(3.14159*t)));
 }
 float a=s*(1.03+3.06*smoothstep(.24,1.,grip));
 float r=.491-.107*s+.012*s*sin(phase+.8);
 return top+vec2(r*sin(a),r*cos(a)-.491)+vec2(.39,-.035)*(1.-grip)*s;
}
float radius(float s){return .016+.348*pow(max(.0,.5-.5*s),1.24)*(1.+.07*pull);}
vec3 key;
vec3 light(vec3 c,vec3 N,float wet,float ao){
 float f=dot(key,N);
 vec3 h=normalize(key+vec3(0,0,1));
 float k=max(dot(h,N),0.);
 return ao*(c*(vec3(.14,.29,.35)*(.7+.3*N.y)+vec3(1.36,1.22,.98)*max(0.,.24+.76*f)+vec3(.23,.076,.032)*max(-N.y,0.))+
 wet*(vec3(.85,1.,1.)*(.22*pow(k,18.)+.83*pow(k,125.))+vec3(.19,.38,.46)*sq(1.-sat(N.z))));
}
vec3 normalH(float h,float px){return normalize(vec3(-dFdx(h),-dFdy(h),px));}
void main(){
 phase=tau*fract(uTime/3.);
 grip=smoothstep(.023,.89,.5-.5*cos(phase+.13));
 pull=smoothstep(.76,1.,.5-.5*cos(phase-.125));
 center=vec2(.51-.27*pull,-.324+.078*pull);
 top=center+vec2(-1.02,.36)*(1.-smoothstep(0.,.59,grip))+vec2(0,.491+.13*sin(3.14159*grip));
 float px=(uCamMode==1?.84:2.)/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=mix(vec2(-.48,.07),center+vec2(-.28,.27),grip);
 key=normalize(uLightMode==2?vec3(1,.26,.06):uLightMode==3?vec3(-.35,.78,-.58):vec3(-.54,.83,.54));
 // Project the tapered sweep onto the sensor.
 float best=10.,s=0.;vec2 prev=path(-1.);
 for(int i=1;i<=16;++i){
 float u=float(i)/8.-1.;
 vec2 b=path(u),v=b-prev,w=p-prev;
 float t=sat(dot(w,v)/dot(v,v));
 vec2 q=w-t*v;
 float d=dot(q,q);
 if(d<best){best=d;s=u+(t-1.)/8.;}
 prev=b;
 }
 if(best<sq(radius(s)+.17))for(int i=0;i<2;i++){
 vec2 b=path(s),a0=path(s-.006),a1=path(s+.006);
 vec2 vel=.5*(a1-a0);
 s=clamp(s+.006*clamp(dot(p-b,vel)/max(.000025,dot(vel,vel)-dot(p-b,(a0-b)+(a1-b))),-9.,9.),-1.,1.);
 }
 vec2 tangent=normalize(path(s+.003)-path(s-.003));
 vec2 delta=p-path(s);
 best=dot(delta,delta);
 float R=radius(s),side=dot(delta,vec2(tangent.y,-tangent.x));
 float dist=sqrt(best)-R;
 vec2 q=rot(.34-.21*pull)*(p-center);
 q.y*=1.09;
 vec2 fan=q+vec2(0,.47);
 float a=atan(fan.x,fan.y+1e-7),r=length(fan);
 float ridge=cos(46.*a+.32*sin(9.*a)+.5*n(fan*15.));
 float shell=length(q*vec2(1.+.52*max(0.,-q.y),1.))-.407-.009*ridge-.006*n(q*30.)+.013*sin(6.*a);
 float grain=hash(gl_FragCoord.xy)-.5;
 // Receding bed and water
 float z=1./max(.22,.36-p.y);
 vec2 uv=vec2(p.x*z,z);
 float focus=ga((p.y+.688)*6.);
 
 vec3 col=mix(vec3(.003,.018,.029),vec3(.022,.18,.205),sat(.46+.45*p.y+.34*p.x+.32*(fb(p*3.)-.5)));
 col*=.38+.72*fb(p*vec2(6,3));
 float reef=fb(p*3.6+9.)+.26*n(p*9.)-.38*p.y-.09*p.x;
 col*=1.-.8*smoothstep(.4,.78,reef);
 col+=vec3(.015,.045,.042)*smoothstep(.56,.85,fb(vec2(p.x-.45*p.y,p.y*.2)*4.));
 if(p.y<.05){
 float bed=fb(uv*5.),grit=n(uv*145.);
 vec3 sand=mix(vec3(.016,.041,.048),vec3(.43,.3,.17),sq(bed));
 sand*=.43+focus*(.31+grit*grit*1.75+grain*.52)+.24*n(uv*21.);
 sand*=1.-.91*ga((p.x-center.x-.05)/.49)*ga((p.y+.696)/.105);
 sand*=1.-.68*ga(max(0.,shell)*11.);
 // Defocused limestone chips
 for(int i=0;i<3;i++){
 float layer=float(i);
 vec2 grid=uv*(9.+layer*15.)+layer*11.;
 vec2 cell=floor(grid);
 float seed=hash(cell);
 vec2 local=fract(grid)-.5+.28*(vec2(hash(cell+1.),hash(cell-2.))-.5);
 vec2 ell=rot(seed*21.)*local;
 ell.y*=1.3+.45*seed;
 float rad=.079+.22*sq(seed);
 float blur=.031+.24*(1.-focus);
 float d=length(ell);
 vec3 rock=mix(vec3(.048,.043,.031),vec3(.59,.47,.32),hash(cell+3.));
 sand*=1.-.54*focus*(1.-smoothstep(rad*.5,rad+blur+.09,length(ell-vec2(.03,-.06))));
 sand=mix(sand,rock*(.16+.83*sat(.51+dot(local,vec2(-.6,1.))/rad))*(.71+.35*grit),(.07+.83*focus)*(1.-smoothstep(rad-blur,rad+blur,d)));
 }
 sand*=1.-.89*ga((p.x-center.x-.04)/.44)*ga((p.y+.69)/.1);
 col=mix(col,sand,1.-smoothstep(-.6,-.05,p.y+.18*(bed-.5)));
 }
 // Backscatter from plankton and a short sediment wake
 vec2 drift=vec2(sin(phase),cos(phase));
 vec2 motes=p*14.+drift*.39;
 vec2 site=floor(motes);
 float m=hash(site);
 vec2 off=fract(motes)-.5+.65*(vec2(hash(site+2.),hash(site-1.))-.5);
 float dust=ga(length(off)/(.018+.09*sq(m)));
 col+=vec3(.42,.78,.79)*dust*(.022+.23*hash(site+4.))*(1.-.94*m);
 float wake=ga(length((p-vec2(.52,-.67+.075*pull))*vec2(3.1,7.)))*pull;
 col+=vec3(.16,.123,.071)*wake*sq(fb(p*14.-1.8*pull));
 // Scalloped calcareous valve
 if(shell<px*3.){
 float fine=n(q*330.);
 float bands=r*210.+2.*n(q*7.)+.66*ridge;
 float h=sqrt(max(.00001,.423*.423-sq(shell+.405+.009*ridge)))*.76+.009*ridge+.0013*sin(bands)+.0011*ga(sin(bands*.29)*3.)+.0009*fine;
 vec3 N=normalH(h,px);
 N=normalize(N+.56*vec3(q*2.5,sqrt(max(0.,1.-6.*dot(q,q)))));
 float rust=fb(q*12.)+.14*sin(r*47.+fb(q*22.)*5.)+.15*cos(a*11.);
 vec3 calcium=mix(vec3(.67,.46,.27),vec3(.29,.084,.032),smoothstep(.48,.88,rust));
 calcium*=.73+.12*ridge+.14*fine+.045*sin(2.*bands);
 vec3 valve=light(calcium,N,.16,.15+.85*smoothstep(-.01,.18,dist))*(.44+.56*smoothstep(-.4,-.16,q.y));
 col=mix(col,valve,1.-smoothstep(-px,px,shell));
 }
 if(dist<.32*R+px*3.){
 float y=side/R;
 float angle=asin(clamp(y/1.085,-.999,.999));
 float roll=.65+.41*sin(6.*s-phase)+.54*smoothstep(-.25,.38,s)-.38*uOpen;
 float v=angle-roll;
 vec2 skin=vec2(s*2.,angle*R);
 float cells=fb(skin*17.), fleck=n(skin*226.), pigment=fb(skin*54.);
 float wart=smoothstep(.63,.85,n(skin*82.)+.27*(cells-.5));
 float bumps=.0022*wart+.009*cells+.0016*pigment+.00085*fleck;
 float body=bumps;
 float pale=smoothstep(-.66,-.22,v+.24*(cells-.5));
 vec3 flesh=mix(vec3(.115,.018,.015),vec3(.56,.112,.042),smoothstep(.26,.7,cells+.43*(pigment-.5)));
 flesh=mix(flesh,vec3(.94,.58,.35),smoothstep(.63,.79,pigment*.42+cells*.58));
 flesh=mix(flesh,vec3(.82,.39,.255)*(.68+.51*cells),pale)*(.72+.49*fleck);
 flesh*=1.+.48*wart-.36*smoothstep(.62,.83,fleck);
 float bulge=0.; float cup=0.,lip=0.,dark=0.,shadow=1.;
 for(int j=0;j<2;j++){
 float row=float(j);
 float track=-14.*log(1.08-s)+row*.45;
 float id=floor(track+.5),rnd=hash(vec2(id,row));
 vec2 st=vec2(track-id+.118*(rnd-.5),(v+(row-.5)*.78+.18*(rnd-.5))*1.17);
 st.y+=.19*(rnd-.5)*st.x+.047*(cells-.5);
 float d=length(st)*2.39*(.86+.31*rnd)+.068*(pigment-.5);
 float rays=sin(23.*atan(st.y,st.x+1e-7)+1.7*cells)*ga((d-.55)*6.)*smoothstep(.06,.24,R);
 float edge=ga((d-.8)*8.);
 float disk=1.-smoothstep(.72,1.19,d);
 bulge=max(bulge,disk*smoothstep(.79,.99,y));cup+=disk;lip+=edge;dark+=ga(d*(2.7+1.7*rnd))-.074*rays+.18*ga((d-.62)*14.);
 body+=R*(.145*disk+.073*edge-.12*ga(d*3.6)+.003*rays);
 shadow*=1.-.38*ga((d-1.13)*4.);
 }
 flesh=mix(flesh,vec3(.98,.68,.48)*(.54+.39*lip-.66*dark+.16*fleck),sat(cup));
 body+=sqrt(max(.00001,sq(R*(1.+.078*bulge))-best));
 vec3 N=normalH(body,px);
 float pool=fb(skin*5.+drift*.25);
 vec3 arm=light(flesh,N,.32+.23*wart,shadow)*(.58+.91*pool)*(.65+.35*smoothstep(-.04,.09,shell));
 col=mix(col,arm,1.-smoothstep(-px,px,dist+(cells-.5)*.014-.078*bulge*R));
 }
 col*=1.-.43*dot(p*.77,p*.77);
 col=film(max(col,vec3(.0018)))+.012*grain;
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
