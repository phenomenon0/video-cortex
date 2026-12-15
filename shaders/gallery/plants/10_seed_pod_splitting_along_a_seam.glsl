#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-plants-lib-10-seed-pod-splitting-along-a-seam
// Splitting speckled bean pod, with an attached row of seeds. Three-second reversible dehiscence study.
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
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
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}
float drive;
struct Section{float y,r,tw,a,b,i;};
Section cut(float x){
 float t=sat((x+1.08)/2.17);
 float y=.119-.25*x*x+.04*sin(4.*x)-.022*x;
 float core=smoothstep(-1.11,-.788,x)*(1.-smoothstep(.77,1.12,x));
 float r=.006+(.157+.013*sin(4.*x+.5)+.006*cos(21.66*x-3.14+.4*sin(13.*x))+.0015*sin(53.*x)+.001*sin(103.*x))*core;
 float open=smoothstep(.31-.31*t,1.17-.29*t,drive)*core;
 return Section(y,r,.45*sin(3.6*x+.45)-.23,open*(1.08+.29*sin(4.*x)),open*(.71-.26*sin(3.*x)),clamp(floor(x/.29),-3.,2.)+.5);
}
vec3 bean(vec3 p,float i){
 float x=.29*i+.006*sin(7.2*i);
 float y=.119-.25*x*x+.04*sin(4.*x)-.022*x;
 vec2 e=rot(.5*x-.15*cos(4.*x)+.16*sin(i*8.))*(p.xy-vec2(x,y));
 e/=vec2(.125+.007*cos(i*4.),.095+.008*sin(i*3.));
 e.y-=.22*exp(-5.*sq(e.x+.06))-.09;
 return vec3(e,(p.z+.024)/.091);
}
// Both half shells pivot on the same dorsal bundle.
vec2 local(vec2 h,float s,float angle,float r){
 return rot(s*angle)*vec2(h.x,h.y+r)-vec2(0,r);
}
float wall(vec2 q,float s,float r){
 float d=q.x*s>=0.?abs(length(q)-r):length(vec2(q.x,abs(q.y)-r));
 return min(d-.0065,length(q-vec2(0,r))-.0085);
}
vec2 field(vec3 p,Section c){
 vec2 h=rot(-c.tw)*vec2(p.y-c.y,p.z);
 float a=wall(local(h,1.,c.a,c.r),1.,c.r);
 float b=wall(local(h,-1.,c.b,c.r),-1.,c.r);
 vec2 f=vec2(min(a,b),a<b?1.:-1.);
 float d=(length(bean(p,c.i))-1.)*.083;
 if(d<f.x)f=vec2(d,2);
 // A short funicle from the fixed bundle into the concavity of each seed.
 float i=c.i, x=.29*i+.006*sin(7.2*i);
 float angle=.5*x-.15*cos(4.*x)+.16*sin(i*8.);
 vec2 seat=rot(-angle)*vec2(-.010,-.064);
 vec3 end=vec3(x+seat.x,.119-.25*x*x+.04*sin(4.*x)-.022*x+seat.y,-.024);
 vec3 root=vec3(x-.036,c.y+sin(c.tw)*c.r,-cos(c.tw)*c.r);
 vec3 axis=end-root;
 float along=sat(dot(p-root,axis)/max(dot(axis,axis),.00001));
 float cord=length(p-root-along*axis)-.011-.008*sq(along);
 if(cord<f.x)f=vec2(cord,3);
 if(p.x< -1.){
 float stem=length(h)-.021-.019*exp(-sq((p.x+1.059)*19.));
 if(stem<f.x)f=vec2(stem,4);
 }
 f.x=max(f.x,p.x-1.14+length(h)*.94);
 return f;
}
float D(vec3 p){return field(p,cut(p.x)).x;}
vec3 normal(vec3 p){
 vec2 e=vec2(.0006,0.);
 return normalize(vec3(D(p+e.xyy)-D(p-e.xyy),D(p+e.yxy)-D(p-e.yxy),D(p+e.yyx)-D(p-e.yyx)));
}
// Elongated areoles in unrolled valve coordinates.
float vein(vec2 u){
 vec2 g=floor(u),v=fract(u);
 float a=9.,b=9.;
 for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
 vec2 k=vec2(i,j);
 vec2 d=k+.09+.82*vec2(hash(k+g),hash(g+k+27.))-v;
 float l=dot(d,d);
 b=min(b,max(a,l));a=min(a,l);
 }
 return sqrt(b)-sqrt(a);
}
vec3 garden(vec2 p){
 float f=fbm(p*2.+3.)+.26*p.y-.13*p.x;
 vec3 col=mix(vec3(.003,.01,.011),vec3(.055,.083,.04),smoothstep(.19,1.23,f));
 for(int i=0;i<26;i++){
 float j=float(i);
 vec2 b=vec2(hash(vec2(37,j)),hash(vec2(j,65)))*2.-1.;
 float d=length(p-b*vec2(1.6,1.1));
 col+=vec3(.032,.038,.018)*(1.-smoothstep(.04,.24,d))*(.55+.5*b.y);
 }
 return col;
}
vec3 render(vec2 uv){
 vec2 q=rot(-.5)*uv+vec2(-.06,-.023);
 Section c=cut(q.x);
 if(q.x>1.14||abs(q.y-c.y)>.54)return garden(uv);
 vec3 p=vec3(q,.25);
 vec2 f;
 for(int k=0;k<100;k++){
 f=field(p,c);
 if(f.x<.00035||p.z<-.51)break;
 p.z-=f.x*.83;
 }
 if(f.x>=.00035)return garden(uv);
 vec3 n=normal(p),L=normalize(vec3(-.63,.43,.96));
 if(uLightMode==2)L=normalize(vec3(.97,.3,.15));
 if(uLightMode==3)L=normalize(vec3(-.3,.8,-.64));
 float sh=1.,t=.006;
 for(int k=0;k<34;k++){
 float d=D(p+n*.002+t*L);
 sh=min(sh,3.2*d/t);
 if(d<.0003||t>.65)break;
 t+=max(.003,d*.76);
 }
 sh=smoothstep(.0,1.,sh);
 float ao=1.;
 for(int k=1;k<=5;k++){
 float h=.009*float(k*k);
 ao-=.164*sat(1.-D(p+h*n)/h);
 }
 vec3 base;float gloss=.032;
 if(f.y==2.){
 vec3 e=bean(p,c.i);
 vec2 u=e.xy+e.z*vec2(.16,.24)+12.*c.i;
 float m=fbm(u*vec2(4,9)+fbm(u*5.)*1.9)+.12*noise2(u*48.);
 base=mix(vec3(.76,.48,.29),vec3(.18,.014,.023),smoothstep(.55,.685,m+.08*(noise2(u*85.)-.5)));
 base*=.76+.35*noise2(u*6.);
 float scar=length((e.xy-vec2(-.08,-.67))*vec2(3.6,9));
 base=mix(base,vec3(.94,.74,.43),1.-smoothstep(.7,1.,scar));
 base*=1.-.44*exp(-sq((scar-1.)/.18))-.57*exp(-sq(scar*3.));
 base*=.90+.18*fbm(u*23.);
 n=normalize(n+.057*vec3(noise2(u*47.)-.5,noise2(u*56.)-.5,0.));
 gloss=.38;
 }else{
 vec2 h=rot(-c.tw)*vec2(p.y-c.y,p.z);
 vec2 w=local(h,f.y,f.y==1.?c.a:c.b,c.r);
 float v=atan(abs(w.x)+.00001,w.y);
 vec2 u=vec2(p.x,v*.16);
 float curl=fbm(u*vec2(19,37));
 vec2 st=u+vec2(.007,.009)*(curl-.5);
 float grain=fbm(st*vec2(38,235));
 float stain=fbm(u*vec2(7,17)+.6*curl);
 float pulp=fbm(u*vec2(112.,92.));
 float fleck=smoothstep(.65,.85,pulp*.72+.38*stain);
 float veins=vein(vec2(st.x+.52*st.y+.03*sin(st.y*10.),st.y)*vec2(29,9)+.43*curl);
 float rib=exp(-10.*veins);
 float lining=smoothstep(-.003,.004,c.r-length(w));
 base=mix(vec3(.10,.028,.009),vec3(.69,.38,.09),smoothstep(.2,.8,stain));
 base=mix(base,vec3(.85,.63,.33)*(.54+.76*stain),lining);
 base*=.47+.45*grain+.5*pulp+.28*rib-.63*fleck;
 float edge=1.-smoothstep(.035,.15,v+.044*(grain-.5));
 base=mix(base,vec3(.94,.56,.19)*(.22+.78*grain+.47*pulp),edge);
 if(f.y==4.)base=vec3(.19,.123,.028)*(.54+grain);
 if(f.y==3.)base=vec3(.83,.48,.16)*(.63+.71*grain);
 if(abs(f.y)==1.){
 float seatShadow=length(vec3((p.x-.29*c.i)*.8,p.y-c.y,p.z+.024));
 base*=1.-.65*exp(-sq(seatShadow/.155));
 }

 n=normalize(n+vec3(.17*(grain-.5),.26*(pulp-.5)+.13*rib,.12*(curl-.5)));
 }
 float lam=sat(dot(n,L));
 float spec=pow(sat(dot(n,normalize(L+vec3(0,0,1)))),f.y==2.?46.:16.);
 return (base*(vec3(.22,.192,.155)*ao+vec3(.32,.155,.052)*(1.-abs(n.z))*max(0.,-dot(n,L))+vec3(1.,.9,.81)*sh*lam)+gloss*spec*sh)*ao;
}
void main(){
 drive=.5-.5*cos(6.2831853*fract(uTime/3.));
 drive=mix(drive,sqrt(drive),.45);
 float px=max(2.71/uResolution.x,2.035/uResolution.y)*(uCamMode==1?.412:1.);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)uv+=vec2(.09,.20);
 vec3 c=(render(uv+px*vec2(.24,.18))+render(uv-px*vec2(.24,.18)))*.5;
 c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1);
}
