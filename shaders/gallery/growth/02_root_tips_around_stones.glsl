#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define V vec2
#define S smoothstep
float sat(float a){return clamp(a,0.,1.);}
float hash(V x){
 uvec2 b=uvec2(ivec2(x))*uvec2(1597334677u,3812015801u);
 uint h=(b.x^b.y)*2246822519u; h=(h^(h>>15))*3266489917u;
 return float(h^(h>>16))*2.3283064e-10;
}
float n(V p){
 V i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+V(1,0)),f.x),mix(hash(i+V(0,1)),hash(i+1.),f.x),f.y);
}
V p,q;float aa,phase;
vec3 L,H;
float grain,chip,cloud;
vec3 soil;
// Overlapping clasts in three independent size bands.
void gravel(float scale,float amount){
 V x=p*scale+V(chip,n(p*94.)-.5)*.076;
 float best=2.,id=0.; V d=V(0);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
 V k=V(i,j),c=floor(x)+k;
 float r=hash(c);
 V v=(fract(x)-k-.18-.64*V(hash(c+43.),hash(c-62.)))*V(1.,1.24)/(0.19+.47*r);
 float f=dot(v,v);
 if(f<best){best=f;id=r;d=v;}
 }
 float z=sqrt(max(.0,1.-best));
 float dif=sat(dot(vec3(d,z),L));
 vec3 rock=mix(vec3(.045,.024,.019),vec3(.31,.148,.06),fract(id*43.));
 soil=mix(soil,rock*(.12+1.29*dif)*(.26+.74*z),amount*(1.-S(.76,1.07,best+chip*.65+.15*grain)));
}
float sd=1.,height=0.,stoneId; V face;
void stone(V center,V radius,float tilt,float id){
 V v=p-center;
 v=mat2(1.,-tilt,tilt,1.)*v/radius;
 float r=length(v)+.15*cloud+.042*chip+.009*grain+.114*clamp(v.x*v.y*v.y,-.6,.6)+.063*(n(p*22.)-.5);
 float dist=(r-1.)*radius.y;
 if(dist<sd){sd=dist;face=normalize(v+V(.00001))*min(r,1.);stoneId=id;height=radius.y*sqrt(max(0.,1.-r*r));}
}
float dist=.3,width=.001,along=0.,across=0.,opacity=1.,tip=0.;
V axis=V(0,1);
V bez(V a,V b,V c,V d,float t){
 float r=1.-t;
 return a*r*r*r+3.*t*r*(b*r+c*t)+d*t*t*t;
}
// Each child starts at a fixed parameter on its parent. Only the distal
// section cycles. Clamp projection to the moving front for a rounded cap.
void grow(V a,V b,V c,V e,float w,float end,float start,float span,float delay){
 // Dilate the cubic hull for hairs and contact shadow.
 V gap=max(min(min(a,b),min(c,e))-q,q-max(max(a,b),max(c,e)));
 if(max(gap.x,gap.y)>w+min(dist,.036+w*4.))return;
 float t=fract(phase+delay);
 float front=mix(start,1.,S(.0,.79,t)*(1.-S(.81,1.,t)));
 front=mix(front,1.,uOpen);
 float fade=mix(1.-S(.80,1.,t),1.,uOpen);
 if(span==0.){front=1.;fade=1.;}
 V prev=a;
 for(int i=1;i<=18;i++){
 float s=float(i)/18.,r=1.-s;
 V next=r*r*r*a+3.*s*r*(r*b+s*c)+s*s*s*e;
 V v=next-prev,u=q-prev;
 float f=min(sat(dot(u,v)/dot(v,v)),sat(front*18.-float(i-1)));
 float h=(float(i-1)+f)/18.;
 float g=(front-h)*span;
 float alpha=mix(1.,fade,S(start,start+.047,h));
 float radius=mix(w,end,h)*(.55+.45*alpha);
 if(span>0.)radius*=1.-.41*exp(-max(g,0.)*82.);
 V delta=u-v*f;
 float m=length(delta)-radius;
 if(m<dist && alpha>.001){
 dist=m;width=radius;axis=normalize(v);
 across=dot(delta,V(axis.y,-axis.x))/radius;
 along=h;opacity=alpha;tip=span==0.?1.:g;
 }
 if(s>=front)break;
 prev=next;
 }
}
vec3 film(vec3 x){return sqrt(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.));}
void main(){
 phase=fract(uTime/3.);
 V uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*V(1,-1);
 p=uv+V(0,.5);aa=1./uResolution.y;
 if(uCamMode==1){p=uv*.4+V(-.164,.538);aa*=.4;}
 L=normalize(uLightMode==2?vec3(1,-.27,.14):uLightMode==3?vec3(.16,-1,-.34):vec3(-.59,-.84,.72));
 H=normalize(L+vec3(0,0,1));
 grain=n(p*654.)-.5;chip=n(p*171.)-.5;cloud=n(p*12.)-.5;
 float dust=n(p*44.)-.5;
 q=p+V(.007*cloud+.0028*dust+.00065*chip,.004*dust+.001*chip);
 soil=vec3(.034,.017,.011);
 gravel(10.,.87);gravel(28.,.71);gravel(73.,.48);
 soil*=max(.13,.85+cloud+dust*.86+chip*.63+grain*.8);
 stone(V(.015,.487),V(.226,.168),-.22,1.);
 stone(V(-.411,.598),V(.144,.122),.38,2.);
 stone(V(.367,.221),V(.152,.109),.36,3.);
 stone(V(.254,.867),V(.179,.102),-.4,4.);
 stone(V(-.165,.902),V(.097,.079),.14,5.);
 stone(V(-.57,.182),V(.091,.077),-.31,6.);
 stone(V(.615,.567),V(.107,.186),.25,7.);
 V slope=face+V(chip,dust)*.28+V(grain,n(p*290.)-.5)*.33;
 vec3 N=normalize(vec3(slope,sqrt(max(.001,1.-dot(face,face)))));
 float light=sat(dot(N,L));
 vec3 base=mix(vec3(.084,.118,.137),vec3(.215,.144,.096),fract(stoneId*.91+.14));
 vec3 rock=base*(.87+.64*cloud+.62*dust+.33*chip+.56*grain)*(.18+1.25*light)+.15*pow(sat(dot(N,H)),18.);
 float vein=abs(sin((24.+stoneId*8.)*p.y+(39.-stoneId*15.)*p.x+2.8*cloud+.72*dust+.22*chip));
 rock*=.76+.48*cloud+.24*chip+.53*(1.-S(.0,.091,vein));
 rock+=vec3(.097,.082,.042)*S(.27,.46,grain)*S(.04,.33,chip);
 rock*=.26+.74*S(0.,.081,height);
 soil*=.18+.82*S(0.,.055,sd);
 vec3 color=mix(soil,rock,1.-S(-aa,aa,sd));
 grow(V(-.165,-.06),V(-.16,.09),V(-.035,.088),V(-.065,.277),.026,.017,0.,0.,0.);
 grow(V(-.065,.273),V(-.096,.347),V(-.213,.33),V(-.224,.545),.018,.011,0.,0.,0.);
 grow(V(-.224,.542),V(-.228,.70),V(-.025,.622),V(-.048,.95),.011,.004,.38,.47,.22);
 grow(V(-.068,.254),V(.04,.363),V(.202,.201),V(.25,.451),.014,.009,0.,0.,0.);
 grow(V(.25,.45),V(.255,.60),V(.065,.632),V(.097,.825),.009,.004,.245,.43,.118);
 grow(bez(V(-.165,-.06),V(-.16,.09),V(-.035,.088),V(-.065,.277),0.41),V(-.32,.155),V(-.216,.385),V(-.514,.427),.012,.003,.69,.52,.23);
 grow(bez(V(-.065,.273),V(-.096,.347),V(-.213,.33),V(-.224,.545),0.89),V(-.287,.705),V(-.274,.632),V(-.49,.816),.006,.0018,.16,.39,-.16);
 grow(bez(V(-.224,.542),V(-.228,.70),V(-.025,.622),V(-.048,.95),0.32),V(-.184,.769),V(-.277,.725),V(-.285,.965),.0035,.001,.16,.35,.02);
 grow(bez(V(-.068,.254),V(.04,.363),V(.202,.201),V(.25,.451),0.81),V(.284,.437),V(.52,.28),V(.44,.637),.0055,.0019,.11,.42,.18);
 grow(bez(V(-.165,-.06),V(-.16,.09),V(-.035,.088),V(-.065,.277),0.31),V(.07,.081),V(.12,.213),V(.165,-.05),.006,.0015,.26,.43,-.21);
 grow(bez(V(.25,.45),V(.255,.60),V(.065,.632),V(.097,.825),0.18),V(.394,.58),V(.261,.764),V(.514,.737),.005,.0012,.17,.41,.08);
 grow(bez(bez(V(-.165,-.06),V(-.16,.09),V(-.035,.088),V(-.065,.277),.41),V(-.32,.155),V(-.216,.385),V(-.514,.427),0.4),V(-.428,.251),V(-.30,.06),V(-.475,.017),.004,.001,.12,.4,.14);
 grow(bez(bez(V(-.165,-.06),V(-.16,.09),V(-.035,.088),V(-.065,.277),.41),V(-.32,.155),V(-.216,.385),V(-.514,.427),0.63),V(-.46,.293),V(-.55,.4),V(-.591,.691),.0032,.001,.24,.51,-.05);
 grow(bez(V(-.065,.273),V(-.096,.347),V(-.213,.33),V(-.224,.545),.55),V(-.267,.407),V(-.347,.376),V(-.382,.472),.004,.001,.37,.22,.19);
 grow(bez(V(-.068,.254),V(.04,.363),V(.202,.201),V(.25,.451),.43),V(.137,.257),V(.101,.123),V(.243,.083),.0038,.0009,.28,.3,.06);
 grow(bez(V(-.224,.542),V(-.228,.70),V(-.025,.622),V(-.048,.95),.29),V(-.236,.785),V(-.369,.728),V(-.40,.974),.003,.001,.12,.38,.27);
 float mask=opacity*(1.-S(-aa*.76,aa*.76,dist));
 float side=dot(L.xy,V(axis.y,-axis.x))*clamp(across,-1.,1.);
 color*=1.-opacity*(.83-.10*side)*exp(-max(dist,0.)/(.002+width*(.93-.62*side)));
 if(dist<.034){
 float strand=along*0.41;
 float reach=max(.0,dist);
 float hairs=0.;
 for(int i=0;i<3;i++){
 float u=strand*(93.+float(i)*41.)+float(i)*3.65-reach*(21.+float(i)*29.+cloud*68.)+dust*1.3+.19*chip;
 float seed=hash(V(floor(u),i));
 float len=.003+.029*seed*seed;
 hairs+=sat(.00069/aa)*(1.-S(.0,max(.09,aa*153.),abs(fract(u)-.24-.52*fract(seed*21.))))*(1.-S(.001,len,reach))*S(.006,.036,tip);
 }
 color+=vec3(.205,.124,.064)*hairs*(1.-mask)*opacity*S(-.01,.005,sd)*(.65+.55*dust)*(1.-S(.0101,.017,width));
 if(mask>0.){
 float x=clamp(across,-1.,1.),z=sqrt(max(.0,1.-x*x));
 vec3 R=vec3(V(axis.y,-axis.x)*x,z);
 float fib=n(V(x*9.+dust,along*14.));
 float fresh=exp(-max(tip,0.)*18.);
 vec3 bark=mix(vec3(.51,.205,.057),vec3(1.12,.789,.392),sat(fresh+1.-width*44.+.32*cloud));
 vec3 root=bark*(.7+.44*fib+.17*grain)*(.29+.91*sat(dot(R,L))+.21*z)+.32*pow(sat(dot(R,H)),22.);
 root*=.66+.44*cloud+.28*dust+.18*fib;
 float grit=S(.09,.44,grain+.31*chip+.52*dust)*S(.34,1.,abs(x));
 root=mix(root,soil,.66*grit*(1.-fresh));
 root+=vec3(.31,.16,.055)*fresh*(.48+.52*z);
 color=mix(color,root,mask);
 }
 }
 // A cool recess beneath a diagonal shaft of warm light.
 float beam=exp(-6.*(p.x-.43*p.y+.22)*(p.x-.43*p.y+.22));
 color*=mix(vec3(.42,.52,.66),vec3(1.19,1.09,.95),beam);
 color*=1.06-S(.12,.91,length(uv))*.81;
 color=film(color*1.13+vec3(.003,.0038,.005));
 if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
 fragColor=vec4(color,1.);
}
