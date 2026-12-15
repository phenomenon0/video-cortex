#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
const vec3 ice=vec3(.38,.88,1.), honey=vec3(1.,.54,.18);
float aa,t,c;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint k=q.x*1597334677u+q.y*3812015801u;
 k=(k^(k>>16))*2246822519u;
 k=(k^(k>>13))*3266489917u;
 return float(k^(k>>16))*2.3283064e-10;
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 mat2 m=mat2(1.7,1.31,-1.31,1.7);
 return .5*n(p)+.27*n(m*p)+.15*n(m*m*p)+.08*n(m*m*m*p);
}
float line(float d,float w){return g(d/(w+aa*.64))*w/(w+aa*.38);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float seg(vec2 p,vec2 a,vec2 b,out float h){
 vec2 v=b-a; h=clamp(dot(p-a,v)/max(dot(v,v),1e-10),0.,1.);
 return length(p-a-v*h);
}
// Suspended inclusions with a directional phase halo
vec3 drops(vec2 p,float scale,float blur){
 p*=scale;
 vec3 col=vec3(0);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
 vec2 id=floor(p)+vec2(i,j);
 float k=hash(id);
 vec2 v=p-id-.16-.68*vec2(hash(id+52.),hash(id-76.));
 float r=.04+.31*k*k*k;
 float d=length(v)-r;
 float w=blur+aa*scale*.65;
 float f=(.07*r+.018)/(.07*r+.018+w);
 vec3 tint=mix(ice,honey,smoothstep(.45,.76,hash(id+11.)));
 col+=tint*(.16*g(length(v)/(r+w))+.6*line(d/scale,(.04*r+w)/scale)*f+
 1.7*g(length(v+vec2(.5,.64)*r)/(.26*r+w))*f)*hash(id-19.);
 }
 return col;
}
vec3 water(vec2 p){
 float a=fb(p*3.+fb(p*4.));
 vec3 col=vec3(.004,.011,.023)+vec3(.01,.076,.097)*sq(a)*(.75+p.y);
 // Scattered detritus at different focal distances, confined to each cell
 for(int i=0;i<5;i++){
 float k=float(i);
 vec2 v=(p+vec2(.018*cos(t+k),.016*sin(t+k)))*(4.3*exp2(1.16*k))+k;
 vec2 id=floor(v);
 float h=hash(id), f=hash(id-37.);
 vec2 o=fract(v)-.5-(vec2(h,f)-.5)*.5;
 float r=length(o);
 float w=.081-.016*k+.026*f;
 float b=.088*sq(h)+.009;
 float spot=.21*g((r-b)/w)+g(r/(b+w));
 col+=mix(ice,honey,f)*spot*sq(hash(id+33.))*(.011+.019*k)*(1.-smoothstep(.19,.25,r))*smoothstep(.32,.83,a+.32*f);
 }
 float height=p.y+.405+.53*(p.x+.39)-.13*sq(p.x+.39);
 if(height>.175)return col;
 // Biofilm on a curved submerged fibre
 float d=height+.052*(fb(p*20.)-.5)+.009*(n(p*243.)-.5);
 if(d<.14){
 float al=fb(p*65.+fb(p*210.)*3.);
 vec3 mat=mix(vec3(.005,.024,.025),vec3(.31,.23,.055),al*al);
 mat+=drops(p,40.,.03)*.27+drops(p,182.,.02)*.18;
 col=mix(col,mat*(.42+al)*(.26+g(d/.076)),1.-smoothstep(-.003,.003,d));
 col+=mix(ice,honey,al)*(.7*line(d,.0017)+.27*g(d/.017)+.07*g(d/.061))*al;
 }
 return col;
}
float len,rad;
vec3 spine(float h){
 float a=tau*3.5*h;
 float bow=sin(h*3.14159)*(.038+.021*sin(t+h*5.));
 return vec3(bow+rad*sin(a),len*h-.77*rad*(cos(a)-1.+2.*h),rad*cos(a));
}
vec3 stalk(vec3 col,vec2 p){
 if(abs(p.x)>.14||p.y>len+.05)return col;
 int lo=int(112.*clamp((p.y-.074)/len,0.,1.));
 int hi=min(112,1+int(112.*max(0.,(p.y+.074)/len)));
 vec3 a=spine(float(lo)/112.);
 float best=2.,z=0.,u=0.,s=0.;
 for(int i=lo+1;i<=hi;i++){
 float h=float(i)/112.,f;
 vec3 b=spine(h);
 float d=seg(p,a.xy,b.xy,f);
 float depth=mix(a.z,b.z,f);
 if(d<best && (best>.007 || d>.007 || depth>z || d<best-.001)){
 best=d;z=depth;u=h+(f-1.)/112.;
 s=sign(dot(p-a.xy,vec2(b.y-a.y,a.x-b.x)))*d;
 }
 a=b;
 }
 float w=.0075+.009*g(u/.046)+.011*g((u-1.)/.036);
 float f=.74+z*13.+.12*n(p*190.);
 float edge=best-w;
 col*=1.-.55*(1.-smoothstep(-aa,aa,edge));
 col+=ice*f*(.13*g(best/w)+(.46+.25*s/w)*line(edge,.0014)+.06*g(edge/.008));
 col+=ice*.24*line(s+w*.61,.00058)*(.6+.4*sin(220.*u));
 col+=honey*(.24+.24*f)*line(s-.0025*sin(64.*u+t),.002);
 return col;
}
vec3 bell(vec3 col,vec2 p){
 if(abs(p.x)>.27||p.y<-.04||p.y>.46)return col;
 float H=.324-.081*c;
 vec2 q=p/H;
 float y=clamp(q.y,0.,1.);
 float tex=fb(p*108.);
 float r=.012+.115*sqrt(max(0.,1.-sq(1.-y)))*(.76+.36*y)+.012*g((y-.41)*5.)+.018*g((y-1.)*16.);
 r=mix(r,.023+.096*sqrt(max(.0,1.-sq(2.*y-1.)))+.023*y,c);
 float x=p.x+.012*sin(4.*y)+.004*(tex-.5);
 float d=max(abs(x)-r,max(-p.y,p.y-H));
 vec2 lip=vec2(p.x+.012*sin(4.),p.y-H);
 float R=.162-.111*c;
 float ring=length(lip*vec2(1.,3.3))-R;
 float a=atan(3.3*lip.y,lip.x+.0000001);
 d=min(d,ring*.4);
 float l=clamp(x/r,-1.,1.);
 float z=sqrt(max(.0,1.-l*l));
 float light=.51-.43*l+.18*sin(6.*y);
 if(d>.025 && (abs(lip.y)>.135 || abs(lip.x)>.26))return col;
 float pulp=fb(p*39.+tex+.23*vec2(sin(t),cos(t)));
 vec2 uv=vec2(p.x,p.y*.324/H)+.004*vec2(sin(31.*p.y+t),cos(31.*p.x+t))+.002*tex;
 vec3 tissue=mix(ice,honey,smoothstep(.25,.79,pulp))*(.035+.39*sq(pulp))*(.35+tex);
 tissue+=drops(uv,27.,.022)*.54+drops(uv,86.,.008)*.53+drops(uv,210.,.009)*.46;
 // recurved macronucleus
 vec2 v=rot(.39)*(uv-vec2(.003,.324*.47));
 float b=clamp(atan(v.y*.67,v.x+.000001),-2.24,2.66);
 float nd=length(v-vec2(.061,.087)*vec2(cos(b),sin(b))*(1.-.38*c))-.016;
 tissue=mix(tissue,honey*(.048+.19*tex)+drops(uv,124.,.02)*.38,.72*(1.-smoothstep(-.004,.004,nd)));
 tissue+=honey*(.12*line(nd,.0015)+.07*g(nd/.009));
 vec2 vac=p-vec2(-.057,H*.713);
 float vd=length(vac)-.023-.004*sin(t)+.004*(tex-.5);
 tissue*=.21+.79*smoothstep(-.004,.001,vd);
 tissue+=ice*(.33*line(vd,.0017)+.61*g(length(vac+vec2(.012,.016))/.006));
 float folds=.5+.5*cos(543.*p.y+z*10.+tex*2.);
 tissue+=ice*(.018+.074*folds)*(.2+light)*(1.-z*.83);
 // Curving oral funnel and interrupted pellicle striations
 float canal=abs(x-.026-.038*sin(10.*y+1.2))-.009-.027*sq(y);
 tissue=mix(tissue,tissue*.29+ice*(.028+.12*line(canal,.002)),smoothstep(.51,.9,y)*(1.-smoothstep(.0,.008,canal)));
 tissue+=ice*(.014+.089*sq(folds))*sq(l)*(.19+.7*tex);
 tissue*=.74+.45*z-.26*l;
 tissue*=1.-.6*uOpen;
 col=mix(col,col*.44+tissue,1.-smoothstep(-aa,aa,d));
 col+=ice*(.18+light)*(.66*line(d,.0014)+.19*line(d+.006,.0016)+.11*g(d/.009))*(.51+tex);
 // vestibule and raised peristomial collar
 col=mix(col,vec3(.014,.041,.052)+ice*.054*tex,.79*(1.-smoothstep(-.032,-.009,ring)));
 float ribs=.5+.5*cos(104.*a+tex*5.);
 col+=ice*(.08+.27*ribs)*g((ring+.016)/.012)*(.7-.46*sin(a));
 col+=mix(honey,ice,.56+.4*sin(a))*(.64+.36*cos(a*3.))*(.59*line(ring,.005)+.28*g(ring/.021)+.17*line(ring+.023,.003));
 if(abs(lip.y)<.135&&abs(lip.x)<.26){
 for(int i=0;i<132;i++){
 float j=float(i),ang=j*tau/132.;
 float k=hash(vec2(j,8)),wave=ang*7.-t*13.+.65*k+.6*sin(3.*ang+t);
 vec2 root=R*vec2(cos(ang),.303*sin(ang));
 if(length(lip-root)>.106) continue;
 vec2 start=root;
 float dist=1.,h=0.;
 for(int m=1;m<=5;m++){
 float f=float(m)*.2,w=wave-2.6*f;
 vec2 end=root+(.067+.026*k)*(1.-.76*c)*f*vec2(.47*cos(ang)+.39*sin(w)-.27*sin(ang),.79+.21*sin(ang)+.19*cos(w)-.19*f);
 float u;float e=seg(lip,start,end,u);
 if(e<dist){dist=e;h=f+.2*(u-1.);}
 start=end;
 }
 col+=mix(ice,honey,k*.85)*(.81-.41*sin(ang))*(1.-.68*h)*line(dist,.0011-.00048*h);
 }
 }
 return col;
}
void main(){
 t=tau*fract(uTime/3.);
 float time=3.*fract(uTime/3.);
 c=smoothstep(.36,.51,time)*(1.-smoothstep(.54,1.81,time));
 len=.692-.508*c;
 rad=.032*sqrt(max(0.,1.-sq(len/.692)));
 mat2 axis=rot(-.914+.042*sin(t));
 vec2 base=vec2(-.427,-.377);
 vec2 head=base+axis*vec2(0,len);
 mat2 tilt=axis*rot(.126*sin(t+.4)+.23*c);
 float zoom=uCamMode==1?2.19:1.;
 aa=1./(uResolution.y*zoom);
 vec2 screen=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 p=screen/zoom+(uCamMode==1?head+tilt*vec2(0,.205-.074*c):vec2(0));
 vec3 col=water(p);
 col=stalk(col,(p-base)*axis);
 col=bell(col,(p-head)*tilt);
 col*=1.-.58*dot(screen,screen);
 if(uLightMode==2)col*=vec3(1.57,.88,.68)*(.91-screen.x);
 if(uLightMode==3)col=col.bgr*.76+vec3(.19,.105,.054)*g(length(p-head)/.33);
 col=max(col,vec3(.003));
 col=col*(2.51*col+.03)/(col*(2.43*col+.59)+.14);
 col=sqrt(col)+.014*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
