#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define S smoothstep
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 uvec2 n=uvec2(ivec2(p))*uvec2(1597334677u,3812015801u);
 uint h=(n.x^n.y)*2246822519u;
 return float(h^(h>>16u))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fluff(vec2 p){return noise(p*9.)*.45+noise(p*23.)*.32+noise(p*56.)*.23-.5;}
float ell(vec2 p,vec2 r){return (length(p/r)-1.)*min(r.x,r.y);}
float joinD(float a,float b,float k){return min(a,b)-.25*k*sq(max(1.-abs(a-b)/k,0.));}
mat2 rot(float a){float c=cos(a),s=sin(a);return mat2(c,s,-s,c);}
float t,wind,aa,through;
// Front-to-back coverage allows dense huddles to skip hidden plumage.
void cover(inout vec3 col,vec3 c,float opacity){
 col+=through*opacity*c;
 through*=1.-opacity;
}
vec3 L,key,sky;
vec3 light(vec3 n,float ao){
 float sun=sat(dot(n,L)*.8+.22);
 float edge=sq(1.-n.z)*sat(.55+dot(n,L));
 return sky*(.25+.23*n.y+.15*n.z)*ao+key*(sun*sun*ao+edge*.37);
}
void bird(inout vec3 col,vec2 uv,vec2 base,float size,float id,float yaw,float tilt,float fog){
 if(through==0.)return;
 if(abs(uv.x-base.x*(1.+.29*uOpen))>size*.847+.211||uv.y-base.y>size*2.26||uv.y-base.y<-.24*size)return;
 float side=sign(base.x),expose=sat(abs(base.x)*.73+fog);
 float gust=.5+.5*sin(t-side*1.45-id*.13);
 expose=mix(expose,1.,.38*uOpen);
 // Separate stance intervals keep the loaded foot planted.
 float lead=S(.08,.48,gust),trail=S(.52,.92,gust);
 float stepIn=expose*.5*(lead+trail);
 float liftA=4.*lead*(1.-lead),liftB=4.*trail*(1.-trail);
 float load=side*expose*(liftA-liftB);
 float press=stepIn*(1.-uOpen);
 yaw+=.065*sin(t+id*1.9)+.034*sin(2.*t+.73*id);
 base.x+=side*(.29*uOpen*abs(base.x)-.204*stepIn);
 vec2 p=(uv-base)/size;
 if(abs(p.x)>.794||p.y>2.25||p.y<-.24)return;
 float a=aa/size+.055*fog;
 if(p.y<.39){
   float crust=fluff(uv*vec2(2,6));
   float sh=exp(-sq(p.x/.541)-sq((p.y+.03+.03*crust)/.123));
   if(p.y<.16){
     float leg=sign(p.x);
     float swing=leg==side?trail:lead;
     float lift=expose*4.*swing*(1.-swing);
     vec2 foot=vec2(abs(p.x)-.157+leg*side*.204*(expose*swing-stepIn),p.y-.005-.045*lift);
     float v=sat(.46-foot.y*5.7);
     foot.x+=foot.y*(.38+leg*yaw*.45);
     float k=clamp(round(foot.x/(.064+.05*v)),-1.,1.);
     vec2 toe=vec2(foot.x-k*(.064+.05*v),foot.y+.016-.024*abs(k));
     float web=ell(foot,vec2(.112+.048*v,.061));
     float digit=ell(toe,vec2(.043-.019*v,.08));
     float pad=joinD(web,digit,.021)+.021*crust;
     float ridge=exp(-sq((toe.x+.011)/.018));
     vec3 skin=sky*(.012+.048*ridge*(1.+.24*sin(174.*toe.y)+.53*crust))*S(-.095,.009,foot.y);
     cover(col,skin,(1.-S(-a,a,pad))*S(-.051,.003,.018-p.y+.031*crust));
     sh+=.25*exp(-sq(foot.x/.12)-sq((p.y+.056)/.043))*(1.-lift);
   }
   through*=1.-min(.975,sh)*(1.-fog*2.8);
 }
 float lean=.063*load+.027*wind-.061*side*stepIn;
 p.x-=lean*S(0.,.87,p.y)+.042*yaw*p.y;
 p.y+=.036*abs(load)+.013*cos(t+id)+.028*press;
 float tuck=.139*press+.054*cos(t+2.7*id)+.063*sin(id*2.);
 float neckY=1.772-tuck;
 vec2 pivot=vec2(.119*yaw+.014*sin(t-id),neckY);
 float pitch=tilt+.048*sin(t+id*3.)+sign(yaw)*(.105*press+.048*load);
 vec2 h=rot(pitch)*(p-pivot);
 h.y+=.031*yaw*h.x+.012*sq(h.x/.29);
 vec2 b=p-vec2(-.044*yaw,.815);
 float width=.494-.097*b.y+.028*cos(4.*b.y+id*.45)-.021*press;
 float belly=ell(b,vec2(width,.846));
 vec2 neck=p-vec2(pivot.x*.59,neckY-.361);
 neck.x-=pivot.x*neck.y*.84;
 float collar=ell(neck,vec2(.305-.1*neck.y,.476));
 float body=joinD(belly,collar,.194);
 vec2 skull=vec2(.293+.027*abs(yaw)-.03*h.y,.258);
 float head=ell(h,skull);
 float outline=joinD(body,head,.109);
 // Scapular fold, elbow, taper into a swept-back tip
 float flank=sign(p.x);
 float v=sat((1.332-p.y)/.994);
 float nearSide=.5-.5*flank*yaw;
 float axis=.328+.155*sin(2.53*v)+.034*v-.151*nearSide*v-.022*press;
 float wx=abs(p.x)-axis;
 float wr=.066+.085*nearSide-.052*v;
 float wing=ell(vec2(wx,p.y-.836),vec2(wr,.497))+.035*sq(v);
 // Project the bill along its own axis, including the exposed tip outside the skull.
 float beak=1.,crossB=0.,rw=.04,u=0.;
 if(h.y>-.25&&h.y<.09){
 vec2 root=vec2(.249*yaw,-.023);
 vec2 axisB=vec2(.248*yaw,-.092+.067*abs(yaw));
 vec2 rel=h-root;
 float along=dot(rel,axisB)/dot(axisB,axisB);
 u=sat(along);
 crossB=(axisB.x*rel.y-axisB.y*rel.x)/length(axisB)*sign(yaw)+.023*u*u;
 rw=.041*(1.-u)+.006+.008*exp(-sq((u-.18)/.22));
 float socket=length(vec2(along*length(axisB)*1.02,crossB))-.042;
 crossB-=.009*sin(u*3.14159);
 beak=max(abs(crossB)-rw,max(-along,along-1.)*length(axisB));
 beak=joinD(beak,socket,.009);
 }
 float d=min(outline,min(wing,beak));
 if(d>.069)return;
 vec2 fur=p+id*13.;
 float f=fluff(fur);
 float line=fur.x+.24*b.x*b.y+.043*sin(p.y*5.+id)+.029*f;
 vec2 strand=vec2(line,fur.y);
 float hair=noise(strand*vec2(163,31))-.5;
 float fleck=noise(fur*376.)-.5;
 float barb=noise(strand*vec2(332.,65.))-.5;
 float tex=f*.53+hair*.31+fleck*.16+barb*.31;
 float crown=S(-.27,-.068,h.y);
 outline-=mix(.059,.017,crown)*f+mix(.036,.009,crown)*hair+mix(.018,.007,crown)*barb;
 wing-=tex*.025;
 d=min(outline,min(wing,beak));
 if(d>a)return;
 vec2 bn=b/vec2(width,.846);
 vec2 hn=h/skull;
 float blend=S(-.332,-.057,h.y+.061*sq(h.x/.31)+.027*f);
 vec2 nn=mix(bn,vec2(neck.x/.35,.23+neck.y*.45),S(1.03,1.52,p.y));
 nn=mix(nn,hn,blend);
 vec3 n=normalize(vec3(nn,sqrt(max(.002,1.-dot(nn,nn)))));
 float ao=(.46+.54*S(.0,.141,wing))*(.16+.84*S(-.03,.46,p.y));
 ao*=1.-.56*exp(-sq((h.y+.252+.085*sq(h.x/.31)+.053*f)/.097)-sq((h.x-.06)/.25));
 ao*=1.-(.34+.45*press)*sat(-side*p.x*2.1)*expose;
 float bib=1.-S(.09,.416,abs(b.x-yaw*.206)+.045*b.y+.173*f);
 vec3 c=vec3(.358,.36,.36)*(.61+.59*bib+tex*1.28)*light(n,ao)+.017*sky;
 if(wing<a){
    float edge=wx/wr;
    vec3 wn=normalize(vec3(flank*(edge+.39),.34-v,sqrt(max(.01,1.-edge*edge))));
    vec3 wc=(.124+tex*.28+.103*(1.-v))*light(wn,.71-.21*press)+sky*.01;
    c=mix(c,wc,(1.-S(-a,a,wing))*S(.0,.25,v));
 }
 if(h.y>-.437){
    // Rotate facial landmarks over the curved cranium.
    float sy=clamp(yaw,-.995,.995),cy=sqrt(1.-sy*sy);
    vec2 q=vec2(abs(n.x*cy-n.z*sy),hn.y);
    float cheek=ell(q-vec2(.518,-.218),vec2(.423,.605));
    float mask=joinD(cheek,ell(q-vec2(0,-.58),vec2(.76,.45)),.24)+.087*f+.034*barb;
    float forward=n.z*cy+n.x*sy;
    float pale=(1.-S(-.049,.057,mask))*S(.18,.35,forward+.09*f);
    float featherEdge=h.y+.081*sq(h.x/.31)+.104*f+.048*hair;
    float cap=S(-.332,-.168,featherEdge);
    cap=mix(cap,1.,S(.42,.82,-forward)*S(-.48,-.215,h.y));
    vec3 hc=mix(vec3(.014,.017,.023),vec3(.87,.88,.861),pale)*light(n,ao)*(1.+tex)+sky*(.011+.028*sat(n.y));
    vec2 e=q-vec2(.587,.075);
    float blink=1.-.92*S(.992,.999,cos(t+id*2.3+.127));
    float eye=length(e*vec2(1.06,1.12/blink));
    hc*=1.-.62*(1.-S(.06,.129,length(e*vec2(1.,1.25))))*S(.0,.35,forward);
    vec3 iris=vec3(.006,.005,.007)+vec3(.032,.021,.009)*S(.045,.068,eye)+sky*.043*S(.0,.064,e.y);
    iris+=.84*exp(-sq(length(e-vec2(.018,.024))/.013));
    hc=mix(hc,iris,(1.-S(.068-a*3.,.068+a*3.,eye))*S(.04,.26,forward));
    c=mix(c,hc,cap);
    c*=.38+.62*S(-.014,.047,beak+.019);
    vec3 horn=vec3(.015,.015,.018)+sky*(.009+.086*exp(-sq((crossB/rw-.49)/.32)))*(1.-.7*u);
    horn*=.23+.77*S(.0,.007,abs(crossB+.013*(1.-u)));
    horn*=1.+.24*fleck-.84*exp(-sq((u-.244)/.086)-sq((crossB-.014)/.005));
    c=mix(c,horn,max(S(.0,.018,outline),1.-S(-a,a,beak)));
 }
 // Neighbour occlusion grows as the outer flank compresses.
 if(id==1.||id==2.){
   float gap=side*p.x+.52-.135*press+.11*uOpen;
   c*=1.-.57*(1.-S(-.07,.25,gap))*S(.1,.42,p.y);
 }
 float rim=exp(min(0.,outline*52.))*sat(dot(n.xy,L.xy));
 c+=key*rim*max(.0,.213+tex*.62)*(1.-S(.0,.02,outline))*S(.0,.018,beak);
 c=mix(c,vec3(.284,.448,.63),fog);
 cover(col,c,1.-S(-a,a,d));
}
float snow(vec2 p,float z,float radius){
 p*=z;
 p.x-=sin(t)*2.+cos(t)*.64*p.y*.1;
 p.y+=fract(uTime/3.)*6.;
 vec2 i=floor(p),q=fract(p)-.5;
 i.y=mod(i.y,6.);
 q+=(vec2(hash(i),hash(i+31.))-.5)*.575;
 q.x-=wind*q.y;
 return (1.-S(0.,radius,length(q*vec2(1,.74))))*hash(i-7.);
}
void main(){
 t=6.2831853*fract(uTime/3.);wind=cos(t);
 float scale=uCamMode==1?1.2:3.;
 aa=scale/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*aa;
 if(uCamMode==1)p+=vec2(-.213,.606);
 L=normalize(uLightMode==2?vec3(1,.2,.1):uLightMode==3?vec3(-.35,.45,-1):vec3(-.81,.69,.12));
 key=uLightMode==2?vec3(2.,1.26,.7):vec3(2.12,1.14,.48);
 sky=vec3(.46,.731,1.14)*(uLightMode==3?.56:1.);
 vec3 col=vec3(0);
 through=1.;
 bird(col,p,vec2(-.056,-1.185),1.04,0.,-.827,-.11,0.);
 bird(col,p,vec2(.894,-1.106),.979,1.,-.734,-.378,.012);
 bird(col,p,vec2(-1.043,-1.028),1.046,2.,.365,.123,.021);
 bird(col,p,vec2(.363,-.691),.953,3.,.83,.235,.16);
 bird(col,p,vec2(-1.805,-.853),.95,6.,.84,.31,.19);
 bird(col,p,vec2(1.507,-.856),.971,5.,-.213,-.135,.23);
 bird(col,p,vec2(-.494,-.595),.943,4.,-.64,-.306,.27);
 float ice=p.y<.28?fluff(p*vec2(.58,3.)):0.;
 if(through>0.){
 float sun=exp(-length((p-vec2(-1.23,1.15))*vec2(.92,1.5)));
 vec3 backdrop=vec3(.126,.335,.55)+vec3(3.4,1.21,.33)*sun+fluff(p*.25)*.145;

 backdrop=mix(backdrop,sky*(.84+.18*ice),1.-S(-.24,.23,p.y+ice*.18));
 col+=through*backdrop;
 }
 float spindrift=p.y>-.5?0.:noise(p*vec2(2.5,19.)-vec2(1.7*sin(t),cos(t)));
 float bank=p.y+1.268+ice*.135-.166*abs(p.x);
 col=mix(col,sky*(.65+.46*ice+.16*noise(p*169.))+.13*key*S(-.08,.04,bank),1.-S(-.031,.014,bank));
 col=mix(col,.77*sky,.155*sq(spindrift)*exp(-sq((p.y+1.074)/.19))*(.37+.63*abs(wind)));
 col+=sky*(snow(p,13.,.068)*.61+snow(p,5.,.069)*.42+snow(p,2.2,.089)*.21);
 col*=.92-.047*dot(p,p);
 col=max(col,vec3(.006));
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.45455));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1);
}
