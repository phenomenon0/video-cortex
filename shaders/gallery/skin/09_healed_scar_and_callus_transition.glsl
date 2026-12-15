#version 300 es
// Healed collagen scar ridge with transverse suture cross-hatch marks
// interrupting normal skin furrows and pores, transitioning into thickened
// yellowish-matte keratin callus on a 3D curved palm/forearm skin specimen.
// uOpen (0..1): shifts scar maturity from fresh pinkish-vascular (0) to pale mature collagen (1).
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Hash without sine (adapted from David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-skin-lib-09-healed-scar-and-callus-transition
const float TAU=6.283185307;
float sq(float x){return x*x;}
float g(float x){return exp(-x*x);}
float n(vec2 p){return vnoise(p)-.5;}
float tissue(vec2 p){
    mat2 m=mat2(1.76,1.16,-1.16,1.76);
    return n(p)+.53*n(m*p+5.)+.28*n(m*m*p-2.)+.15*n(m*m*m*p);
}
struct Skin {float height;float scar;float flush;float keratin;float track;float cavity;float scale;};
float crease(float d,float width){
    return .62*g(d/width)+.38*g(.25*d/width);
}
// One additional ridge terminates at each phase singularity.
float forkAt(vec2 r){
    return atan(r.y,r.x+1.e-6)/TAU;
}
Skin surface(vec2 p,float pixel){
    float age=clamp(uOpen,0.,1.);
    // Millimetres, with x following the incision.
    vec2 q=mat2(.88,-.475,.475,.88)*p;
    float x=q.x;
    float cloud=tissue(p*.73);
    float grain=tissue(p*4.6);
    float fine=n(p*17.);
    float y=q.y-.58*sin(.32*x)+.035*x+.21*tissue(q*vec2(.73,.35))+.06*grain;
    float ends=smoothstep(0.,3.4,11.9-abs(x+.8));
    float groove=0.,pit=0.;
    for(int i=0;i<8;i++){
        float k=float(i);
        float u=x+10.65-k*2.83-.99*n(vec2(k,4.2));
        u+=y*.59*n(vec2(k,6.1))+.07*cloud;
        float arm=1.64+.6*n(vec2(k,2.7*clamp(y*2.,-1.,1.)));
        float a=.75+.48*n(vec2(k,5.2));
        groove+=a*g(u/.19)*g(y/arm);
        pit+=a*g(u/.235)*g((abs(y)-arm)/.21);
    }
    float width=(.68+.46*n(vec2(x*.61,3.))+.16*cloud-.18*groove)*(.52+.48*ends);
    float r=abs(y)/width;
    float scar=ends*(1.-smoothstep(.55,1.39,r));
    float flush=g(r*.51)*ends;
    float h=(.36-.17*age)*ends*(.68*g(r)+.32*g(r*r*.87));
    h-=.075*ends*g((r-1.53)/.54)+(.125*groove+.132*pit)*(1.-.33*age);
    h+=scar*(.053*cloud+.025*tissue(vec2(x*1.5,y*7.)));
    // Pressure pad and flexion furrows
    vec2 pad=(p-vec2(9.7,1.55))*vec2(.145,.165);
    float load=dot(pad,pad);
    float cal=(1.-smoothstep(.18,1.62,load+.38*tissue(.33*p)+.18*cloud+.11*grain))*(1.-scar);
    h+=1.32*exp(-load*.54)+.32*cal-.013*p.x*p.x-.018*p.y*p.y+.22*tissue(.14*p);
    vec2 w=p+.13*cloud+.036*grain+vec2(.64*tissue(p*.31),.59*tissue(p*.21+3.));
    float d=w.y+6.3-.31*w.x-.022*w.x*w.x;
    float b=w.x+11.2+.55*w.y-.025*w.y*w.y;
    float fold=(.29+.20*tissue(p*.28))*crease(d,.18)+.136*crease(d+1.1-.18*w.x,.099)*g((w.x-4.)/6.)
           +(.19+.18*tissue(p*.26))*crease(b,.136)+.126*crease(b-1.7+.31*w.y,.074)*g((w.y-3.)/6.);
    // Shorter secondary creases fan out through the mobile tissue.
    fold+=.11*crease(w.y-7.+.48*w.x-.019*w.x*w.x,.082)*g((w.x-2.)/8.);
    fold+=.12*crease(w.y-4.6+.24*w.x+.024*w.x*w.x,.059)*g((w.x+6.)/5.);
    fold+=.097*crease(b+1.36+.39*w.y,.065)*g((w.y+1.)/4.);
    fold+=.084*crease(d-1.25-.27*w.x,.067)*g((w.x+3.)/5.);
    fold+=.088*crease(w.y+8.+.36*w.x-.012*w.x*w.x,.068)*g((w.x-6.)/7.);
    fold*=1.-.95*scar;
    h-=fold;
    // Curved friction ridges and sweat duct depressions
    float lane=(p.y+.35*p.x-.024*p.x*p.x+.61*tissue(p*.18)+.083*cloud+.023*grain+.17*flush*y/sqrt(.14+y*y)*(1.-scar))/.49;
    lane+=forkAt(p-vec2(-6.,4.))-forkAt(p-vec2(3.1,-4.6))
         +forkAt(p-vec2(10.,-8.))-forkAt(p-vec2(-9.,-7.))
         -forkAt(p-vec2(2.,8.))+forkAt(p-vec2(7.,-1.));
    float v=abs(fract(lane)-.5);
    float pore=g((fract(p.x*2.02+.78*tissue(p*1.13)+.46*n(p*2.1))-.5)/.122)*g(v/.14)*smoothstep(-.36,.18,n(p*1.85));
    float relief=(.53+.43*tissue(.48*p))*(1.-smoothstep(.02,.22,fold))*(1.-scar)*(1.-.76*cal)*(1.-smoothstep(.05,.26,pixel));
    float valley=g((.5-v)/.147);
    h+=relief*(.021*cos(TAU*(lane-.5))-.019*valley-.034*pore);
    // Skin microfolds between ridges
    float wrinkle=g(tissue(w*vec2(1.1,.48))/.093)*smoothstep(-.2,.38,n(.87*p));
    h-=.032*wrinkle*(1.-scar);
    float slit=abs(tissue(p*vec2(.61,1.33))+.17*grain);
    float split=g(slit/.061)*smoothstep(.32,.86,cal);
    float scale=cal*smoothstep(.11,.48,grain+.37*fine);
    h+=.018*grain+.006*fine+cal*(.073*cloud+.04*grain)-.042*split+.023*scale;
    return Skin(h,scar,flush,cal,groove+pit,fold+.118*split+.065*wrinkle*(1.-scar)+relief*(.072*valley+.13*pore),scale);
}
vec3 sampleSkin(vec2 p,float px){
    float age=clamp(uOpen,0.,1.);
    Skin a=surface(p,px);
    vec2 e=vec2(max(.013,px*.58),0);
    vec3 N=normalize(vec3(surface(p-e,px).height-surface(p+e,px).height,
              surface(p-e.yx,px).height-surface(p+e.yx,px).height,2.*e.x));
    float t=TAU*fract(uTime/3.)-2.51;
    vec3 L=normalize(vec3(-.87*cos(t)+.57*sin(t),.66*cos(t)+.81*sin(t),.69+.21*sin(t)));
    if(uLightMode==2)L=normalize(vec3(-1.,.45*sin(t),.24));
    if(uLightMode==3)L=normalize(vec3(.65*sin(t),1.,.35));
    float mott=tissue(p*.48)+.52*tissue(p*2.7);
    vec3 base=vec3(.54,.225,.15)+vec3(.075,.122,.091)*mott;
    base*=1.+.12*tissue(p*6.);
    base=mix(base,vec3(.635,.412,.203)+.13*mott,a.keratin);
    base=mix(base,vec3(.89,.727,.493),.67*a.scale);
    base=mix(base,vec3(.59,.134,.127),a.flush*.63*(1.-age));
    base=mix(base,mix(vec3(.73,.265,.232),vec3(.79,.566,.427),age)+.12*mott,a.scar);
    base=mix(base,mix(vec3(.49,.127,.106),vec3(.72,.51,.381),age),.59*a.track);
    float nd=dot(N,L);
    float ao=exp(-1.43*a.cavity-.33*a.track);
    vec3 diff=vec3(.083,.078,.094)+vec3(1.01,.92,.91)*max(vec3(0.),(nd+vec3(.42,.22,.14))/vec3(1.42,1.22,1.14));
    float gloss=mix(51.,115.,a.scar);
    float spec=pow(max(.0001,dot(N,normalize(L+vec3(0,0,1)))),gloss)*(.161+.19*a.scar)*(1.-.86*a.keratin);
    vec3 c=(base*diff+spec)*ao;
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    return c;
}
void main(){
    float px=(uCamMode==1?10.:25.)/uResolution.y;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+(uCamMode==1?vec2(5.,2.7):vec2(0));
    vec3 c=.5*(sampleSkin(p+vec2(.24,.18)*px,px)+sampleSkin(p-vec2(.24,.18)*px,px));
    fragColor=vec4(pow(acesToneMap(c*.91),vec3(1./2.2)),1.);
}
