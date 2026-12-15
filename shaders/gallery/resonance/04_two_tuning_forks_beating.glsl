#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float TAU=6.283185307;
float a,b,t,beat;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 rot(float x){return mat2(cos(x),sin(x),-sin(x),cos(x));}
float hash(vec2 p){
 uvec2 v=uvec2(ivec2(p));
 uint n=v.x*1597334677u+v.y*3812015801u;
 n=(n^(n>>16))*2246822519u;
 return float(n^(n>>13))*2.32830644e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),q=fract(p);q=q*q*(3.-2.*q);
 return mix(mix(hash(i),hash(i+vec2(1,0)),q.x),mix(hash(i+vec2(0,1)),hash(i+1.),q.x),q.y);
}
float round2(vec2 d){return min(max(d.x,d.y),0.)+length(max(d,0.));}
float join(float x,float y,float r){return min(x,y)-.25/r*sq(max(r-abs(x-y),0.));}
vec3 local(vec3 p){
 float s=sign(p.x);
 p.xz-=s*vec2(.56,-.19);
 p.xz=rot(s<0.?.32:-.49)*p.xz;
 return p;
}
float fork(vec3 p,float w){
 float h=p.y-.68,f=max(h/1.56,0.);
 float x=abs(p.x)-w*f*f*(1.5-.5*f);
 if(h>.18){
   vec3 box=vec3(abs(x-.193)-.069,h-1.56,abs(p.z)-.085)+.019;
   return length(max(box,0.))+min(0.,max(box.x,max(box.y,box.z)))-.019;
 }
 float d=abs(length(vec2(x,min(h,0.)))-.193)-.069;
 
 d=round2(vec2(d,abs(p.z)-.085)+.019)-.019;
 return join(d,length(p.xz)-.057+max(p.y-.45,0.),.061);
}
float mount(vec2 q){
 float d=round2(abs(q-vec2(0,.034))-vec2(.165,.028))-.008;
 d=min(d,round2(abs(q-vec2(0,.096))-vec2(.105,.048))-.006);
 d=min(d,length(q-vec2(.112,.077))-.012);
 return min(d,length(q-vec2(.104,.14))-.011);
}
float scene(vec3 p){
 vec3 q=local(p);
 float d=fork(q,p.x<0.?a:b);
 if(p.y>.34)return min(d,p.y-.151);
 return min(d,mount(vec2(length(q.xz),q.y)));
}
vec3 warm=vec3(1.,.48,.17),cool=vec3(.46,.79,1.);
vec3 air(vec2 p){
 vec3 c=vec3(.004,.011,.018)+cool*.082*bell(length((p-vec2(-.66,.55))*vec2(.83,1.12)));
 c+=warm*.05*bell(length((p-vec2(1.12,.16))*1.6));
 for(int i=0;i<3;i++){
 vec2 g=p*(1.68+float(i)*.92)+float(i)*18.6;
 vec2 id=floor(g);
 float r=hash(id),d=length(fract(g)-.5-.31*(vec2(hash(id+17.),hash(id-2.))-.5));
 c+=mix(cool,warm,smoothstep(-.8,.4,p.x))*max(r-.872,0.)*(.47*bell(d*4.)+.19*(1.-smoothstep(.12,.29,d)));
 }
 return c*(.65+.54*noise(p*2.)+.18*noise(p*6.));
}
vec3 metal(vec3 p,vec3 n,vec3 rd){
 vec3 q=local(p);
 bool gold=p.y<.155;
 vec2 uv=vec2(q.x+q.z,p.y)+sign(p.x)*7.;
 float g=noise(uv*vec2(44,840)), fleck=hash(floor(uv*950.));
 float pat=noise(uv*21.)*.5+noise(uv*73.)*.3+noise(uv*184.)*.2;
 n=normalize(n+vec3(.04*(pat-.5),.042*(g-.5),.016*(fleck-.5)));
 float radius=length(q.xz);
 float ridges=gold?sin(86.*atan(q.z,q.x+.000001)):0.;
 float grip=smoothstep(.009,.017,p.y)*(1.-smoothstep(.048,.057,p.y));
 if(gold)n=normalize(n+vec3(-p.z+sign(p.x)*(-.19),0,p.x-sign(p.x)*.56)*grip*ridges*1.21);
 vec3 r=reflect(rd,n);
 float shift=uLightMode==2?.53:uLightMode==3?-.45:0.;
 float x=r.x+.19*p.y+.16*p.x+shift;
 float y=r.y+.25*p.y;
 vec3 c=vec3(.026)+cool*(.07+.22*smoothstep(.1,.9,r.y));
 c+=cool*(1.7*bell((x+.58)*3.)+.98*bell((x+.97)*19.)+.57*bell((y-.87)*5.));
 c+=warm*(1.45*bell((x-1.28)*7.)+.89*bell((x-.57)*13.));
 c+=vec3(1.3)*bell((y-.35+x*.22)*12.);
 c+=vec3(.72,.84,.95)*bell((x-1.)*6.);
 c+=warm*.28*smoothstep(.1,.7,-r.y);
 if(uLightMode==3)c=c*.24+warm*3.*bell((r.z+.77)*6.);
 if(uLightMode==2)c=c*.45+cool*2.*bell((r.x+.95)*10.);
 if(!gold){
 float band=x-.32*y+.09*p.y;
 c*=.13+.54*smoothstep(.12,.38,abs(band-.86)) * smoothstep(.04,.32,abs(x+.76));
 c+=cool*.65*bell((band-.53)*15.);
 c+=warm*.58*bell((band-1.13)*21.);
 c*=.33+.67*smoothstep(.15,.245,p.y);
 }
 if(gold)c*=vec3(.96,.54,.19)*(.29+.49*pat);
 if(gold){
 c*=1.-.81*bell((radius-.067)*168.)*smoothstep(.142,.149,p.y);
 c*=1.-.65*bell((p.y-.096)*355.);
 c*=.86+.14*cos(p.y*2100.);
 }else{
 // A dark flag reflected across the far fork, with a soft silver fill.
 if(p.x>0. && uLightMode<2){
 float flag=p.y+.24*p.x+.37*r.x;
 c*=.085+.74*smoothstep(.08,.84,abs(flag-1.52));
 c+=vec3(.043,.065,.1)*bell((flag-1.52)*3.);
 }
 float edge=1.-smoothstep(.08,.45,abs(dot(n,rd)));
 c+=edge*(.16*cool+.09*warm);
 // Inside walls receive less light from the opposite tine.
 vec3 ln=n;
 ln.xz=rot(p.x<0.?.32:-.49)*n.xz;
 c*=1.-.58*max(0.,-ln.x*sign(q.x))*smoothstep(.49,.76,p.y);
 }
 float ao=mix(.33,1.,smoothstep(.0,.12,p.y));
 ao*=1.-.54*smoothstep(.05,.135,scene(p+n*.135)*-1.+.135);
 return c*ao*(.71+.31*g+.18*fleck+.31*(pat-.5));
}
vec3 wood(vec3 p){
 vec2 v=p.xz;
 float k=noise(v*vec2(1.6,4.))+.24*noise(v*9.);
 v.y+=.066*k+.02*sin(v.x*3.);
 float grain=noise(v*vec2(6.,145.)), pores=noise(v*vec2(45.,510.));
 vec3 c=vec3(.165,.056,.023)*(.21+.8*grain+.45*pores)*(.41+k);
 c+=cool*.084*bell((p.x+.7)*2.)+warm*.16*bell((p.x-1.)*3.);
 float band=abs(abs(p.z)-.72);
 c=mix(c,warm*(.21+.22*grain),1.-smoothstep(.002,.012,band));
 for(int i=0;i<2;i++){
 vec2 q=p.xz-(float(i)*2.-1.)*vec2(.56,-.19);
 c*=.13+.87*smoothstep(.157,.217,length(q));
 c*=1.-.76*bell(length(q)*4.8);
 c*=1.-.6*bell(length((q-vec2(.06,.055))*vec2(4.,6.)));
 c+=vec3(.062,.027,.006)*bell(q.x*13.)*smoothstep(.15,.31,q.y)*bell((q.y-.2)*3.);
 c*=1.-.52*bell(length((q-vec2(.12,.13))*vec2(3.,4.)));
 }
 return c*(.72-.32*smoothstep(.54,1.1,p.z));
}
void main(){
 t=TAU*fract(uTime/3.);
 // Integer beat count plus a smooth phase excursion in manual mode.
 float knob=3.*max(0.,uOpen-.01)/.99;
 float count=floor(knob+.5);
 float delta=uOpen==0.?t:count*t+(knob-count)*sin(t);
 a=.053*cos(7.*t);b=.053*cos(7.*t+delta);
 beat=.5+.5*cos(delta);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec2 screen=rot(-.154)*uv;
 bool macro=uCamMode==1;
 vec3 target=macro?vec3(-.53,.53,.18):vec3(0,1.105,0);
 vec3 up=vec3(0,.935,-.355),forward=vec3(0,.355,.935);
 vec3 ro=target+6.*forward;
 vec3 rd=normalize((vec3(screen.x,0,0)+up*screen.y)*(macro?1.14:3.05)-6.*forward);
 vec3 col=vec3(0);
 
 float floorT=-ro.y/rd.y;
 vec3 deck=ro+rd*floorT;
 bool hit=false;
 // Clip to the local slab of the fork on this side of the view.
 float side=sign(ro.x+rd.x*(ro.z/-rd.z));
 mat2 m=rot(side<0.?.32:-.49);
 vec3 o=ro,v=rd;
 o.xz=m*(ro.xz-side*vec2(.56,-.19));
 v.xz=m*rd.xz;
 vec3 halfSize=vec3(.319,1.121,.175);
 vec3 center=vec3(0,1.12,0);
 vec3 inv=1./(v+vec3(1.e-8));
 vec3 mid=(center-o)*inv,span=halfSize*abs(inv);
 vec3 lo=mid-span,hi=mid+span;
 float dist=max(lo.x,max(lo.y,lo.z));
 float end=min(floorT,min(hi.x,min(hi.y,hi.z)));
 for(int i=0;i<68;i++){
 if(dist>end)break;
 vec3 p=ro+rd*dist;
 vec3 pt=o+v*dist;
 float d=fork(pt,side<0.?a:b);
 if(pt.y<.34)d=min(d,mount(vec2(length(pt.xz),pt.y)));
 else d=min(d,pt.y-.151);
 if(d<.00032){
 vec2 k=vec2(1,-1);float e=.00028;
 vec3 n=normalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
 col=metal(p,n,rd);hit=true;break;
 }
 dist+=.9*d;
 }
 if(!hit)col=deck.z> -1.12?wood(deck)*(uLightMode==3?.42:1.):air(screen*2.6)*(uLightMode==3?1.8:1.);
 if(!hit && abs(screen.x*(macro?1.14:3.05)+target.x)<.5 && screen.y*(macro?1.14:3.05)+target.y<1.)
 for(int i=0;i<3;i++){
 vec2 q=screen*(macro?1.14:3.05)+target.xy;
 q.y-=(.115+.087*float(i))*beat+.25*(a+b)+.022*sin(t+float(i));
 vec2 v=q*(13.+float(i)*9.)+float(i)*7.;
 vec2 cell=floor(v);
 float r=hash(cell),d=length(fract(v)-.5-.72*(vec2(hash(cell+12.),hash(cell-9.))-.5));
 col+=warm*max(0.,r-.79)*13.*bell(d*12.)*bell(q.x*5.)*bell((q.y-.13)*5.);
 }
 col*=1.-.62*dot(uv,uv);
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.45455))+.012*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
