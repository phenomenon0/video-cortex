#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
float sat(float v){return clamp(v,0.,1.);}
float sq(float v){return v*v;}
float H(vec2 p){
 vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
 q+=dot(q,q.yzx+33.33); return fract((q.x+q.y)*q.z);
}
float N(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(H(i),H(i+vec2(1,0)),f.x),mix(H(i+vec2(0,1)),H(i+1.),f.x),f.y);
}
float F(vec2 p){return .54*N(p)+.27*N(p*2.13)+.13*N(p*4.51)+.06*N(p*9.8);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 L;
float g,lift,spread,leaf,root,aa;
vec2 bud;
vec3 sky(vec2 p){
 vec2 q=p+vec2(.012*g,.01*lift);
 float f=F(q*3.)+.3*F(q*9.);
 vec3 c=mix(vec3(.004,.018,.023),vec3(.058,.144,.104),sq(f));
 float sun=exp(-2.7*dot(q-vec2(-.66,.92),q-vec2(-.66,.92)));
 c+=sun*vec3(.78,.47,.13)*sq(f);
 for(int i=0;i<3;i++){
 vec2 v=q*(3.+float(i)*2.1)+float(i)*34.;
 float h=H(floor(v));
 float d=length(fract(v)-.5+.27*(vec2(h,fract(h*17.))-.5));
 c+=vec3(1.,.86,.43)*(.07+sun)*sq(sq(h))*(1.-S(.11,.35,d))*.19;
 }
 return c*(.1+.9*S(-.12,.52,p.y));
}
float ridge(float x){return .034+.12*(F(vec2(x*4.,3.))-.5)+.036*N(vec2(x*48.,4.))+.065*exp(-17.*x*x)*lift;}
vec3 earth(vec2 p,float y){
 float a=F(p*9.),b=F(p*42.),c=N(p*175.),d=N(p*429.);
 float h=.55*a+.48*b+.19*c+.13*d;
 vec3 col=mix(vec3(.024,.012,.009),vec3(.31,.146,.061),S(.32,.99,h));
 float face=sat(.38+dot(vec2(N(p*175.+vec2(.37,0))-c,N(p*175.+vec2(0,.37))-c),L.xy)*2.1);
 col*= (.09+.75*face)*(.22+.93*S(-.75,.08,y))*(.3+1.4*b);
 col+=vec3(.32,.24,.17)*S(.78,.98,d)*S(.52,.84,b)*face;
 return col;
}
float axis(float t){return -.057+.056*sin(9.*t)+.023*sin(17.*t)-.009*sin(33.*t); }
// Angular soil aggregates, nested at independent depths
vec3 stones(vec3 c,vec2 p,float scale,float level,float y){
 vec2 q=p*scale+level*31.;
 vec2 i=floor(q),v=fract(q)-.5;
 float id=H(i),j=H(i+23.9);
 
 float bury=y;
 
 v-=.25*(vec2(id,j)-.5);
 float top=.024-.055*uOpen;
 if(j<.23 || dot(v,v)>.244)return c;
 vec2 r=rot(6.28*id)*v;
 r.y*=1.+.78*j;
 float f=F(q*5.);
 float radius=.125+.177*j;
 float d=length(r)/radius+.64*(f-.5);
 float edge=min(.34,aa*scale/radius);
 float z=sqrt(max(0.,1.-d*d));
 vec3 n=normalize(vec3(v/radius,z)+.68*(vec3(N(q*14.),N(q*21.),f)-.5));
 float k=sat(dot(L,n));
 vec3 tint=mix(vec3(.045,.021,.015),vec3(.34,.169,.069),id*id);
 vec3 rock=tint*(.14+1.45*k)*(.39+f+N(p*370.)*.38);
 rock+=vec3(.35,.29,.22)*pow(sat(dot(normalize(L+vec3(0,0,1)),n)),21.)*sq(j);
 rock*=.24+.76*S(-.7,.06,bury);
 c*=.36+.64*S(.85,1.45,d);
 return mix(c,rock,(1.-S(1.-edge,1.+edge,d))*(1.-S(top-.026,top+.01,bury)));
}
vec3 plant(vec3 c,vec2 p){
 float t=max(0.,-.177-p.y);
 float x=axis(t);
 if(t>.018)for(int i=0;i<12;i++){
 float id=float(i),s=mod(id,2.)*2.-1.,h=H(vec2(id,3.));
 float start=.045+id*.049+.032*h;
 float u=s*(p.x-axis(start));
 if(u<-.006||u>.44||t<start-.065||t>start+.51)continue;
 float v=t-start;
 float len=min(.11+.32*h,.53*(.79-start)+.03)*S(start,start+.32,.85*root);
 float dist=abs(v-u*(.28+h*.39)-u*u*.94-(.009*sin(u*49.+id)+.004*sin(u*86.+id)+.042*sin(u*13.+id))*S(0.,.06,u));
 // Fine branchlets grow behind each advancing tip.
 if(u>.025 && u<len+.09){
   float branch=.049+.055*h;
   float along=u-branch;
   float thread=abs(v-branch*(.28+h*.39)-branch*branch*.94
     -(.009*sin(branch*49.+id)+.004*sin(branch*86.+id)+.042*sin(branch*13.+id))
     -along*(1.48+.55*h)-.006*sin(along*93.));
   float end=min(.11,.32*(len-branch));
   c=mix(c,vec3(.49,.32,.14),.69*(1.-S(.0,.003+aa*2.,thread))*S(.0,.007,along)*(1.-S(max(.0,end-.05),max(.001,end),along)));
 }
 float w=.011*(1.-sat(u/(len+.001)));
 float m=(1.-S(w,w+aa,dist*.78))*S(-aa,aa,u)*(1.-S(len,len+aa,u))*S(.0,.02,len);
 c*=1.-.49*exp(-dist*69.)*S(.0,.04,u)*(1.-S(len,len+.025,u));
 c=mix(c,vec3(.76,.49,.21)*(.22+.68*sat(1.-dist/(w+.001))),m*S(.0,.04,t));
 }
 float z=sat((p.y+.177)/(max(.00001,bud.y+.177)));
 x=mix(x,bud.x,z*z*(3.-2.*z))+.116*sin(3.14159*z)*lift-.11*sin(6.283*z)*exp(-z*4.)*lift;
 float r=(.046+.006*z-.032*t-.01*S(.0,.16,t)+.002*sin(p.y*44.))*(1.-S(.703*root,.703*root+.054,t));
 float dx=(p.x-x)/max(.001,r);
 float k=sqrt(max(0.,1.-dx*dx));
 float light=sat(dot(vec3(dx,0.,k),L));
 vec3 base=mix(vec3(.94,.66,.32),vec3(.34,.69,.067),S(-.17,.24,p.y));
 vec3 col=base*(.18+.77*light+.14*k+.15*N(vec2(dx*14.,p.y*9.)))+vec3(.56,.36,.08)*sq(1.-k);
 float mask=max(abs(p.x-x)-r,max(t-.703*root-.05,p.y-bud.y));
 c*=1.-.69*exp(-max(mask,0.)*24.)*(1.-S(-.08,.08,p.y));
 col*=(.37+.63*S(-.07,.12,p.y)+.35*S(.15,.45,t))*(1.-.63*exp(-abs(p.y-bud.y)*18.));
 float soilShadow=F(p*34.);
 col*=mix(.38+soilShadow,.95,S(-.18,.14,p.y)+.3*uOpen);
 col+=vec3(.21,.22,.11)*sq(k)*sq(light)*N(vec2(dx*43.,p.y*14.));
 return mix(c,col,1.-S(-aa,aa,mask));
}
vec3 blade(vec3 c,vec2 p,float s){
 vec2 q=p-bud-vec2(0.,.128*leaf);
 q.x*=s;
 q=rot(-1.3+leaf*(s>0.?1.17:.79))*q;
 float len=.035+leaf*(s>0.?.78:.64);
 float u=q.x/len;
 if(u<0.||u>1.)return c;
 float arc=sin(3.14159*u);
 float w=(.013+.155*leaf)*pow(max(.0,arc),.82)*(1.28-.62*u);
 float v=(q.y-.16*arc*leaf+.052*leaf*u*u)/max(.0001,w);
 if(abs(v)>1.15)return c;
 float f=F(q*73.);
 float d=(abs(v)-1.)*w+.008*(f-.5);
 float b=u+.015*sin(12.*u+s)-.135*abs(v)-.048*v*v+.013*f;
 float veins=abs(fract(b*7.)-.5);
 float cell=abs(fract(22.*(v*.53+b+.045*f))-.5);
 float rib=.12*exp(-cell*19.)+exp(-abs(v)*49.)+.56*exp(-veins*24.);
 float fold=sin(3.2*u+v*1.7+s)*.18+sin(43.*b)*.08;
 float glow=sat(.47+.13*s+.23*cos(6.*u)+.22*v+.37*(f-.5)+fold-.18*L.z+.12*L.x*s);
 vec3 col=mix(vec3(.022,.105,.003),vec3(.49,.86,.014),sq(glow));
 col*=.7+.37*abs(v)+.16*sin(44.*b)+.24*N(q*320.);
 col+=vec3(.08,.12,.025)*sq(sat(fold*4.+v*.44))*N(q*190.);
 col+=vec3(.29,.38,.033)*(rib+.44*S(.88,1.,abs(v)));
 // Condensation on the folded lamina, with a dark meniscus and a focused rim.
 vec2 bead=vec2(u*14.,v*2.7)+s*19.3;
 vec2 cellId=floor(bead);
 float wet=H(cellId+11.);
 vec2 a=(fract(bead)-.5+.26*(vec2(H(cellId),H(cellId+3.))-.5))/(.09+.23*H(cellId+4.));
 float rr=length(a);
 if(wet>.84 && rr<1.3 && abs(v)<.78){
   float spec=exp(-19.*dot(a-vec2(-.32,.42),a-vec2(-.32,.42)));
   vec3 drop=col*(.51+.79*S(.1,.9,-a.y)) + vec3(.96,.98,.67)*(spec+.11*exp(-sq((rr-.84)*9.)));
   col=mix(col,drop,1.-S(.89,1.09,rr));
 }
 return mix(c,col*(.15+.85*S(.0,.38,u)),1.-S(-aa,aa,d));
}
vec3 seed(vec3 c,vec2 p,float s){
 vec2 q=p-bud;
 q.x*=s;
 q=rot(-.03+(.86+.13*s)*spread)*q;
 q.x-=.026*spread;
 vec2 uv=(q-vec2(.0,.079))/vec2(.284,.198);
 uv.y-=.31*uv.x*uv.x;
 if(max(abs(uv.x),abs(uv.y))>1.1)return c;
 float f=F(q*29.+s*5.);
 float cut=-q.x+.032*(f-.5);
 float outerD=(length(uv)-1.)*.21+.009*(f-.5);
 float bevel=.017+.066*spread;
 float d=max(outerD,cut)+.25*bevel*sq(sat(1.-abs(outerD-cut)/bevel));
 float nz=sqrt(max(.0,1.-dot(uv,uv)));
 float edge=1.-S(.0,.074,-cut);
 vec2 n=rot(.03-(.86+.13*s)*spread)*(uv-vec2(.64*edge,.0));
 vec3 norm=normalize(vec3(n.x*s,n.y,nz)+.067*(vec3(N(q*245.),N(q*322.),f)-.5));
 float light=sat(dot(norm,L));
 float mar=F(q*vec2(24.,14.)+f*2.3+s);
 float pore=N(q*330.);
 vec3 coat=mix(vec3(.068,.007,.004),vec3(.43,.055,.011),f);
 coat=mix(coat,vec3(.91,.57,.28),S(.53,.61,mar));
 float flesh=S(-.016,.012,cut+spread*(.084+.028*uv.y)+.038*(f-.5)+.017*(mar-.5));
 coat=mix(coat,vec3(.95,.81,.29)*(.77+.35*f),flesh);
 vec3 col=coat*(.16+.92*light+.07*nz)+vec3(.87,.47,.11)*sq(1.-nz)*(.39+.49*light);
 col+=vec3(.89,.77,.66)*pow(sat(dot(norm,normalize(L+vec3(0,0,1)))),36.)*(.25+.65*f);
 col*=.55+.45*S(.0,.14,q.y+.095);
 col*=.84+.25*pore;
 col+=vec3(.74,.43,.21)*pow(sat(dot(norm,normalize(L+vec3(0,0,1)))),142.)*sq(pore);
 col*=.44+.56*S(.0,.115,length(p-bud));
 if(s>0. && p.x<bud.x+.015)c*=1.-.29*(1.-S(0.,.016,d))*(1.-S(.03,.12,length(p-bud)));
 return mix(c,col,1.-S(-aa,aa,d));
}
void main(){
 float phase=fract(uTime/3.);
 g=.5-.5*cos(6.2831853*phase);
 root=S(.015,.64,g);lift=S(.29,.96,g);spread=S(.02,.95,g);leaf=S(.49,1.,g);
 bud=vec2(-.057+.066*lift,-.177+.545*lift);
 vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y*2.;
 aa=1.55/uResolution.y;
 if(uCamMode==1){p=p*.4+bud+vec2(0,.069);aa*=.4;}
 L=normalize(uLightMode==2?vec3(.97,.23,.09):uLightMode==3?vec3(-.47,.67,-.74):vec3(-.71,.66,.49));
 float y=p.y-ridge(p.x);
 vec3 c=vec3(0.);
 vec2 soil=p;
 float surge=exp(-sq(p.x*3.6)-sq(y*8.))*sin(3.14159*lift);
 soil.y-=.08*surge;
 soil.x-=.23*p.x*surge;
 if(y<.04){
   vec2 warp=soil+.046*(vec2(N(soil*12.),N(soil*16.+31.))-.5);
   c=earth(soil,y);
   c=stones(c,warp,5.7,1.,y);
   c=stones(c,rot(.76)*warp,11.7,2.,y);
   c=stones(c,rot(-.42)*warp,24.5,3.,y);
   c*=1.-.61*exp(-sq((p.x-axis(max(0.,-.177-p.y)))*5.))*(1.-uOpen);
   c*=1.-.72*uOpen*exp(-sq(p.x*1.95));
 }
 if(y>-.016)c=mix(c,sky(p),S(-.016,.021,y));
 if(abs(p.x)<.59){
 c*=1.-.72*exp(-sq((p.x-bud.x)*3.6)-sq((p.y-bud.y+.05)*5.))*(1.-S(-.04,.08,y));
 c=plant(c,p);
 }
 float neck=p.y-bud.y;
 float mid=p.x-bud.x-.012*sin(neck*24.);
 if(neck>-.025&&neck<leaf*.16)c=mix(c,vec3(.27,.48,.034)*(.65-.5*sin(mid*46.)),1.-S(.028,.028+aa,abs(mid)));
 c=blade(c,p,-1.); c=blade(c,p,1.);
 c=seed(c,p,-1.); c=seed(c,p,1.);
 if(abs(y)<.09 && uOpen<1.){
   float dirt=F(soil*41.)+.18*(N(p*244.)-.5);
   float lip=(1.-S(-.017,.013,y+.011-.047*(dirt-.42)))*S(-.08,-.03,y)*S(.25,.48,dirt);
   c=mix(c,vec3(.15,.067,.023)*sq(dirt*1.48),lip*(1.-uOpen));
 }
 c*=1.-.28*dot(p,p);
 c=max(c,vec3(0.)) +vec3(.006,.006,.007);
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.454545))+.017*(H(gl_FragCoord.xy)-.5);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
