#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: floor y=-1, medium bounded by an ellipsoid.
// Light direction points from the sample toward the source.
uniform float uTime;
uniform vec2 uResolution;
uniform int uReference, uDebug;
vec3 domainExtent();
struct Lamp {
    vec3 dir;
    float reach;
    vec3 irradiance;
};
Lamp distant(vec3 direction, vec3 power) {
    return Lamp(normalize(direction), 8., power);
}
float segmentTransmission(float extinctionCoefficient, float distance) {
    return exp(-extinctionCoefficient * distance);
}
float phaseHG(float mu, float g) {
    float d = 1. + g * g - 2. * g * clamp(mu, -1., 1.);
    return (1. - g * g) / (12.5663706 * d * sqrt(d));
}
float lattice(vec3 cell) {
    uvec3 c = uvec3(ivec3(cell));
    uint h = c.x * 1597334677u + c.y * 3812015801u + c.z * 2798796415u;
    h = (h ^ (h >> 16u)) * 2246822519u;
    return float((h ^ (h >> 13u)) >> 8u) / 16777216.;
}
float grain(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    f = f * f * (3. - 2. * f);
    vec4 a = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    i.x += 1.;
    vec4 b = vec4(lattice(i), lattice(i + vec3(0, 1, 0)), lattice(i + vec3(0, 0, 1)),
                  lattice(i + vec3(0, 1, 1)));
    vec4 v = mix(a, b, f.x);
    return mix(mix(v.x, v.y, f.y), mix(v.z, v.w, f.y), f.z);
}
float billow(vec3 p) {
    return .56 * grain(p) + .29 * grain(p * 2.07 + 3.1) + .15 * grain(p * 4.19 - 2.8);
}
vec2 volumeSpan(vec3 o, vec3 d) {
    vec3 extent = domainExtent();
    vec3 a = o / extent, b = d / extent;
    float v = dot(a, b), q = dot(b, b);
    float h = v * v - q * (dot(a, a) - 1.);
    if (h <= 0.)
        return vec2(1., 0.);
    return (-v + vec2(-1., 1.) * sqrt(h)) / q;
}
float envelope(vec3 p) {
    return 1. - smoothstep(.77, 1., length(p / domainExtent()));
}

// Coefficients per unit length for the component-resolved studies.
struct Medium {
    vec3 extinction;
    vec3 scattering;
    vec3 emission;
    float g;
};
// Integral of exp(-sigma*x) over a constant segment, including the vacuum limit.
vec3 segmentWeight(vec3 sigma, float ds) {
    vec3 x = sigma * ds;
    vec3 exact = (1. - exp(-x)) / max(sigma, vec3(1.e-20));
    return mix(exact, ds * (1. - .5 * x + x * x / 6.), lessThan(x, vec3(.002)));
}

