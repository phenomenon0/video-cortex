#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: medium bounded by an ellipsoid.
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-01-backlit-cumulus
// Backlit Cumulus
const float anisotropy = 0.64;
const vec3 albedo = vec3(0.99, 0.98, 0.96), ambient = vec3(0.29, 0.4, 0.55);
const vec3 skyLow = vec3(0.1392, 0.192, 0.264), skyHigh = vec3(0.232, 0.32, 0.44);
uniform int uCamMode;
uniform int uLightMode;

out vec4 fragColor;
const float TAU=6.283185307;
vec3 domainExtent(){return vec3(2.05,1.54,1.32);}
float parcel(vec3 p,vec3 centre,vec3 radii){
    vec3 v=(p-centre)/radii;
    return (1.-length(v))*radii.y;
}
const mat3 spin=mat3(0.,.8,.6,-.8,.36,-.48,-.6,-.48,.64);
float cloud(vec3 p,bool fine){
    if(p.y<-.72)return 0.;
    float t=TAU*fract(uTime/3.);
    // Updraft maxima travel up the cloud, with a delay across the wind.
    vec3 q=p;
    float h=smoothstep(-.53,.76,p.y);
    float wave=t-4.*p.y-2.3*p.x+1.7*p.z;
    q.y-=h*.058*sin(wave);
    q.x-=h*(.115+.049*cos(wave));
    float a=parcel(q,vec3(-.12,-.395,0),vec3(1.19,.29,.61));
    a*=1.85;
    a=max(a,parcel(q,vec3(-1.06,-.295,.09),vec3(.29,.235,.34)));
    a=max(a,parcel(q,vec3(-.69,-.175,-.10),vec3(.52,.54,.48)));
    a=max(a,parcel(q,vec3(-.28,.06,.12),vec3(.44,.56,.45)));
    a=max(a,parcel(q,vec3(.18,.21,-.1),vec3(.46,.85,.52)));
    a=max(a,parcel(q,vec3(.57,.115,.16),vec3(.36,.51,.41)));
    a=max(a,parcel(q,vec3(.99,-.205,-.04),vec3(.34,.38,.39)));
    a=max(a,parcel(q,vec3(.07,-.19,.45),vec3(.51,.46,.30)));
    // Smaller thermals rolling out of the main column
    a=max(a,parcel(q,vec3(-.42,.41,.16),vec3(.235,.26,.24)));
    a=max(a,parcel(q,vec3(-.67,.12,.25),vec3(.24,.29,.23)));
    a=max(a,parcel(q,vec3(-.07,.61,.19),vec3(.25,.255,.22)));
    a=max(a,parcel(q,vec3(.26,.51,.35),vec3(.24,.25,.215)));
    a=max(a,parcel(q,vec3(.56,.24,.43),vec3(.19,.23,.20)));
    a=max(a,parcel(q,vec3(.36,-.17,.59),vec3(.26,.26,.21)));
    if(a<-.46)return 0.;
    vec3 r=spin*q*3.8+3.81;
    float w=grain(r)-.5;
    r=spin*r.zxy*2.12+vec3(3.1,w*.74,-2.3);
    float b=grain(r)-.5;
    r=spin*r.yzx*2.08+.42*b;
    float c=grain(r)-.5;
    float d=.27*w+.18*b+.115*c+.045*(.17-abs(b));
    r=spin*r.zxy*2.11+.37*c;
    if(fine){
        d+=.072*(grain(r)-.5)+.046*(grain(spin*r*2.06)-.5)+.029*(grain(r.yzx*4.23)-.5);
    }
    float base=p.y+.50+.135*w+.087*b+.062*c+.052*(grain(r*1.17)-.5);
    return 20.*smoothstep(-.042,.056,min(a+d,base));
}
float density(vec3 p){return cloud(p,true);}
float extinction(vec3 p){return density(p)*envelope(p);}
Lamp lighting(vec3 p){
    vec3 sun=vec3(-.072,.273,-1.);
    if(uLightMode==2)sun=vec3(.96,.4,-.14);
    if(uLightMode==3)sun=vec3(.08,.31,-1.);
    if(uLightMode==1)sun=vec3(-.54,.8,.46);
    return distant(sun,vec3(5.2,3.6,2.1));
}
float optical(vec3 p,Lamp lamp,int count){
    float end=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    if(end<=0.)return 0.;
    float last=0.,tau=0.;
    for(int j=1;j<=count;j++){
        float f=float(j)/float(count);
        float next=end*f*(.27+.73*f);
        vec3 samplePoint=p+lamp.dir*(.5*(last+next));
        tau+=cloud(samplePoint,uReference!=0 || j<4)*envelope(samplePoint)*(next-last);
        if(tau>15.)break;
        last=next;
    }
    return tau;
}
float marchLight(vec3 p,Lamp lamp,int count){return exp(-optical(p,lamp,count));}
float lightTransmission(vec3 p,Lamp lamp){return marchLight(p,lamp,uReference!=0?32:12);}
// Narkowicz filmic fit
vec3 film(vec3 v){
    return pow(clamp((v*(2.51*v+.03))/(v*(2.43*v+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    float t=TAU*fract(uTime/3.);
    vec3 eye=vec3(.36*sin(t),-.84+.105*cos(t),4.2);
    vec3 target=uCamMode==1?vec3(-.07,.53,0):vec3(0,.14,0);
    vec3 f=normalize(target-eye),rt=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?7.2:3.00)*f+rt*uv.x+cross(rt,f)*uv.y);
    Lamp lamp=lighting(eye);
    float ang=length(rd-lamp.dir);
    vec3 sky=mix(vec3(.28,.37,.47),vec3(.019,.085,.215),smoothstep(-.14,.43,rd.y));
    sky+=vec3(1.,.68,.37)*(.0035/(.001+ang*ang)+.31*exp(-ang*9.));
    vec2 span=volumeSpan(eye,rd);
#ifdef VOLUME_BLOCKER
    float blocker=blockerT(eye,rd);
    if(blocker<1.e4){
        span.y=min(span.y,blocker);
        vec3 normal=normalize(eye+rd*blocker-vec3(-.46,.37,.06));
        sky=vec3(.042,.055,.061)*(.3+max(0.,dot(normal,lamp.dir)));
    }
#endif
    float T=1.;
    vec3 sum=vec3(0.);
    int count=uReference!=0?188:128;
    float ds=(span.y-span.x)/float(count);
    float phase=phaseHG(dot(rd,lamp.dir),anisotropy);
    if(ds>0.)for(int i=0;i<count;i++){
        vec3 p=eye+rd*(span.x+(float(i)+.5)*ds);
        float s=extinction(p);
        if(s<=.00001)continue;
        float sun=optical(p,lamp,uReference!=0?32:16);
        float zen=optical(p,distant(vec3(-.26,1.,.41),vec3(1)),uReference!=0?16:7);
        vec3 fill=vec3(.033,.045,.076)+vec3(.155,.202,.302)*exp(-.68*zen);
        vec3 source=fill+lamp.irradiance*(phase*exp(-sun)+.205*exp(-.32*sun)+.045*exp(-.125*sun));
        float tr=segmentTransmission(s,ds);
        sum+=T*(1.-tr)*albedo*source;
        T*=tr;
        if(T<.006)break;
    }
    vec3 color=film(sum+T*sky);
    if(uLightMode==1)color=vec3(dot(color,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):color,1.);
}
