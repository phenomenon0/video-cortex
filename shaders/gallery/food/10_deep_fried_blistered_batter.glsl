#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Deep fried blistered batter | food/10
// Hoskins hash, Quilez distance blend & tetrahedral normal, Narkowicz filmic fit.
// See THIRD_PARTY_NOTICES.md and credit.md#shader-food-lib-10-deep-fried-blistered-batter
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float hash13(vec3 p){
 p=fract(p*.1031);
 p+=dot(p,p.yzx+33.33);
 return fract((p.x+p.y)*p.z);
}
float noise3(vec3 p){
 vec3 i=floor(p),u=fract(p); u=u*u*(3.-2.*u);
 vec3 s=vec3(1,0,0);
 vec4 a=mix(vec4(hash13(i),hash13(i+s.yxy),hash13(i+s.yyx),hash13(i+s.yxx)),
 vec4(hash13(i+s),hash13(i+s.xxy),hash13(i+s.xyx),hash13(i+1.)),u.x);
 return mix(mix(a.x,a.y,u.y),mix(a.z,a.w,u.y),u.z);
}
float sm(float a,float b,float k){return min(a,b)-.25*k*sq(max(1.-abs(a-b)/k,0.));}
// Irregular rounded loin. Semi-flattened cross section and a narrow trailing end.
float loin(vec3 p){
 float x=p.x;
 p.z-=.09*sin(3.2*x)-.04;
 p.y-=.020*(1.-smoothstep(0.,.18,p.y));
 p.y-=.247+.024*cos(5.*x)+.004*max(0.,-x);
 float taper=.49+.51*smoothstep(-1.18,.04,x)+.047*sin(x*10.)-.046*p.z;
 vec3 q=abs(p)-vec3(.76,.234*taper,.317*taper)+vec3(.0,.18,.18);
 q.x=abs(x+.012)-.712;
 return length(max(q,0.))+min(max(q.x,max(q.y,q.z)),0.)-.18;
}
float section(vec3 p){return .945*(p.x-.525)+.32*p.z-.07*(p.y-.28);}
float flake(vec3 p){
 float a=p.y+.045*p.z+.51*sq(p.z)-.12*p.x+.062*noise3(p*vec3(3.,5.,3.));
 return a+.033*noise3(p*10.)+.008*noise3(p*31.);
}
// Rounded steam pockets on the coating. Neighbouring cells compete
// by inflated radius; thin caps may rupture before the starch sets.
vec2 bubble(vec2 uv){
 vec2 id=floor(uv),f=fract(uv);
 float best=0.,pit=0.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
  vec2 k=vec2(i,j);
  vec2 o=.1+.8*vec2(hash13(vec3(k+id,9.)),hash13(vec3(k+id,2.)));
  float r=.16+.43*hash13(vec3(k+id,3.));
  vec2 d=(k+o-f)/r;
  float h=sat(1.-dot(d,d));
  float openCap=smoothstep(.62,.83,hash13(vec3(k+id,7.)));
  float hole=openCap*smoothstep(.68,1.,h);
  best=max(best,r*(h*(1.6-.6*h)-hole*.96));
  pit=max(pit,hole);
 }
 return vec2(best,pit);
}
vec3 skin(vec3 p){
 float w=noise3(p*5.+2.);
 vec3 u=p-vec3(0,.25,.09*sin(3.2*p.x)-.04);
 float arc=atan(u.y,u.z+1.e-7)*.37;
 vec2 uv=vec2(p.x,arc)+.025*vec2(noise3(p*17.),noise3(p*12.));
 vec2 bubbles=bubble(uv*7.8)*smoothstep(-.84,-.65,p.x)*(1.-smoothstep(2.55,3.1,abs(arc/.37)));
 vec3 q=p+vec3(w,noise3(p*6.),noise3(p*6.+13.))*.034;
 float f=noise3(q*11.);
 float g=noise3(q*24.+3.);
 float r=noise3(p*53.);
 float vent=smoothstep(.69,.83,g+.11*(r-.5));
 float h=.026+.042*w+.037*smoothstep(.32,.87,f)+.021*smoothstep(.36,.79,g)-.016*vent+.011*(r-.5)+.080*bubbles.x;
 vent=max(vent,bubbles.y);
 return vec3(h,vent,f);
}
float piece(vec3 p){
 float b=loin(p),c=section(p);
 float bound=max(b-.192,c-.046);
 if(bound>.02)return bound*.75;
 float outer=b-skin(p).x;
 if(c>-.08){
  float a=flake(p)*8.3;
  float split=abs(fract(a)-.5);
  float relief=.018*(noise3(p*29.)-.5)+.026*smoothstep(.39,.5,split)*smoothstep(.22,.66,noise3(p*7.+21.))+.036*(noise3(p*8.)-.5);
  c+=mix(relief,.033*(noise3(p*45.)-.5)+.025*(noise3(p*18.)-.5),smoothstep(-.018,.02,b));
 }
 return mix(-sm(-outer,-c,.005),bound*.75,smoothstep(-.028,.02,bound));
}
// Broken flecks on slate. All cells surround a center on the support plane.
float bits(vec3 p){
 if(p.y>.065)return p.y-.032;
 vec2 id=floor(p.xz*7.);
 float r=hash13(vec3(id,4.));
 vec2 center=(id+.5+.39*(vec2(hash13(vec3(id,7)),hash13(vec3(id,8)))-.5))/7.;
 float size=(.006+.028*r*r*r)*smoothstep(.12,.5,hash13(vec3(id,21.)));
 size*=1.-smoothstep(.16,.38,length((center-vec2(.55,.255))*vec2(.84,1.)));
 if(size<.006||section(vec3(center.x,0.,center.y))<.052)return .041;
 vec3 q=vec3(p.x-center.x,p.y-size*.27,p.z-center.y);
 return length(q*vec3(1.,1.72,1.23))-size*(.73+.50*noise3(p*86.));
}
float field(vec3 p){return min(piece(p),bits(p)*.65);}
vec2 pinholes(vec3 p){
 float arc=.36*atan(p.y-.25,p.z-.09*sin(p.x*3.2)+.0400001);
 vec2 uv=vec2(p.x,arc)+.006*vec2(noise3(p*71.),noise3(p*58.+1.));
 return bubble(uv*39.)*smoothstep(.23,.67,noise3(p*14.+2.));
}
float rough(vec3 p){
 float b=loin(p),c=section(p);
 float micro=noise3(p*105.)+.46*noise3(p*211.);
 float crust=.011*pinholes(p).x+.005*micro+.0019*noise3(p*385.)+.005*smoothstep(.36,.66,noise3(p*61.));
 float flakes=.003*noise3(vec3(p.z*45.,flake(p)*230.,p.x*45.))+.0025*micro;
 return field(p)-mix(crust,flakes,smoothstep(-.07,-.04,c)*(1.-smoothstep(-.02,.015,b)));
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float e=uCamMode==1?.00078:.00135;
 vec3 n=k.xyy*rough(p+e*k.xyy)+k.yyx*rough(p+e*k.yyx)+k.yxy*rough(p+e*k.yxy)+k.xxx*rough(p+e*k.xxx);
 return n*inversesqrt(max(dot(n,n),1.e-14));
}
float shadow(vec3 p,vec3 l){
 float t=.008,s=1.;
 for(int i=0;i<42;i++){
  float h=piece(p+t*l); if(t<.07&&p.y+t*l.y<.04)h=min(h,bits(p+t*l)*.65);
  s=min(s,5.*h/t);
  if(s<.002||t>2.)break;
  t+=max(.007,.55*h);
 }
 return smoothstep(0.,1.,s);
}
vec3 film(vec3 x){return clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.);}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/max(uResolution.y,1.);
 // Elliptical inspection path, with elevation in quadrature.
 float a=6.2831853*fract(uTime/3.);
 bool closeup=uCamMode==1;
 float az=.48+.18*sin(a-2.6),el=.46+.115*cos(a-2.6);
 vec3 v=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
 vec3 right=vec3(cos(az),0,-sin(az));
 vec3 target=closeup?vec3(.09,.445,.30):vec3(-.095,.212,.03);
 vec3 ro=target+v*3.7;
 vec3 rd=normalize((right*uv.x+cross(v,right)*uv.y)*(closeup?.64:1.63)-3.7*v);
 float floorT=-ro.y/min(-.001,rd.y),t=2.26,prev=t;
 bool hit=false;
 for(int i=0;i<240;i++){
  if(t>=min(5.,floorT))break;
  float h=field(ro+t*rd);
  if(h<.00015){
   hit=true;
   if(h<0.)for(int k=0;k<5;k++){
    float m=(prev+t)*.5;
    if(field(ro+m*rd)<0.)t=m;else prev=m;
   }
   break;
  }
  prev=t;t+=h*(h>.18?.86:.33);
 }
 vec3 p=ro+rd*(hit?t:floorT);
 vec3 n=hit?normalAt(p):vec3(0,1,0);
 vec3 l=normalize(vec3(-.54,.86,.24));
 if(uLightMode==2)l=normalize(vec3(-1,.22,.18));
 if(uLightMode==3)l=normalize(vec3(.1,.55,-1.));
 vec3 rim=normalize(vec3(.3,.65,-.84));
 float sh=shadow(p+n*.004,l), sr=shadow(p+n*.004,rim);
 float ao=1.;
 for(int i=0;i<5;i++){
  float h=.008*exp2(float(i));
  ao-=.144*(1.-sat(min(p.y+n.y*h,piece(p+n*h))/h));
 }
 vec3 col;
 if(hit){
  float b=loin(p),c=section(p);
  if(bits(p)<piece(p))c=-1.;
  vec3 s=skin(p);
  float grain=noise3(p*103.)+.52*noise3(p*210.)+.52*(noise3(p*345.)-.5);
  float brown=sat(.39+.44*uOpen+2.2*(s.x-.085)+.37*(noise3(p*6.+11.)-.5)+.31*(grain-.76));
  vec3 base=mix(vec3(.98,.63,.22),vec3(.67,.214,.021),smoothstep(.0,.55,brown));
  base=mix(base,vec3(.215,.044,.006),smoothstep(.5,1.,brown));
  float core=(1.-smoothstep(-.017,.005,b+.026*(noise3(p*24.)-.5)))*smoothstep(-.06,-.039,c);
  float seam=smoothstep(.39,.5,abs(fract(flake(p)*8.3)-.5))*smoothstep(.22,.66,noise3(p*7.+21.));
  float wall=(1.-smoothstep(.0,.023,c))*smoothstep(-.029,-.008,c)*(1.-smoothstep(-.023,.002,b-s.x));
  vec2 fine=pinholes(p);
  float pore=smoothstep(.6,.8,noise3(p*59.)+.14*(grain-.8));
  base=mix(base,vec3(.96,.62,.25)*(1.-.75*pore),wall);
  base=mix(base,vec3(.91,.845,.72)*(.95+.11*grain-.35*seam),core);
  base*=1.-(1.-core)*(.29*s.y+.17*pore+.49*fine.y);
  float diffuse=sat(.2+.8*dot(n,l))*sh;
  float edge=sat(dot(n,rim))*sr;
  vec3 light=vec3(.29,.265,.245)*(.82+.44*n.y)*ao+vec3(1.06,.95,.81)*diffuse+vec3(1.65,1.53,1.37)*edge;
  light+=vec3(.31,.32,.315)*sat(dot(n,normalize(vec3(1,.54,.62))))*ao;
  // Broad and narrow reflections on dry starch and oil film.
  float oil=sat(.24+.82*noise3(p*24.)-.33*pore);
  float spec=pow(sat(dot(n,normalize(l-rd))),82.)*sh+1.45*pow(sat(dot(n,normalize(rim-rd))),125.)*sr;
  spec+=.74*pow(sat(dot(n,normalize(vec3(.82,.42,.46)-rd))),145.)*ao;
  light+=vec3(.13,.075,.035)*(1.-ao)+vec3(.23,.24,.245)*core;
  col=(base*light+vec3(.68*spec)*oil)*ao;
 }else{
  float d=length(p.xz);
  float grain=.64+.32*noise3(p*9.)+.24*noise3(p*80.)+.14*noise3(p*202.);
  float fleck=smoothstep(-.003,.025,bits(p));
  float contact=smoothstep(-.035,.32,max(loin(p),section(p)));
  col=vec3(.061,.079,.092)*grain*(.26+.48*sh+.40*sr)*(.29+.71*contact)*(.4+.6*fleck)*ao/(1.+.46*d*d);
 }
 col=pow(film(col*.86)+.001,vec3(.4545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
