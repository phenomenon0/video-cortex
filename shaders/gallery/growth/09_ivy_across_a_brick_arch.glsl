#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;

const vec2 origin=vec2(810,-110);
float t,px,sun;
vec2 p;
vec3 col,L;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 x){
 vec3 a=fract(x.xyx*vec3(.1031,.1030,.0973));
 a+=dot(a,a.yzx+33.33);
 return fract((a.x+a.y)*a.z);
}
float n(vec2 x){
 vec2 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec2 ort(vec2 d){return vec2(-d.y,d.x);}
vec3 garden(){
 vec2 q=p+vec2(5.*sin(t+p.y*.01),0);
 float a=n(q/190.)+.48*n(q/57.);
 vec3 c=mix(vec3(.012,.034,.033),vec3(.49,.59,.22),smoothstep(.33,1.33,a));
 for(int i=0;i<4;i++){
 vec2 v=q/(76.+float(i)*26.)+float(i)*17.;
 float h=hash(floor(v));
 float r=length(fract(v)-.29-.42*vec2(hash(floor(v)+5.),hash(floor(v)+17.)));
 c+=vec3(1.,.84,.38)*(1.-smoothstep(.03+.17*h,.29,r))*smoothstep(.66,1.,h)*a*.62;
 }
 return c*(uLightMode==3?2.1:.54);
}
vec3 wall(){
 vec2 v=p-origin;
 float r=length(v),a=atan(v.y,-v.x);
 float fine=n(p*.73),grain=n(p*.32),m=n(p*.093),b=n(p*.026);
 float chip=1.5*(grain-.5)+5.*(m-.5)+.75*(fine-.5);
 float edge=r-585.+chip;
 bool inside=edge<0.;
 vec2 w=v-vec2(94,-69);
 if(inside&&length(w)<585.)return garden();
 float row=floor(p.y/99.);
 vec2 uv=vec2(p.x+row*137.,p.y);
 vec2 gap=abs(mod(uv+vec2(0,49.5),vec2(270,99))-vec2(135,49.5));
 float id=hash(vec2(floor((uv.x+135.)/270.),row));
 float d=min(gap.x,gap.y);
 if(r+chip<830.){
 float turn=inside?atan(w.y+69.*(length(w)-585.)/115.,-w.x-94.*(length(w)-585.)/115.):a;
 float sector=turn/.142;
 id=hash(vec2(12,floor(sector)));
 d=min((.5-abs(fract(sector)-.5))*r*.142,inside?150.:830.-r);
 }else d=min(d,r-830.);
 d+=chip;
 float brick=smoothstep(2.,6.,d);
 float h=6.*smoothstep(2.,13.,d)+2.*b+2.3*m+.93*grain+.45*fine+id*2.*brick;
 vec3 normal=normalize(vec3(-dFdx(h)/px,-dFdy(h)/px,1.));
 vec3 clay=mix(vec3(.132,.039,.019),vec3(.56,.212,.081),id);
 clay=mix(clay,vec3(.36,.25,.17),smoothstep(.55,.98,b)*.8);
 vec3 base=mix(vec3(.42,.345,.262),clay,brick)*(.17+.54*m+.45*grain+.49*fine);
 float oc=.41+.59*smoothstep(-2.,11.,d);
 vec3 lit=vec3(.19,.23,.29)+vec3(1.45,1.13,.78)*max(0.,dot(normal,L))*sun;
 if(inside)lit=vec3(.065,.078,.098)+vec3(.43,.37,.24)*exp(-.042*(length(w)-585.));
 // Lichen in damp mortar.
 float moss=smoothstep(.91,1.33,n(p*.041+grain*.14)+.44*b+.3*fine-.021*d);
 base=mix(base,vec3(.096,.115,.033)*(.24+1.5*fine),moss);
 return base*lit*oc;
}
// Parametric runners, measured along the arch and two lateral shoots.
vec2 path(int k,float s){
 if(k==2)return origin+vec2(-cos(.994),sin(.994))*(608.+s)+vec2(sin(s*.049)*5.,0);
 if(k==3)return vec2(751.+sin(.027*s)*15.+.06*s+6.*sin(t)*s/400.,461.-s);
 float R=k==0?830.:595.;
 float a=.096+s/R;
 return origin+vec2(-cos(a),sin(a))*(R+6.*sin(s*.037)+3.*sin(s*.082)+14.*sin(s*.013));
}
void leaf(vec2 root,vec2 dir,float len,float h,float youth){
 vec2 side=ort(dir),v=p-root;
 float shade=length(v+L.xy*len*.32-dir*len*.36);
 col*=1.-.69*(1.-smoothstep(.21,.67,shade/len))*smoothstep(0.,10.,len);
 if(dot(v,v)>sq(len*1.14+13.))return;
 vec2 q=vec2(dot(v,side),dot(v,dir))/len;
 q.x-=.24*(h-.5)*q.y*q.y;
 q.x/= .58+.48*fract(h*38.);
 q.y+=.15*q.x*sin(7.*h)+.12*q.x*q.x;
 float r=length(q),a=abs(atan(q.x,q.y+.00001));
 float sector=floor(a/.94+.5);
 float offset=a-sector*.94;
 float wing=.57+.28*fract(7.3*h)+sign(q.x)*.05;
 float heel=.32+.24*fract(11.2*h);
 float extent=sector<.5?1.:sector<1.5?wing:heel;
 float valley=(sector+sign(offset)*.5<1.?wing:heel)*(.61+.27*fract(h*15.));
 float k=abs(offset)/.47;
 float radius=mix(extent,valley,.74*sqrt(k)+.26*k*k);
 radius+=.017*sin(16.*a+31.*h)+.009*sin(39.*a+h*8.);
 radius*=1.-smoothstep(2.02,2.48,a);
 float sd=(r-radius)*len;
 if(abs(sd)<5.)sd+=(n(q*43.)-.5)*1.7;
 col*=1.-.31*(1.-smoothstep(-8.,14.,sd));
 if(sd>px||a>2.49)return;
 float speck=n(q*58.+h*12.);
 float vein=sin(offset)*r,along=cos(offset)*r;
 float ribs=9.*(along-.77*abs(vein)-.3*vein*vein)+h+.135*sin(29.*vein);
 float lat=abs(fract(ribs)-.5);
 float mid=1.-smoothstep(.002,.012+px*.006,abs(vein));
 float net=(1.-smoothstep(.0,.12,lat))*(1.-smoothstep(.04,.22,abs(vein)));
 float fold=.72*vein*exp(-abs(vein)*15.)*21.;
 float g=n(q*13.+h*8.);
 vec3 N=normalize(vec3(side*((h-.5)*1.1+fold*sign(q.x)+q.x*.86+.17*sin(12.*q.y+h*18.))+dir*(.85*q.y-.45+.21*sin(8.*along))+side*.07*sin(ribs*6.283)+.19*(g-.5)+.1*(speck-.5),1));
 float diffuse=max(0.,dot(N,L));
 float wax=pow(max(0.,dot(N,normalize(L+vec3(0,0,1)))),48.);
 vec3 albedo=mix(vec3(.018,.085,.035),vec3(.115,.245,.018),sat(youth*.95+.27*h));
 albedo*=.60+.5*g+.29*speck;
 albedo=mix(albedo,vec3(.43,.51,.19),(.33*mid+.11*net)*(1.-.65*r));
 vec3 c=albedo*(vec3(.21,.33,.41)+vec3(1.65,1.47,.74)*diffuse*sun)+vec3(.17,.21,.23)*wax*sun;
 if(uLightMode==3)c+=albedo*vec3(2.1,1.5,.45)*(.95-.55*mid);
 c+=vec3(.095,.12,.022)*(1.-smoothstep(.0,1.9,abs(sd)))*sun;
 // Dew lens with meniscus and sky reflection
 vec2 bead=q-vec2(.22*sin(h*46.),.27+.29*fract(h*9.));
 vec2 lens=(side*bead.x+dir*bead.y)/(.013+.036*fract(37.*h));
 float rr=dot(lens,lens);
 if(rr<1.6&&h>.36){
   float z=sqrt(max(0.,1.-rr));
   float pin=pow(max(0.,dot(vec3(lens,z),normalize(L+vec3(0,0,1)))),42.);
   vec3 drop=c*(.45+.84*z+1.6*max(0.,-dot(lens,L.xy)))+vec3(.1,.16,.18)*sq(1.-z)+vec3(2.3)*pin;
   c=mix(c*(.52+.48*smoothstep(1.,1.6,rr)),drop,1.-smoothstep(.75,1.1,rr));
 }
 col=mix(col,c,smoothstep(-px,px,-sd));
}
void runner(int k,float end,float spacing){
 vec2 v=p-origin;
 float s=k==3?461.-p.y:k==2?dot(v,vec2(-cos(.994),sin(.994)))-608.:(atan(v.y,-v.x)-.096)*(k==0?830.:595.);
 float reach=k>1?139.:187.;
 if(s< -reach||s>end+reach)return;
 if(k<2&&abs(length(v)-(k==0?830.:595.))>reach+23.)return;
 if(k==3&&abs(p.x-764.)>161.)return;
 float u=clamp(s,0.,end);
 vec2 at=path(k,u);
 if(length(p-at)>reach+26.)return;
 if(length(p-at)<36.){
 vec2 tang=normalize(path(k,u+1.)-at);
 float across=dot(p-at,ort(tang));
 float d=s<0.||s>end?length(p-at):abs(across);
 float width=(k==0?6.:k==1?8.:4.)*(1.-.83*u/end);
 if(k!=3&&u>1.&&u<end-3.){
   float foot=u*.154+.25*n(vec2(u*.09,1.));
   float size=(5.+13.*hash(vec2(floor(foot),2.)))*width*.14;
   float hair=abs(fract(foot)-.5+.2*sin(.6*across+floor(foot)));
   col=mix(col,vec3(.062,.032,.012),.76*(1.-smoothstep(.02,.19,hair))*(1.-smoothstep(.52,1.,d/size)));
 }
 col*=.28+.72*smoothstep(0.,width+10.,d);
 width*=.96+.12*n(vec2(.18*u,1.));
 col=mix(col,mix(vec3(.033,.019,.009),vec3(.31,.22,.056),sat(.78-.61*d/width+.23*dot(p-at,L.xy)/width+.17*n(p*.63))),1.-smoothstep(width-px,width+px,d));
 }
 float span=sqrt(max(0.,reach*reach-sq(max(0.,length(p-at)-52.))))*1.14;
 int lo=max(0,int(floor((s-span)/spacing)));
 int hi=int(floor(min(s+span,end)/spacing));
 for(int i=lo;i<=hi;i++){
 float j=float(i);
 float h=hash(vec2(j,float(k)+22.)),f=hash(vec2(j,9.+float(k)));
 float z=(j+.38*h)*spacing;
 float grow=smoothstep(0.,95.,end-z);
 if(z<0.||grow<.01)continue;
 vec2 node=path(k,z);
 float len=(69.+h*55.)*grow*(k>1?.72:1.)*(1.-.56*uOpen);
 if(dot(p-node,p-node)>sq(1.55*len+13.))continue;
 float signSide=mod(j,2.)*2.-1.;
 vec2 axis=normalize(path(k,z+2.)-node);
 vec2 dir=normalize(ort(axis)*signSide+axis*(1.65*f-.64+.12*sin(t+z*.028)));
 vec2 pet=dir*len*.36;
 vec2 delta=p-node;
 float dist=length(delta-pet*sat(dot(delta,pet)/dot(pet,pet)));
 col=mix(col,vec3(.146,.088,.023)*(.74+.53*sun),1.-smoothstep(.5,2.1,dist));
 leaf(node+pet,normalize(dir+vec2(0,-.42)+axis*(h-.52)),len,h,smoothstep(.62,1.,z/end));
 }
}
void main(){
 px=900./uResolution.y;
 p=gl_FragCoord.xy*px;
 if(uCamMode==1){px/=2.5;p=(p-vec2(600,450))/2.5+vec2(385,402);}
 t=6.2831853*fract(uTime/3.);
 L=normalize(uLightMode==2?vec3(.98,.26,.13):uLightMode==3?vec3(.1,.8,-.55):vec3(-.54,.61,.75));
 sun=.22+1.13*smoothstep(.29,.78,n(p*.004+vec2(.04*sin(t),0))+.25*n(p*.016)-.13);
 col=wall();
 float growth=.5-.5*cos(t);
 runner(0,840.+598.*growth,55.);
 runner(2,131.+224.*growth,39.);
 runner(3,36.+365.*growth,41.);
 runner(1,860.+378.*growth,49.);
 vec2 uv=gl_FragCoord.xy/uResolution-.5;
 vec3 x=col*(1.13-1.39*dot(uv,uv));
 x=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
 x=pow(x,vec3(.45455));
 if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
 fragColor=vec4(x,1);
}
