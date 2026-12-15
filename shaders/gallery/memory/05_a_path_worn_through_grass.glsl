#version 300 es
precision highp float;
precision highp int;
// 984   After the walker
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
#define sat(x) clamp(x,0.,1.)
float hash(vec2 p){
 uvec2 q=uvec2(ivec2(p));
 uint n=q.x*1597334677u+q.y*3812015801u;
 n=(n^(n>>16))*2246822519u;
 return float(n^(n>>13))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
// Ground coordinates in metres
float trail(float y){return .225*sin(3.32*y+.29)+.092*y-.054;}
float phase,t;
vec4 pressure(vec2 p){
 float n=floor(p.y/.425+.5),y=.425*n;
 float side=2.*mod(n,2.)-1.;
 vec2 q=p-vec2(trail(y)+side*.129,y);
 float a=.6*cos(3.32*y+.29)+side*.127;
 q=mat2(cos(a),sin(a),-sin(a),cos(a))*q;
 float r=length(q/vec2(.085+.014*sin(26.*q.y),.176));
 float age=3.*fract(phase-.315-n/7.-.16*q.y);
 float load=smoothstep(0.,.115,age)*(1.-smoothstep(.28,1.82,age));
 load*=1.-smoothstep(.179,.212,abs(p.y-y));
 return vec4(load*(1.-smoothstep(.68,1.42,r)),sin(a),q);
}
float wearAt(vec2 p){
 float margin=abs(p.x-trail(p.y))+.211*(noise(p*5.)-.5)+.139*(noise(15.*p)-.5);
 return (1.-smoothstep(.065,.332,margin))*(1.-uOpen);
}
void main(){
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 float zoom=uCamMode==1?.40:1.;
 vec2 v=uv*zoom+vec2(-.156,-.124)*(1.-zoom)/.6;
 float z=1./(1.-v.y*1.39);
 vec2 p=vec2(1.28,1.76)*v*z;
 float px=1.28*z*zoom/uResolution.y;
 phase=fract(uTime/3.); t=phase*6.2831853;
 float a=noise(p*3.3),b=noise(p*11.),c=noise(p*35.),d=noise(p*101.),e=noise(p*308.);
 float wear=wearAt(p);
 float sun=smoothstep(.155,.65,.65*noise(p*vec2(1.86,2.1)+2.76)+.23*a+.12*b+.092*p.y);
 float grit=hash(floor(p*770.));
 float soil=.13+.39*c+.47*d+.44*e+.27*grit;
 // Pebbles and their offset shadows in compacted loam
 vec2 cell=p*38.;
 float rock=hash(floor(cell));
 vec2 q=fract(cell)-.5+.35*(fract(rock*vec2(51.,93.))-.5);
 q.x+=q.y*(rock-.5);
 q.y*=1.16+.57*fract(rock*29.);
 float rad=.022+.205*rock*rock*rock;
 float dist=length(q)+.042*(e-.5)-rad;
 soil*=1.-.61*(1.-smoothstep(rad,rad+.115,length(q+vec2(.046,.09))));
 soil=mix(soil,.61+.34*grit+.65*sat(.36+(q.x*.48+q.y)/rad),1.-smoothstep(-px*18.,px*18.,dist));
 vec3 col=mix(vec3(.033,.054,.014),vec3(.212,.111,.052),smoothstep(.28,1.,wear+.34*(c-.5)))*soil*soil;
 float bank=p.x-trail(p.y);
 float shade=smoothstep(.21,.88,wearAt(p+vec2(.086,.044))+.23*(c-.5));
 col*=(.38+sun*(.21+shade*1.2))*(.55+.45*wear);
 // Transient compaction exposes moist facets along the sole ridges.
 vec4 contact=pressure(p);
 float loadNow=smoothstep(.035,.79,contact.x+.095*(c-.5));
 float mark=fract(37.*(contact.w+.28*abs(contact.z)+.006*d+.005*c));
 float soleEdge=smoothstep(.028,.05,abs(contact.z));
 mark=fract(mark+.31*soleEdge);
 loadNow*=.51+.49*smoothstep(.014,.055,abs(contact.w+.036));
 float ridge=smoothstep(.02,.27,mark)-smoothstep(.54,.91,mark);
 float shine=smoothstep(.44,.84,e*.39+d*.27+.45*ridge);
 col=mix(col,col*(.29+.47*ridge)+vec3(.072,.067,.052)*shine*(.34+.67*sun),loadNow*wear);
 // Low thatch, broken stems and leaf litter beneath living blades.
 for(int m=0;m<4;m++){
  vec2 tile=p*(10.+float(m)*1.3)+float(m)*38.23;
  float seed=hash(floor(tile));
  vec2 f=fract(tile)-.5+.37*(fract(seed*vec2(27.,73.))-.5);
  float angle=seed*6.283;
  f=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*f;
  f.y+=f.x*f.x*(fract(189.*seed)-.5)*1.85;
  float h=sat(1.-abs(f.x)/(.08+.22*fract(seed*29.)));
  float w=(.008+.024*seed)*sqrt(h);
  float line=sat((w-abs(f.y))/(px*13.)+.5)*smoothstep(0.,.18,h);
  col*=1.-.45*sat(.5+(w-abs(f.y+.026))/(px*15.))*h;
  col=mix(col,vec3(.39,.246,.091)*(.34+.72*sun)*(.46+seed)*(.6+.39*step(0.,f.y)),line*sat(.32+1.3*b-.69*wear));
 }
 // Wind moves the tips. Root positions never depend on time.
 float gust=sin(t-3.7*p.x+2.33*p.y)+.38*sin(2.*t+5.*p.y);
 const float S=.056;
 vec2 grid=floor(p/S);
 for(int j=0;j<4;j++){
  for(int i=-1;i<=1;i++){
   vec2 cellID=grid+vec2(i,-j);
   float key=hash(cellID);
   vec2 root=(cellID+.5+.74*(fract(key*vec2(333.3,91.7))-.5))*S;
   vec2 delta=p-root;
   if(delta.y<-.006||abs(delta.x)>.063||delta.y>.166)continue;
   float potential=.049+.108*key;
   if(delta.y>potential+.005)continue;
   float wearR=abs(bank)>.64?0.:wearAt(root);
   float fertility=fract(key*719.);
   float stands=smoothstep(.0,.88,1.-wearR+.85*(fertility-.43));
   vec2 load=abs(bank)>.55?vec2(0.):pressure(root).xy;
   float press=load.x;
   float height=potential*(.58+.42*stands);
   float projected=height*(1.-.83*press);
   if(delta.y>projected+.005)continue;
   float invHeight=1./projected;
   float straw=fract(key*233.)+.54*wearR;
   float lean=(fract(key*47.)-.5)*.073+.004*gust+.036*(a-.5);
   float spread=.019+.029*fract(key*99.);
   float count=6.+5.*stands-2.65*wearR;
   for(int k=0;k<11;k++){
    if(float(k)>count)break;
    float id=fract(key*(17.21+float(k)*39.73)+float(k)*.291);
    vec3 rand=fract(id*vec3(387.,71.,131.));
    float across=id*2.-1.;
    float l=(.36+.64*rand.y)*(1.-.18*abs(across));
    float dy=(delta.y+.01*(rand.z-.5))*invHeight;
    if(dy<0.||dy>=l)continue;
    float u=dy/l;
    
    float splay=spread*across;
    float bend=lean+splay*.83+press*load.y*.037;
    float start=.030*(fract(id*29.)-.5);
    float tip=clamp(splay+bend,-.054,.054);
    float dir=.48*splay+.56*lean+.057*(rand.z-.5);
    float x=delta.x-mix(start,tip,u*u)-dir*u*(1.-u);
    float width=(.0014+.00255*rand.x)*(1.-u*u*u)*(.64+.36*stands);
    float slope=(dir+2.*(tip-start-dir)*u)*invHeight/l;
    if(abs(x)>.012)continue;
    float aa=min(.007,.72*px*sqrt(1.+slope*slope*z*z));
    float cover=sat(.5+(width-abs(x))/(2.*aa))-sat(.5+(-width-abs(x))/(2.*aa));
    if(cover<.002)continue;
    float rib=clamp(x/width,-1.,1.);
    float fold=smoothstep(-.12,.11,rib+.27*across);
    float dry=smoothstep(.97,1.31,straw+.42*rand.z);
    vec3 leaf=mix(vec3(.028,.089,.018),vec3(.23,.302,.061),rand.x*.56+.44*a);
    leaf=mix(leaf,vec3(.42,.286,.121),dry);
    float light=(.15+1.39*u*u)*(.39+1.42*sun)*(.56+.68*rand.z);
    light*=.61+.63*fold+.29*abs(rib);
    if(uLightMode==2)light*=.44+1.78*sat(rib);
    if(uLightMode==3)light*=.54+u*u+.31*fold;
    float facing=abs(rib);
    light*=.72+.43*rand.y+.34*facing;
    col=mix(col,leaf*light*mix(1.,1.56,press),cover*smoothstep(0.,.21,u));
   }
  }
 }
 // Clover in low open patches, three folded leaflets and a pale chevron
 for(int k=0;k<3;k++){
  vec2 tile=p*(12.+float(k)*3.)+float(k)*16.7;
  float key=hash(floor(tile));
  if(key>.42)continue;
  vec2 f=fract(tile)-.5+.29*(fract(key*vec2(219.,51.))-.5);
  if(dot(f,f)>.14)continue;
  float angle=atan(f.y,f.x+.000001)+key*33.;
  float phi=mod(angle+1.0472,2.0944)-1.0472;
  float scale=.62+.65*fract(key*277.);
  vec2 local=length(f)*vec2(sin(phi),cos(phi))/scale;
  float axis=abs(local.x);
  float radius=length((local-vec2(0.,.139))*vec2(1.14,1.))+.035*exp(-81.*axis)*step(.14,local.y);
  float mask=smoothstep(.34,.69,b+.18*(c-.5))*(1.-.71*loadNow)*(1.-smoothstep(.48,.92,wear));
  float chevron=1.-smoothstep(.004,.029,abs(local.y+.62*axis-.165));
  vec3 leaf=vec3(.068,.178,.048)*(.51+.65*step(0.,local.x)+.47*chevron+.36*key)*(.38+sun);
  col*=1.-.57*mask*(1.-smoothstep(.13,.19,radius));
  col=mix(col,leaf,mask*sat(.5+(.118-radius)/(px*21.)));
 }
 // Taller flowering culms. Invert the lateral bend for each root band.
 for(int j=0;j<3;j++){
  float band=floor(p.y*6.)-float(j);
  float dy=p.y-band/6.;
  float seed=hash(vec2(band,81));
  float lean=(seed-.5)*.71;
  float arc=.157*sin(t+seed*19.-band*.44)+.67*(fract(seed*37.)-.5);
  float xx=(p.x-dy*(lean+arc*dy))*4.3+seed*47.;
  float key=hash(vec2(floor(xx),band+351.));
  float ht=.226+.162*fract(key*143.);
  float along=dy/ht;
  if(along>1.04||key<.37)continue;
  float dx=(fract(xx)-.5+.71*(fract(key*19.)-.5))/4.3;
  if(abs(dx)>.012)continue;
  float root=p.x-dx-dy*(lean+arc*dy);
  if(abs(root-trail(band/6.))<(.29+.066*key)*(1.-uOpen))continue;
  float top=sat((along-.78)*4.55);
  float plume=4.*top*(1.-top);
  float grain=fract(top*11.+step(dx,0.)*.5);
  float husk=1.-abs(2.*grain-1.);
  float width=.00112*(1.-top)+plume*(.0031+.0021*husk);
  float edge=abs(dx)-width;
  float blur=px*.82+.00036;
  float cover=sat(.5-edge/(2.*blur))*min(1.,width/blur*1.6);
  float awns=plume*sat(1.-abs(dx)*141.)*smoothstep(.66,1.,fract(top*23.-abs(dx)*740.));
  vec3 straw=mix(vec3(.24,.27,.047),vec3(1.,.57,.137)*(.41+.88*husk+.47*step(0.,dx)),smoothstep(.77,.83,along));
  straw*= (.22+sun*1.22)*(.42+key);
  col=mix(col,straw,smoothstep(.37,.85,along)*max(cover,.54*awns));
 }
 // Subpixel coverage approaches the local canopy average with distance.
 float farBlur=smoothstep(.57,2.63,p.y);
 vec3 mean=mix(vec3(.086,.122,.027),vec3(.163,.078,.043),wear)*(.4+.96*sun)*(.49+.68*b);
 col=mix(col,mean,.86*farBlur);
 if(uLightMode==2)col*=vec3(1.65,.8,.45)*(.55+1.3*sun);
 if(uLightMode==3)col*=vec3(2.6,1.75,1.)*(.79+min(p.y,.54));
 col*=mix(vec3(.75,.98,1.81),vec3(1.18,1.,.82),sun);
 col=mix(col,vec3(.78,.65,.45),.13*smoothstep(.63,2.92,p.y));
 col*=1.18-.8*dot(uv,uv);
 col=(col*(2.51*col+.03))/(col*(2.43*col+.59)+.14);
 col=pow(sat(col+.0012),vec3(.454545));
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
