#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float T=6.28318530718;
float px,t;
vec3 L;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash(vec2 p){
 vec3 h=fract(p.xyx*vec3(.1031,.1030,.0973));
 h+=dot(h,h.yzx+33.33);return fract((h.x+h.y)*h.z);
}
float n(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec2 unit(float a){return vec2(cos(a),sin(a));}
vec2 local(vec2 p,vec2 d){return vec2(dot(p,d),dot(p,vec2(-d.y,d.x)));}
float edge(float x,float w){return 1.-smoothstep(-w,w,x);}
float seg(vec2 p,vec2 a,vec2 b){vec2 d=b-a;return length(p-a-d*sat(dot(p-a,d)/dot(d,d)));}
vec3 garden(vec2 p){
 vec2 q=p+vec2(.025*cos(t),.012*sin(t));
 float b=n(q*2.)*.69+.31*n(q*4.+42.);
 vec3 c=mix(vec3(.003,.015,.018),vec3(.22,.31,.104),b*b)*(.45+.55*sat(p.y+.6));
 for(int i=0;i<26;i++){
 float k=float(i);
 vec2 v=vec2(hash(vec2(k,48)),hash(vec2(k,11)))*vec2(3.,2.4)-vec2(1.5,1.2);
 float r=hash(vec2(k,2));
 c+=vec3(.62,.62,.26)*sq(r)*(.13+.5*sat(v.y))*edge(length(q-v)-.16*r,.026+.082*r);
 }
 return c;
}
vec3 blossom(vec2 p){
 vec3 c=vec3(0.);
 float opacity=0.;
 vec2 q=(p+vec2(0,.13))*vec2(1,1.25);
 float a=atan(q.y,q.x+.000001)/T;
 float r=length(q);
 if(length(p*vec2(1,1.22))>.53)for(int i=0;i<2;i++){
 float layer=float(i),k=17.+layer*4.,id=floor(a*k+.5)+.38*layer;
 for(int j=-1;j<=1;j++){
 float m=id+float(j);
 vec2 d=unit(T*m/k);
 float h=hash(floor(d*50.+.5));
 vec2 v=local(q,d);
 float x=(v.x-.22)/(.89+.4*h+.2*d.x);
 if(x<0.||x>1.1)continue;
 float y=(v.y+.12*x*x*(h-.64)+.023*sin(x*6.+h*8.))/ (.112+.061*h);
 if(abs(y)>1.4)continue;
 float line=y*(42.+12.*h)/(x+.62)+2.*sin(4.*x+h*7.);
 float w=.38+.66*sin(2.65*x);
 float dist=max(abs(y)-w,x*4.-3.94+.48*y*y+.032*sin(15.*y+h*30.)+.02*sin(line));
 float blur=.021+.32*smoothstep(.62,1.33,r);
 float ribs=n(vec2(line*1.2,x*8.))+.35*n(vec2(line*4.,x*22.));
 float f=.54+.17*cos(6.*y+2.*x)+.086*sin(line*.46)+.175*sq(sat(cos(y*4.+h*6.+x*4.)))+.36*ribs+.4*y*dot(d,L.yx);
 vec3 pet=mix(vec3(.31,.012,.049),vec3(.813,.217,.316),sat(x*.86+.19*h+.13*y));
 pet*=f*(.7+.38*n(vec2(line*.13,3.*x))+ .23*n(v*88.))*mix(.22,1.,layer)*(.085+.91*smoothstep(.3,1.,r))*(.43+.47*dot(d,L.xy)+.36*h);
 pet*=.65+.35*smoothstep(.0,.28,w-abs(y)+.05);
 if(uLightMode==3)pet*=1.75;
 float cover=edge(dist,blur);
 c*=1.-.58*edge(dist+.09*dot(L.xy,d.yx)-.056,.13+blur);
 pet*=.88+.23*cos(9.*y+1.5*x+3.*h);
 c=mix(c,pet,cover);
 opacity=mix(opacity,1.,cover);
 }}
 // Disc florets
 q=p*vec2(1,1.22);r=length(q);
 if(r>.53&&opacity<1.)c+=garden(p)*(1.-opacity);
 if(r<.62){
 float z=sqrt(max(.01,1.-sq(r/.61)));
 vec3 N=normalize(vec3(q*1.55,z));
 float light=.124+1.04*sat(dot(N,L))+.22*z;
 light*=.71+.44*n(q*8.)+.12*n(q*27.);
 vec2 g=q*(20.+6.*r*r)+.22*vec2(n(q*10.),n(q*11.+45.));
 g=local(g,unit(.55*r));
 g.y*=1.155;
 vec3 disc=vec3(.072,.009,.002)*light*(.47+n(q*66.));
 for(int j=1;j>=-1;j--)for(int i=-1;i<=1;i++){
 float row=floor(g.y+.5)+float(j);
 vec2 id=vec2(floor(g.x-.5*row+.5)+float(i),row);
 float h=hash(id),b=hash(id+15.);
 vec2 v=(g-vec2(id.x+.5*row,row)-.57*(vec2(h,b)-.5))*vec2(1.,.86);
 if(dot(v,v)>1.28)continue;
 float rad=r-dot(q,v)*.071+.016*(b-.5);
 if(rad>.58)continue;
 vec2 axis=q*(.66+.56*h)+vec2(.39*(b-.5),.55*h);
 float s=sat(dot(v,axis)/max(.02,dot(axis,axis))+.5);
 vec2 u=v-axis*(s-.5);
 float D=length(u);
 if(D>.47+px*20.)continue;
 vec3 fl=mix(vec3(.093,.007,.002),vec3(.73,.119,.004),s*s)*(.3+h);
 fl*=.45+.55*sat(dot(normalize(vec3(u,.18)),L));
 float tip=length(v-axis*.5);
 vec2 top=v-axis*.5;
 float scallop=cos(5.*atan(top.y,top.x+.00001)+b*19.);
 float pollen=edge(abs(tip-.14-.054*scallop)-.058,.051);
 fl+=vec3(.54,.135,.014)*sat(.55+.52*scallop)*s;
 fl*=.6+.53*sat(1.-2.*tip);
 fl+=vec3(1.38,.614,.043)*pollen*smoothstep(.03,.72,b)*smoothstep(.14,.49,rad+.29*h);
 float beard=hash(floor(v*7.));
 fl*=.52+.66*beard;
 fl+=vec3(.64,.18,.008)*sat(1.-tip*4.)*h;
 fl+=vec3(.72,.24,.012)*sq(sat(1.-abs(D-.28)*17.))*b*s;
 disc=mix(disc,fl*light,edge(D-.4+.16*s-.06*beard,px*20.));
 }
 c=mix(c,disc,edge(r-.575,.045));
 }
 return c;
}
// Projected worker frame. The longitudinal axis runs from tail to mouth.
void bee(inout vec3 c,vec2 p,vec2 heading,float air,float seed,vec2 drift,float turn,float age){
 if(dot(p,p)>1.65)return;
 float w=px;
 vec2 l=local(L.xy,heading);
 vec3 light=vec3(l,L.z),halfway=normalize(light+vec3(0,0,1));
 float twitch=sin(seed+5.*t),roll=.16*sin(seed*3.+2.)+.23*air;
 vec2 sh=p+l*(.055+.29*air);
 c*=1.-(.89-.58*air)*edge(length((sh+vec2(.087,0))*vec2(.39,1.))-.127,.068+.25*air);
 c*=1.-.67*(1.-air)*edge(length((p-vec2(.062,0))*vec2(.61,1.))-.102,.059);
 if(abs(p.x)>.55||abs(p.y)>.575)return;
 vec3 horn=vec3(.016,.008,.003);
 float grain=hash(floor(p*688.+seed));
 float dust=hash(floor(p*229.+seed));
 float probe=(1.-air)*(.5+.5*twitch);
 vec2 head=vec2(.146-.014*probe,.009*sin(4.*t+seed));
 vec2 hd=unit(.144*sin(4.*t+seed)+.086*cos(7.*t));
 vec2 face=local(p-head,hd);
 // Tibia, basitarsus and articulated tips. Hold toes stationary in flower coordinates.
 for(int i=0;i<2;i++){
 float signY=float(i)*2.-1.;
 vec2 flip=vec2(1.,signY),q=p*flip;
 if(q.y<.034||q.y>.285||abs(q.x)>.36)continue;
 for(int j=0;j<3;j++){
 float k=float(j)-1.,asym=sin(33.*k+seed+signY*2.);
 float reach=smoothstep(-.148+.067*k,-.006+.057*k,age)*(1.-smoothstep(1.22,1.36,age));
 vec2 hip=vec2(.059*k,.043);
 vec2 st=j==0?vec2(-.178,.168):j==1?vec2(-.014,.189):vec2(.168,.131);
 st+=vec2(.029*asym,.019*sin(seed+signY*4.+k));
 vec2 foot=mix(vec2(.153*k-.066,.13+.028*asym+.036*sin(5.*t+signY+seed+k)),local(st,unit(turn*signY))-drift*flip,reach);
 float lift=smoothstep(.24,.44,age+.1*asym)-smoothstep(.44,.61,age+.1*asym);
 if(j==2)foot+=vec2(.029,-.033)*lift;
 vec2 knee=vec2(.082*k+.017*asym,.108+.022*asym-.017*k+.016*reach);
 vec2 ankle=mix(knee,foot,.57)+vec2(-.028,.027+.016*asym);
 if(j==0)ankle.y+=.025*air;
 vec2 toe=foot+vec2(k*.029-.005,.009+.012*asym);
 if(abs(q.x-hip.x)>.29||q.y>.285)continue;
 float fem=seg(q,hip,knee),tib=seg(q,knee,ankle);
 float thick=smoothstep(0.,.088,length(q-knee));
 float r=min(fem-.010,tib-(j==0?.009+.009*thick:.006+.002*thick));
 float d=min(r,min(seg(q,ankle,foot)-.0049,seg(q,foot,toe)-.003));
 d=min(d,seg(q,toe,toe+vec2(.005*k,-.008))-.0023);
 c*=1.-reach*.81*edge(min(seg(q+.011*l*flip,knee,foot)-.018,length(q-toe)-.017),.026);
 float hair=grain*.0021+.0008*sin(980.*q.x+q.y*576.);
 float shine=sat(1.-abs(d+.005)*218.);
 vec3 leg=horn*(.67+grain)+vec3(.15,.076,.024)*shine*grain;
 leg+=vec3(.17,.082,.025)*sat(1.-length(q-ankle)*75.);
 c=mix(c,leg,edge(d-hair,w));
 if(j==0&&tib<.04){
 float pack=.007+.012*(.5+.5*cos(seed*.74+signY*.82));
 float ball=seg(q,mix(knee,ankle,.44),mix(knee,ankle,.63));
 c=mix(c,vec3(.83,.258,.009)*(.41+.85*grain)*(.23+.81*sat(1.1-ball/pack)),edge(ball-pack+.004*(dust-.5),w));
 }
 }
 }
 float tongue=seg(face,vec2(.03,0),vec2(.078+.053*probe,.006*twitch));
 c=mix(c,vec3(.078,.029,.006),edge(tongue-.004,w));
 // Six visible tergites, with dark posterior margins and broken tomentum.
 float flex=.079*cos(seed+.22)+.08*sin(3.*t+seed)+.19*air;
 vec2 tail=local(p+vec2(.081,0),unit(flex));
 float s=-tail.x/(.357-.031*air+.006*sin(t*4.));
 if(s>0.&&s<1.){
 float breadth=.106*sqrt(max(.0001,1.-sq(s*2.-1.)))*(1.23-.53*s);
 float y=tail.y+.013*s*s*twitch;
 if(abs(y)<breadth+.012){
 float u=y/max(.012,breadth);
 float plate=4.96*s+.99*s*s-.225*u*u+.013*(grain-.5)+.044*sin(seed*.46+s*12.);
 float f=fract(plate),id=floor(plate);
 float ridge=smoothstep(.0,.23,f)-smoothstep(.66,1.,f);
 breadth*=.962+.047*ridge;
 vec3 N=normalize(vec3(.41-s+.14*cos(6.28*f),u+roll,sqrt(max(.002,1.-u*u))));
 float lam=sat(dot(N,light))*(.81+.18*ridge);
 float gloss=pow(sat(dot(N,halfway)),17.);
 float stripe=smoothstep(.31,.65,f+.14*s+.09*u*u);
 float amber=(1.-stripe)*(1.-smoothstep(.21,.71,s+.09*cos(seed)));
 float fiber=n(vec2(plate*3.,y*394.+plate*1.7));
 float fringe=smoothstep(.67,.86,f+.16*fiber)*smoothstep(0.,.12,1.-f);
 vec3 shell=mix(vec3(.018,.008,.003),vec3(.52,.157,.018),amber)*(.5+.51*ridge);
 shell+=vec3(.48,.339,.167)*fringe*sq(fiber+.19)*(.54+.28*cos(id+seed));
 shell*=.86+.28*grain;
 vec3 ab=shell*(.25+lam)+vec3(.22,.173,.136)*gloss*(.3+.86*grain)*ridge;
 ab+=vec3(.19,.106,.044)*sq(sat(abs(u)))*lam*fiber;
 c=mix(c,ab*(.32+.68*smoothstep(.035,.243,s)),edge(abs(y)-breadth-.004*fiber,w));
 }
 }
 // Hair direction fans away from the scutum. Individual locks break the contour.
 for(int j=0;j<2;j++){
 vec2 q=j==0?(p+vec2(.011,0))/vec2(.119,.103):face/vec2(.067,.084);
 q.y*=j==0?1.+.055*q.x:.93+.22*q.x;
 float r=length(q);
 if(r>1.25)continue;
 vec2 flow=q+vec2(.34+.089*sin(seed+3.*q.y),.12*sin(4.*q.x+seed));
 float a=atan(flow.y,flow.x+.00001);
 float clump=n(q*8.+seed);
 float shear=n(q*vec2(6.,3.)+17.);
 a+=.049*(clump-.5)+.167*(shear-.5);
 float lock=n(vec2(27.*a+seed,r*6.));
 float tuft=n(vec2(a*83.+4.*r+lock*1.6,r*14.+seed));
 float fil=n(vec2(a*153.+lock*2.+r*11.,r*24.));
 float coat=tuft*.31+fil*.29+lock*.26+clump*.14;
 coat=mix(coat,.26+.28*grain,smoothstep(.0,.38,.38-length(flow)));
 float z=sqrt(max(.001,1.-r*r));
 vec3 N=normalize(vec3(q.x,q.y+roll,z));
 float lam=sat(dot(N,light));
 float rim=sq(1.-z)*sat(dot(N,light)+.31);
 float guard=smoothstep(.18,.82,coat);
 float hair=j==0?smoothstep(.21,.88,r+.31*lock-.14*q.x+.05*sin(4.*a)):.075+.24*smoothstep(.49,.9,r);
 hair*=.42+.35*lock+.28*shear+.16*sin(seed*.32+2.);
 vec3 fur=mix(vec3(.127,.051,.013),vec3(.52,.256,.076),guard)*hair;
 fur*=.21+1.16*coat+.31*grain;
 vec3 color=(fur+vec3(.019,.011,.008))*(.16+lam+.09*z);
 color+=vec3(.86,.54,.225)*rim*guard*(.4+fil);
 color+=vec3(.128,.126,.117)*pow(sat(dot(N,halfway)),19.)*(1.-hair)*grain;
 color+=vec3(1.28,.59,.043)*smoothstep(.96,1.,dust)*sat(lock*2.-.52)*(.27+lam);
 float outline=r-1.-(coat-.39)*(j==0?.265:.089)-.04*(clump-.5);
 c=mix(c,color,edge(outline,w*11.));
 }
 // Three ocelli on the vertex
 if(length(face)<.043){
 vec2 o=vec2(face.x,abs(face.y));
 float oc=min(length(o-vec2(-.016,.017)),length(o-vec2(-.003,0)));
 c=mix(c,vec3(.006)+.18*edge(oc-.002,w),edge(oc-.006,w));
 }
 for(int i=0;i<2;i++){
 float side=float(i)*2.-1.;
 vec2 flip=vec2(1.,side),q=face*flip;
 if(q.y>0.&&q.x>-.064&&q.x<.182){
 vec2 eye=(q-vec2(.003,.061+.005*side))/vec2(.054,.023-.004*side);
 eye.y+=.51*eye.x*eye.x+.28*eye.x;
 float e=length(eye);
 if(e<1.2){
 vec3 en=normalize(vec3(eye.x,side*(eye.y+.45),sqrt(max(.001,1.-e*e))));
 float spec=sat(dot(en,halfway));
 vec2 grid=eye*vec2(26.,12.);
 grid.x+=.5*mod(floor(grid.y),2.);
 float facets=hash(floor(grid));
 vec3 black=vec3(.009,.007,.005)+vec3(.086,.103,.112)*pow(spec,5.)*(.32+facets);
 black+=vec3(.83,.77,.68)*pow(spec,108.)*(.37+.84*facets);
 c=mix(c,black,edge(e-1.,w*37.));
 }
 float scan=sin(6.*t+seed+side*1.8);
 vec2 joint=vec2(.102-.014*probe,.041+.021*scan);
 vec2 end=joint+unit(.78+.48*scan+.17*sin(9.*t+side))*.078;
 vec2 mid=mix(joint,end,.5)+vec2(.005,-.005);
 float ant=min(seg(q,vec2(.037,.016),joint)-.0032,min(seg(q,joint,mid),seg(q,mid,end))-.0022);
 c*=1.-.63*edge(ant-.004,w*2.);
 c=mix(c,horn*(.53+grain)+vec3(.111,.067,.026)*edge(ant+.002,w),edge(ant-.00065,w));
 }
 // Coupled wings. Costa lies on the outer edge of the forewing.
 float beat=sin(61.*t+seed);
 float spread=.148+.064*sin(seed+.87*side)+.21*uOpen+air*(1.05+.38*beat);
 vec2 root=vec2(.014,.076);
 vec2 v=local(p*flip-root,unit(3.141593-spread));
 if(v.x<-.01||v.x>.51||abs(v.y)>.168)continue;
 float x=v.x/.482,y=-v.y/.482;
 float hind=length(vec2((x-.366)*3.06,(y+.111*x+.064)*12.9));
 if(hind<1.12){
 float vein=seg(vec2(x,y),vec2(.079,-.029),vec2(.568,-.157));
 c=mix(c,mix(c*.78+vec3(.056,.054,.045),horn,.61*edge(min(vein,.067*abs(1.-hind))-.002,w*2.)),edge(hind-1.,w*23.)*.82);
 }
 float span=sqrt(max(.0,1.-sq(2.*x-1.)));
 float top=.104*span+.019*x;
 float lower=-.166*span*(.34+.83*x)+.019*x;
 float d=max(max(y-top,lower-y),max(-x,x-1.));
 if(d>.016)continue;
 vec2 uv=vec2(x,y);
 float vein=min(seg(uv,vec2(.035,0),vec2(.477,.065)),seg(uv,vec2(.477,.065),vec2(.812,.081)));
 vein=min(vein,seg(uv,vec2(.477,.065),vec2(.588,-.006)));
 vein=min(vein,seg(uv,vec2(.069,-.004),vec2(.371,-.021)));
 vein=min(vein,seg(uv,vec2(.371,-.021),vec2(.588,-.006)));
 vein=min(vein,seg(uv,vec2(.588,-.006),vec2(.755,.009)));
 vein=min(vein,seg(uv,vec2(.755,.009),vec2(.928,.038)));
 vein=min(vein,seg(uv,vec2(.755,.009),vec2(.712,.076)));
 vein=min(vein,seg(uv,vec2(.643,.071),vec2(.679,.002)));
 vein=min(vein,seg(uv,vec2(.072,-.015),vec2(.509,-.086)));
 vein=min(vein,seg(uv,vec2(.509,-.086),vec2(.674,-.097)));
 vein=min(vein,seg(uv,vec2(.509,-.086),vec2(.588,-.006)));
 vein=min(vein,seg(uv,vec2(.371,-.021),vec2(.322,-.056)));
 vein=min(vein,seg(uv,vec2(.674,-.097),vec2(.708,.004)));
 vein=min(vein,seg(uv,vec2(.812,.081),vec2(.928,.038)));
 float film=sat(.49+.39*sin(7.*x-23.*y+seed)+.12*grain);
 float sheen=pow(sat(cos(17.*y+2.4*x+side*l.y+seed)),8.);
 vec3 wing=c*(.74+.08*film)+vec3(.055,.043,.021)*film+vec3(.077,.087,.097)*sheen;
 wing+=vec3(.13,.081,.027)*pow(sat(cos(35.*y-4.*x+.52*side)),19.)*film;
 float line=min(min(vein,abs(d)*1.23),abs(top-y-.007));
 wing=mix(wing,vec3(.031,.017,.007),.86*edge(line-.0023,w*1.96));
 c=mix(c,wing,edge(d,w*2.)*(1.-.58*air));
 }
}
void main(){
 t=T*fract(uTime/3.);
 L=normalize(uLightMode==2?vec3(.98,.22,.09):uLightMode==3?vec3(-.13,.88,-.53):vec3(-.64,.66,.56));
 float zoom=uCamMode==1?.4:1.;
 px=2.*zoom/uResolution.y;
 vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?unit(2.84+.66*uOpen)*.50:vec2(.107,.107));
 p+=vec2(.014*sin(t),.012*cos(t));
 // Local elastic deflection beneath the loaded sectors.
 vec2 bent=p;
 for(int i=0;i<3;i++){
 float k=float(i),age=mod(3.*fract(uTime/3.)-.12-k+1.,3.)-1.;
 float load=smoothstep(-.06,.08,age)-smoothstep(1.22,1.35,age);
 vec2 axis=unit(2.84-k*T/3.+.12*sin(k*4.)+.66*uOpen);
 vec2 delta=p-axis*vec2(.365,.315);
 float weight=sq(sat(1.-dot(delta,delta)*11.));
 bent+=weight*(vec2(0,.014)-axis*.007)*(load+.24*sin(age*34.)*exp(-abs(age)*9.));
 }
 vec3 c=blossom(bent);
 // Scattered grains caught on ray florets
 vec2 cell=p*123.;
 float grit=hash(floor(cell));
 if(grit>.973&&dot(p,p)>.255&&dot(p,p)<1.28){
 float speck=edge(length(fract(cell)-.5)-.21,px*102.);
 c+=vec3(1.,.56,.065)*speck*sat(c.r*2.)*sat(1.7-1.86*dot(p,p)+.48*n(p*8.))*smoothstep(.0,.12,c.r-c.g);
 }
 for(int i=0;i<3;i++){
 float k=float(i);
 float age=mod(3.*fract(uTime/3.)-.12-k+1.,3.)-1.;
 float fly=1.-smoothstep(-.98,-.049,age),outbound=smoothstep(1.255,1.96,age);
 float air=1.-smoothstep(-.31,.015,age)+smoothstep(1.23,1.46,age);
 float a=2.84-k*T/3.+.12*sin(k*4.)+.66*uOpen;
 // A one-second arrival interval and a 1.23 s hold leave one occupied site.
 // Probe the previous sector first, then move to the next vacant one.
 float previous=mod(k+2.,3.);
 float occupied=step(age+1.,1.23);
 float arc=T/3.+.12*(sin(previous*4.)-sin(k*4.));
 float steer=occupied*arc*smoothstep(.015,.95,fly)-.41*outbound;
 vec2 radial=unit(a+steer);
 vec2 pos=radial*vec2(.476,.417)*(1.+1.95*fly+3.25*fly*fly+5.2*outbound);
 float settle=.019*exp(-abs(age-.051)*13.)*sin(23.*age);
 vec2 drift=vec2(.014*sin(4.*t+k),.01*cos(5.*t+k)-settle)-radial*(.017*sin(3.*t+1.8*k)+.01);
 pos+=drift;
 float turn=.079*sin(3.*t+k)+3.1*smoothstep(1.24,1.64,age);
 vec2 dir=unit(a+3.14159+steer+.83*air*(1.-smoothstep(.0,1.22,age))+turn+.17*sin(7.*k+.55));
 float size=(1.+air*.18)*(1.+.089*sin(k*4.));
 bee(c,local(p-pos,dir)/size,dir,air,k*22.,local(drift,dir)/size,turn,age);
 }
 c*=1.-.22*dot(p,p);
 c=max(c,vec3(.006));
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
