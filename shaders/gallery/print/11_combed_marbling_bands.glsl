#version 300 es
// Combed marbling bands
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-11-combed-marbling-bands
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
out vec4 fragColor;

float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

float cloud(vec2 p) {
    float n=0., weight=.53;
    for(int i=0;i<5;i++) {
        n+=weight*noise2(p);
        p=mat2(1.67,1.21,-1.21,1.67)*p+vec2(5.1,7.6);
        weight*=.48;
    }
    return n;
}

uniform float uTime;
uniform int uCamMode,uLightMode;
const float tau=6.2831853;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float rect(vec2 p, vec2 b,float r){
 vec2 d=abs(p)-b+r;
 return min(max(d.x,d.y),0.)+length(max(d,0.))-r;
}
float board(vec2 p){return rect(p,vec2(.41,.53),.012);}
float slab(float d,float z,float r){
 vec2 q=vec2(d,z)+r;
 return min(max(q.x,q.y),0.)+length(max(q,0.))-r;
}
vec2 book(vec3 p){
 float z=abs(p.z-.072);
 float a=slab(board(p.xy),abs(z-.064)-.008,.003);
 float b=slab(rect(p.xy-vec2(.020,0),vec2(.374,.514),.004),z-.056,.001);
 float s=slab(rect(p.xy+vec2(.382,0),vec2(.028,.529),.007),z-.072,.007);
 return min(s,a)<b?vec2(min(s,a),1.):vec2(b,2.);
}
// Difference of opposing tine wakes. Shear across the comb before and
// after pulling so the narrow necks follow the painter's hand.
// Inverse area-preserving displacement by an expanding circular deposit.
vec2 deposit(vec2 p, vec2 center, float r){
 vec2 d=p-center;
 float a=dot(d,d);
 return center+d*sqrt(max(.00001,1.-r*r/max(a,.00001)));
}
float comb(vec2 p){
 p.x+=.027*sin(6.*p.y+.8)+.012*sin(13.*p.y-1.);
 p.x+=.004*sin(p.y*26.+4.*p.x)+.008*(cloud(p*10.)-.5);
 float t=p.x*5.86+.072*sin(15.*p.x);
 float k=cos(t*tau);
 float pull=.33-.255*clamp(uOpen,-1.,1.);
 p.y-=pull*(.91+.19*sin(p.x*27.))*(exp(-2.7*(1.-k))-.15*exp(-.95*(1.+k)));
 p=deposit(p,vec2(.17,.14),.079);
 p=deposit(p,vec2(-.13,-.29),.063);
 p=deposit(p,vec2(.34,-.31),.048);
 p=deposit(p,vec2(-.06,.38),.086);
 p.x+=.073*sin(10.*p.y+1.);
 return p.y*4.87+.32*sin(8.*p.x+4.*p.y)+.63*cloud(p*4.3);
}
float stroke(float x,float a,float b,float w){
 return smoothstep(a-w,a+w,x)-smoothstep(b-w,b+w,x);
}
vec3 pigment(float s,float w, out float leaf){
 float t=fract(s);
 vec3 blue=vec3(.035,.105,.16), sea=vec3(.055,.41,.397), cream=vec3(.94,.813,.59), rust=vec3(.72,.213,.115);
 vec3 c=blue;
 c=mix(c,sea,stroke(t,.07,.28,w));
 c=mix(c,cream,stroke(t,.28,.348,w));
 c=mix(c,rust,stroke(t,.354,.51,w));
 c=mix(c,cream,stroke(t,.51,.555,w));
 c=mix(c,sea*.71,stroke(t,.70,.79,w));
 c=mix(c,cream,stroke(t,.81,.92,w));
 leaf=stroke(t,.093,.109,w)+stroke(t,.638,.663,w)+stroke(t,.793,.809,w);
 return c;
}
vec3 shade(vec2 uv,float pixel){
 float phase=tau*fract(uTime/3.);
 vec3 eye=normalize(vec3(.48,-.73,1.));
 vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
 vec3 plane=vec3(0,0,.072)+uv.x*right+uv.y*up;
 vec3 p=plane+eye*((.144-plane.z)/eye.z);
 vec2 hit;
 for(int i=0;i<52;i++){
  hit=book(p);
  if(hit.x<.00007||p.z<0.) break;
  p-=eye*hit.x;
 }
 vec2 floorP=plane.xy-eye.xy*plane.z/eye.z;
 // Unroll the paper over the two visible board edges.
 vec2 q=p.xy;
 float turn=clamp(.144-p.z,0.,.016);
 if(p.z<.017)turn=.016-p.z;
 q+=vec2(turn*smoothstep(.408,.41,q.x),-turn*smoothstep(.528,.53,-q.y));
 if(p.z<.017)q.y+=.32;

 float grain=noise2(q*630.);
 float s=comb(q+.00094*(vec2(grain,noise2(q*412.+7.))-.5));
 float w=clamp(.55*fwidth(s),.003,.13);
 float leaf;
 vec3 dye=pigment(s,w,leaf);
 vec3 light=vec3(-.47+.64*cos(phase),.68+.3*sin(phase),1.1);
 if(uLightMode==2)light=vec3(-1.,.15,.26);
 if(uLightMode==3)light=vec3(.3,1.,.44);
 vec3 L=normalize(light);
 if(p.z<0.||hit.x>.00007){
  vec2 f=rot(.32)*floorP;
  float shade=1.;
  for(int j=0;j<20;j++){
   float h=.144*float(j)/19.;
   shade=min(shade,smoothstep(-.004-h*.42,.004+h*.42,board(floorP+h*light.xy/light.z)));
  }
  float ao=1.-.62*exp(-max(0.,board(floorP))*29.);
  float dust=(.28+.34*cloud(f*12.))+.28*noise2(f*357.)+.17*noise2(f*vec2(32,620));
  return vec3(.192,.222,.243)*(.55+.66*dust)*ao*(.41+.59*shade)*(.53+.66*bell(length(f-vec2(-.29,.32))));
 }
 vec2 e=vec2(.00023,0.);
 vec3 n=normalize(vec3(book(p+e.xyy).x-book(p-e.xyy).x,book(p+e.yxy).x-book(p-e.yxy).x,book(p+e.yyx).x-book(p-e.yyx).x));
 if(hit.y==2.){
  float along=p.x-p.y;
  float row=p.z*385.+.11*noise2(vec2(along*13.,p.z*97.));
  float edges=noise2(vec2(along*3.,row))-.5;
  float sig=fract(row/6.7);
  float gap=min(.128-p.z,p.z-.016);
  float occ=.34+.66*smoothstep(0.,.027,gap);
  float binding=smoothstep(-.354,-.327,p.x);
  float knot=fract(p.z*166.+.09*sin(530.*p.x));
  vec3 band=mix(vec3(.49,.145,.074),vec3(.83,.63,.32),smoothstep(.42,.52,knot))*(.68+.32*sin(3.14159*knot));
  return mix(band,vec3(.94,.826,.639),binding)*occ*(.77+.45*edges-.23*bell((sig-.5)*11.)+.10*noise2(vec2(along,p.z)*452.))*(.88+.29*dot(n,L));
 }
 float x=p.x+.41;
 if(abs(p.y)>.528 && x<.061)q.y=p.z;

 float fold=(x-.081)/.009;
 float linen=1.-smoothstep(.129,.130,x+.0008*(grain-.5));
 float thread=noise2(q*vec2(413,87))+.65*noise2(q*vec2(65,482))-.825;
 float pulp=cloud(q*77.)-.5;
 vec2 weave=q*320.+thread*.15;
 float crossing=cos(weave.x*tau)*cos(weave.y*tau);
 thread+=.43*crossing*(1.-smoothstep(.22,.5,320.*pixel));
 // Sparse flecks where the resist left the stock uncoloured.
 float pore=noise2(q*272.+pulp*.49);
 dye=mix(dye,vec3(.93,.775,.49),.68*smoothstep(.86,.995,pore+.10*(grain-.5)));
 vec3 base=dye*(1.+.28*pulp+.15*(grain-.5));
 base=mix(base,vec3(.071,.156,.158)*(1.+.33*thread+.29*pulp+.35*(grain-.5)),linen);
 base*=1.-.43*bell(fold);
 leaf=mix(leaf,stroke(x,.112,.115,pixel)+stroke(x,.121,.1225,pixel),linen);
 n=normalize(n+vec3(-.72*fold*bell(fold)+.09*(grain-.5),.082*thread,0));
 vec3 H=normalize(eye+normalize(light-vec3(.94*q,0)));
 float spec=bell(dot(H-n,normalize(vec3(1.,.38,0)))/.122)*bell(H.y/.42);
 spec*=max(n.z,0.);

 float diff=.49+.53*max(0.,dot(n,L))-.14*p.x+.12*p.y+.105*bell((p.x-.4*cos(phase))/.35);
 diff*=1.-.19*smoothstep(.525,.53,abs(p.y))*(1.-abs(n.z));
 vec3 c=base*diff+vec3(1.,.92,.77)*(.193*spec*(.87+.35*grain-.48*linen)+.012)*max(0.,n.z);
 vec3 gold=vec3(.81,.548,.235)*(.54+.84*spec+.21*grain)+vec3(.24,.26,.32)*spec;
 vec3 result=mix(c,gold,leaf*(.69+.31*grain));
 return min(result,vec3(.85))+.144*(1.-exp(-max(result-.85,vec3(0.))/.144));
}
void main(){
 float pix=max(1.24/uResolution.y,1.54/uResolution.x);
 if(uCamMode==1)pix*=.40;
 vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pix;
 if(uCamMode==1)uv+=vec2(-.174,-.062);
 vec3 c=.5*(shade(uv+pix*vec2(.24,.18),pix)+shade(uv-pix*vec2(.24,.18),pix));
 if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
 fragColor=vec4(c,1.);
}
