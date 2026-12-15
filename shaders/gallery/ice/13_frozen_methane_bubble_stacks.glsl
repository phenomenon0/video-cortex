#version 300 es
// Frozen methane bubble stacks: crystal-clear black lake ice (IOR 1.31) with
// real Snell surface refraction, vertical multi-tiered stacks of oblate
// buoyancy-flattened methane gas discs frozen during downward ice growth,
// internal thermal cleavage cracks, Beer-Lambert glacial depth absorption,
// and slowly rising benthic bubbles below the freeze front.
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
const float IOR_ICE = 1.31;
const float FAR = 32.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

float safeAtan(float y, float x) {
    return (abs(x) + abs(y) > 1e-6) ? atan(y, x) : 0.0;
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

// Hash without Sine (adapted from David Hoskins)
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

float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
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
        p = m * p * 2.04 + vec2(11.3, 27.1);
        a *= 0.5;
    }
    return s;
}

// -----------------------------------------------------------------------------
// ACES fit by Krzysztof Narkowicz. Original study credits in credit.md.
// Coordinates on a horizontal plane are x and z. Depth increases downwards.
const vec3 vents[13]=vec3[13](
 vec3(-.17,.14,.255),vec3(.52,.47,.181),vec3(.87,.19,.061),
 vec3(-.83,.66,.19),vec3(-.55,.36,.049),vec3(.33,-.45,.117),
 vec3(.66,-.69,.101),vec3(-.85,-.61,.238),vec3(.02,1.24,.155),
 vec3(-.33,1.47,.106),vec3(1.28,1.10,.29),vec3(-1.48,1.54,.31),vec3(-.63,-.05,.049));
