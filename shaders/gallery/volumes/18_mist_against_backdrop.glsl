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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-18-mist-against-backdrop
// A cool backlight and warm side light reveal the two layers of a low mist bank.
const int sourceCount = 2;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const vec3 skyLow=vec3(.012,.018,.028),skyHigh=vec3(.003,.005,.011),floorTint=vec3(.034,.039,.046);
vec3 domainExtent(){return vec3(3.45,1.76,1.54);}
#define mediumSpan volumeSpan
#define mediumEnvelope envelope
float clockPhase;
float sq(float a){return a*a;}
// Two overlapping parcels per layer. Fade each only at the ends of its transit.
float parcel(vec3 p,float age,bool front,float seed,bool filtered){
    float t=age-.5;
    vec3 q=p;
    q.x-=t*((front?1.12:1.62)+.29*p.y);
    q.y-=t*(.12+.18*gaussianProfile((p.x-.24)/.56));
    q.z*=.38;
    q.y*=1.34;
    q+=seed;
    q+=front?vec3(5.1,7.3,2.4):vec3(2.4,3.2,1.7);
    vec3 r=q*2.8;
    vec3 fine=q;
    vec2 curl=vec2(grain(r+1.4),grain(r.yzx+4.1))-.5;
    q.xy+=.51*curl;
    q.xy+=.21*(vec2(grain(q*5.6+1.),grain(q*5.6+12.))-.5);
    // A finite lamp averages the fine folds along the shadow path.
    float crest=front?-.75+.24*gaussianProfile((p.x+1.05)/.59):
                         -.34+.54*gaussianProfile((p.x-.39)/.85);
    if(filtered){
        float m=grain(q*4.4)-.5;
        return (.53+.68*m)*gaussianProfile((p.y-crest-.55*curl.y-.16*m)/(front?.184:.274));
    }
    q.xy+=.094*(vec2(grain(q*13.),grain(q*13.+7.1))-.5);
    q.xy+=.039*(vec2(grain(fine*34.+q*4.),grain(fine*31.+q*7.+7.1))-.5);
    q.xy+=.016*(vec2(grain(fine*72.),grain(fine*71.+7.1))-.5);
    float h=.62*grain(q*4.4)+.25*grain(q.yzx*10.2+4.)+.13*grain(q*24.2);
    float y=p.y-crest-.55*curl.y-.32*(h-.5);
    float body=gaussianProfile(y/(front?.148:.248));
    float veil=gaussianProfile((h-.55)/.061);
    return body*smoothstep(.33,.62,h)*(.26+1.52*veil+.41*h);
}
float density(vec3 p,bool filtered){
    bool front=p.z>0.;
    float depth=gaussianProfile((p.z-(front?.47:-.52))/.242);
    depth*=smoothstep(0.,.105,abs(p.z));
    if(depth<.00001)return 0.;
    float a=fract(clockPhase+(front?.23:0.)), b=fract(a+.5);
    float w=.5-.5*cos(6.2831853*a);
    return depth*mix(parcel(p,b,front,9.7,filtered),parcel(p,a,front,0.,filtered),w)*(front?4.6:5.6);
}
Medium optics(vec3 p){
    float n=density(p,false);
    return Medium(vec3(n),vec3(.96*n),vec3(0.),.54);
}
Lamp sourceAt(vec3 p,int j){
    if(j==0)return distant(vec3(.36,.47,-1.),vec3(1.33,2.54,4.06)*(uLightMode==2?.18:1.));
    return distant(vec3(-.89,.29,-.38),vec3(7.,3.42,1.67)*(uLightMode==3?.08:1.));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    float end=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    if(end<=0.)return vec3(1.);
    float tau=0.;
    // Concentrate the quadrature near the scattering event.
    float start=0.;
    for(int j=0;j<samples;j++){
        float stop=end*sq((float(j)+1.)/float(samples));
        vec3 q=p+lamp.dir*(.5*(start+stop));
        tau+=(stop-start)*density(q,true)*envelope(q);
        start=stop;
    }
    return vec3(exp(-tau));
}
vec3 incident(vec3 p,vec3 viewRay,Medium m,int samples){
    vec3 L=vec3(0.);
    for(int j=0;j<sourceCount;j++){
        Lamp lamp=sourceAt(p,j);
        float beam=j==0?exp(-.5*sq(p.x-.76)-.48*sq(p.y-.36)):exp(-.8*sq(p.x+1.36)-.52*sq(p.y+.29));
        L+=lamp.irradiance*beam*shadowTo(p,lamp,samples)*phaseHG(dot(viewRay,lamp.dir),m.g);
    }
    return L;
}
// ACES fit by Krzysztof Narkowicz
vec3 displayColor(vec3 x){
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    clockPhase=fract(uTime/3.);
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.13,.04,4.4),target=vec3(0.,-.125,0.);
    if(uCamMode==1)target=vec3(.10,.28,-.5);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?7.85:2.88)*f+uv.x*right+uv.y*cross(right,f));
    float floorT=rd.y<-.0001?(-1.-eye.y)/rd.y:1.e4;
    vec3 bg=mix(skyLow,skyHigh,smoothstep(-.14,.33,rd.y));
    if(floorT<11.){
        vec3 p=eye+rd*floorT;
        vec3 light=vec3(.18);
        for(int j=0;j<2;j++){
            Lamp lamp=sourceAt(p,j);
            float pool=exp(-sq((p.x-(j==0?.9:-1.55))/.95)-sq((p.z-.2)/1.68));
            light+=lamp.irradiance*pool*lamp.dir.y*shadowTo(p,lamp,24);
        }
        bg=mix(floorTint*light*(.61+.63*billow(p*32.)),bg,smoothstep(5.,10.,floorT));
    }
    vec2 span=volumeSpan(eye,rd);
    float lo=max(0.,span.x),hi=min(span.y,floorT);
    float T=1.;
    vec3 direct=vec3(0.);
    if(hi>lo){
        int count=uReference!=0?256:184;
        float ds=(hi-lo)/float(count);
        // Cache light along the view ray. Reconstruct it between nodes while
        // resolving extinction and the source integral on the finer grid.
        vec3 left=vec3(0.),rightLight=vec3(0.);
        int stride=uReference!=0?4:8;
        int node=-100;
        for(int i=0;i<count;i++){
            vec3 p=eye+rd*(lo+(float(i)+.5)*ds);
            Medium m=optics(p);
            float tau=m.extinction.x*envelope(p)*ds;
            if(i%stride==0){
                left=i==node+stride?rightLight:incident(p,rd,m,uReference!=0?32:12);
                node=i;
                rightLight=incident(p+rd*min(ds*float(stride),hi-lo-(float(i)+.5)*ds),rd,m,uReference!=0?32:12);
            }
            if(tau<.000001)continue;
            float tr=exp(-tau);
            direct+=T*(1.-tr)*.96*mix(left,rightLight,float(i-node)/float(stride));
            T*=tr;
            if(T<.02)break;
        }
    }
    vec3 L=direct+T*bg;
    if(uDebug==2)L=direct;
    if(uDebug==3||uDebug==4)L=vec3(0.);
    fragColor=vec4(uDebug==1?vec3(T):displayColor(L),1.);
}
