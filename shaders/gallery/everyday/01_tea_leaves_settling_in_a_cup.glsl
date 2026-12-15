#version 300 es
// 950 · Tea leaves settling in a cup | analytic overhead projection
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.283185307;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
vec2 rnd(vec2 p){
 uvec2 v=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 v=(v^v.yx>>16u)*2246822519u;
 v=(v^v.yx>>13u)*3266489917u;
 return vec2(v^(v>>16u))/4294967296.;
}
float n(vec2 p){
 vec2 f=fract(p),i=floor(p); f=f*f*(3.-2.*f);
 return mix(mix(rnd(i).x,rnd(i+vec2(1,0)).x,f.x),mix(rnd(i+vec2(0,1)).x,rnd(i+1.).x,f.x),f.y);
}
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
float px,ph,spread;
vec2 L;
vec3 leaves(vec2 p,vec3 col){
 float r=length(p);
 // Bound all possible orbits before evaluating the individual eddies.
 float fMax=smoothstep(0.,1.,spread+.855*spread*(1.-spread));
 if(r>.371+.704*fMax)return col;
 float flow=ph+sin(ph-.63);
 for(int j=0;j<12;j++){
  float id=float(j);
  vec2 h=rnd(vec2(j,73));
  float f=smoothstep(.0,1.,spread+1.78*(h.y-.52)*spread*(1.-spread));
  float radius=mix(.058,.23+.43*h.x,f);
  float width=.118+.061*f;
  if(abs(r-radius)>width*1.6+.105)continue;
  float a=id*2.4+flow+.93*h.y*sin(flow)+h.x*.5;
  mat2 turn=rot(a);
  vec2 q=transpose(turn)*p-vec2(radius,0);
  // The group lives in a rotating rectangle. Include the shadow footprint.
  if(any(greaterThan(abs(q),width*vec2(.87,1.31)+.136)))continue;
  vec2 localL=transpose(turn)*L;
  for(int i=0;i<9;i++){
   vec2 seed=vec2(i+23,j+7),b=rnd(seed),e=rnd(seed+50.);
   vec2 d=q-width*(2.*b-1.)*vec2(.87,1.31);
   float size=.006+.062*e.x*e.x;
   if(dot(d,d)>sq(size*1.4+.04))continue;
   float lift=f*e.y;
   float blur=.0015+.006*lift;
   vec2 offset=localL*(.004+.027*lift);
   mat2 roll=rot(T*e.y+sin(flow+b.x*T)*(.7+f));
   vec2 v=roll*(d+offset);
   float w=size*(.085+.39*b.y);
   col*=1.-(.69-.37*lift)*exp(-sq(v.x/(size+blur))-sq(v.y/(w+blur*2.)));
   v=roll*d;
   float x=v.x/size;
   if(abs(x)>1.2)continue;
   float y=v.y/w+.55*x*x-.23*sin(5.*x+b.y*T);
   if(abs(y)>1.8+px/w)continue;
   float tex=.63*n(v*165.+seed)+.37*n(v*525.+seed);
   float edge=(abs(y)+x*x*(.92+.32*e.x)+.67*(tex-.5)-.93)*w;
   float aa=px+.002*lift;
   float mask=(1.-smoothstep(-aa,aa,edge))*clamp(6.-5.*abs(x),0.,1.);
   vec3 leaf=mix(vec3(.014,.004,.001),vec3(.185,.085,.009),b.x*b.x);
   leaf*=.27+tex*(.8+.66*y)+.42*sin(x*8.+b.x*4.);
   float rib=bell(6.*sin(x*12.+abs(y)*2.1));
   leaf+=vec3(.092,.048,.007)*(rib+.65*tex)*max(0.,.4-y)*b.x;
   leaf+=vec3(.108,.057,.009)*bell(y*8.)+vec3(.08,.03,.004)*bell(edge/.0016);
   col=mix(col,max(leaf,vec3(.004,.002,.001)),mask);
  }
 }
 return col;
}
// Air beads pinned in the concave meniscus
vec3 beads(vec3 c,float a,float r,vec2 p){
 if(r<.84)return c;
 for(int i=0;i<3;i++){
  float count=89.+float(i)*68.;
  float u=count*(a/T+.5)+float(i)*.33;
  vec2 b=rnd(vec2(floor(u),i+83));
  float rad=(.004+.022*b.x*b.x)/(1.+float(i));
  if(b.y>.47+.28*sin(a*5.)-.13*float(i))continue;
  vec2 d=vec2((fract(u)-.5)*5.68/count,r-.909+rad+.019*float(i)*b.y)/rad;
  float z=length(d);
  if(z>1.24)continue;
  vec2 l=vec2(dot(vec2(p.y,-p.x),L),dot(p,L));
  vec3 body=c*(.36+.44*bell(z*2.)+.3*dot(d,l))+
   vec3(1.,.59,.24)*bell((z-.76)*8.)*max(0.,-dot(d,l))*2.;
  body+=vec3(2.5,2.2,2.)*bell(length(d-.52*l)*4.);
  c=mix(c,body,1.-smoothstep(.96-px/rad,1.+px/rad,z));
 }
 return c;
}
vec3 tea(vec2 p){
 float r=length(p);
 float a=atan(p.y,p.x+1e-6);
 float t=ph;
 float wave=smoothstep(.0,.22,r)*sin(r*36.-3.*t+2.*a)+.46*smoothstep(.0,.22,r)*sin(49.*r-4.*t-3.*a)+.19*smoothstep(.0,.22,r)*sin(91.*r-6.*t+a);
 vec2 slope=rot(.45*wave)*p*(.014*wave*(.23+spread)+.18*exp(95.*(r-.92)));
 vec2 q=p+slope*.18;
 float sun=dot(p,L);
 float light=smoothstep(-.08,.12,.86-length(q+.38*L));
 float caust=bell((length(q+.17*L)-.88+.007*wave)/.054);
 vec3 col=vec3(.127,.023,.003)+vec3(.95,.302,.032)*light;
 col*=.83+.16*n(q*5.)+.045*n(q*131.);
 col+=vec3(1.55,.68,.094)*caust*smoothstep(.1,.7,-sun);
 col*=1.-.69*smoothstep(.52,.91,r);
 float shade=n(q*2.7+1.)+.35*n(q*9.)+.5*(1.-smoothstep(.03,.51,r));
 col*=.57+.54*smoothstep(.32,.84,shade);
 col+=vec3(.89,.33,.04)*bell((r-.78+.012*wave)/.048)*smoothstep(.25,1.,-sun);
 // Fines suspended just above the coarser tea.
 float scale=.27+.64*spread;
 if(r<scale){
  vec2 cell=rot(-ph-sin(ph-.63)-.62*spread*r/scale)*q*(17./scale);
  vec2 b=rnd(floor(cell));
  vec2 delta=(fract(cell)-.21-.58*b)*scale/17.;
  float fleck=.00065+.0028*b.x*b.y;
  float sigma=max(fleck,px*.64);
  col*=1.-.67*sq(fleck/sigma)*exp(-dot(delta,delta)/(sigma*sigma))*(1.-smoothstep(.67,1.,r/scale));
 }
 col=leaves(q,col);
 col+=vec3(.023,.005,.001);
 vec2 uv=rot(-.48)*(p+4.*slope);
 float window=(1.-smoothstep(.29,.34,abs(uv.x+.17)))*(1.-smoothstep(.21,.26,abs(uv.y-.79)));
 window*=smoothstep(.009,.032,abs(uv.x+.18))*smoothstep(.008,.02,abs(uv.y-.73));
 col+=vec3(.41,.54,.72)*(.33+.7*smoothstep(.1,.86,n(uv*7.)+.28*n(uv*18.)))*window*(1.-uOpen);
 col+=vec3(1.,.74,.39)*bell((r-.904)/.004)*(.06+1.6*bell((sun+.74)*8.));
 col+=vec3(.15,.19,.25)*bell((uv.y-.74)*4.)*bell((uv.x+.2)*2.)*(1.-uOpen);
 return beads(col,a,r,p);
}
vec3 scene(vec2 p){
 float r=length(p),sun=dot(p,L);
 vec2 surface=p+vec2(0.,.046);
 float inner=length(surface);
 if(inner<.915)return tea(surface);
 vec3 c=vec3(0.);
 if(r>1.043-px){
 vec2 wood=rot(.38)*p;
 wood+=.008*n(wood*6.);
 float grain=n(wood*vec2(12,135)+n(wood*5.)*2.);
 float weave=sin(wood.x*601.)*sin(wood.y*590.);
 grain+=.42*weave+.58*(n(wood*312.)-.5);
 c=vec3(.041,.083,.087)*(.52+grain*.53+.4*n(wood*vec2(3,35)));
 c*=.55+.59*smoothstep(.35,.76,n(p*2.9)+.21*n(p*13.));
 c*=.21+.79*smoothstep(1.,1.23,length(p+.36*L));
 c*=.5+.5*smoothstep(1.01,1.19,r);
 vec2 handle=rot(.23)*p-vec2(1.13,0);
 float h=length(handle*vec2(1.,1.25))-.239;
 if(abs(h)<.069){
  float z=h/.069;
  c=vec3(.78,.83,.76)*(.26+.6*sqrt(max(0.,1.-z*z))+.44*z*dot(normalize(handle),L));
  float hl=dot(normalize(handle),L);
  c+=vec3(.93,.99,1.)*bell((z-.64*hl)*9.)*sq(hl);
  c*=.23+.77*smoothstep(1.,1.29,r);
  c*=.79+.24*hl;
 }
 }
 if(r<1.045+px){
  vec3 outside=c;
  float z=clamp((r-1.016)/.029,-1.,1.);
  float light=.53+.42*sun*z+.52*sqrt(1.-z*z);
  light*=.91+.1*n(p*98.)+.035*n(p*357.);
  c=vec3(.84,.89,.8)*light*(.35+.65*smoothstep(.0,.083,inner-.915));
  c+=vec3(.92,.98,1.)*bell((z-.72*sun)*7.);
  c+=vec3(.52,.37,.17)*exp(-85.*(inner-.915))*smoothstep(-.8,.6,-sun);
  vec3 gold=vec3(1.,.49,.095)*(.12+2.2*sq(sun)*n(p*81.)+bell((sun-.4)*15.));
  c=mix(c,gold,1.-smoothstep(.004-px,.004+px,abs(r-1.028)));
  c*=.75+.31*smoothstep(-.7,.5,-sun);
  c+=vec3(.53,.62,.7)*bell((r-1.006)*250.)*bell((sun-.83)*7.);
  c=mix(c,outside,smoothstep(1.045-px,1.045+px,r));
 }
 return c;
}
void main(){
 float zoom=uCamMode==1?.438:1.065;
 px=2.*zoom/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
 p.y*=1.064;
 p+=uCamMode==1?vec2(.02,0):vec2(.124,.025);
 ph=T*fract(uTime/3.);
 spread=1.-smoothstep(.04,.68,ph/T)+smoothstep(.71,1.,ph/T);
 L=normalize(uLightMode==2?vec2(.95,.1):uLightMode==3?vec2(.1,1.):vec2(-.72,.78));
 vec3 c=scene(p);
 c*=uLightMode==2?.57:uLightMode==3?1.29:.86;
 c=film(max(c,vec3(.005))*(1.-.157*dot(p,p)));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
