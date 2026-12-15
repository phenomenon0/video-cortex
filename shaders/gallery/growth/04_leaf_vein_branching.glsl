#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
#define S smoothstep
float sat(float v){return clamp(v,0.,1.);}
vec2 hash(vec2 p){
 uvec2 q=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 q=(q^q.yx>>16u)*uvec2(2246822519u,3266489917u);
 return vec2(q^(q.yx>>15u))*2.32830644e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 // Four lattice corners in one integer vector.
 uvec2 k=uvec2(ivec2(i));
 uvec4 h=(k.x+uvec4(0,1,0,1))*1597334677u+(k.y+uvec4(0,0,1,1))*3812015801u;
 h=(h^(h>>16u))*2246822519u;
 vec4 r=vec4(h)*2.32830644e-10;
 return mix(mix(r.x,r.y,f.x),mix(r.z,r.w,f.x),f.y)-.5;
}
float cell(vec2 p){
 vec2 a=floor(p),b=p-a;
 float d=9.,e=9.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
 vec2 o=vec2(i,j),v=o+.12+.76*hash(a+o)-b;
 float r=dot(v,v);e=min(e,max(d,r));d=min(d,r);
 }
 return sqrt(e)-sqrt(d);
}
vec3 forest(vec2 p){
 float light=exp(-3.*dot(p-vec2(-.34,.43),p-vec2(-.34,.43)));
 float f=noise(p*3.)+.6*noise(7.*p)+.25*noise(15.*p);
 vec3 c=mix(vec3(.002,.013,.019),vec3(.13,.22,.073),light*light)*exp2(3.*f);
 for(int i=0;i<3;i++){
 vec2 q=p*(3.+float(i)*2.7)+float(i)*12.8;
 vec2 h=hash(floor(q));
 float r=length(fract(q)-.32-.36*h);
 c+=mix(vec3(.018,.07,.075),vec3(.5,.34,.105),light)*S(.65,1.,h.x)*(1.-S(.08,.33,r))*(.3+h.y);
 }
 return c;
}
vec3 film(vec3 x){
 x=max(x,.0018);
 return sqrt((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14));
}
void main(){
 float t=6.2831853*fract(uTime/3.);
 float g=mix(.5-.5*cos(t+.46),1.,uOpen);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float zoom=uCamMode==1?2.5:1.;
 vec2 p=uv/zoom;
 
 float a=.563+.022*sin(t);
 vec2 q=mat2(cos(a),-sin(a),sin(a),cos(a))*p;
 float len=1.39+.13*g;
 float px=1./(len*zoom*uResolution.y);
 q.x+=.82;
 q/=len;
 // Beads pinned to the expanding epidermis. Sample underlying tissue through a cap.
 float w=.65+.35*g; float stretch=w*(1.+sign(q.y)*(.06+.038*cos(t+4.*q.x)));
 vec2 mat=vec2(q.x,q.y/stretch);
 // Spatial partition for cap footprints and their contact shadows.
 vec3 c;
 if(mat.y>0.) c=mat.x>.55?vec3(.782,.037,.009):
 (mat.x-.6*mat.y<.323?vec3(.376,.123,.013):vec3(.405,.105,.005));
 else if(mat.x<.45)c=vec3(.294,-.074,.016);
 else if(mat.x<.55)c=vec3(.526,-.12,.004);
 else c=mat.x-.41*mat.y<.671?vec3(.611,-.068,.022):vec3(.653,-.085,.007);
 float radius=c.z;
 vec2 drop=(mat-c.xy)*vec2(1.,stretch);
 vec2 cap=drop/radius;
 cap.y*=1.+.09*sin(c.x*103.);
 cap.x+=.065*cap.y*cos(84.*c.x);
 float rho=length(cap);
 float water=1.-S(1.-px/radius,1.+px/radius,rho);
 q-=water*drop*(.38+.37*min(1.,rho*rho));
 float x=q.x;
 q.y-=x*(1.-x)*(.29-.31*x+.046*sin(t))+.011*sin(8.*x);
 float side=sign(q.y);
 q.y/=w*(1.+side*(.06+.038*cos(t+4.*x)));
 float y=abs(q.y);
 float width=.266*sqrt(max(0.,4.*x*(1.-x)))*(1.34-1.18*x);
 float n=noise(q*16.),m=noise(q*52.),h=noise(q*145.);
 width*=1.+.065*n+.014*m;
 float v=y/max(.001,width);
 float s=(x-y*(.27+1.54*y))/(1.+.64*y);
 float id=s*10.6+side*.19+.27*noise(vec2(s*7.,side))+.32*noise(q*6.);
 float tooth=fract(3.*id+.17*m);
 float edge=width-y-width*(.029+.024*n)*max(.32-tooth,(tooth-.32)*.47)*2.+.0012*h;
 edge=min(edge,1.-x);
 float trunk=.012*sat(1.-x)+.0008;
 edge=max(edge,min(trunk-y,1.-x));
 float aa=px*1.25;
 vec3 bg=vec3(0.);
 if(edge<aa) bg=forest(p+.022*vec2(sin(t),cos(t)));
 vec3 col=bg;
 if(edge> -aa){
 float f=id+(.038*m+.014*h+.132*n)*S(0.,.07,y);
 float d=abs(fract(f+.5)-.5);
 float reach=g*1.24+.26-.43*s+.08*n;
 float bud=1.-S(reach-.12,reach+.05,v);
 float flush=bud*S(reach-.29,reach-.08,v)*(1.-S(.86,1.,g));
 float r=(.041+.016*n+.005*m)*(1.-.71*sat(v))*(1.16-.53*x);
 float b=d/max(.003,r);
 float mid=y/trunk;
 float rib=(1.-S(.44,1.12+aa*10./r,b))*bud;
 float stem=1.-S(.72,1.06+aa/trunk,mid);
 float tier=y*36.-d*(1.34+.47*n)+.24*m+.073*h+.68*n+.82*s;
 float twig=abs(fract(tier+.5)-.5);
 float branch=(1.-S(.008,.048+aa*25.,twig))*(1.-S(.13,.54,d))*bud*S(.015,.05,y);
 vec2 z=q+vec2(.006*m+.0016*h,.006*n+.0028*h);
 float lace=cell(z*105.);
 float tiny=noise(z*485.);
 float net=(1.-S(.0,.065+min(.075,px*49.),lace))*bud*(.84+.32*m);
 // Thin walls and pigment inclusions vary independently of the major ridges.
 float relief=.0016*bud*cos(6.283*f)+.007*noise(q*8.)+.002*n+.00055*m+.00014*h+
 .0038*exp(-2.*b*b)*bud+.008*exp(-1.55*mid*mid)+.00033*branch+.00009*net;
 vec3 N=normalize(vec3(-dFdx(relief)/px,-dFdy(relief)/px+side*.22,1.));
 vec3 L=normalize(uLightMode==2?vec3(.94,.26,.12):vec3(-.52,.71,.47));
 float diff=sat(dot(N,L));
 float gloss=pow(sat(dot(N,normalize(L+vec3(0,0,1)))),32.);
 float sky=sat(.41+p.y-.48*p.x+.69*noise(p*4.+.18*sin(t))+.13*n);
 if(uLightMode==3)sky=.82+.18*sky;
 if(uLightMode==2)sky*=.18;
 float vein=max(max(stem,rib*.87),max(branch*.55,net*.34));
 float mottled=exp2(.95*m+.6*h+.55*noise(q*330.)+.31*noise(q*740.)+.27*tiny+.084);
 vec3 flesh=mix(vec3(.004,.063,.037),vec3(.49,.68,.023),sky*sky);
 flesh*=mottled*(.71+.45*diff+.057*bud*cos(6.283*f));
 vec3 sap=mix(vec3(.12,.32,.076),vec3(1.28,1.16,.24),sky)*(.6+.75*diff);
 vec3 leaf=mix(flesh,sap,vein)+vec3(.84,.62,.073)*flush*(rib+.24*branch);
 leaf+=vec3(.17,.24,.22)*gloss*(.33+h*.47);
 leaf+=vec3(.69,.68,.15)*exp(-max(0.,edge)*680.)*(.22+sky);
 leaf*=1.-.32*exp(-abs(mid-1.12)*2.)-.17*bud*exp(-abs(b-1.3));
 leaf*=1.+stem*(.068*sin(18.*mid+1.4*m+2.*n)+.07*h);
 float fleck=S(.31,.49,tiny+.44*m+.31*n)*(1.-vein);
 leaf=mix(leaf,vec3(.28,.113,.012)*(.45+sky),fleck*.29);
 leaf+=vec3(.12,.16,.046)*S(.37,.49,h+.34*tiny)*net;
 if(rho<2.3){
 vec2 k=mat2(cos(a),sin(a),-sin(a),cos(a))*cap;
 vec2 sun=normalize(L.xy+vec2(.23*sin(c.x*66.),.14*cos(c.x*91.)));
 if(uLightMode==3)sun=vec2(-.8,.6);
 float sh=length(k+.46*sun);
 vec3 through=leaf*(.33+.7*S(-.45,.72,-dot(k,sun)));
 vec3 normal=vec3(k,sqrt(max(.0,1.-rho*rho)));
 vec3 reflectDir=reflect(vec3(0,0,-1),normal);
 float spec=pow(sat(dot(normal,normalize(L+vec3(0,0,1)))),150.);
 vec3 glass=through+vec3(1.,1.,.76)*spec*4.;
 glass+=vec3(.31,.53,.51)*S(.34,.95,reflectDir.y+.37*reflectDir.x)*(.64+.44*m+.4*n);
 glass+=vec3(.75,.89,.35)*exp(-13.*abs(rho-.755))*S(.32,.78,-dot(k,sun))*(.92+1.2*h);
 glass=mix(glass,vec3(.02,.055,.026),S(.81,1.,rho)*.88);
 leaf*=.32+.68*S(.53,1.66,sh);
 leaf+=vec3(.82,.93,.26)*exp(-8.*length(k+1.09*sun));
 glass+=vec3(.43,.63,.31)*S(.83,.99,rho)*sat(dot(k,sun));
 leaf=mix(leaf,glass,water);
 }
 col=mix(bg,leaf,S(-aa,aa,edge));
 }
 col=film(col);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
