#version 300 es
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float tau=6.2831853;
float time,phase,px;
vec2 sun;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p){
 uvec2 v=uvec2(ivec2(p));
 uint a=v.x*1597334677u+v.y*3812015801u;
 a=(a^(a>>16))*2246822519u;
 return float(a^(a>>13))*(1./4294967296.);
}
float noise(vec2 p){
 vec2 i=floor(p),f=p-i;f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fb(vec2 p){
 float s=0.;
 for(int i=0;i<6;i++){s+=exp2(-float(i)*.84)*(noise(p)-.5);p=mat2(1.72,1.15,-1.15,1.72)*p;}
 return s;
}
float light(vec2 p){
 vec2 t=vec2(cos(time),sin(time));
 p=p*18.+t*.55;
 p+=1.3*sin(p.yx*.76+t.yx)+.45*cos(p*.94-t);
 float a=sin(p.x)+cos(p.y)+.7*sin(dot(p,vec2(.63,.82))+time);
 return .74+.46*bell(a*2.5)+.83*bell(a*7.);
}
float heightAt(vec2 p){
 vec2 q=p*vec2(5.35,6.15);
 return 1.-dot(q,q)+.56*fb(p*8.+3.)+.041*fb(p*83.);
}
// Rounded alluvium seen through the water column
vec3 gravel(vec3 c,vec2 p,float grain,float haze){
 vec2 i=floor(p),q=fract(p)-.5;
 float k=hash(i),m=hash(i+7.);
 q+=.32*(vec2(hash(i-23.),m)-.5);
 float r=.089+.236*k;
 vec2 f=q*vec2(1.,1.05+.59*m);
 f.y+=.36*(k-.5)*f.x;
 float d=length(f)/r+.12*grain;
 float l=dot(f/r,sun);
 c*=1.-.52*bell(length(f/r+sun*.36)*.93)*smoothstep(.32,.85,k);
 vec3 stone=mix(vec3(.053,.072,.057),vec3(.52,.38,.19),hash(i+13.));
 stone*=.61+.74*grain+.4*m;
 stone*=.23+max(0.,.6*sqrt(max(0.,1.-d*d))+l);
 return mix(c,stone,(1.-smoothstep(.84-haze,1.+haze,d))*smoothstep(.29,.80,k));
}
vec3 reef(vec2 p){
 float h=dot(p,p)<.082?heightAt(p):-1.;
 float n=fb(p*5.),s=fb(p*71.),g=noise(p*650.);
 float shadow=smoothstep(.09,.276,length((p+sun*.101)*vec2(.91,1.1))+.034*n);
 vec3 sand=mix(vec3(.075,.115,.092),vec3(.48,.395,.23),smoothstep(-.46,.56,n+.21*s));
 sand*=.78+.48*s+.39*g;
 vec2 q=p+.026*vec2(n,noise(p*12.));

 sand=gravel(sand,mat2(18.,13.,-13.,18.)*q,s+.17*g,.24);
 sand=gravel(sand,q*10.+.56,s+.28*g,.13);
 sand*=mix(vec3(.08,.16,.23),vec3(1),shadow);
 sand*=.23+.77*smoothstep(-.08,.67,-h);
 sand*=vec3(.55,.99,1.32)*light(p);
 if(h<-.04)return sand;
 float d=.003;
 vec3 N=normalize(vec3(h-heightAt(p+vec2(d,0)),h-heightAt(p+vec2(0,d)),.051));
 float l=max(dot(N,normalize(vec3(sun,uLightMode==2?.08:.73))),0.);
 float moss=smoothstep(-.03,.37,s+n*.43+g*.18);
 vec3 rock=mix(vec3(.072,.087,.093),vec3(.149,.135,.047),moss);
 float vein=bell(29.*(p.x+1.9*p.y+.043*n+.01*s-.16));
 rock+=vec3(.17,.147,.11)*vein;
 rock*=.68+.5*g+.67*s;
 rock*=vec3(.091,.19,.26)+l*1.58*smoothstep(-.06,.43,h);
 return mix(sand,rock*light(p+.04*h),smoothstep(-.04,.014,h));
}
vec3 animal;
float coverage,depth,shadow;
vec2 wave;
float mask(float d,float e){return 1.-smoothstep(-e,e,d);}
void swim(vec2 p,float lane,float cell){
 float start=(cell+phase*6.+.62*fract(lane*.618034))*.32-.96;
 if(abs(p.x-start-.0608)>.34)return;
 vec2 key=vec2(lane*2.,mod(cell,6.));
 float id=hash(key);
 float x=start+.1216*id;
 x+=.038*sin(6.54*x-time+lane*.23)+.013*sin(time+id*41.);
 if(abs(p.x-x)>.226)return;
 float k=abs(lane)/5.;
 float inv=1./(.29+.026*k);
 float lift=sign(lane)*(.247+.06*uOpen-.045*k)*bell(x*inv);
 float a=6.*x-time+lane*.125;
 float b=9.*x+id*32.+time;
 float amp=.021+.022*smoothstep(.20,.60,abs(x));
 float y=.045*lane+lift+amp*sin(a)+.009*sin(b);
 if(abs(p.y-y)>.224)return;
 float slope=-2.*x*inv*inv*lift+6.*amp*cos(a)+.081*cos(b);
 float turn=clamp(((4.*sq(x*inv)-2.)*inv*inv*lift-36.*amp*sin(a)-.729*sin(b))/(1.+slope*slope)*.13,-1.,1.);
 float z=.17+.66*hash(key+58.)+.131*sin(id*38.+time+3.*x);
 float len=.119+.046*z+.035*hash(key+32.);
 vec2 center=vec2(x,y);
 vec2 q=(p-center-wave*z*.54)/len;
 if(dot(q,q)>1.28)return;
 vec2 dir=normalize(vec2(1.,slope));
 mat2 basis=mat2(dir.x,-dir.y,dir.y,dir.x);
 vec2 uv=basis*q;
 vec2 L=basis*sun;
 
 float beat=(8.+floor(id*4.))*time+hash(key+116.)*35.+.62*sin(time+id*46.);
 float flex=.071+.038*sq(sin(time+18.*id))+.017*abs(turn);
 // Project the swimming midline onto the substrate.
 vec2 sh=uv+L*(.17+.355*z);
 float t=clamp(.45-sh.x,0.,1.);
 sh.y-=flex*t*t*sin(beat-6.2*t)+.52*turn*sq(t-.38);
 float penumbra=.044+.071*z;
 float occlusion=bell((sh.y)/penumbra)*smoothstep(-.09,.14,.45-sh.x)*(1.-smoothstep(.52,.99,.45-sh.x));
 shadow*=1.-(.86-.34*z)*occlusion;
 if(abs(uv.x)>.608||abs(uv.y)>.4||z<depth)return;
 float e=px/len;
 float u=.45-uv.x;
 // Head counter-yaw and posterior bending wave, then a separate caudal hinge.
 float stroke=beat-6.2*u;
 float stem=flex*u*u*sin(stroke)+.52*turn*sq(u-.38)+.013*sin(beat+.8)*(1.-2.*u);
 float v=uv.y-stem;
 float bank=.52*turn+.14*sin(beat-1.6)+.18*sin(id*38.+time);
 float w=clamp(u/.845,0.,1.);
 float radius=(.096+.015*id+.017*abs(bank))*sqrt(max(0.,4.*w*(1.-w)))*(1.-.77*w)+.011*w;
 radius*=1.-.16*smoothstep(.49,.76,u)+.11*bell((u-.185)*19.);
 float body=max(abs(v)-radius,max(-u,u-.846));
 float hinge=u-.814;
 float sweep=flex*.663*sin(beat-5.64)+.098*sin(beat-6.1)+.098*turn;
 float root=flex*.663*sin(beat-5.047)+.098*turn-.008*sin(beat+.8);
 float ty=uv.y-root-hinge*clamp((sweep-root)*5.,-.78,.78);
 float span=.37+.41*abs(bank)+.22*abs(cos(beat-5.));
 float cy=abs(ty)/span;
 float leading=cy-.71*hinge-.019-.019*bell((hinge-.098)*19.);
 float trailing=hinge-.105-.086*smoothstep(.015,.145,cy);
 float tail=max(max(-hinge-.025,hinge-.189+.026*sq((cy-.126)*16.)),max(leading,trailing));
 float paddle=.44+.17*sin(beat-1.)+sign(v)*turn*.22;
 float fy=abs(v)-.055-(u-.218)*paddle;
 float fin=length(vec2((u-.30)*.41,fy+.016*sq((u-.30)*11.)))-.036;
 float pelvic=length(vec2((u-.523)*.49,abs(v)-.058-.24*(u-.52)))-.022;
 float wing=min(fin,min(tail,pelvic));
 if(min(wing,body)>e)return;
 float rays=cos(u>.72?ty*118./max(.5,span)-sign(ty)*hinge*48.:abs(v)*277.-u*116.);
 vec3 membrane=mix(vec3(.251,.145,.052),vec3(.065,.086,.084),smoothstep(.53,.76,u));
 membrane*=.82+.31*rays+.35*bell(wing*105.);
 membrane+=vec3(.18,.205,.185)*smoothstep(.781,.90,u)*bell(leading*68.)*(.48+.41*z);
 float opacity=mask(wing,e)*(.68+.12*rays+.14*bell(wing*95.));
 vec3 skin=membrane;
 if(body<e){
 float f=clamp(v/max(radius,.001),-1.,1.);
 float side=abs(f+bank*.64);
 vec3 N=normalize(vec3(.24*cos(5.*u),f,sqrt(max(.001,1.-f*f))));
 vec3 H=normalize(vec3(L,1.55));
 float diffuse=max(0.,dot(N,normalize(vec3(L,.83))));
 vec2 scaleUV=vec2(u*59.,f*6.);
 scaleUV.x+=.5*mod(floor(scaleUV.y),2.);
 float scales=hash(floor(scaleUV));
 float cresc=bell((fract(scaleUV.x)-.78+.92*sq(fract(scaleUV.y)-.5))*5.);
 float facets=smoothstep(.15,.23,u);
 float spec=bell((N.y-H.y+.11*bank+.18*(scales-.5)*facets)*5.6)*bell((N.x-H.x)*2.7);
 vec3 back=mix(vec3(.019,.044,.035),vec3(.095,.099,.037),id);
 vec3 base=mix(back,vec3(.48,.57,.53),smoothstep(.36,1.04,side));
 base*=.25+diffuse*.91;
 base+=vec3(.78,.92,1.)*spec*(.16+.84*side)*(.44+.7*scales);
 base*=1.+facets*(.58*(scales-.52)+.18*cresc);
 base*=1.-.44*bell((side-.73)*13.)*facets;
 float gill=u-.201+.048*sq(f)-.014*f;
 base*=1.-.79*bell(gill*131.)*smoothstep(.14,.7,abs(f));
 base+=vec3(.26,.243,.14)*bell((gill+.015)*108.)*abs(f)*diffuse;
 // Dark folded dorsal, tilted in the direction of the bank.
 float dorsal=abs(v-.023*bank-.12*(u-.48)*sin(beat-2.))-.010;
 base*=1.-.76*mask(max(dorsal,abs(u-.504)-.076),e);
 float eye=length(vec2(u-.091,abs(v)-.038));
 base=mix(base,vec3(.39,.305,.106),mask(eye-.015,e));
 base=mix(base,vec3(.002,.004,.003),mask(eye-.011,e));
 base+=.73*bell(185.*length(vec2(u-.087,abs(v)-.042)));
 float fill=mask(body,e);
 skin=mix(skin,base,fill);
 opacity=mix(opacity,1.,fill);
 }
 depth=z;
 coverage=opacity;
 animal=skin*light(p+.048*z)*(.76+.91*z)+vec3(.004,.022,.022)*(1.-z);
}
void main(){
 phase=fract(uTime/3.);time=tau*phase;
 px=(uCamMode==1?.4:1.)/uResolution.y;
 vec2 p=mat2(.966,-.259,.259,.966)*(gl_FragCoord.xy-.5*uResolution)*px;
 if(uCamMode==1)p+=vec2(-.16,.24);
 sun=uLightMode==3?vec2(-.26,-.97):normalize(vec2(-.72,.82));
 wave=.0028*sin(42.*p.yx+time+1.4*sin(p*23.-time))+.0011*sin(91.*p+time*2.+1.67*cos(p.yx*47.-time));
 p+=wave;
 vec3 c=reef(p);
 shadow=1.;coverage=0.;depth=-1.;animal=vec3(0.);
 float cell=floor((p.x+.96)/.32-phase*6.);
 for(int i=0;i<10;i++){
 float lane=float(i)-4.5;
 if(p.y*sign(lane)<.045*abs(lane)-.284)continue;
 for(int j=-1;j<=1;j++)swim(p,lane,cell+float(j));
 }
 c=mix(c*shadow,animal,coverage);
 c+=vec3(.002,.014,.021)*(.8-.56*p.y)*(1.-coverage*.64);
 c*=.96*exp(-2.18*dot(p,p)+.65*p.y);
 if(uLightMode==3)c*=vec3(.52,.86,1.2)*exp(-2.*p.y);
 if(uLightMode==2)c*=vec3(1.42,.85,.52);
 c=max(vec3(.0),c)+vec3(.0015,.008,.012);
 c=sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
