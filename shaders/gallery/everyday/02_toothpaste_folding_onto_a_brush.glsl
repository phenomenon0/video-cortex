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
float hash(vec2 v){
 uvec2 p=floatBitsToUint(v+17.21);
 uint n=p.x*1664525u+p.y*1013904223u;
 n=(n^(n>>16))*2246822519u;
 n=(n^(n>>13))*3266489917u;
 return float(n^(n>>16))*2.3283064e-10;
}
float noise(vec2 p){
 vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
 return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
vec3 V,L,key;
float startX,endX,lift,drop,amount,px;
vec2 mouth;
float ridge(float x,float w){return exp(-sq(x/w));}
vec3 gloss(vec3 n,float rough){
 vec3 r=reflect(-V,n);
 float f=pow(1.-sat(dot(n,V)),4.);
 float a=pow(sat(dot(r,L)),14./rough);
 float soft=ridge(r.y-.76,.055*rough)*S(-.2,.5,-r.x);
 float b=ridge(r.x-.84,.045*rough)*S(-.3,.6,r.y);
 return (key*(a+soft)+vec3(.42,.8,1.)*b)*(.54+f)+vec3(.38,.72,1.)*f*.42;
}
// Sweep around the moving elbow. q is the outward section coordinate.
vec4 paste(vec3 p){
 float x=clamp(p.x,startX,endX);
 // Ease the centreline tangent into the rounded cap.
 x-=.23*sat((x-startX)/.23)*sq(1.-sat((x-startX)/.23));
 float y=.316+.041*sin(x*4.2)+.016*sin(x*7.);
 float r=.414+.022*sin(x*4.2+.5);
 vec2 d=p.xy-vec2(endX,y+.52);
 float q=p.y-y;
 float s=min(p.x,endX);
 q+=.08*min(p.x-startX,0.);
 float h=0.;
 float dist=length(vec3(min(p.x-startX,0.),q,p.z*.92))-r;
 if(d.x>0.){
   float len=length(vec2(d.x,min(d.y,0.)));
   q=.52-len;
   h=max(d.y,0.);
   float a=atan(d.x,max(.0001,-d.y));
   s+=.52*a+h;
   float tip=S(.65,1.6,a);
   float k=lift*tip;
   float shrink=.32*k+.68*lift*sat(h/.5)*(.66+.34*sat(h/.5));
   r*=1.-shrink;
   q-=.16*lift*sq(sat(h/.5));
   dist=max(length(vec2(q,p.z*.92))-r,h-.5);
 }
 return vec4(dist,s,q,p.z*.92);
}
float body(vec3 p){
 float t=S(1.55,2.85,p.x);
 vec2 a=vec2(length(vec2(min(p.x+1.55,0.),p.z))-.68+.29*t,abs(p.y+1.27+.09*t)-.225+.058*t)+.127;
 return length(max(a,0.))+min(0.,max(a.x,a.y))-.127;
}
float neck(vec3 p){
 vec2 v=p.xy-mouth;
 float r=length(vec2(v.x-.16*v.y,p.z));
 float w=.495+.053*S(.25,.29,v.y)*S(-1.04,-.97,-v.y)*(.5+.5*sin(30.*v.y-atan(p.z,v.x-.16*v.y+.00001)));
 w+=.78*S(1.,1.58,v.y);
 vec2 a=vec2(r-w,-v.y)+.04;
 return min(max(a.x,a.y),0.)+length(max(a,0.))-.04;
}
float field(vec3 p,int id){return id==0?paste(p).x:id==1?body(p):neck(p);}
vec3 normalAt(vec3 p,int id){
 const vec2 k=vec2(1,-1);
 float e=.001;
 return normalize(k.xyy*field(p+e*k.xyy,id)+k.yyx*field(p+e*k.yyx,id)+k.yxy*field(p+e*k.yxy,id)+k.xxx*field(p+e*k.xxx,id));
}
vec3 shade(vec3 p,int id){
 vec3 n=normalAt(p,id);
 vec3 albedo=vec3(.85,.88,.89);
 float ao=1.,rough=1.;
 if(id==0){
  vec4 m=paste(p);
  float s=m.y,a=atan(m.z,m.z==0.?.0001:m.w);
  float u=a+.018*sin(13.*s+2.*a)+.012*(noise(vec2(s*8.,a*4.))-.5)+.22*sin(3.6*s)+.09*sin(6.4*s+.3)+.04*s;
  float band=S(.21,.39,cos(4.*u+.2));
  float blue=S(.56,.74,cos(4.*u-2.8));
  albedo=mix(vec3(.96,.94,.88),mix(vec3(.84,.007,.024),vec3(.0,.48,.32),uOpen),band);
  albedo=mix(albedo,vec3(.001,.146,.58),blue);
  float grain=noise(vec2(s*70.,a*92.));
  albedo*=.92+.16*grain;
  n=normalize(n+vec3(.013*(grain-.5),n.z*.023,-n.y*.023)*(sin(92.*u)+sin(57.*u)));
  ao=.42+.58*S(-.05,.32,p.y);
  ao*=1.-.49*ridge(p.x-mouth.x,.55)*S(-.9,0.,p.y-mouth.y);
  float groove=sin(43.*u+2.*sin(15.*u)+.5*sin(7.*s))+sin(19.*u);
  float grit=noise(vec2(s*166.,a*94.));
  n=normalize(n+vec3(.028*(grit-.5),n.z,-n.y)*vec3(1.,.041*groove+.04*(grain-.5),.041*groove));
  // Air inclusions caught in the outer gel, in transported material space.
  vec2 cell=vec2(s,a*.415)*26.;
  vec2 id2=floor(cell);
  vec2 offset=fract(cell)-.5+.54*(vec2(hash(id2),hash(id2+111.))-.5);
  float size=hash(id2-37.);
  float edge=length(offset)-.158*size;
  float bead=S(.78,.98,size)*(1.-S(-.05,.058,edge));
  albedo*=1.-.36*bead;
  albedo+=bead*vec3(.78,.9,1.)*ridge(length(offset-vec2(-.044,.071)),.052);
  rough=.54;
  albedo+=vec3(.066,.049,.042)*S(.3,.9,n.y);
  ao*=.76+.26*S(-.1,.66,p.y);
 }else if(id==1){
  vec2 cell=p.xz/vec2(.293,.228);
  vec2 center=clamp(round(cell),vec2(-6,-2),vec2(6,2));
  float socket=length((cell-center)*vec2(.293,.228));
  if(abs(center.x)+abs(center.y)<7.5)
    ao*=1.-.92*S(.92,1.,n.y)*(1.-S(.092,.184,socket));
  ao*=1.-.49*S(.9,1.,n.y)*(1.-S(.36,.69,abs(p.z)));
  float line=p.y+1.31+.05*sin(2.*p.x);
  albedo=mix(vec3(.002,.06,.115),vec3(.013,.45,.52),S(-.014,.014,line));
  albedo=mix(albedo,vec3(.7,.94,.94),S(.105,.11,line+.065*S(1.6,2.7,p.x)));
  ao*=.55+.45*S(.42,.68,p.z);
 }else{
  albedo=mix(albedo,vec3(.01,.18,.28),S(1.27,1.30,p.y-mouth.y));
  ao=.63+.37*S(.0,.26,p.y-mouth.y);
 }
 float l=sat((dot(n,L)+.34)/1.34);
 vec3 rim=vec3(.45,.76,.89)*pow(sat(dot(n,normalize(vec3(.58,.9,-.52)))),5.);
 vec3 wet=gloss(n,rough);
 if(uLightMode==3){
   wet+=vec3(.53,.86,1.1)*pow(1.-sat(dot(n,V)),1.8);
   albedo+=vec3(.085,.14,.15)*S(.1,.94,n.y);
 }
 if(id==0){
   vec3 r=reflect(-V,n);
   wet+=vec3(.99)*ridge(r.y-.48,.056)*S(.32,.81,r.z);
   wet+=vec3(.23,.38,.52)*ridge(r.y+.61,.17)*S(.52,.88,r.z);
 }
 return ao*(albedo*(vec3(.102,.145,.19)+key*l*.94+rim)+wet);
}
// Project the individual nylon filaments onto the camera plane, back to front.
vec3 fibres(vec2 uv,vec3 col){
 float c=V.z,b=V.y;
 for(int row=-2;row<=2;row++){
  float z=float(row)*.228;
  float y=(uv.y+b*z)/c;
  float h=sat((y+1.045)/1.1);
  float idx=round(uv.x/.293/(1.+.038*h));
  if(abs(idx)>6.||abs(idx)+abs(float(row))>7.)continue;
  float x=idx*.293;
  float rel=uv.x-x*(1.+.038*h);
  float top=.015+.065*cos(idx*1.13)+.09*S(4.,6.,abs(idx));
  float rnd=hash(vec2(idx,row));
  rel-=(rnd-.5)*.042*h*h;
  top+=.036*(rnd-.5)-.045*amount*S(-2.,-1.47,x)*S(-endX-.91,-endX-.28,-x);
  if(abs(rel)>.17||y>top+.1||y< -1.09)continue;
  vec3 tint=abs(idx)>4.||abs(idx)<1.5?vec3(.013,.39,.54):vec3(.69,.87,.86);
  // Invert the fan projection and test the nearest five strands in each layer.
  float nearX=round(rel/(.022*(1.+.16*h)))+5.;
  for(int j=0;j<15;j++){
    float slot=nearX+float(j%5)-2.;
    float layer=float(j/5);
    float f=slot+11.*layer;
    if(slot<0.||slot>10.||f>31.)continue;
    vec2 seed=vec2(f+idx*37.,float(row));
    float a=hash(seed),d=hash(seed+83.),g=hash(seed+47.);
    float dx=rel-((slot-5.)*.022+(a-.5)*.021)*(1.+.16*h)-(d-.5)*.049*h*h;
    float base=-1.047+.029*sqrt(max(0.,1.-sq(rel/.132)))-.026*layer+.011*a;
    if(y<base)continue;
    float dy=y-top-(g-.5)*.061+.022*(layer-1.);
    float w=.010+.004*d;
    float rr=length(vec2(dx,max(dy,0.)));
    float cover=1.-S(w-px*.65,w+px*.65,rr);
    if(cover<=.001)continue;
    float depth=(.18+.72*h*h+.114*float(row))*(.18+.82*S(-1.09,-.74,y));
    depth*=.49+.51*sqrt(max(.0,1.-sq(rel/.153)));
    float shadow=1.-.78*amount*S(-1.99,-1.42,uv.x)*S(-endX-.94,-endX-.4,-uv.x)*S(-.54,.0,y)*(1.05-.058*float(row));
    float sp=ridge(dx/w+L.x*.52,.32);
    vec3 fiber=tint*(.44+.62*g+.18*dx/w)+vec3(.25,.42,.49)*sp*(.35+.65*ridge(y+.5+.14*idx*.28+.21*d,.23))+vec3(.54)*S(-.03,.014,dy);
    col=mix(col,fiber*max(.025,depth)*shadow*(.65+.36*L.y+.2*L.z),cover);
  }
 }
 return col;
}
void main(){
 float t=fract(uTime/3.)*3.;
 float run=S(.02,1.28,t);
 startX=-1.55;
 endX=-1.55+2.53*run-2.53*S(2.37,2.62,t);
 lift=S(1.22,1.46,t)*(1.-S(2.37,2.60,t));
 amount=1.-S(2.3,2.35,t)+S(2.74,2.99,t);
 drop=4.1*(S(2.03,2.36,t)-S(2.52,2.94,t));
 mouth=vec2(-1.03+2.53*(run-S(1.94,2.57,t)),.836+.041*sin(endX*4.2)+.016*sin(endX*7.)+1.61*S(1.22,1.84,t)-1.12*S(1.89,2.48,t)-.49*S(2.59,2.93,t));
 V=vec3(0,.28,.96);
 L=normalize(uLightMode==2?vec3(-1,.15,.04):uLightMode==3?vec3(.4,.53,-1):vec3(-.56,.82,.58));
 key=uLightMode==2?vec3(1.43,.81,.45):vec3(1.15,1.09,1.);
 float zoom=uCamMode==1?1.83:4.18;
 px=zoom/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
 vec3 col=mix(vec3(.003,.009,.027),vec3(.049,.23,.28),S(-.56,.68,uv.y-.42*uv.x));
 col+=vec3(.47,.57,.54)*ridge(uv.x+.49-.29*uv.y,.127)*S(-.35,.62,uv.y);
 col+=vec3(.036,.084,.09)*ridge(uv.x-.44,.115);
 col+=vec3(.12,.17,.19)*ridge(uv.x+.48,.24)*ridge(uv.y+.28,.062);
 col+=vec3(.028,.046,.062)*noise(uv*4.+.68);
 uv=mat2(.994,.109,-.109,.994)*uv*zoom+(uCamMode==1?vec2(.52,.19):vec2(0,-.055));
 vec3 o=vec3(uv.x,uv.y*V.z,-uv.y*V.y);
 vec3 local=o+vec3(0,drop,0);
 bool covered=false;
 // Front-to-back object bounds exclude hidden brush work.
 for(int id=-1;id<=1;id++){
  int obj=id==-1?2:id;
  vec3 ro=obj==2?o:local;
  float y=obj==2?uv.y:uv.y+drop*V.z;
  if(obj==1&&(y< -1.78||y>.45||uv.x< -2.25))continue;
  if(obj==0 && t>2.59){
    if(amount<.001)continue;
    // The next bead swells at the orifice while the clean brush rises.
    vec3 anchor=vec3(mouth,0);
    ro=anchor+(o-anchor)/amount;
    ro-=V*dot(ro,V);
    ro.y-=.49*(1.-S(2.59,2.93,t));
    y=ro.y*V.z-ro.z*V.y;
  }
  if(obj==0&&(amount<.001||y<-.26||y>1.54||ro.x< -2.04||ro.x>endX+1.04))continue;
  if(obj==2&&(y<mouth.y*.96-.19||abs(uv.x-mouth.x-.16*(y-mouth.y))>1.55))continue;
  float z=obj==2?1.43:.81;
  if(obj==1 && y>-.81)z=-3.;
  if(obj==0)z=.61-y*.291667;
  for(int i=0;i<62;i++){
   vec3 p=ro+V*z;
   if(z< -2.1)break;
   float d=field(p,obj);
   if(d<.00055){col=shade(p,obj);covered=true;break;}
   z-=d*(obj==2?.68:.87);
  }
  if(covered && obj!=1)break;
  if(obj==1&&y> -1.27&&y<.43)col=fibres(vec2(uv.x,y),col);
 }
 col*=.84;
 col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
 col=pow(col,vec3(.4545))+.009*(hash(gl_FragCoord.xy)-.5);
 if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
 fragColor=vec4(col,1.);
}
