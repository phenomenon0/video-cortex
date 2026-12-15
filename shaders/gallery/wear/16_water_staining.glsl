#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-16-water-staining
// An old supply-pipe penetration leaks into lime plaster; retreating water leaves ochre rims.
// uResolution in framebuffer pixels. Optional uTime in seconds; three-second raking-light inspection.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uOpen, uLoop;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float sat(float a){return clamp(a,0.,1.);}
float disk(vec2 p,float r,float z,float h,float b){
 vec2 d=abs(vec2(p.x,p.y-z))-vec2(r,h)+b;
 return min(max(d.x,d.y),0.)+length(max(d,0.))-b;
}
vec2 pick(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 fitting(vec3 p){
 float r=length(p.xy);
 vec2 q=vec2(r,p.z);
 float plate=disk(q,.302,.021,.023,.009);
 plate=min(plate,length(q-vec2(.282,.042))-.012);
 plate=min(plate,disk(q,.179,.050,.024,.015));
 plate=min(plate,disk(q,.148,.089,.035,.008));
 plate=min(plate,length(q-vec2(.145,.112))-.009);
 vec2 s=p.xy-vec2((p.x<0.?-.228:.228),0.);
 float screw=length(s);
 plate=max(plate,-disk(vec2(screw,p.z),.038,.049,.014,.004));
 s=rot(p.x>0.?-.43:1.04)*s;
 float head=disk(vec2(screw,p.z),.034,.046,.011-.005*pow(min(screw/.034,1.),2.),.004);
 head=max(head,-max(abs(s.y)-.005,.048-p.z));
 vec2 hit=pick(vec2(plate,1),vec2(head,3));
 // Quarter circle tangent to the outlet stub and the vertical riser.
 vec2 bend=vec2(p.z-.138,.21-p.y);
 float radial=bend.x<0.?min(abs(p.y),.348-p.z):(bend.y<0.?abs(.348-p.z):length(bend)-.21);
 float tube=length(vec2(p.x,radial))-.105;
 float a=length(vec2(p.x,p.z-.348));
 float joint=disk(vec2(a,p.y),.125,.277,.050,.007);
 joint=min(joint,length(vec2(a-.123,p.y-.305))-.005);
 return pick(hit,pick(vec2(joint,1),vec2(max(tube,.09-p.z),2)));
}
vec3 normalAt(vec3 p){
 vec2 k=vec2(1,-1);
 float h=.00042;
 return normalize(k.xyy*fitting(p+h*k.xyy).x+k.yyx*fitting(p+h*k.yyx).x+
 k.yxy*fitting(p+h*k.yxy).x+k.xxx*fitting(p+h*k.xxx).x);
}
float shadow(vec3 p,vec3 l){
 float t=.003,res=1.;
 for(int i=0;i<36;i++){
  float h=fitting(p+l*t).x;
  res=min(res,6.*h/t);
  if(res<.003||p.z+t*(l.z-.167)>.48)break;
  t+=max(.002,h);
 }
 return smoothstep(0.,1.,res);
}
float oval(vec2 p,vec2 c,vec2 size){
 return (length((p-c)/size)-1.)*min(size.x,size.y);
}
float joinWet(float a,float b,float k){
 float m=max(k-abs(a-b),0.);
 return min(a,b)-m*m*.25/k;
}
vec3 plaster(vec2 p,vec3 l,vec3 v,float px){
 float base=fbm(p*3.6), lime=fbm(17.*p),grit=fbm(88.*p);
 float sand=noise2(p*417.);
 float pores=smoothstep(.72,.93,fbm(95.*p+grit)+.31*(sand-.5)+.31*(lime-.5));
 float flakes=smoothstep(.55,.69,grit*.56+lime*.44+.15*(sand-.5));
 vec2 w=vec2(fbm(p*5.7+7.),fbm(p*6.3-19.))-.5;
 vec2 q=p+.252*w+.041*(lime-.5)+.013*(grit-.5);
 float a=oval(q,vec2(.035,-.443),vec2(.604,.481));
 a=joinWet(a,oval(q,vec2(.37,-.61),vec2(.36,.329)),.13);
 a=joinWet(a,oval(q,vec2(-.154,-.88),vec2(.233,.393)),.11);
 a=joinWet(a,oval(q,vec2(.32,-.903),vec2(.101,.177)),.083);
 vec2 t=mix(q,p,.35)+.09*(base-.5);
 float b=oval(t,vec2(-.027,-.413),vec2(.455,.385));
 b=joinWet(b,oval(t,vec2(-.104,-.739),vec2(.147,.437)),.08);
 b=joinWet(b,oval(t,vec2(.332,-.62),vec2(.212,.18)),.13);
 float c=oval(t,vec2(.004,-.289),vec2(.286,.311));
 c=joinWet(c,oval(t,vec2(-.065,-.551),vec2(.115,.36)),.08);
 // Water tracks branch below the bottom edge of the fitting.
 float trails=fbm(vec2(45.,3.)*p+1.5*w);
 float wick=p.x+.05+.049*(fbm(vec2(5.*p.x,p.y*7.))-.5)-.036*p.y+.012*(lime-.5);
 float run=gauss(wick/(.008+.032*lime))*smoothstep(-1.05,-.67,p.y)*(1.-smoothstep(-.3,-.2,p.y));
 float edge=exp(-abs(a)*118.)+.88*exp(-abs(b)*148.)+.6*exp(-abs(c)*98.);
 float bloom=(exp(-abs(a+.026)*65.)+.62*exp(-abs(b+.019)*78.))*smoothstep(.34,.66,grit+.23*(sand-.5));
 float dry=1.-smoothstep(-.048,.04,a);
 float wash=1.-smoothstep(-.071,.017,b);
 float wet=1.-smoothstep(-.114,.027,c);
 vec3 albedo=mix(vec3(.38,.32,.238),vec3(.79,.75,.65),base);
 albedo*=.71+.44*lime+.15*grit;
 albedo*=exp(-vec3(.105,.24,.43)*dry*(.22+lime)-vec3(.16,.32,.49)*wash*(.2+1.34*trails)-vec3(.77,.63,.48)*wet*(.28+1.6*trails)
             -vec3(.83,1.13,1.43)*edge*(.21+grit+.74*lime)-run*.86);
 albedo=mix(albedo,vec3(.91,.865,.72),sat(bloom));
 float loss=smoothstep(.5,.66,.51*lime+.27*grit+.22*trails+.13*(sand-.5))*dry;
 albedo*=1.-.35*pores-.18*loss;
 albedo=mix(albedo,vec3(.057,.099,.079),.52*wet*smoothstep(.27,.74,trails));
 albedo*=.84+.32*fbm(p*vec2(3.,9.)+.8*w);
 float h=.011*base+.003*lime+.00135*grit+.00028*sand-.0011*pores+.00155*bloom-.0013*loss+.00043*flakes;
 vec3 n=normalize(vec3(-dFdx(h)/px,-dFdy(h)/px,1));
 float ao=1.-.82*exp(-max(length(p)-.294,0.)*28.);
 float sh=shadow(vec3(p,.001),l);
 float key=max(0.,dot(l,n))*sh;
 vec3 lit=vec3(.182,.206,.239)+vec3(1.26,1.15,.96)*key;
 return ao*(lit*albedo+(.03*wet+.16*run)*sh*pow(max(dot(n,normalize(l+v)),0.),25.));
}
// Volumetric patina avoids projecting one corrosion patch through the bend.
float mineral(vec3 p){
 float z=floor(p.z);
 vec2 q=p.xy+z*vec2(17.,37.);
 return mix(noise2(q),noise2(q+vec2(17.,37.)),smoothstep(0.,1.,fract(p.z)));
}
vec3 metal(vec3 p,vec3 l,vec3 v,float id){
 vec3 n=normalAt(p);
 float pits=mineral(p*372.);
 float scale=.44*mineral(p*28.)+.28*mineral(p*65.)+.18*mineral(p*135.)+.10*mineral(p*241.);
 float oxide=smoothstep(.54,.73,scale+.36*(mineral(p*11.)-.5)+.17*(pits-.5)-.14*p.y+.068*exp(-abs(length(p.xy)-.178)*87.));
 float lathe=noise2(vec2(410.*(id==2.?p.y:length(p.xy)),5.*p.x));
 vec3 m=normalize(n+vec3(pits-.5,mineral(p*261.)-.5,lathe-.5)*(.071+.16*oxide));
 vec3 r=reflect(-v,m);
 float sh=shadow(p+n*.002,l);
 float ao=1.;
 for(int i=1;i<=4;i++){
  float d=.006*exp2(float(i));
  ao-=.18*sat(1.-fitting(p+n*d).x/d);
 }
 vec3 tint=id==2.?vec3(.82,.303,.127):vec3(.76,.499,.206);
 if(id==3.)tint=vec3(.48,.42,.32);
 float face=max(dot(m,l),0.);
 vec3 env=vec3(.051,.043,.036)+vec3(.28,.339,.431)*smoothstep(.1,.8,r.y);
 env+=vec3(1.2,1.38,1.61)*gauss((r.x-.77)/.11)*smoothstep(-.54,.16,r.z);
 env+=vec3(1.74,1.54,1.33)*gauss((r.x-l.x)/.175)*(.23+.77*gauss((r.y-l.y)/.46))*smoothstep(.01,.53,r.z);
 env+=vec3(4.,3.4,2.7)*pow(max(dot(l,r),0.),38.);
 vec3 col=tint*(env*(.24+.76*sh)+.16*face*sh)*(.41+.84*scale+.22*lathe);
 col=mix(col,mix(vec3(.026,.067,.053),vec3(.141,.32,.232),smoothstep(.46,.81,scale+.34*(pits-.5)))*(.46+face*sh),oxide);
 return col*ao*ao;
}
vec3 sampleScene(vec2 offset){
 float px=(uCamMode==1?.78:1.86)/uResolution.y;
 vec2 f=(gl_FragCoord.xy+offset-.5*uResolution)*px;
 vec2 wall=f+(uCamMode==1?vec2(.228,-.451):vec2(.048,-.475));
 vec3 v=normalize(vec3(.45,-.16,1.));
 vec3 o=vec3(wall,0.);
 float phase=6.2831853*fract(uTime/3.);
 vec3 l=normalize(vec3(-.74+.52*cos(phase),.52+.29*sin(phase),.84));
 if(uLightMode==2)l=normalize(vec3(-1.,.12,.27));
 if(uLightMode==3)l=normalize(vec3(.83,.91,.42));
 vec3 col=plaster(wall,l,v,px);
 float t=.49/v.z;
 for(int i=0;i<90;i++){
  vec3 p=o+t*v;
  vec2 h=fitting(p);
  if(h.x<.00018){col=metal(p,l,v,h.y);break;}
  t-=h.x*.9;
  if(t<0.)break;
 }
 col*=.72*exp(-.39*dot(f+vec2(.33,-.28),f+vec2(.33,-.28)));
 col=pow(clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.),vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 return col;
}
void main(){
 vec2 offset=vec2(.23,-.24);
 fragColor=vec4(.5*(sampleScene(offset)+sampleScene(-offset)),1.);
}
