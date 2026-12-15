#version 300 es
// Frost flowers on sea ice: 3D feathery 60-degree dendritic ice crystal rosettes
// nucleated across flat dark young nilas sea ice, with glistening capillary brine
// skim halos, translucent saline lower stems, deeply serrated crystalline plumes,
// and low-lying Arctic frost vapor.
// Standard uniforms: uResolution, uTime, uOpen, uLightMode, uCamMode.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318530;
// Original study and method credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-12-frost-flowers-on-sea-ice
// Hash without Sine adapted from David Hoskins. Filmic fit by Krzysztof Narkowicz.
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 q = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    const mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    p = m * p;
    for (int i = 0; i < 4; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.07 + vec2(13.7, 29.3);
        a *= 0.5;
    }
    return s;
}

// x,z, maximum reach, crystallite seed. Satellites share a brine seam.
vec4 site(int i){
 if(i==0)return vec4(-.10,.03,.46,11);
 if(i==1)return vec4(.153,.105,.255,32);
 if(i==2)return vec4(-.39,-.07,.19,53);
 if(i==3)return vec4(.594,-.30,.26,24);
 if(i==4)return vec4(.48,-.39,.115,15);
 if(i==5)return vec4(-.72,-.71,.29,90);
 if(i==6)return vec4(.72,.72,.42,45);
 if(i==7)return vec4(-.81,.56,.33,38);
 if(i==8)return vec4(-.6,.79,.134,35);
 if(i==9)return vec4(.29,.90,.204,51);
 if(i==10)return vec4(.30,-.96,.09,8);
 return vec4(-.21,1.14,.21,66);
}
vec3 V,L,sun;
float pixel,growth;
vec4 layer;
float optical,grainID;
float along(vec3 p,vec3 d){
 return sat(dot(p,d)/max(1.e-10,dot(d,d)));
}
// Project a tapered prism onto the ray-normal plane. Integrate subpixel
// branches by coverage, weighting translucent overlaps toward the eye.
void needle(vec3 p,vec3 d,float width,float blur,vec3 tint,float root,float slope){
 float t=along(p,d);
 float exposure=smoothstep(0.,.21,t);
 float w=width*(.83-.34*t-.40*smoothstep(.80,1.,t));
 w*=.73+.44*vnoise2(vec2(t*14.,grainID));
 float r=length(p-d*t);
 float alpha=sat(.5+(w-r)/blur)*sat(1.85*w/blur);
 if(alpha<=0.)return;
 float weight=alpha*exp(15.*(root+t*slope));
 float facet=sat(r/max(w,.00001));
 float rib=vnoise2(vec2(t*32.,grainID+1.7));
 float plane=1.-smoothstep(.34,.49,facet);
 float glint=smoothstep(.72,.98,rib)*smoothstep(.25,.85,facet);
 layer+=vec4(tint*(.31+.72*exposure)*(.20+.59*facet+.17*plane+.48*t+.36*rib+3.*glint),1.)*weight;
 optical+=alpha;
}
vec3 project(vec3 a,vec3 v){return a-v*dot(a,v);}
vec4 crystals(vec3 floorP,vec3 view,float spread){
 layer=vec4(0);optical=0.;
 for(int i=0;i<12;i++){
  vec4 s=site(i);
  float scale=s.z*growth;
  vec3 base=vec3(s.x,0,s.y);
  vec3 q=project(floorP-base,view);
  float blur=1.36*pixel+spread+(spread>0.?0.:.028*smoothstep(.30,1.38,abs(dot(base,V))));
  if(length(q)>1.50*scale+blur)continue;
  for(int j=0;j<29;j++){
   float id=s.w+float(j)*13.31;
   grainID=id;
   vec2 h=hash22(vec2(id,s.w));
   float a=float(j)*2.39996+s.w+h.y*.72;
   float pitch=.27+1.13*h.x;
   vec3 radial=vec3(cos(a),0,sin(a));
   vec3 axis=radial*cos(pitch)+vec3(0,sin(pitch),0);
   float roll=(hash11(id+5.)-.5)*min(2.6,1.12*pitch);
   vec3 lat=vec3(-radial.z,0,radial.x);
   vec3 wing=lat*cos(roll)+cross(lat,axis)*sin(roll);
   float len=scale*(.38+.63*h.y);
   vec3 d=project(axis*len,view);
   float u=along(q,d);
   if(length(q-u*d)>.45*len+blur)continue;
   vec3 b=project(wing*len,view);
   vec3 n=cross(axis,wing);
   float lit=abs(dot(n,L));
   float flash=pow(abs(dot(n,normalize(V+L))),65.);
   vec3 dry=vec3(.127,.282,.48)*(.32+.75*abs(n.y))+sun*(.018+.69*lit*lit+flash*3.);
   vec3 wet=vec3(.025,.108,.176);
   float z=dot(base-floorP,view),dz=dot(axis*len,view);
   needle(q,d,len*.0115,blur,mix(wet,dry,.31),z,dz);
   for(int k=0;k<42;k++){
    grainID=id+float(k)*5.68;
    float side=(k%2==0)?1.:-1.;
    vec2 rnd=hash22(vec2(id,float(k)+14.));
    float t=.044+.045*(float(k/2)+rnd.x*.96);
    float reach=(.047+.24*sin(t*PI))*(.31+.74*rnd.y);
    vec3 e=(d*.5+b*(side*.8660254))*reach;
    vec3 p=q-d*t;
    float bound=length(p-e*along(p,e));
    if(bound>blur+.43*reach*len+.012*len)continue;
    float height=t*axis.y;
    vec3 tint=mix(wet,dry,smoothstep(.02,.28+.12*sat(uOpen),height))*(.46+.94*rnd.x)*(.48+.63*t);
    float ez=dot((axis*.5+wing*(side*.8660254))*reach*len,view);
    if(bound<blur+.013*len)needle(p,e,len*.008,blur,tint,z+t*dz,ez);
    if(reach<.066)continue;
    for(int m=0;m<10;m++){
     vec2 noise=hash22(vec2(id+float(k)*.437,float(m)+7.1));
     float g=.10+.166*(float(m/2)+noise.x);
     float f=reach*(.09+.33*noise.y)*(1.-.52*g);
     bool outside=(m%2==0);
     vec3 twig=outside?(e/reach-d):d;
     float tz=outside?(ez/reach-dz):dz;
     // Stop at the brine surface when a lateral points down.
     float by=.5*axis.y+.8660254*side*wing.y;
     if(outside)f=min(f,(t*axis.y+g*reach*by)/max(.001,axis.y-by));
     grainID+=.7;
     if(f>.001)needle(p-g*e,twig*f,len*.0048,blur,tint*(.62+1.28*noise.x),z+t*dz+g*ez,tz*f);
    }
   }
  }
 }
 return vec4(layer.rgb/max(1.e-23,layer.a),1.-exp(-1.64*optical));
}
void main(){
 float phase=TAU*fract(uTime/3.);
 float az=.23*sin(phase-.55);
 float el=.47+.089*cos(phase-.55);
 V=vec3(sin(az)*cos(el),sin(el),-cos(az)*cos(el));
 vec3 X=vec3(cos(az),0,sin(az)),Y=cross(X,V);
 L=normalize(vec3(-.64,.42,.78));
 sun=vec3(1.52,1.,.61);
 if(uLightMode==1)L=normalize(vec3(.6,.9,-.4));
 if(uLightMode==2){L=normalize(vec3(.92,.13,.24));sun=vec3(1.7,.69,.28);}
 if(uLightMode==3){L=normalize(vec3(.04,.32,1));sun=vec3(2.25,1.4,.82);}
 growth=1.+.18*sat(uOpen);
 pixel=(uCamMode==1?.42:.98)/max(1.,uResolution.y);
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixel;
 vec3 p=vec3(-.07,.168,.04)+X*uv.x+Y*uv.y;
 p-=V*p.y/V.y;
 vec4 frost=crystals(p,V,0.);
 vec2 st=p.xz;
 float pool=0.;
 for(int i=0;i<12;i++){
  vec4 s=site(i);
  pool=max(pool,exp(-sq(length(st-s.xy)/s.z*1.55)));
 }
 float grit=fbm2(st*24.);
 float wet=smoothstep(.24,.76,pool+.43*(grit-.5));
 // Trapped channels and breaks follow the roughness seam below the film.
 vec2 under=st+.051*refract(-V,vec3(0,1,0),.76).xz;
 float seam=under.y-.33*under.x+.105*(fbm2(under*5.)-.5);
 float split=abs(seam+.09+.009*(fbm2(under*55.)-.5));
 float cracks=exp(-split/.0024)*smoothstep(.25,.61,fbm2(under*6.));
 float saline=fbm2(st*82.+grit*.52);
 float crust=smoothstep(.44,.74,grit*.6+saline*.4);
 float rim=exp(-sq((pool+.33*(grit-.5)-.52)/.24))*crust;
 vec2 rough=vec2(fbm2(st*7.),fbm2(st*9.+21.))-.47;
 rough+=.21*(vec2(saline,fbm2(st*64.))-.46)*(1.-wet);
 vec3 N=normalize(vec3(rough.x*.084,1.,rough.y*.084));
 vec3 R=reflect(-V,N);
 vec4 mirror=crystals(p,R,.012);
 float sh=1.-.72*crystals(p,L,.018).a;
 float brine=smoothstep(.47,.72,grit)*pool*(1.-wet);
 vec3 c=vec3(.013,.047,.082)*(.34+fbm2(st*3.)+.7*grit)*(1.-.65*wet);
 c+=vec3(.085,.19,.24)*(brine+.63*rim+.45*cracks);
 c+=vec3(.18,.24,.35)*smoothstep(.66,.89,saline)*(.14+rim*3.+pool*.54);
 c*=.72+.47*saline;
 c*=sh*(1.-.8*pool);
 float F=.023+.977*pow(1.-sat(dot(N,V)),5.);
 vec3 sky=vec3(.063,.14,.24)+sun*.56*pow(sat(dot(R,L)),26.);
 c+=mix(sky,mirror.rgb*.70,mirror.a)*F;
 c*=1.-.48*pow(pool,6.);
 c=mix(c,frost.rgb,frost.a);
 float haze=smoothstep(.41,1.76,-dot(p,V));
 c=mix(c,vec3(.14,.22,.33),haze*(.38+.34*fbm2(st*2.)));
 c*=.87;
 c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,.98);
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
