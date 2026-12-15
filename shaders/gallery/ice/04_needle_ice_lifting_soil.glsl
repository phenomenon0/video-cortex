#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-04-needle-ice-lifting-soil
// Needle ice beneath a torn lip of moist, stony soil.
precision highp float;
uniform vec2 uResolution;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float px;
float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
float fbm(vec2 p) {
    mat2 twist = mat2(1.68,1.20,-1.20,1.68);
    float sum = 0.0, amplitude = .53;
    for(int i=0;i<4;i++) {
        sum += amplitude*noise2(p);
        p = twist*p+vec2(3.2,7.1);
        amplitude *= .5;
    }
    return sum;
}
float sq(float x) { return x*x; }
float sat(float x){return clamp(x,0.,1.);}
float mask(float d,float a){return 1.-smoothstep(-a,a,d);}
vec3 lightDir;
// Relief of mixed gravel and clay. Keep mineral identity with the highest face.
vec2 grit(vec2 p){
 vec2 id=floor(p),best=vec2(0);
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 k=id+vec2(i,j);
  float s=hash(k);
  vec2 v=p-k-.1-.8*vec2(hash(k+2.1),hash(k-3.2));
  v.y+=v.x*(s-.5);
  float r=max(length(v)*.87,dot(abs(v),vec2(.61,.71)));
  float h=.22+.46*hash(k+13.)-r;
  if(h>best.x)best=vec2(h,s);
 }
 return best;
}
vec2 relief(vec2 p){
 vec2 a=grit(p*9.),b=grit(p*29.);
 float n=fbm(p*37.);
 float stone=smoothstep(.04,.24,a.x);
 return vec2(.09*fbm(p*7.)+.089*a.x+(.031*b.x+.032*n+.009*noise2(p*205.))*(1.-.68*stone),mix(b.y,a.y,stone));
}
vec3 loam(vec2 p,float d,float top){
 float e=max(.002,px*1.32);
 vec2 r=relief(p);
 vec2 slope=(vec2(relief(p+vec2(e,0)).x,relief(p+vec2(0,e)).x)-r.x)/e;
 vec3 n=normalize(vec3(-slope,1.));
 float ao=smoothstep(.034,.119,r.x);
 float shadow=sat(.78+16.*(r.x-relief(p+.048*lightDir.xy).x));
 float key=max(0.,dot(n,lightDir))*shadow;
 float shine=pow(max(0.,dot(n,normalize(lightDir+vec3(0,0,1)))),27.);
 vec3 earth=mix(vec3(.068,.033,.017),vec3(.22,.15,.098),pow(r.y,3.));
 return (1.+.55*top*exp(-abs(d)*72.))*(.35+.65*ao)*(.22+.78*top)*(.78+.44*fbm(p*4.))*(earth*(vec3(.35,.42,.55)+3.2*key)+vec3(.18,.21,.25)*shine*shadow);
}
float ground(float x){return -.61+.09*sin(3.8*x-2.)+.13*(noise2(vec2(x*4.,11.))-.5);}
vec3 frost(vec3 behind,vec2 p,float id,float x,float w,float height,float tilt,float drift,float depth){
 float foot=ground(x)-.31;
 float t=clamp((p.y-foot)/(height-foot),0.,1.25);
 float bow=(hash(vec2(id,7.))-.5)*.165;
 float y=p.y-height;
 float fault=noise2(vec2(y*4.2,id*7.));
 float axis=x+drift*t+bow*4.*t*(1.-t)+.029*(fault-.5);
 float aa=px+.006*depth;
 float u=p.x-axis;
 if(abs(u)>w+.08||p.y>height+.18||p.y<foot)return behind;
 for(int k=0;k<27;k++){
  vec2 key=vec2(float(k),id);
  float s=hash(key),g=hash(key+9.);
  float pos=(s-.5)*1.48*w;
  float off=pos*(1.09-.2*t)+.041*(g-.5)*sin(t*5.+s*2.)+.006*sin(t*9.+g*21.);
  float radius=(.004+.017*hash(key-4.))*(1.12-.24*t);
  float a=u-off;
  if(abs(a)>radius*1.14+aa+.004)continue;
  float band=noise2(vec2(y*13.,id+g*.24));
  float fleck=noise2(vec2(y*54.+a*4.,g*56.));
  a+=.005*(band-.5)+.002*(fleck-.5);
  radius*=.81+.32*band;
  float f=clamp(a/radius,-1.,1.);
  float end=y-off*tilt-.071+.19*pow(g,8.)+.065*depth;
  float cover=mask(max(abs(a)-radius,end+.009*f),aa);
  float edge=abs(f);
  float vein=noise2(vec2(f*3.+s*34.,y*9.+g*42.));
  float face=f*sign(-lightDir.x)+.52*(vein-.5)+.25*(fleck-.5);
  float edgeLight=exp(-sq((face+.69)/.155));
  float shard=noise2(vec2(f*2.+s*45.,y*42.+g*42.));
  float broken=noise2(vec2(y*21.+f*.24,g*17.));
  float crack=abs(y+.12+.56*hash(vec2(id,3.1))+.09*off+.012*shard+.034*g);
  float seam=exp(-sq(crack/.008))+.47*exp(-sq((crack-.018)/.004));
  float pores=smoothstep(.67,.92,noise2(vec2(f*5.+s*18.,y*166.)));
  float glint=pow(sat(.49*shard+.51*vein+.15),10.);
  float lum=.018+.14*sq(face)+.72*edgeLight+.2*band*vein+1.36*glint;
  lum*=.53+.83*noise2(vec2(pos*9.+id,y*3.));
  lum*=.25+1.3*broken;
  lum+=.38*seam*(.26+shard)+.4*pores*(.18+seam+sq(fleck));
  float bloom=smoothstep(.38,.82,noise2(vec2(y*7.,id+pos*4.)))*smoothstep(.08,.44,-y);
  lum+=bloom*(.19+.47*pores+.18*shard);
  float shade=(.21+.79*smoothstep(0.,.33,-end))*(.09+.91*smoothstep(-.08,.29,p.y-ground(p.x)));
  vec3 ice=vec3(.64,.89,1.)*lum*shade*(.38+g)*mix(1.,.21,depth);
  ice+=vec3(.16,.16,.14)*glint;
  if(uLightMode==3)ice*=1.65;
  ice+=vec3(.58,.54,.42)*edgeLight*sq(shard)*shade*(1.-depth);
  behind=mix(behind,ice+.26*behind,cover*.80);
 }
 return behind;
}
// x, half width, highest underside, thickness
vec4 clod(int i){
 if(i==0)return vec4(-1.26,.28,.28,.25);
 if(i==1)return vec4(-.85,.16,.075,.14);
 if(i==2)return vec4(-.37,.339,.39,.31);
 if(i==3)return vec4(.12,.15,.245,.112);
 if(i==4)return vec4(.59,.374,.48,.29);
 if(i==5)return vec4(1.13,.26,.13,.24);
 return vec4(1.48,.19,.27,.27);
}
vec3 render(vec2 samplePos){
 float zoom=uCamMode==1?.45:1.;
 px=2.*zoom/max(1.,uResolution.y);
 vec2 p=(samplePos-.5*uResolution)*px+(uCamMode==1?vec2(-.36,.205):vec2(0));
 lightDir=normalize(uLightMode==2?vec3(1,.25,.06):uLightMode==3?vec3(-.6,.6,-.7):vec3(-.68,.82,.51));
 float phase=6.2831853*fract(uTime/3.);
 vec3 c=mix(vec3(.009,.014,.017),vec3(.16,.20,.133),smoothstep(.25,1.15,fbm(p*2.8)+.44*p.y));
 for(int m=0;m<24;m++){
  vec2 seed=vec2(m,17);
  vec2 q=p-vec2(hash(seed)*3.-1.5,hash(seed+1.)*.93+.17);
  float r=.036+.16*hash(seed+8.);
  c+=vec3(.12,.11,.074)*sq(hash(seed+5.))*mask(length(q)-r,.047)*smoothstep(.12,.89,p.y);
 }
 c=mix(c,vec3(.049,.032,.021)*(.46+fbm(p*9.)),mask(p.y-.05-.55*(fbm(p*3.)-.5),.093));
 vec2 uv=p;
 float dist=10.,top=0.;
 for(int layer=1;layer>=0;layer--)for(int i=0;i<7;i++){
  float z=float(layer),id=float(i)+11.*z;
  vec4 b=clod(i);
  float x=b.x+.17*z;
  float w=b.y;
  float s=hash(vec2(id,4.));
  float lift=.5-.5*cos(phase+.42*(s-.5));
  float h=b.z-(.23+.14*s)*(1.-lift)-.12*z;
  float tilt=.51*(s-.5);
  float drift=.21*(hash(vec2(id,3.))-.5);
  c=frost(c,p,id,x,w,h,tilt,drift,z);

  vec2 q=p-vec2(x+drift,h);
  q.y-=tilt*q.x;
  if(abs(q.x)>w+.13||abs(q.y-.5*b.w)>.5*b.w+.17)continue;
  vec2 local=q+id*3.;
  // Shear the profile first vertically, then horizontally, preserving continuity.
  vec2 v=q-vec2(0,.5*b.w);
  v.y+=min(.17,b.w)*(.92*(fbm(vec2(local.x*10.,id+1.))-.5)+.13*(noise2(vec2(local.x*69.,id))-.5));
  v.x+=.101*(fbm(vec2(v.y*12.,id+2.))-.5);
  vec2 a=abs(v/vec2(w,.5*b.w));
  float d=(pow(dot(a*a,a*a),.25)-1.)*min(w,.5*b.w);
  d+=.027*(fbm(local*22.)-.5)+.008*(noise2(local*128.)-.5);
  if(layer==1){
   c=mix(c,vec3(.067,.044,.026)*(.18+fbm(local*9.))*smoothstep(-.08,b.w,q.y),mask(d,.033));
   continue;
  }
  if(d<dist){dist=d;uv=local;top=smoothstep(-.02,b.w,q.y);}
 }
 float floorD=p.y-ground(p.x)+.21*(fbm(vec2(p.x*9.,4.))-.5)+.056*(fbm(p*33.)-.5);
 if(floorD<dist){dist=floorD;uv=p+8.;top=.28+.72*smoothstep(-.32,.03,dist);}
 if(dist<px)c=mix(c,loam(uv,dist,top),mask(dist,px));
 c*=1.-.19*dot(p,p);
 c=max(c,vec3(.004));
 c=sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 return c;
}

void main(){
 vec2 p=gl_FragCoord.xy;
 vec2 dx=vec2(.31,.14),dy=vec2(-.14,.31);
 fragColor=vec4(.25*(render(p+dx)+render(p-dx)+render(p+dy)+render(p-dy)),1.);
}
