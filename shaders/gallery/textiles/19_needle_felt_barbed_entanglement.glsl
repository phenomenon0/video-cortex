#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-19-needle-felt-barbed-entanglement
// Needle felt barbed entanglement — a triangular brushed-steel felting needle
// with angled edge barbs plunging into a lofted cinnamon merino roving tuft atop
// a heather-cream compacted felt mat, with a front cutaway revealing vertical
// entangled fibre columns dragged down by the barbs.
// uOpen (0..1): withdraws the barbed needle higher to expose the caught wool barbs.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265;
const float TAU = 6.28318531;
const float FAR = 18.0;

const vec2 NEEDLE_XZ = vec2(0.0, 0.0);
const float CUT_Z    = 0.0;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x)  { return x * x; }

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

// Quadratic smooth min/max (Inigo Quilez)
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-6);
    return min(a, b) - h * h * k * 0.25;
}
float smax(float a, float b, float k) { return -smin(-a, -b, k); }

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0,0,0));
    float n100 = hash13(i + vec3(1,0,0));
    float n010 = hash13(i + vec3(0,1,0));
    float n110 = hash13(i + vec3(1,1,0));
    float n001 = hash13(i + vec3(0,0,1));
    float n101 = hash13(i + vec3(1,0,1));
    float n011 = hash13(i + vec3(0,1,1));
    float n111 = hash13(i + vec3(1,1,1));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float lift,press,px,phase;
vec3 light;
// Local coordinates aligned to the slightly tilted triangular felting needle
vec3 toNeedleLocal(vec3 p, float lift) {
    vec3 q = p - vec3(NEEDLE_XZ.x, lift, NEEDLE_XZ.y);
    // Keep the stroke coaxial with the channel.
    // Rotate blade around Y so one sharp barbed edge faces right toward the macro camera!
    q.xz = rot2(.34) * q.xz;
    return q;
}

// Equilateral triangle 2D SDF (Inigo Quilez)
float sdEqTriangle2D(vec2 p, float r) {
    const float k = 1.7320508;
    p.x = abs(p.x) - r;
    p.y = p.y + r / k;
    if (p.x + k * p.y > 0.0) p = vec2(p.x - k * p.y, -k * p.x - p.y) * 0.5;
    p.x -= clamp(p.x, -2.0 * r, 0.0);
    return -length(p) * sign(p.y);
}

// Triangular barbed steel felting needle SDF
float evalNeedle(vec3 p, float lift, out float barbFactor) {
    barbFactor = 0.0;
    vec3 q = toNeedleLocal(p, lift);

    // Quick bounding cylinder prune
    float rXZ = length(q.xz);
    if (rXZ > 0.16) return rXZ - 0.08;

    // Height q.y = 0 at sharp tip, 0..0.78 precision equilateral-triangular barbed blade,
    // 0.78..0.98 tapered cylindrical shoulder, 0.98..1.90 polished round tool-steel shank
    float tipTaper = sat(q.y/.16);
    float bladeR = mix(0.0002, 0.043, tipTaper) * (1.0 + 0.07 * smoothstep(0.16, 0.78, q.y));

    float dTri = sdEqTriangle2D(q.xz, bladeR * 0.90) - 0.0028;
    float shankR = mix(0.035, 0.049, smoothstep(0.76, 0.98, q.y));
    float dShank = rXZ - shankR;
    float blendShank = smoothstep(0.76, 0.94, q.y);
    float dBody = mix(dTri, dShank, blendShank);

    float dCapBot = -q.y;
    float dCapTop = q.y - 1.90;
    dBody = max(dBody, max(dCapBot, dCapTop));

    // Carve 4 precision-stamped, fine angled downward-facing micro-barbs along each of the 3 sharp edges!
    if (q.y > 0.11 && q.y < 0.72 && rXZ < 0.08) {
        const vec2 edgeDirs[3] = vec2[3](
            vec2( 0.0,       1.0),
            vec2(-0.866025, -0.5),
            vec2( 0.866025, -0.5)
        );
        for (int e = 0; e < 3; e++) {
            vec2 dir = edgeDirs[e];
            vec2 perp = vec2(-dir.y, dir.x);
            float along = dot(q.xz, dir);
            float side  = abs(dot(q.xz, perp));
            if (along < 0.012 || side > 0.030) continue;

            float yOff = 0.16 + float(e) * 0.036;
            float spacing = 0.125;
            float idx = clamp(floor((q.y - yOff) / spacing + 0.5), 0.0, 3.0);
            float yb = yOff + idx * spacing;

            float dy = q.y - yb;
            float rEdge = bladeR * 1.039 + .0028;
            float edge=along-rEdge+.015;
            float dNotch=max(max(dy-.003+.16*edge,-dy-.005-.89*edge),-edge);
            if (-dNotch > dBody - 0.003) {
                barbFactor = max(barbFactor, (1.-smoothstep(-.003,.006,dNotch)));
            }
            dBody = smax(dBody, -dNotch, 0.0014);
        }
    }

    return dBody;
}