float gaussianProfile(float offset) {
    return exp(-offset * offset);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-09-underwater-shimmer
// Underwater Shimmer
const float anisotropy = 0.54;
const vec3 albedo = vec3(0.39, 0.87, 0.96), ambient = vec3(0.035, 0.14, 0.18);
const vec3 skyLow = vec3(0.0168, 0.0672, 0.0864), skyHigh = vec3(0.028, 0.112, 0.144);
float density(vec3 p) {
    return .29 + .16 * grain(p * 3.);
}
uniform int uCamMode, uLightMode;
const float TAU=6.283185307;
float phase(){return TAU*fract(uTime/3.);}
vec3 domainExtent(){return vec3(3.8,1.85,2.6);}
vec3 sun(){
    if(uLightMode==2)return normalize(vec3(-.95,1.,-.38));
    if(uLightMode==3)return normalize(vec3(.1,1.,-1.07));
    return normalize(vec3(.43,1.,-.52));
}
// Crossing wave packets. The Hessian approximates the convergence of
// neighboring rays at the receiver, with finite width for the solar disk.
vec4 swell(vec2 q){
    return vec4(6.3*q.x+2.2*q.y,5.9*q.y-2.7*q.x,10.1*q.x-6.3*q.y,6.4*q.x+12.6*q.y)
          +vec4(-1.,1.,-2.,-2.)*phase()+vec4(.2,1.3,2.1,4.);
}
float focus(vec2 q,float z,float blur){
    vec4 a=swell(q);
    vec4 c=cos(a+1.13*sin(vec4(2.4*q.y,2.3*q.x,4.2*q.y,4.3*q.x)+vec4(1.,-1.,1.,-1.)*phase()));
    vec3 h=c.x*vec3(.78,.10,.27)+c.y*vec3(.16,.74,-.34)
          +c.z*vec3(.47,.19,-.29)+c.w*vec3(.11,.44,.22);
    h*=z;
    float det=(1.-h.x)*(1.-h.y)-h.z*h.z;
    return .15+.47*inversesqrt(det*det+blur*blur);
}
float pool(vec2 q){
    vec2 v=(q-vec2(1.6,-1.6))*vec2(.53,.22);
    float x=q.x+.084*sin(3.1*q.y+phase())+.033*sin(8.2*q.y-phase());
    float aperture=exp(-9.*abs(x-1.55))+.62*exp(-18.*abs(x-1.84))
                  +.62*exp(-5.*abs(x-.65))+.33*exp(-17.*abs(x-.32))
                  +.59*exp(-6.*abs(x+1.21));
    return .036+.42*exp(-dot(v,v))+1.65*aperture;
}
Lamp lighting(vec3 p){
    vec3 l=sun();
    float depth=1.45-p.y;
    vec2 q=p.xz+l.xz*depth/l.y;
    return distant(l,vec3(3.8,5.4,5.8)*pool(q)*focus(q,depth*.43,.075));
}
out vec4 fragColor;
float extinction(vec3 p){return density(p);}
float marchLight(vec3 p,Lamp lamp,int count){
    float ds=min(lamp.reach,max(0.,1.45-p.y)/max(.001,lamp.dir.y))/float(count);
    float tau=0.;
    for(int j=0;j<count;j++)tau+=extinction(p+lamp.dir*(float(j)+.5)*ds)*ds;
    return exp(-tau);
}
float lightTransmission(vec3 p,Lamp lamp){return marchLight(p,lamp,uReference!=0?32:12);}
float bed(vec2 q){
    float s=grain(vec3(q*.94,1.));
    float r=sin(12.*q.y+2.*q.x+6.*s+2.7*grain(vec3(q*2.8,7.))+1.2*sin(2.3*q.x+q.y));
    return -1.+.19*(s-.5)+(.011+.017*s)*(r+.15*r*r);
}
vec3 sand(vec3 p,float t){
    vec2 e=vec2(.003,0.);
    vec2 q=p.xz;
    vec3 n=normalize(vec3(bed(q-e)-bed(q+e),.006,bed(q-e.yx)-bed(q+e.yx)));
    float grit=mix(grain(p*395.),.5,smoothstep(1.,4.,t));
    float s=billow(p*13.);
    vec3 base=mix(vec3(.42,.31,.19),vec3(.91,.83,.62),s)*(.58+.78*grit)*(.71+.54*grain(p*91.));
    Lamp l=lighting(p);
    return base*(vec3(.037,.071,.092)+l.irradiance*max(0.,dot(n,l.dir))*lightTransmission(p,l)*vec3(.86,.46,.32));
}
vec3 roof(vec3 p,vec3 rd){
    vec4 w=sin(swell(p.xz)+1.4*sin(swell(p.xz*.41)));
    vec2 slope=vec2(.13*w.x-.05*w.y+.07*w.z,.13*w.y+.06*w.w+.04*w.x);
    vec3 n=normalize(vec3(slope.x,1.,slope.y));
    float a=dot(rd,n);
    float fine=billow(p*6.+vec3(cos(phase()),0.,sin(phase())));
    a+=.41*(fine-.5)+.16*(grain(p*24.+vec3(sin(phase()),0.,cos(phase())))-.5);
    float sky=smoothstep(.60,.71,a);
    return (vec3(.002,.018,.04)+vec3(.046,.33,.36)*smoothstep(.23,.59,a)
          +vec3(2.9,3.6,3.2)*sky)*(.35+pool(p.xz));
}
// ACES fit by Krzysztof Narkowicz.
vec3 finishColor(vec3 c){
    c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    return pow(max(c,vec3(0)),vec3(1./2.2));
}
// Sparse suspended sediment sampled on staggered depth slices.
// Centers stay in [0.23,0.77] plus at most 0.09 of orbital drift.
vec3 suspended(vec3 eye,vec3 rd,float end){
    vec3 sum=vec3(0);
    for(int k=0;k<9;k++){
        float z=.39+.48*float(k);
        float t=z/(-rd.z);
        if(t>=end)break;
        vec3 p=eye+t*rd;
        vec2 q=p.xy*4.7;
        vec3 id=vec3(floor(q),float(k));
        float seed=lattice(id);
        if(seed<.61)continue;
        vec2 c=.23+.54*vec2(lattice(id+87.),lattice(id-14.));
        c+=vec2(.085,.045)*vec2(sin(phase()+seed*12.),cos(phase()+seed*12.));
        vec2 d=fract(q)-c;
        float width=.004+.011*lattice(id+43.)+.009*t;
        float a=exp(-dot(d,d)/(width*width));
        float glow=pool(p.xz+sun().xz*(1.45-p.y)/sun().y);
        sum+=a*(.019+.21*glow)*exp(-.51*t)*vec3(.65,1.,.94)*smoothstep(0.,.12,end-t);
    }
    return sum;
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(0.,-.12,3.);
    vec3 f=normalize(vec3(0.,uCamMode==1?-.45: .027,-1.));
    vec3 rd=normalize((uCamMode==1?3.6:1.27)*f+vec3(uv.x,0,0)+uv.y*cross(vec3(1,0,0),f));
    float end=16.;
    vec3 bg=vec3(.0008,.013,.039);
    if(rd.y>.1){
        end=(1.45-eye.y)/rd.y;
        bg=mix(roof(eye+rd*end,rd),bg,smoothstep(6.,15.,end));
    }else if(rd.y<-.045){
        float t=(-.86-eye.y)/rd.y;
        float lo=t;
        for(int i=0;i<132;i++){
            vec3 p=eye+rd*t;
            float d=p.y-bed(p.xz);
            if(d<=0.||t>16.)break;
            lo=t;
            t+=max(.025,d/(1.48-rd.y));
        }
        if(t<16.){
            for(int j=0;j<9;j++){
                float mid=(lo+t)*.5;
                vec3 p=eye+mid*rd;
                if(p.y>bed(p.xz))lo=mid;else t=mid;
            }
            end=t;
            bg=mix(sand(eye+t*rd,t),bg,smoothstep(6.,14.,t));
        }
    }
#ifdef VOLUME_BLOCKER
    float blocker=blockerT(eye,rd);
    if(blocker<end){
        end=blocker;
        vec3 p=eye+rd*end;
        bg=vec3(.042,.055,.061)*(.3+max(0.,dot(normalize(p-vec3(-.46,.37,.06)),sun())));
    }
#endif
    vec3 T=vec3(1.),scatter=vec3(0.);
    int count=uReference!=0?144:64;
    float prev=0.;
    vec3 l=sun();
    float hg=phaseHG(dot(rd,l),anisotropy);
    for(int i=0;i<count;i++){
        float u=(float(i)+1.)/float(count);
        float next=min(end,6.*u+10.*u*u);
        float ds=next-prev;
        vec3 p=eye+rd*(next+prev)*.5;
        prev=next;
        float z=1.45-p.y;
        vec2 q=p.xz+l.xz*z/l.y;
        vec3 tr=exp(-vec3(2.22,.79,.68)*ds*extinction(p));
        float direct=pool(q)*focus(q,.43*z+.25,.14)*exp(-.34*z/l.y);
        vec3 src=vec3(.0008,.013,.039)+vec3(.49,3.6,4.9)*direct*hg;
        scatter+=T*(1.-tr)*src;
        T*=tr;
        if(next>=end||T.b<.02)break;
    }
    fragColor=vec4(uDebug==1?vec3(T.g):finishColor(scatter+T*bg+suspended(eye,rd,end)),1.);
}
