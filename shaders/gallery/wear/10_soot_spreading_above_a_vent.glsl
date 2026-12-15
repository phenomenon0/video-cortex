#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-10-soot-spreading-above-a-vent
// Cast-iron furnace register. Particulates plate onto a painted masonry wall.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uOpen;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float sq(float v) { return v*v; }
float bell(float x){return exp(-x*x);}
float sat(float x){return clamp(x,0.,1.);}
float box(vec2 p,vec2 b,float r){
 vec2 d=abs(p)-b+r;
 return length(max(d,0.))+min(max(d.x,d.y),0.)-r;
}
vec3 L;
float pitch=.118;
float channel(float x){return x-pitch*clamp(floor(x/pitch)+.5,-4.5,4.5);}
float flow(float i){return .26+1.15*hash(vec2(i,4.1));}
// Persistent wall loading from ten flues, widening and diluting with height.
float traceSoot(vec2 p){
 float h=max(0.,p.y-.218);
 vec2 a=vec2(p.x-.23*h*h,h);
 a.x-=.09*h;
 float bend=(fbm(a*vec2(4.,2.))-.5)*(.015+.95*h);
 float s=0.;
 for(int i=0;i<10;i++){
  float k=float(i)-4.5;
  float w=.032+h*(.088+.083*hash(vec2(k,5)));
  float dx=a.x+bend-k*pitch*(1.-.2*h)+.09*h*sin(k*3.2+h*6.);
  s+=flow(k)*bell(dx/w)*.045/w;
 }
 float streak=fbm(a*vec2(35.,6.)+bend*4.);
 return smoothstep(.105,.22,p.y)*s*exp(-1.92*h*h)*(.48+1.28*streak);
}
vec3 masonry(vec2 p){
 float grain=fbm(p*107.),mottle=fbm(6.*p),sand=noise2(p*389.);
 vec2 uv=p+.013*(mottle-.5)+.016*(grain-.5);
 float row=floor((uv.y+.19)/.405);
 vec2 b=vec2(uv.x+.46*row+.06,uv.y+.19);
 vec2 dim=vec2(.92,.405);
 float id=hash(floor(b/dim));
 float joint=box(mod(b,dim)-.5*dim,.5*dim-.014,.022);
 float edge=smoothstep(-.025,.009,joint);
 float pore=smoothstep(.61,.85,grain*.53+sand*.47);
 float relief=.0021*grain+.00044*sand-.009*edge-.001*pore+.012*mottle;
 vec2 slope=vec2(dFdx(relief),dFdy(relief))/max(length(dFdx(p)),.0001);
 vec3 n=normalize(vec3(-slope,1.));
 id=mix(id,.48,edge);
 float wear=smoothstep(.635,.79,mottle*.48+.28*grain+.24*id+.077*edge);
 vec3 c=mix(vec3(.834,.782,.676),vec3(.55,.324,.193),wear);
 c*=.76+.3*grain+.15*id-.115*edge-.15*pore;
 float carbon=traceSoot(p);
 c=mix(vec3(.062,.056,.05),c,exp(-2.65*carbon*(.28+grain+.22*edge+.42*mottle)));
 // Sweep shadow from the wall contact to the face, including grazing incidence.
 float shade=1.;
 for(int j=0;j<=6;j++)
   shade=min(shade,box(p+.012*float(j)*L.xy/L.z,vec2(.748,.244),.053));
 float ao=exp(-22.*max(0.,box(p,vec2(.75,.245),.05)));
 float key=smoothstep(-.023,.032,shade);
 return c*(.42*vec3(.82,.94,1.1)+.87*max(dot(n,L),0.)*key)*(1.-.58*ao);
}
vec2 screw(vec2 p){
 float a=p.x>0.?.63:-.84;
 p.x-=(p.x>0.? .682:-.682);
 return mat2(cos(a),sin(a),-sin(a),cos(a))*p;
}
// Positive outside the iron. Rounded through-slots leave a continuous perimeter.
float casting(vec3 p){
 float rim=box(p.xy,vec2(.748,.244),.053);
 float throat=box(p.xy,vec2(.622,.19),.035);
 float base=max(rim,abs(p.z-.024)-.032);
 float bead=length(vec2(rim+.016,p.z-.054))-.015;
 float lip=length(vec2(throat-.014,p.z-.075))-.012;
 float face=max(rim+.029,abs(p.z-.05)-.024);
 float hole=box(vec2(channel(p.x),p.y),vec2(.035,.168),.032);
 float grate=length(max(vec2(.006-hole,p.z-.076),0.))-.006;
 grate=max(max(grate,throat-.004),-p.z-.003);
 float d=min(min(base,face),min(bead,lip));
 d=min(max(d,-throat),grate);
 vec2 s=screw(p.xy);
 float bolt=max(length(s)-.029,abs(p.z-.081)-.012+.003*sq(length(s)/.032));
 bolt=max(bolt,-max(abs(s.y)-.005,.084-p.z));
 return min(d,bolt);
}
vec3 iron(vec3 p,vec3 eye){
 float e=.002;
 vec2 k=vec2(1,-1);
 vec3 n=normalize(k.xyy*casting(p+e*k.xyy)+k.yyx*casting(p+e*k.yyx)+k.yxy*casting(p+e*k.yxy)+k.xxx*casting(p+e*k.xxx));
 vec2 uv=p.xy+p.z*vec2(-.81,-.96);
 float grit=noise2(uv*537.),m=.67*fbm(uv*72.)+.33*fbm(uv*17.);
 float rust=smoothstep(.57,.74,m*.83+.17*grit+.108*bell((p.y+.18)/.05));
 float bolt=1.-smoothstep(.029,.031,length(screw(p.xy)));
 vec3 c=mix(vec3(.19,.216,.219),vec3(.48,.378,.25),bolt);
 c=mix(c,vec3(.39,.188,.085)*(.45+grit),rust);
 float ao=.3+.7*smoothstep(.01,.08,p.z);
 float shadow=1.;
 for(int i=1;i<=6;i++){
  float t=float(i)*.009;
  shadow=min(shadow,sat(6.*casting(p+n*.001+L*t)/t));
  ao*=1.-.1*sat(1.-casting(p+n*t)/t);
 }
 n=normalize(n+.13*vec3(grit-.5,m-.5,0.));
 vec3 r=reflect(-eye,n);
 float strip=bell((r.y-.67)/.17)*(.33+.67*sat(.5-r.x));
 float glint=pow(max(0.,dot(n,normalize(L+eye))),38.);
 return (1.-.63*traceSoot(p.xy)*.33)*ao*(c*(.43+.83*shadow*max(dot(L,n),0.))*(.62+.68*m+.22*grit)
 +(.32*strip+.59*glint*shadow)*(1.-.83*rust)*(.5+.77*grit));
}
// Stagger two independently seeded columns. Each resets at zero optical weight.
float exhaust(vec2 p,float f,float seed){
 float h=max(p.y-.13,0.);
 vec2 q=vec2(p.x-.23*h*h-.09*h,h-1.92*f+seed);
 float swirl=fbm(q*3.9+3.2)-.5;
 q+=vec2(swirl,.5*swirl)*(.03+.66*h);
 q.x+=.23*h*(fbm(q*10.)-.5);
 float v=fbm(q*vec2(13.,6.));
 float sum=0.;
 for(int i=0;i<10;i++){
  float k=float(i)-4.5;
  float w=.018+.18*h;
  sum+=flow(k)*bell((q.x-k*pitch*(1.-.28*h))/w)*.05/w;
 }
 return sum*smoothstep(.048,.22,p.y)*exp(-1.55*h*h)*smoothstep(.34,.79,v);
}
void main(){
 vec2 st=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec3 target=uCamMode==1?vec3(.38,.19,0):vec3(.07,.466,0);
 vec3 eye=normalize(vec3(.30,.31,1));
 vec3 right=normalize(cross(vec3(0,1,0),eye));
 vec3 up=cross(eye,right);
 vec3 ro=target+eye*(uCamMode==1?1.76:4.19);
 vec3 rd=normalize(-eye+(right*st.x+up*st.y)*.47);
 vec2 wall=ro.xy-rd.xy*ro.z/rd.z;
 L=normalize(uLightMode==2?vec3(-1,.4,.235):uLightMode==3?vec3(.75,.8,.34):vec3(-.72,.82,.79));
 vec3 col=masonry(wall);
 vec3 p=vec3(wall,0)+rd*(.105/rd.z);
 if(abs(p.x)<.85&&abs(p.y)<.36){
  if(box(wall,vec2(.6,.178),.03)<0.) col=vec3(.032,.036,.04);
  for(int i=0;i<55;i++){
   float d=casting(p);
   if(d<.00012){col=iron(p,-rd);break;}
   p+=rd*d;
   if(p.z<0.)break;
  }
 }
 vec2 air=wall+rd.xy*(.105/rd.z);
 float t=fract(uTime/3.);
 float smoke=mix(exhaust(air,t,0.),exhaust(air,fract(t+.5),7.2),sq(cos(3.14159265*t)));
 col=mix(col,vec3(.414,.403,.382),1.-exp(-1.58*smoke));
 col*=1.-.43*dot(st,st);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(clamp(col,.018,.995),1.);
}
