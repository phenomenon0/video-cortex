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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-15-twilight-limb
// A curved atmospheric shell with wavelength-dependent extinction, in-scatter and planetary shadow.
#define RAYLEIGH_PHASE
const vec3 planetCenter = vec3(0., -3.46, 0.);
const float planetRadius = 3.26;
const int sourceCount = 1;
const vec3 skyLow = vec3(.0012, .0021, .006), skyHigh = vec3(.003, .006, .014),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uCamMode,uLightMode;
uniform float uOpen;
const float H=.014;
float phaseTime(){return 6.2831853*fract(uTime/3.);}
vec3 solar(){
    float x=uLightMode==2?-.83:uLightMode==3?-.09:-.55;
    return normalize(vec3(x,-.013+.148*cos(phaseTime()-1.45),-1.));
}
Medium optics(vec3 p){
    float h=max(0.,length(p-planetCenter)-planetRadius);
    vec3 ray=vec3(1.1,3.9,10.7)*exp(-h/H);
    float dust=2.1*exp(-h/.003);
    vec3 ozone=vec3(.32,.54,.055)*gaussianProfile((h-.036)/.021);
    return Medium(ray+dust+ozone,ray+.93*dust,vec3(0),0.);
}
Lamp sourceAt(vec3 p,int j){
    vec3 q=p-planetCenter,l=solar();
    float t=max(0.,-dot(q,l));
    float clear=length(q+t*l)-planetRadius;
    float w=.005*t+.0001;
    return distant(l,vec3(24.,15.,8.)*smoothstep(-w,w,clear));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-components
out vec4 fragColor;
vec2 chord(vec3 q,vec3 d,float r){
    float b=dot(q,d);
    vec3 perp=q-b*d;
    float h=r*r-dot(perp,perp);
    return h<=0.?vec2(1.,0.):-b+vec2(-1.,1.)*sqrt(h);
}
vec2 mediumSpan(vec3 o,vec3 d){return chord(o-planetCenter,d,planetRadius+.29);}
float mediumEnvelope(vec3 p){return 1.-smoothstep(.25,.29,length(p-planetCenter)-planetRadius);}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    float end=mediumSpan(p,lamp.dir).y;
    vec3 tau=vec3(0);
    for(int i=0;i<samples;i++){
        float t=(float(i)+.5)/float(samples);
        tau+=optics(p+lamp.dir*(end*t*t)).extinction*(2.*end*t/float(samples));
    }
    return exp(-tau);
}
vec3 incident(vec3 p,vec3 d,Medium m,int samples){
    Lamp lamp=sourceAt(p,0);
    if(lamp.irradiance.r<=0.)return vec3(0);
    float c=dot(d,lamp.dir);
    float dust=.93*2.1*exp(-max(0.,length(p-planetCenter)-planetRadius)/.003);
    vec3 phase=mix(vec3(.0596831*(1.+c*c)),vec3(phaseHG(c,.78)),clamp(dust/max(m.scattering,vec3(1.e-9)),0.,1.));
    return phase*lamp.irradiance*shadowTo(p,lamp,samples);
}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float weather(vec3 n){
    vec2 p=n.xz-vec2(-.192,.449);
    float r=length(p);
    vec2 eddy=vec2(billow(vec3(p*51.,3.)),billow(vec3(p*51.,11.)))-.5;
    vec2 small=vec2(billow(vec3(p*198.,4.)),billow(vec3(p*198.,1.)))-.5;
    p+=.012*eddy+.004*small;
    p=spin(4.15*exp(-r*10.))*p;
    p+=.043*(vec2(billow(vec3(p*15.,2.)),billow(vec3(p*16.,8.)))-.5);
    vec3 q=vec3(p*vec2(16.,26.),5.);
    float f=0.,a=.44;
    for(int k=0;k<8;k++){
        f+=a*grain(q);
        q.xy=spin(.73)*q.xy*2.11;
        q.z+=3.7;
        a*=.595;
    }
    float convection=billow(vec3(n.xz*130.,8.));
    float clusters=billow(vec3(n.xz*32.,21.));
    return smoothstep(.38,.825,f+.21*(convection-.5)+.24*(clusters-.5));
}
// High cloud deck. Sample the terrain of the deck along the light tangent.
vec4 cloud(vec3 p){
    vec3 n=normalize(p-planetCenter),l=solar();
    float mu=dot(n,l);
    float w=weather(n),up=weather(normalize(n+.002*l));
    float farUp=weather(normalize(n+.011*l));
    float shade=exp(-max(0.,up-w)*8.-max(0.,farUp-w)*3.);
    vec3 fill=vec3(.057,.112,.195)*(.46+.54*smoothstep(-.6,.05,mu));
    Lamp sun=sourceAt(p,0);
    vec3 beam=sun.irradiance*shadowTo(p,sun,24);
    vec3 light=fill*(.16+.84*shade)+beam*(.09+.35*max(0.,mu))*shade;
    return vec4(light*(.36+.64*w),1.-exp(-1.6*w*w/max(.25,n.z)));
}
vec3 space(vec2 xy){
    vec2 f=xy*19.;
    vec2 cell=floor(f);
    vec2 off=vec2(lattice(vec3(cell,1)),lattice(vec3(cell,2)));
    vec2 r=fract(f)-(.15+.7*off);
    float b=lattice(vec3(cell,3));
    float star=exp(-dot(r,r)*1800.)*pow(b,28.);
    return vec3(.002,.0035,.0075)+star*vec3(.22,.24,.28);
}
// Narkowicz filmic curve (see THIRD_PARTY_NOTICES.md)
vec3 film(vec3 c){
    c=max(c,vec3(0));
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 xy=uCamMode==1?uv*.62+vec2(.16,3.115):uv*1.53+vec2(.32,3.14);
    xy=spin(.245)*xy;
    vec3 d=vec3(0,0,-1),o=planetCenter+vec3(xy,4.);
    vec2 air=mediumSpan(o,d),solid=chord(o-planetCenter,d,planetRadius);
    bool hit=solid.y>solid.x;
    vec3 bg=space(xy);
    vec2 deck=chord(o-planetCenter,d,planetRadius+.009);
    vec4 clouds=vec4(0);
    if(deck.y>deck.x){
        clouds=cloud(o+d*deck.x);
        // Foreshortening integrates unresolved fragments along tangent rays.
        clouds.a*=smoothstep(0.,.33,deck.y-deck.x);
    }
    if(hit)bg=vec3(.0026,.005,.011);
    float end=hit?solid.x:air.y;
    vec3 T=vec3(1),direct=vec3(0),bounce=vec3(0);
    if(end>air.x){
        int steps=uReference!=0?144:64;
        for(int i=0;i<steps;i++){
            float s=(float(i)+.5)/float(steps);
            float t=hit?s*(1.85-.85*s):s;
            float ds=(end-air.x)/float(steps)*(hit?1.85-1.7*s:1.);
            float pos=mix(air.x,end,t);
            if(pos+.5*ds>=deck.x && clouds.a>0.){
                bounce+=T*clouds.rgb*clouds.a;
                T*=1.-clouds.a;
                clouds.a=0.;
            }
            vec3 p=o+d*pos;
            Medium m=optics(p);
            vec3 w=T*segmentWeight(m.extinction,ds)*m.scattering;
            direct+=w*incident(p,d,m,uReference!=0?32:12);
            float sun=dot(normalize(p-planetCenter),solar());
            bounce+=w*vec3(.018,.048,.117)*smoothstep(-.32,.21,sun);
            T*=exp(-ds*m.extinction);
            if(T.r<.002&&T.g<.002&&T.b<.002)break;
        }
    }
    vec3 c=direct+bounce+T*mix(bg,clouds.rgb,clouds.a);
    if(uDebug==2)c=direct;
    if(uDebug==3)c=vec3(0);
    if(uDebug==4)c=bounce;
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(uDebug==1?T:film(c*.73),1.);
}
