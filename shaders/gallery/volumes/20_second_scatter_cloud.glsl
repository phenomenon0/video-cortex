#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-00-common
// Volume scene coordinates: open sky, medium bounded by an ellipsoid.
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-20-second-scatter-cloud
// A bounded second scattering event carries light into the shaded side of a two-lobed cloud.
#define SECOND_ORDER
const int sourceCount = 1;
const vec3 skyLow = vec3(.018, .022, .034), skyHigh = vec3(.035, .049, .072),
           floorTint = vec3(.14, .13, .12);
vec3 domainExtent() {
    return vec3(1.93, 1.37, 1.42);
}
uniform int uCamMode,uLightMode;
uniform float uOpen;
out vec4 fragColor;
const mat3 R=mat3(.8,.6,0.,-.36,.48,.8,.48,-.64,.6);
float parcel(vec3 p,vec3 c,vec3 r){return (1.-length((p-c)/r))*min(r.x,r.y);}
float density(vec3 p,bool fine){
    if(p.y<-.72)return 0.;
    float t=6.2831853*fract(uTime/3.);
    float lift=smoothstep(-.5,.55,p.y);
    float wave=t-3.8*p.y+2.4*p.x;
    p.xy-=vec2(.034*cos(wave),.058*sin(wave))*(.28+.72*lift);
    float d=parcel(p,vec3(-.22,-.36,0),vec3(.92,.29,.48));
    d=max(d,parcel(p,vec3(-.62,-.054,.03),vec3(.50,.45,.44)));
    d=max(d,parcel(p,vec3(.29,.08,-.09),vec3(.54,.79,.52)));
    d=max(d,parcel(p,vec3(.64,.27,-.1),vec3(.42,.35,.39)));
    d=max(d,parcel(p,vec3(.8,-.27,.07),vec3(.43,.32,.39)));
    d=max(d,parcel(p,vec3(.06,-.14,.34),vec3(.4,.37,.29)));
    d=max(d,parcel(p,vec3(-.26,-.05,.21),vec3(.31,.28,.38)));
    d=max(d,parcel(p,vec3(.42,.28,.26),vec3(.31,.28,.31)));
    d=max(d,parcel(p,vec3(.03,.45,.04),vec3(.29,.26,.27)));
    d=max(d,parcel(p,vec3(.53,.53,-.11),vec3(.28,.28,.27)));
    d=max(d,parcel(p,vec3(-.85,-.17,.21),vec3(.29,.3,.26)));
    if(d<-.40)return 0.;
    vec3 q=R*p*4.6+3.25;
    float a=grain(q)-.5;
    float b=grain(R*q*2.16+a*1.2)-.5;
    d+=.232*a+.153*b;
    q=R*R*q*4.63+vec3(a,b,-a)*1.8;
    d+=.108*(grain(q)-.5);
    if(fine){
        q=R*q*2.13;
        d+=.069*(grain(q)-.5)+.044*(grain(R*q*2.17)-.5)+.026*(grain(R*R*q*4.41)-.5);
    }
    return 19.*smoothstep(-.065,.067,d)*smoothstep(-.54,-.40,p.y+.09*a+.065*b);
}
Medium optics(vec3 p){
    float n=density(p,true);
    return Medium(vec3(n),vec3(.995,.991,.983)*n,vec3(0.),.36);
}
Lamp sourceAt(vec3 p,int j){
    float t=6.2831853*fract(uTime/3.)-2.51;
    vec3 l=vec3(.84+.18*sin(t),.58+.27*sin(t),-.64+.46*cos(t));
    if(uLightMode==2)l=vec3(-1.,.15,.05);
    if(uLightMode==3)l=vec3(.31,.29,-1.);
    return distant(l,vec3(11.7,7.6,4.48));
}
float field(vec3 p){return density(p,false)*envelope(p);}
vec3 shadowTo(vec3 p,Lamp lamp,int samples){
    float tau=0.,s=0.;
    float end=min(lamp.reach,1.78);
    for(int i=0;i<samples;i++){
        float f=float(i+1)/float(samples);
        float h=end*f*f-s;
        vec3 q=p+lamp.dir*(s+.5*h);
        tau+=density(q,i<4 && samples>=12)*envelope(q)*h;
        s+=h;
        if(tau>6.)break;
    }
    return vec3(exp(-tau));
}
vec3 incident(vec3 p, vec3 viewRay, Medium m, int samples){
    Lamp l=sourceAt(p,0);
    return l.irradiance*shadowTo(p,l,samples)*phaseHG(dot(viewRay,l.dir),m.g);
}
// Short-range angular quadrature. Integrate the once-lit source over
// successive shells, attenuating both legs of the broken path.
vec3 secondOrder(vec3 p,vec3 viewRay,float g){
    Lamp l=sourceAt(p,0);
    vec3 total=vec3(0.);
    int count=uReference!=0?14:6;
    for(int i=0;i<count;i++){
        vec3 w=vec3(0.);
        if(i<6)w[i/2]=(i%2==0)?1.:-1.;
        else{
            int k=i-6;
            w=normalize(vec3((k&1)==0?1.:-1.,(k&2)==0?1.:-1.,(k&4)==0?1.:-1.));
        }
        w=R*w;
        float tr=1.,s=0.;
        vec3 incoming=vec3(0.);
        int steps=uReference!=0?5:2;
        for(int j=0;j<steps;j++){
            float f=float(j+1)/float(steps);
            float h=.52*f*f-s;
            vec3 q=p+w*(s+.5*h);
            float n=field(q);
            if(n>.001){
                float pass=exp(-n*h);
                incoming+=tr*(1.-pass)*shadowTo(q,l,uReference!=0?10:5);
                tr*=pass;
            }
            s+=h;
        }
        total+=incoming*phaseHG(dot(viewRay,w),g)*phaseHG(dot(w,l.dir),g);
    }
    return total*l.irradiance*vec3(.995,.991,.983)*(12.56637/float(count));
}
// ACES fit by Krzysztof Narkowicz.
vec3 film(vec3 x){return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(.18,-.12,4.);
    vec3 f=normalize((uCamMode==1?vec3(.37,.36,0.):vec3(0.,.15,0.))-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((uCamMode==1?7.1:2.85)*f+uv.x*right+uv.y*cross(right,f));
    vec2 span=volumeSpan(eye,rd);
    vec3 sky=mix(vec3(.54,.44,.385),vec3(.019,.084,.204),smoothstep(-.31,.32,rd.y));
    // A distant bank seen through a long slant path of haze.
    vec3 farP=vec3(rd.x*7.,rd.y*32.,2.3);
    float bank=billow(farP)+.074*grain(9.*farP);
    float veil=smoothstep(.44,.78,bank)*exp(-75.*(rd.y+.19)*(rd.y+.19));
    sky=mix(sky,vec3(.9,.72,.57),veil*.65);
    vec3 direct=vec3(0.),bounce=vec3(0.);
    float T=1.;
    if(span.y>span.x){
        int count=uReference!=0?224:156;
        float ds=(span.y-span.x)/float(count);
        for(int i=0;i<count;i++){
            vec3 p=eye+rd*(span.x+(float(i)+.5)*ds);
            Medium m=optics(p);
            float n=m.extinction.x*envelope(p);
            if(n<.0001)continue;
            float pass=exp(-n*ds);
            vec3 w=T*(1.-pass)*m.scattering/m.extinction;
            float above=0.;
            for(int k=0;k<5;k++){
                float a=float(k)*2.4;
                vec3 zen=normalize(vec3(.68*cos(a),1.,.68*sin(a)));
                float tau=.082*field(p+zen*.043)+.16*field(p+zen*.16)+.28*field(p+zen*.38);
                above+=.2*exp(-tau);
            }
            vec3 ambient=vec3(.045,.061,.094)+vec3(.107,.161,.24)*above;
            direct+=w*(ambient+incident(p,rd,m,uReference!=0?32:16));
            bounce+=w*secondOrder(p,rd,m.g);
            T*=pass;
            if(T<.006)break;
        }
    }
    vec3 L=direct+bounce+T*sky;
    if(uDebug==2)L=direct;
    if(uDebug==3)L=vec3(0.);
    if(uDebug==4)L=bounce;
    vec3 c=uDebug==1?vec3(T):film(L);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