const float levels[10]=float[10](.056,.12,.23,.27,.408,.56,.618,.74,.93,1.09);
vec3 pocket(int i,int layer){
 vec3 vent=vents[i];
 float d=levels[layer],s=float(i)*17.12;
 vec2 h=hash22(vec2(s+2.3,float(layer)+8.1));
 float flux=.48+.58*h.x+.21*sin(8.*d+s);
 if(i==0) flux=float[10](.44,.61,.92,.72,.49,.95,.82,.52,.84,.76)[layer];
 if(i!=0 && h.y<.28)return vec3(vent.xy,0.);
 vec2 drift=.31*vec2(sin(s+6.*d),cos(s+4.*d))+.51*(h-.5);
 // Each seep owns a disjoint footprint, including the irregular edge.
 drift*=.81;
 flux=min(flux,(1.43-length(drift))/1.12);
 return vec3(vent.xy+vent.z*drift,flux*vent.z);
}
float widthPx;
vec2 sun;
// Isolated gas beads within a freeze band. Keep the entire lens inside its cell.
float beads(vec2 p,float size,float density){
 vec2 id=floor(p/size);
 vec2 rel=fract(p/size)-.5;
 vec2 h=hash22(id);
 float chance=hash21(id+83.1);
 if(chance>density)return 0.;
 vec2 b=rel-.6*(h-.5);
 float r=.022+.133*sq(hash21(id+3.74));
 float aa=clamp(widthPx/size,.003,.19);
 float l=length(b);
 float ring=exp(-sq((l-.76*r)/(.21*r+aa)));
 return (1.-smoothstep(r-aa,r+aa,l))*(.3+.57*ring+.4*sat(b.y/r))*min(1.,r/aa);
}
vec3 ice(vec2 origin,vec2 slope,float phase){
 vec2 deep=origin+slope*1.3;
 vec3 col=vec3(.002,.016,.027)*(.45+1.35*fbm2(deep*2.));
 for(int i=0;i<13;i++){
    vec3 vent=vents[i];
    vec2 gap=vent.xy-origin;
    if(length(gap-slope*clamp(dot(gap,slope)/max(dot(slope,slope),.001),0.,1.65))>1.95*vent.z+.05)continue;
    float rise=fract(phase+hash11(float(i)+7.));
    vec2 b=origin+slope*(1.63-.47*rise)-vent.xy-.025*vec2(cos(TAU*rise),sin(TAU*rise));
    float r=.022+.003*smoothstep(.78,1.,rise);
    b.y*=1.+.75*smoothstep(.75,1.,rise);
    float l=length(b)/r;
    float weight=smoothstep(.0,.22,rise)*(1.-smoothstep(.82,1.,rise));
    col+=vec3(.042,.098,.13)*weight*(.31*sat(1.-l)+(.6+.4*b.y/r)*exp(-sq((l-.83)/.18))+
        .7*exp(-sq(length(b/r-vec2(-.28,.48))/.27)));
 }
 for(int j=9;j>=0;j--){
    float d=levels[j];
    vec2 p=origin+slope*d;
    for(int i=0;i<13;i++){
      vec3 vent=vents[i];
      if(length(p-vent.xy)>2.24*vent.z)continue;
      vec3 g=pocket(i,j);
      if(g.z==0.)continue;
      vec2 q=(p-g.xy)/g.z;
      float seed=float(13*j+i);
      q.y*=1.04+.09*sin(seed);
      float l=length(q);
      if(l>2.2)continue;
      if(l>.86){
        float mist=beads(p+.31*seed,.034,.26)+beads(p-.21*seed,.074,.19);
        float plume=smoothstep(.86,1.08,l)*(1.-smoothstep(1.08,1.66,l));
        col+=.68*mist*plume*vec3(.93,1.12,1.19)*exp(-vec3(4.,3.,2.8)*d);
      }
      if(l>1.27)continue;
      vec2 dir=q/max(l,.0001);
      float field=fbm2(q*3.3+seed);
      float ripple=.106*(field-.47)+.009*(vnoise2(q*31.)-.5);
      float radial=l+ripple;
      float thickness=min(.013,.099*g.z);
      float below=length(q+slope*thickness/g.z)+ripple;
      float above=length(q-slope*thickness/g.z)+ripple;
      float silhouette=min(radial,min(above,below)+.012);
      float aa=(widthPx+.003*d)/g.z;
      float cover=1.-smoothstep(1.-aa,1.+aa,silhouette);
      if(cover<=.001)continue;
      float shadow=1.;
      for(int k=0;k<10;k++){
         if(k>=j)break;
         vec3 cap=pocket(i,k);
         if(cap.z==0.)continue;
         float h=d-levels[k];
         float oc=length(p+sun*h-cap.xy)-cap.z;
         shadow*=.31+.69*smoothstep(-.009-.22*h,.009+.22*h,oc);
      }
      float edge=1.-silhouette;
      float wall=smoothstep(-.05-aa,.025+aa,above-1.);
      float rim=exp(-sq((edge-.013)/(.008+aa)));
      float facing=dot(dir,normalize(sun));
      float cloud=fbm2(p*23.+seed);
      float flecks=beads(p+seed,.016,.73)+beads(p+seed,.039,.25);
      float pits=beads(p+seed*.22,.025,.68);
      float grain=vnoise2(p*580.+seed);
      float feather=fbm2(32.*dir+seed+q*4.);
      float collar=exp(-max(0.,edge)*9.);
      float frost=.24+.42*cloud+.14*grain+.27*field;
      frost*=.64+.57*smoothstep(.36,.72,cloud+collar*feather);
      frost*=1.-.76*pits;
      vec3 gas=vec3(.098,.178,.22)+vec3(1.28,1.26,1.12)*shadow;
      gas*=frost*(1.+.34*facing*radial);
      gas+=.57*flecks;
      gas*=1.-wall*.89;
      gas+=vec3(.79,.93,1.)*(rim*(.7+.5*facing)*(.4+shadow)+
           wall*feather*feather*.6+.29*exp(-sq((above-.962)/(.009+aa))));
      if(uLightMode==2) gas*=vec3(1.17,.83,.59)*(.61+.46*facing*radial+.48*rim);
      if(uLightMode==3) gas=gas*.52+vec3(.66,1.1,1.4)*(rim+.76*collar)*(.76+.56*facing);
      gas*=exp(-vec3(4.65,2.88,2.68)*d);
      col=mix(col,gas+vec3(.002,.012,.018),cover*.956);
    }
 }
 return col;
}
vec3 sampleLake(vec2 uv){
 float phase=fract(uTime/3.);
 float a=TAU*phase;
 bool closeup=uCamMode==1;
 float yaw=.148*sin(a);
 vec2 along=vec2(sin(yaw),cos(yaw));
 vec2 side=vec2(along.y,-along.x);
 float tilt=.64+.061*cos(a);
 float dist=closeup?1.46:2.94;
 float focal=closeup?4.52:3.55;
 vec2 pivot=closeup?vec2(-.17,-.073):vec2(0.,-.12);
 vec3 rd=normalize(vec3(along*(cos(tilt)*focal+uv.y*sin(tilt))+side*uv.x,-sin(tilt)*focal+uv.y*cos(tilt)));
 float t=-dist*sin(tilt)/rd.z;
 vec2 o=pivot-dist*cos(tilt)*along+t*rd.xy;
 widthPx=t/(uResolution.y*focal)*1.75;
 vec3 ray=refract(rd,vec3(0,0,1),1./IOR_ICE);
 sun=uLightMode==2?vec2(.96,.38):uLightMode==3?vec2(.08,1.06):vec2(-.42,.55);
 vec3 col=ice(o,ray.xy/-ray.z,phase);
 float f=.018+.982*safePow(1.+rd.z,5.);
 float glow=exp(-8.*sq(rd.x+.29)-14.*sq(rd.z+.35));
 if(uLightMode==2) glow=.2+.93*exp(-10.*sq(rd.x-.38));
 if(uLightMode==3) glow=2.4*exp(-13.*sq(rd.x)-13.*sq(rd.z+.33));
 col+=f*(vec3(.1,.22,.42)+vec3(.74,.77,.78)*glow);
 vec2 slope=ray.xy/-ray.z;
 for(int k=0;k<2;k++){
    vec2 p=o+slope*(.024+.127*float(k));
    float field=fbm2(p*4.);
    col+=vec3(.53,.8,.94)*(.47-.21*float(k))*(beads(p,.033,.103)+beads(p,.016,.22))*smoothstep(.33,.67,field);
 }
 // A sloping fracture face seen between its surface trace and its buried tip.
 for(int k=0;k<2;k++){
    vec2 n=k==0?vec2(1.,.54):vec2(.37,1.);
    float c=k==0?.54:-1.19;
    float cut=dot(o,n)+c+.063*(fbm2(o*5.)-.48);
    float dep=-cut/max(.14,dot(slope,n)+.22);
    vec2 p=o+slope*dep;
    float limit=(k==0?.153:.06)*(.37+fbm2(p*6.));
    float face=smoothstep(-.003,.005,dep)*(1.-smoothstep(limit*.56,limit,dep));
    float chips=fbm2(vec2(dot(p,n.yx*vec2(-1.,1.))*95.,dep*13.));
    col=mix(col,vec3(.14,.32,.43),face*sq(chips)*.71);
    col+=vec3(.41,.72,.88)*(.11+chips*chips)*exp(-abs(cut)/(.00044+widthPx));
 }
 vec2 wind=rot2(.4)*o;
 float loose=fbm2(wind*vec2(2.,6.)+fbm2(o*10.));
 float grains=vnoise2(o*371.);
 float snow=smoothstep(.615,.86,loose+.083*(grains-.5)+.27*(fbm2(o*58.)-.5))*smoothstep(.51,1.46,length(o));
 float scuff=smoothstep(.66,.92,fbm2(wind*vec2(6.,271.)));
 return col+(snow*(.27+.49*grains)+.028*scuff)*(1.-.89*sat(uOpen));
}
void main(){
 vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
 vec2 offset=vec2(.47,-.43)/uResolution.y;
 vec3 c=.5*(sampleLake(uv+offset)+sampleLake(uv-offset));
 c=clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.);
 c=pow(c,vec3(1./2.2));
 if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
 fragColor=vec4(c,1.);
}
