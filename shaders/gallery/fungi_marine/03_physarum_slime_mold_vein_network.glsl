#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Physarum polycephalum | advancing on wet, decaying bark
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fungi_marine-lib-03-physarum-slime-mold-vein-network
// Hash after David Hoskins, smooth union and segment distance after Inigo Quilez,
// ACES fit after Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// The cycle runs continuously, including in the viewer loop mode.
float t,px;
float sat(float a){return clamp(a,0.,1.);}
float sq(float a){return a*a;}
float join(float a,float b,float k){return min(a,b)-.25*k*sq(max(0.,1.-abs(a-b)/k));}
float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2(p);
        p = rot * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float n(vec2 p){return noise2(p)-.5;}
float f(vec2 p){return fbm2(p)-.47;}
vec2 jitter(vec2 p){return vec2(f(p),f(p+27.23));}
// Gap between first and second arrival, in growth coordinates.
float web(vec2 p){
 vec2 cell=floor(p),q=p-cell;
 float a=8.,b=8.;
 for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
  vec2 s=vec2(i,j);
  vec2 r=s+.09+.82*hash22(cell+s)-q;
  float d=dot(r,r);
  b=min(b,max(d,a));a=min(d,a);
 }
 return .5*(sqrt(b)-sqrt(a));
}
vec2 wood(vec2 p){
 vec2 q=mat2(.933,.36,-.36,.933)*p;
 q.y+=96.*f(q/340.)+18.*f(q/71.)+4.*f(q/13.);
 q.x+=38.*f(q/97.);
 float plate=web(q/vec2(255,83));
 float split=web(q/vec2(98,24)+4.);
 float fiber=f(q/vec2(44,6));
 float grain=n(q/vec2(7,1.4));
 float rot=f(q/vec2(90,51));
 float h=27.*f(q/vec2(220,70))+11.*smoothstep(.0,.12,plate+fiber*.078)
       +5.*smoothstep(.0,.14,split+grain*.06)+5.*fiber+1.45*grain+1.8*f(p/4.);
 return vec2(h,rot+fiber*.48+grain*.24);
}
// A taper carries its local calibre into the cross section.
vec2 pipeField(vec2 p,vec2 a,vec2 b,float r,float s){
 vec2 v=b-a;
 float u=sat(dot(p-a,v)/dot(v,v));
 float w=mix(r,s,u);
 return vec2(length(p-a-v*u)-w,w);
}
vec2 fuse(vec2 a,vec2 b){
 float k=.9*min(a.y,b.y);
 return vec2(join(a.x,b.x,k),mix(a.y,b.y,sat(.5+.5*(a.x-b.x)/k)));
}
float ellipse(vec2 p,vec2 center,vec2 radii){
 return (length((p-center)/radii)-1.)*min(radii.x,radii.y);
}
float dome(vec2 d){float u=max(.0,sq(d.y)-sq(max(0.,d.x+d.y)));return u*inversesqrt(u+.69);}
vec4 colony(vec2 p){
 float phase=length(p+vec2(670,160))*.009-t;
 float pulse=sin(phase);
 vec2 q=p+78.*jitter(p/234.)+13.*jitter(p/53.)+2.5*jitter(p/9.);
 float open=sat(uOpen);
 vec2 A=vec2(-740,-214),B=vec2(-351,-128),C=vec2(-119,2),D=vec2(110,38);
 vec2 E=vec2(347,133),F=vec2(36,242),G=vec2(207,-193),H=vec2(-316,209);
 vec2 I=vec2(-76,-213),J=vec2(-192,118);
 vec2 v=pipeField(q,A,B,14.,11.);
 v=fuse(v,pipeField(q,B,C,11.,8.));
 v=fuse(v,pipeField(q,C,D,8.,6.));
 v=fuse(v,pipeField(q,D,E,6.,2.));
 v=fuse(v,pipeField(q,B,J,7.,5.));
 v=fuse(v,pipeField(q,J,H,4.,2.));
 v=fuse(v,pipeField(q,J,F,5.,2.));
 v=fuse(v,pipeField(q,C,F,4.,2.));
 v=fuse(v,pipeField(q,B,I,6.,4.));
 v=fuse(v,pipeField(q,I,G,4.,2.));
 v=fuse(v,pipeField(q,D,G,5.,2.));
 v=fuse(v,pipeField(q,C,I,3.,2.));
 v=fuse(v,pipeField(q,F,E,3.,2.));
 // Lobes fed by different branches, with spreading tips and a perforated rear.
 vec2 z=q+29.*jitter(p/86.)+5.*jitter(p/21.);
 float front=ellipse(z,E,vec2(87,145));
 front=join(front,ellipse(z,E+vec2(27,113),vec2(64,72)),37.);
 front=join(front,ellipse(z,E+vec2(83,25),vec2(54,73)),31.);
 front=join(front,ellipse(z,E+vec2(52,-72),vec2(59,55)),18.);
 front=join(front,ellipse(z,F,vec2(142,78)),33.);
 front=join(front,ellipse(z,F+vec2(53,68),vec2(88,62)),32.);
 front=join(front,ellipse(z,G,vec2(102,71)),24.);
 front=join(front,ellipse(z,G+vec2(92,-64),vec2(72,91)),25.);
 front=join(front,ellipse(z,H,vec2(72,61)),32.);
 front+=18.*f(p/35.)+5.*f(p/11.)-open*33.-pulse*5.;
 float rear=join(ellipse(q,vec2(-67,19),vec2(410,218)),ellipse(q,B,vec2(459,104)),47.)+68.*f(p/140.)+9.*f(p/38.);
 float edge=join(front,rear,61.);
 float young=1.-smoothstep(-10.,128.,front);
 float w=1.+.21*pulse+.14*f(p/21.);
 v.x-=v.y*(w-1.);v.y*=w;
 vec2 flow=q+22.*jitter(q/94.);
 flow.y-=.24*flow.x;
 float med=web(flow/vec2(162,78)+6.)*80.;
 float fine=web(flow/vec2(66,37))*38.;
 float r=(1.45+1.2*young+1.8*f(p/115.))*w;
 vec2 m=vec2(med-r,r);
 float cap=(.74+1.7*young+f(p/70.))*w;
 vec2 c=vec2(fine-cap,max(.25,cap));
 float sheet=1.-smoothstep(-43.,6.,front+41.*f(p/68.)+12.*f(p/14.));
 float lip=1.-smoothstep(.0,13.,abs(front+6.));
 lip*=smoothstep(-9.,25.,rear);
 sheet=max(sheet,lip);
 float rim=(1.35+.84*f(p/38.)+young*2.)*w;
 float net=join(m.x,c.x,3.);
 net=join(net-sheet*10.,abs(edge)-rim,3.);
 net=max(net,edge-rim);
 float dist=join(v.x,net,3.);
 float relief=-join(-dome(m),-dome(c),1.7);
 float h=relief*mix(1.32,.68,sheet)+sheet*(4.6+1.3*pulse+2.*f(p/14.));
 h+=1.3*smoothstep(0.,4.,-net);
 h*=1.-smoothstep(-6.,.0,edge);
 h=-join(-h,-dome(vec2(abs(edge)-rim,rim)),2.);
 h=-join(-h,-dome(v)*1.32,3.);
 return vec4(dist,h,young,pulse);
}
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));}
void main(){
 t=6.28318530718*fract(uTime/3.);
 px=max(1200./uResolution.x,900./uResolution.y)*(uCamMode==1?.39:1.);
 vec2 p=(gl_FragCoord.xy-uResolution*.5)*px+(uCamMode==1?vec2(180,82):vec2(0));
 vec3 L=normalize(uLightMode==2?vec3(-1,.14,.18):uLightMode==3?vec3(.1,1,.31):vec3(-.47,.68,.73));
 vec2 b=wood(p);
 vec4 s=colony(p);
 float e=max(.32,.52*px);
 vec2 x=vec2(e,0),y=x.yx;
 vec2 db=vec2(wood(p-x).x-wood(p+x).x,wood(p-y).x-wood(p+y).x)/(2.*e);
 vec2 ds=vec2(colony(p-x).y-colony(p+x).y,colony(p-y).y-colony(p+y).y)/(2.*e);
 vec3 N=normalize(vec3(db,1)),M=normalize(vec3(ds+.065*db,1));
 float shade=1.;
 for(int i=1;i<=6;i++){
  float a=float(i*i)*1.35;
  vec2 z=p+L.xy*a;
  float gap=b.x+s.y+a*L.z-wood(z).x-colony(z).y;
  shade=min(shade,smoothstep(-.52,.42,(gap+.8)/a));
 }
 float light=.71-.28*dot(p/600.,p/600.)+.21*f(p/265.);
 float ao=.39+.61*smoothstep(0.,10.,s.x);
 vec3 H=normalize(L+vec3(0,0,1));
 vec3 bark=mix(vec3(.017,.008,.005),vec3(.19,.105,.053),sat(.26+1.4*b.y));
 float patina=smoothstep(.07,.34,f(p/195.)+.36*f(p/27.)+.27*f(p/6.));
 bark=mix(bark,vec3(.092,.118,.053)*(.91+b.y),patina);
 bark*=.40+.72*smoothstep(0.,18.,b.x);
 bark=bark*(vec3(.31,.39,.53)+shade*max(0.,dot(N,L)))+.047*shade*pow(sat(dot(H,N)),24.);
 float body=f(p/6.)+.55*n(p/1.7);
 float stream=f(vec2(length(p+vec2(670,160))-16.*cos(.009*length(p+vec2(670,160))-t),p.y-.24*p.x)/vec2(28,4));
 body+=.83*stream*smoothstep(2.,9.,s.y);
 vec3 gold=mix(vec3(.86,.34,.003),vec3(1.,.83,.046),sat(.14+.44*s.z+body*.68+.19*s.w));
 // Pigment absorption increases with the depth of the moving core.
 gold*=exp(-vec3(.003,.023,.054)*s.y);
 float scatter=(uLightMode==3?.51:.13)*exp(-.17*s.y);
 vec3 gel=gold*(.32+scatter+(.28+.72*shade)*sat(.3+.74*dot(M,L)))*(1.+.45*body);
 gel+=vec3(.84,.94,1.)*(1.1*pow(sat(dot(M,H)),94.)+.11*pow(sat(dot(M,H)),17.))*shade;
 float aa=clamp(.58*fwidth(s.x),.54*px,1.62*px);
 float mask=1.-smoothstep(-aa,aa,s.x);
 vec3 color=film(max(vec3(.0016),mix(bark*ao,gel,mask)*light));
 if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
 fragColor=vec4(color,1.);
}
