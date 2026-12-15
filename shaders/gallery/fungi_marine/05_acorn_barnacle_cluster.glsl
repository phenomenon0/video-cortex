#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Acorn barnacle cluster | Semibalanus on a submerged basalt shelf
// Original study and notices: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi_marine-lib-05-acorn-barnacle-cluster
// David Hoskins hash without sine; Krzysztof Narkowicz filmic fit.
// Original quadratic smoothing and tetrahedral normal references: Inigo Quilez.
// Settlements in shelf coordinates: xy, available radius, height/radius.
const int count=49;
const vec4 sites[count]=vec4[](
vec4(-0.3200,0.0400,0.7600,1.1000),
vec4(0.9100,0.3800,0.5100,0.9400),
vec4(-1.5100,0.5300,0.5100,1.2200),
vec4(0.4300,-0.9400,0.4470,0.8700),
vec4(-0.8600,-1.0000,0.3870,0.7400),
vec4(0.0670,2.0450,0.2810,1.1400),
vec4(1.6200,-0.5200,0.4900,1.1000),
vec4(-1.1991,1.4370,0.4443,0.6904),
vec4(-2.6965,-0.6255,0.3159,0.9762),
vec4(2.5067,-0.1399,0.2738,1.2029),
vec4(0.3048,-2.0008,0.5683,0.8428),
vec4(-0.9572,2.2088,0.3236,0.6171),
vec4(-1.0842,-2.2948,0.5658,0.6251),
vec4(1.9495,0.1997,0.2985,1.2019),
vec4(-2.5682,2.3002,0.5130,1.2224),
vec4(0.8975,-0.5201,0.1795,1.0746),
vec4(-1.9186,-1.1057,0.4050,0.8967),
vec4(-0.3132,2.5239,0.3070,0.8423),
vec4(2.2426,-0.9248,0.2501,1.0158),
vec4(-2.7810,-1.2775,0.3382,0.9512),
vec4(1.4363,-1.5593,0.4167,1.1205),
vec4(-2.6929,-0.1528,0.1553,1.3350),
vec4(-2.7009,0.1976,0.1932,1.0840),
vec4(-2.6589,1.2465,0.3422,0.8540),
vec4(1.0314,-1.0232,0.1585,0.7659),
vec4(-1.1753,-0.3462,0.1766,0.9920),
vec4(1.7281,2.0575,0.3747,1.0602),
vec4(-1.8888,1.1428,0.2083,0.8448),
vec4(1.4710,1.3519,0.3297,0.7871),
vec4(-2.1522,-0.0393,0.3447,0.8861),
vec4(2.2114,0.8309,0.3810,0.7831),
vec4(-1.6346,1.9851,0.2532,0.8073),
vec4(1.5780,-2.5320,0.4232,1.2803),
vec4(2.7277,-2.6577,0.2632,0.9886),
vec4(0.5237,1.6800,0.1610,1.1840),
vec4(1.5046,0.8301,0.1912,1.0051),
vec4(-2.3418,0.6724,0.3105,0.8894),
vec4(-1.5186,-0.2229,0.1863,1.0663),
vec4(0.2529,0.7151,0.1241,1.1557),
vec4(2.2954,-1.6562,0.2481,1.0346),
vec4(1.9311,-1.2758,0.1520,0.6166),
vec4(1.0396,1.5538,0.1452,1.1537),
vec4(2.5458,-1.3761,0.1264,0.7929),
vec4(-0.6590,1.6726,0.1435,1.2819),
vec4(-1.5846,-0.6497,0.1587,1.2700),
vec4(2.7508,-0.5873,0.2335,1.3335),
vec4(2.7639,-1.6105,0.1918,1.0709),
vec4(2.6143,1.3256,0.2545,1.3206),
vec4(-2.1689,1.7211,0.1885,1.3333));
float hash(vec2 p){
 vec3 a=fract(p.xyx*.1031);a+=dot(a,a.yzx+33.33);
 return fract((a.x+a.y)*a.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.7,1.2,-1.2,1.7);
 return .52*n(p)+.27*n(m*p)+.14*n(m*m*p)+.07*n(m*m*m*p);
}
float sat(float x){return clamp(x,0.,1.);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float phase,px,tilt;
float shelf(vec2 p){
 vec2 q=rot(.38)*p*vec2(1.6,1.83);
 return .18*(fb(q)-.5)-.053*abs(n(q*2.7)-.46)+.018*n(q*10.)+.03*p.y;
}
float yaw(int i){return 2.7*sin(float(i)*43.5+.19);}
float beat(int i){return phase+float(i)*2.41-1.1;}
float feed(int i){
 float b=beat(i);
 return mix(smoothstep(-.86,.72,sin(b)),1.,sat(uOpen));
}
// The mantle seals the aperture below the two pairs of opercular plates.
vec4 relief(vec2 p,int i){
 vec4 s=sites[i];float id=float(i);
 vec2 q=rot(yaw(i))*(p-s.xy)/s.z;
 float r=length(q),a=atan(q.y,q.x+1.e-7);
 float f=fb(q*10.+id);
 float t=a+.094*sin(3.*a+id)+.053*sin(2.*a+id)+.035*(f-.5);
 float sector=fract(t*.95492966+.5);
 float seam=smoothstep(.405,.499,abs(sector-.5));
 float rib=n(vec2(cos(t),sin(t))*5.+id);
 float flute=n(vec2(cos(t),sin(t))*13.+id);
 float edge=.93+.034*sin(3.*a+id)+.025*sin(5.*a-id)+.078*(rib-.5)-.021*seam;
 float diamond=abs(q.x)*1.17+abs(q.y)*.91;
 float hole=mix(r,diamond,.48)+.018*(f-.5);
 float rim=.486-.046*cos(2.*a)+.018*sin(3.*a+id);
 float lip=1.+.097*cos(2.*a+3.)+.052*sin(5.*t+id)+.05*(f-.5)-.059*seam;
 float wall=(edge-r)/max(.24,edge-.57+.082*cos(2.*a));
 wall=wall*(.82+.18*sat(wall));
 float h=min(lip,wall+.056*(rib-.5)+.051*(flute-.5)-.067*seam+.041*(f-.5));
 h=min(h,2.25*(.993-r));
 h=min(h,.39+4.6*(hole-rim+.091));
 float gap=abs(q.x)-(.012+.146*smoothstep(.0,.38,feed(i)))*max(.2,1.-1.4*abs(q.y));
 float joint=abs(q.y-.077+abs(q.x)*.42+.013*(f-.5));
 float lid=.88-.39*abs(q.x)-.26*abs(q.y)-.08*feed(i)-.047*(1.-smoothstep(.0,.036,joint));
 lid=min(lid,.41+8.*gap);
 lid=min(lid,.83-3.8*(hole-rim+.105));
 float inner=min(max(.36,lid),.64-5.*(hole-rim));
 float top=max(h,inner);
 return vec4(min(1.22,top)*s.w,inner>=h?2.:1.,seam,.52*rib+.48*flute);
}
// Follow the local stone height at the cement margin.
float shellZ(vec2 p,int i,float base){
 vec4 s=sites[i];
 float h=relief(p,i).x;
 if(h<.29)base=mix(shelf(p),base,smoothstep(.0,.29,h));
 return base+s.z*h;
}
vec2 screen(vec3 p){return vec2(p.x,p.y+tilt*p.z);}
float line(vec2 p,vec2 a,vec2 b,out float u){
 vec2 d=b-a;u=sat(dot(p-a,d)/max(dot(d,d),1.e-9));return length(p-a-u*d);
}
// Project articulated chitin filaments against the solid depth buffer.
vec3 net(vec3 col,vec2 uv,float depth,int i){
 vec4 s=sites[i];float e=smoothstep(.38,1.,feed(i)),b=beat(i);
 float z=shelf(s.xy)+s.z*s.w*.30;
 vec2 v=(uv-screen(vec3(s.xy,z)))/s.z;
 if(abs(v.x)>1.38||v.y<-.55||v.y>2.62||e<.001)return col;
 float aa=px/s.z;
 for(int j=0;j<10;j++){
  float k=(float(j)-4.5)/4.5;
  float alpha=0.,age=0.,brush=0.;
  vec2 prev=rot(-yaw(i))*vec2(.073*k,.0);float prevZ=0.;
  for(int l=1;l<=32;l++){
   float t=float(l)/32.,w=t*e;
   float bend=(.21+.36*cos(b)+.09*sin(phase))*w*w*w+.16*w*w;
   vec2 offset=rot(-yaw(i))*vec2(k*(.073+.62*w*w*w*w),bend+.04*sin(k*9.)*w*w);
   float dz=1.96*w-(.36+.18*k*k)*w*w*w*w;
   vec2 pt=offset+vec2(0,tilt*dz);
   float u,d=line(v,prev,pt,u);
   float a=(float(l)-1.+u)/32.;
   float width=.0086-.0054*w;
   float mask=sat(.5+(width-d)/aa)*min(1.,2.*width/aa);
   if(mask>alpha&&z+s.z*mix(prevZ,dz,u)>depth){alpha=mask;age=a*e;}
   if(w>.39&&z+s.z*dz>depth){
    vec2 tangent=normalize(pt-prev+1.e-8);
    for(int side=-1;side<=1;side+=2){
     vec2 tip=pt+(.079*tangent+.042*float(side)*vec2(-tangent.y,tangent.x))*smoothstep(.39,.69,w)*(.71+.28*sin(float(l)*19.61+k*13.));
     float g=line(v,pt,tip,u);
     brush=max(brush,sat(.5+(.0015-g)/aa)*min(1.,.003/aa)*(1.-u));
    }
   }
   prev=pt;prevZ=dz;
  }
  col=mix(col,vec3(.95,.68,.36),brush*.48);
  col=mix(col,mix(vec3(.04,.014,.008),vec3(.84,.47,.21),age*age)*(.76+.24*cos(97.*age+k*6.)),alpha*.87);
 }
 return col;
}
void main(){
 phase=6.2831853*fract(uTime/3.);
 bool macro=uCamMode==1;
 tilt=macro?.83:.96;
 px=(macro?2.38:4.62)/uResolution.x;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 uv.y*=sqrt(1.+tilt*tilt);
 uv+=macro?vec2(-.32,.91):vec2(-.08,.37);
 vec3 ray=vec3(0,-tilt,1.);
 float best=-.55;
 int hit=-1;
 // Resolve nearest surface on the irregular ledge, then each bounded animal.
 for(int j=0;j<72;j++){
  float z=.48-.014*float(j);
  if(z<shelf(uv+ray.xy*z)){
   best=z;
   for(int k=0;k<6;k++){float m=best+.014*exp2(-float(k+1));if(m<shelf(uv+ray.xy*m))best=m;}
   break;
  }
 }
 for(int i=0;i<count;i++){
  vec4 s=sites[i];
  if(abs(uv.x-s.x)>s.z*1.06)continue;
  float base=shelf(s.xy);
  float start=min(base+1.23*s.z*s.w,(uv.y-s.y+s.z*1.06)/tilt);
  float end=max(best,(uv.y-s.y-s.z*1.06)/tilt);
  if(start<=end)continue;
  float stepZ=s.z*(macro?.003:.006);
  for(int j=0;j<736;j++){
   float z=start-stepZ*float(j);
   if(z<end)break;
   vec2 q=uv+ray.xy*z;
   if(z<shellZ(q,i,base)&&length(q-s.xy)<s.z*1.055){
    for(int k=0;k<7;k++){
     float m=z+stepZ*exp2(-float(k+1));
     if(m<shellZ(uv+ray.xy*m,i,base))z=m;
    }
    best=z;hit=i;break;
   }
  }
 }
 vec2 p=uv+ray.xy*best;

 float grain=fb(p*91.),mottle=fb(p*9.);
 vec3 albedo,N;
 float ao=1.,gloss=.24;
 vec2 dx=vec2(.003,0),dy=dx.yx;
 if(hit>=0){
  vec4 s=sites[hit],a=relief(p,hit);
  dx.x=min(.004,.009*s.z);dy=dx.yx;
  vec2 slope=vec2(relief(p-dx,hit).x-relief(p+dx,hit).x,relief(p-dy,hit).x-relief(p+dy,hit).x)*s.z;
  N=normalize(vec3(slope,2.*dx.x));
  float h=a.x/s.w;
  float stain=smoothstep(.43,.97,.34*mottle+.18*hash(s.xy)+.38*(1.-h)+.31*(1.-a.w)+.13*grain);
  albedo=mix(vec3(.69,.595,.48),vec3(.135,.051,.032),stain);
  vec2 q=rot(yaw(hit))*(p-s.xy)/s.z;
  float co=atan(q.y,q.x+1.e-7);
  float lamina=fb(vec2(10.*cos(co)+3.*sin(co),h*41.+2.*a.w+grain+2.*mottle));
  float riblet=fb(normalize(q+1.e-7)*32.+h*2.1+grain*.38);
  N=normalize(N+vec3(normalize(p-s.xy+1.e-7).yx*vec2(-1,1)*(riblet-.5)*1.1,(lamina-.5)*.8));
  albedo*= (.31+.69*grain+.41*lamina+.39*(riblet-.32))*(1.-.55*a.z);
  albedo*=mix(.26,1.,smoothstep(-.03,.31,h));
  albedo*=.47+.53*smoothstep(.41,.59,length(q));
  ao=.25+.75*smoothstep(0.,.66,h);
  if(a.y>1.5){
   albedo=mix(vec3(.047,.018,.009),vec3(.52,.35,.21),smoothstep(.48,.82,h)*mottle*1.46);
   albedo*=.64+.63*grain;
   ao=.14+.43*smoothstep(.43,.86,h);
  }
 }else{
  N=normalize(vec3(shelf(p-dx)-shelf(p+dx),shelf(p-dy)-shelf(p+dy),.006));
  albedo=mix(vec3(.018,.027,.032),vec3(.084,.069,.016),smoothstep(.48,.8,fb(p*2.)+.28*(mottle-.4)));
  albedo*=.12+1.42*grain;
  gloss=.158;
 }
 N=normalize(N+vec3(n(p*147.)-.5,n(p*151.+7.)-.5,0)*.55);
 vec3 L=normalize(uLightMode==2?vec3(-1,-.2,.24):uLightMode==3?vec3(.15,1,.48):vec3(-.82,-.27,1));
 float sh=1.;
 for(int i=0;i<count;i++){
  if(i==hit)continue;
  vec4 s=sites[i];vec2 d=s.xy-p;
  float r=length(d)/s.z;
  if(r>5.)continue;
  float z=shelf(s.xy)-best;
  ao*=1.-.62*exp(-max(0.,r-.79)*3.)*sat(1.+z/s.z);
  float t=clamp(dot(d,L.xy)/dot(L.xy,L.xy),0.,s.z*3.);
  t=min(t,s.z*.65);
  float edge=length(d-L.xy*t)/s.z;
  float clear=(t*L.z-z)/s.z-s.w*sat((.99-edge)*2.);
  sh=min(sh,smoothstep(-.19,.21,clear+.55*max(0.,edge-.92)));
 }
 vec3 V=normalize(ray);
 float diff=sat(dot(N,L));
 float spec=pow(sat(dot(N,normalize(V+L))),55.);
 if(hit>=0){
  vec4 s=sites[hit];
  for(int j=1;j<12;j++){
   float t=float(j)*.067;
   vec2 q=p+s.z*t*L.xy;
   float clear=(best-shelf(s.xy))/s.z+t*L.z-relief(q,hit).x;
   sh=min(sh,smoothstep(-.31,.18,clear/t+.22));
  }
 }
 // Surface-wave focusing in the incident beam, evaluated in light space.
 vec2 lightUV=p-L.xy*best/L.z;
 vec2 drift=vec2(cos(phase),sin(phase));
 vec2 f=lightUV*1.26+vec2(n(lightUV*1.55+.35*drift),n(lightUV*1.43-.33*drift));
 float lens=abs(fb(f+.3*drift)-.5);
 sh*=.66+.62*exp(-lens*12.)+.25*exp(-lens*52.);
 vec3 col=albedo*(vec3(.18,.26,.31)*(.6+.4*N.z)*ao+vec3(1.09,.96,.76)*sh*diff*sqrt(ao));
 col+=gloss*ao*(spec*.74*sh+vec3(.042,.083,.097)*ao*sat(reflect(-V,N).z));
 for(int i=0;i<7;i++)col=net(col,uv,best,i);
 col*=1.-.32*smoothstep(.98,2.9,length(uv-vec2(-.2,.35)));
 col+=vec3(.002,.004,.005);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(col,vec3(1./2.2)),1.);
}