float bell(float x){return exp(-x*x);}
float drawIn(vec2 p){
 return (.045+.10*press)*bell(length(p)/.127)+.06*bell(length(p-vec2(.31,-.02))/.082)+.075*bell(length(p+vec2(.35,.04))/.095);
}
float heightAt(vec3 p){
 float d=drawIn(p.xz);
 float loft=.273*smoothstep(.0,.73,1.-sq((p.x+.03)/.74)-sq((p.z+.12)/.57));
 float h=.324+loft*(.78+.38*vnoise2(p.xz*vec2(3.7,6.3))+.13*vnoise2(p.xz*vec2(9.,17.)))-d+.043*(vnoise2(p.xz*7.)-.5)+.022*(vnoise2(p.xz*19.)-.5);
 return h;
}
float wool(vec3 p){
 float h=heightAt(p);
 float cut=sdRoundBox(p-vec3(0,.4,-.39),vec3(.84,.37,.36),.03);
 // Preserve the level bearing surface while breaking up the sheared edge.
 if(abs(cut)<.017)cut+=.006*(vnoise3(p*62.)-.5)*smoothstep(.0,.035,p.y)*(1.-smoothstep(.007,.017,abs(cut)));
 float body=smax(cut,p.y-h,.035);
 float channel=.0036+.048*sat((p.y-lift)/.16)+.009*smoothstep(.3,.51,p.y);
 return smax(body,channel-length(p.xz),.009);
}
float steel(vec3 p){float b;return evalNeedle(p,lift,b);}
float root(float x,float y,float width,float depth){
 return bell(x/(width*(.35+.65*sat(y/.32))))*smoothstep(.3-depth,.39-depth,y);
}
vec3 pile(vec3 p,vec3 n,vec3 col){
 float lum=.56;
 vec3 q=p+.014*vec3(vnoise3(p*28.),vnoise3(p*22.+13.),vnoise3(p*23.+8.));
 for(int i=0;i<86;i++){
  float id=float(i),a=3.14*(hash12(vec2(id,5.))-.5)*(i<38?.45:1.);
  float b=hash12(vec2(id,18.))*TAU;
  vec3 dir=vec3(cos(a),sin(a),cos(b)*.77);
  vec3 across=normalize(vec3(-sin(a),cos(a),sin(b)));
  vec2 st=vec2(dot(dir,q),dot(across,q))+id*.038;
  float row=floor(st.y/.022);
  float h=hash12(vec2(row,id)),k=hash12(vec2(id+12.,row));
  float t=st.x*(29.+47.*k)+h*TAU;
  float r=abs(mod(st.y,.022)-.011+.005*sin(t)+.002*sin(t*2.32));
  float foreshorten=clamp(length(cross(across,n)),.19,1.);
  float aa=.61*px*foreshorten;
  float f=sat((.00076*foreshorten+aa-r)/(2.*aa))*(.45+.55*vnoise2(vec2(st.x*11.,row)));
  float sheen=bell(dot(normalize(dir+.28*cos(t)*across),normalize(light+normalize(vec3(.31,.43,1))))*4.);
  lum=mix(lum,.24+1.18*h+.31*sheen,f);
 }
 return col*lum*(.56+.8*vnoise3(p*vec3(9.,20.,17.)));
}
// Section through locks carried by previous strokes and by the working blade.
vec3 locks(vec2 p,float center,float bottom,float spread,float seed,vec3 base,float lightLevel){
 float x=p.x-center;
 if(abs(x)>.32 || p.y<bottom-.05 || p.y>.53)return base;
 for(int i=0;i<76;i++){
  float id=float(i)+seed;
  float h=hash12(vec2(id,32.)),k=hash12(vec2(id,54.)),w=hash12(vec2(id,9.));
  float foot=bottom+.145*k;
  float t=p.y-foot;
  float side=h>.5?1.:-1.;
  float bend=.021*sat(t*5.)+.092*sq(sat((p.y-.19)*4.));
  float path=(h-.5)*spread+side*bend*(.02+1.32*w)+.009*sin(46.*t+id)+.003*cos(103.*t+id);
  float thick=.00072+.0007*w;
  float aa=.7*px;
  float f=sat((thick+aa-abs(x-path))/(2.*aa))*smoothstep(0.,.038,t)*(1.-smoothstep(.33,.48,p.y));
  vec3 fiber=mix(vec3(.19,.028,.006),vec3(.56,.106,.025),w);
  base=mix(base,lightLevel*fiber,f*(.22+.61*k));
 }
 return base;
}
// Trace the stray fleece out to the back edge, with roots below the envelope.
vec3 halo(vec3 ro,vec3 rd,float endT,vec3 base){
 vec3 front=ro-rd*(ro.z/rd.z);
 if(front.y<.24||front.y>.94||abs(front.x)>1.14)return base;
 for(int i=0;i<84;i++){
  float id=float(i);
  float z=.012-.0093*(id+.84*hash12(vec2(id,29.)));
  float t=(z-ro.z)/rd.z;
  if(t>endT)continue;
  vec3 q=ro+rd*t;
  if(abs(q.x)>.86)continue;
  float a=hash12(vec2(id,4.)),b=hash12(vec2(8.,id));
  float loft=1.-smoothstep(.52,.76,length(q.xz+vec2(.03,.12)));
  float amp=.009+.035*loft;
  float u=q.x*(17.+31.*b)+id+2.6*vnoise2(vec2(q.x*16.,id));
  float h=heightAt(q)-.036*smoothstep(.63,.757,-z)-.04*smoothstep(.78,.86,abs(q.x))+amp*(.7*sin(u)+.17*sin(u*3.3)+a-.88);
  float r=abs(q.y-h);
  float f=sat((.00079+px-r)/(2.*px))*smoothstep(.051,.12,abs(q.x))*(1.-smoothstep(.78,.85,abs(q.x)));
  vec3 c=mix(vec3(.7,.59,.42),vec3(.59,.14,.036),loft);
  base=mix(base,c*(.24+1.01*a)*(uLightMode==3?1.25:uLightMode==2?.65:1.),f*.67);
 }
 return base;
}
// Project each side of the loop from the mouth of a front-edge recess.
// The barb carries the bight on descent. Friction retains it on withdrawal.
vec3 caught(vec3 ro,vec3 rd,vec3 base){
 vec2 face=(ro-rd*(ro.z/rd.z)).xy;
 if(abs(face.x)>.36||face.y<.11||face.y>.73)return base;
 for(int i=0;i<16;i++){
  float id=float(i);
  float h=hash12(vec2(id,87.)),k=hash12(vec2(id,32.));
  float tier=i<10?.16:.285;

  float seat=lift+tier-.001;
  float release=smoothstep(3.14159,3.53,phase);
  float grip=seat;
  float reach=(i%2==0?1.:-1.)*(.126+.176*k);
  float z=.031+.003*k;
  vec2 start=vec2(.011+.003*(h-.5),grip-.002*k)-rd.xy/rd.z*z;
  vec2 end=vec2(reach,.438+.102*h-.07*press*bell(reach/.16));
  float u=(face.x-start.x)/(end.x-start.x);
  if(u<0.||u>1.)continue;
  u=u*smoothstep(-.037,.069,u);
  float curl=.01*sin(id+u*(9.+h*7.))+.005*sin(id+23.*u);
  float path=mix(start.y,end.y,u*(1.65-.65*u))+(curl+.023*(k-.68))*sin(PI*u);
  float slope=(end.y-start.y)*(1.65-1.3*u)/(end.x-start.x);
  float d=abs(face.y-path)*inversesqrt(1.+slope*slope);
  float coverage=sat((.00065+.64*px-d)/(1.28*px));
  float engaged=(1.-smoothstep(.492,.56,seat))*(1.-release);
  float fade=engaged*(1.-smoothstep(.38,.99,u));
  vec3 woolColor=mix(vec3(.17,.019,.004),vec3(.56,.149,.038),h)*(.58+.38*smoothstep(.02,.14,u)+.19*sin(13.*u+id));
  base=mix(base,woolColor,coverage*fade*.95);
 }
 return base;
}
vec3 trace(vec3 ro, vec3 rd){
 float t=0.;vec3 p=ro;
 bool metal=false;
 for(int i=0;i<140;i++){
  p=ro+t*rd;
  float m=steel(p),w=wool(p);
  metal=m<w;
  float d=min(m,w);
  if(d<.00018||p.y<0.||t>4.)break;
  t+=.49*d;
 }
 if(p.y<0.||t>4.){
  p=ro-rd*(ro.y/rd.y);
  float gap=length(max(abs(p.xz+vec2(0,.39))-vec2(.87,.39),0.));
  float shade=1.;
  for(int i=1;i<13;i++){
   float h=.056*float(i);
   shade=min(shade,sat(4.*wool(p+light*h)/h));
  }
  float pool=.6+.4*bell((p.x+.55)*.96);
  return halo(ro,rd,t,vec3(.024,.035,.044)*pool*(.21+.79*smoothstep(0.,.24,gap))*(.52+.48*shade)*(.9+.22*vnoise2(p.xz*120.)));
 }
 vec3 e=vec3(.00045,0,0);
 if(metal){
  vec3 n=safeNorm(vec3(steel(p+e)-steel(p-e),steel(p+e.yxz)-steel(p-e.yxz),steel(p+e.zyx)-steel(p-e.zyx)));
  vec3 r=reflect(rd,n);
  float notch;evalNeedle(p,lift,notch);
  float l=.024+.21*bell((p.y-.93)*4.)*smoothstep(-.9,.1,r.x)+1.18*bell((r.x+.55)*4.)+.64*bell((r.x-.78)*8.)+.28*max(r.y,0.);
  l*=1.-.74*notch;
  l*=.66+.56*vnoise2(vec2(p.x*550.,(p.y-lift)*12.));
  return mix(vec3(.68,.82,1.),vec3(1.,.72,.53),.55*bell((p.y-.58)*8.))*l*(.23+.77*smoothstep(.0,.11,wool(p)));
 }
 e.x=.008;
 vec3 n=safeNorm(vec3(wool(p+e)-wool(p-e),wool(p+e.yxz)-wool(p-e.yxz),wool(p+e.zyx)-wool(p-e.zyx)));
 float shadow=1.;
 for(int i=1;i<=18;i++){
  float s=float(i)*.028;
  vec3 q=p+.012*n+s*light;
  shadow=min(shadow,sat(min(wool(q),steel(q))*5./s));
 }
 float x=p.x+.023*(vnoise2(p.xy*26.)-.5);
 float y=p.y+drawIn(p.xz)*smoothstep(0.,.452,p.y);
 float pull=root(x,y,.068,.23)+root(x+.35,y,.066,.23)+root(x-.31,y,.044,.14);
 float dye=smoothstep(.286,.379,y+.072*pull+.068*(vnoise2(p.xy*29.)-.5)-1.45*max(0.,abs(x)-.55));
 vec3 col=mix(vec3(.57,.465,.35),vec3(.37,.067,.022),dye);
 col*=.19+.87*sat(.18+dot(light,n))*shadow+.08*n.y;
 col*=.44+.56*smoothstep(0.,.15,length(p.xz));
 col*=.53+.47*smoothstep(0.,.082,p.y);
 vec3 base=pile(vec3(p.x,y,p.z),n,col);
 if(p.z>-.06){
  float ll=.11+.72*sat(.18+dot(light,n))*shadow;
  vec3 b=locks(p.xy,-.35,.059,.093,17.,base,ll);
  b=locks(p.xy,.31,.117,.057,94.,b,ll);
  b=locks(vec2(p.x,p.y+.036*press*bell(p.x/.1)),0.,.133,.135,190.,b,ll);
  base=mix(base,b,smoothstep(-.06,-.008,p.z));
 }
 return halo(ro,rd,t,base);
}
// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
void main(){
 phase=TAU*fract(uTime/3.);
 lift=.335+.277*cos(phase)+.19*sat(uOpen);
 press=1.-smoothstep(.06,.52,lift);
 bool macro=uCamMode==1;
 vec3 at=macro?vec3(0,.419,0):vec3(.047,.38,-.14);
 vec3 eye=safeNorm(vec3(.31,.43,1));
 vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
 light=normalize(uLightMode==2?vec3(-1,.13,.14):uLightMode==3?vec3(.3,.48,-1):vec3(-.7,.9,.49));
 px=(macro?.437:1.59)/uResolution.y;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
 vec3 ro=at+uv.x*right+uv.y*up+eye*2.;
 vec3 off=px*(.235*right+.19*up);
 vec3 c=.5*(caught(ro+off,-eye,trace(ro+off,-eye))+caught(ro-off,-eye,trace(ro-off,-eye)));
 c=pow(acesToneMap(c),vec3(.45455));
 if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
 fragColor=vec4(c,1.);
}
