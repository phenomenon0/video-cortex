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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-05-vortex-ring
// Vortex Ring
const float anisotropy = 0.45;
const vec3 albedo = vec3(0.8, 0.93, 0.99), ambient = vec3(0.08, 0.13, 0.19);
const vec3 skyLow = vec3(0.0384, 0.0624, 0.0912), skyHigh = vec3(0.064, 0.104, 0.152);
uniform int uCamMode, uLightMode;
const float TAU=6.283185307;
mat2 rotate(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float cycle(){return TAU*fract(uTime/3.);}
// A frame translating with the vortex. Displacements follow the centreline.
vec2 tube(vec3 p){
    float a=atan(p.y,p.x+1.e-7), t=cycle();
    vec2 q=vec2(length(p.xy)-.625,p.z);
    q-=.035*vec2(sin(3.*a+t),cos(3.*a+t))+
       .016*vec2(cos(7.*a-t),sin(7.*a-t))+
       .023*vec2(sin(2.*a-1.),sin(a+.5));
    return q;
}
float density(vec3 p){
    vec2 bound=vec2(length(p.xy)-.625,p.z);
    if(dot(bound,bound)>.235)return 0.;
    vec2 q=tube(p);
    float initialRadius=length(q);
    if(initialRadius>.40)return 0.;
    float t=cycle();
    vec3 w=5.1*p+vec3(.36*cos(t),.36*sin(t),0.);
    q+=.123*(vec2(grain(w),grain(w+17.))- .5);
    q+=.063*(vec2(grain(w*2.43),grain(w*2.43-9.))-.5);
    q+=.023*(vec2(grain(w*5.87+5.),grain(w*5.87-4.))-.5);
    float r=length(q);
    // Trace a rolled-up sheet backwards to its unwrapped cross section.
    vec2 s=rotate(t+5.6*exp(-26.*r*r))*q;
    vec2 axis=p.xy/max(length(p.xy),.001);
    vec3 v=vec3(axis*(.63+s.x),s.y);
    float f=billow(11.*v+3.4);
    float g=grain(42.*v);
    float fold=s.y+.083*(f-.5)+.006*(g-.5);
    float sheet=gaussianProfile(fold/.029)+.29*gaussianProfile((fold-.080)/.023);
    float body=gaussianProfile(r/.138);
    return smoothstep(-1.,-.93,p.y)*(1.-smoothstep(.33,.40,initialRadius))*(1.-smoothstep(.235,.365,r))*(1.45*body+19.*sheet*gaussianProfile(r/.20))*
           smoothstep(.30,.69,f+.23*(g-.5)) * (.4+1.1*grain(w*.72));
}
Lamp lighting(vec3 p){
    if(uLightMode==2)return distant(vec3(-1.,.15,.07),vec3(15.,17.,19.));
    if(uLightMode==3)return distant(vec3(-.52,.14,-1.),vec3(3.,4.,5.));
    return distant(vec3(-.86,.74,-.41),vec3(12.,12.8,13.5));
}
vec3 domainExtent(){return vec3(1.42,1.29,.82);}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-render
out vec4 fragColor;
float extinction(vec3 p) {
    return max(0., density(p)) * envelope(p);
}
// Low-pass optical depth for a broad light source.
float marchLight(vec3 p,Lamp lamp,int count){
    float end=min(lamp.reach,volumeSpan(p,lamp.dir).y);
    float tau=0.;
    if(end<=0.)return 1.;
    float ds=end/float(count);
    for(int i=0;i<count;i++){
        vec3 x=p+lamp.dir*((float(i)+.5)*ds);
        vec2 q=tube(x);
        tau+=10.*exp(-52.*dot(q,q))*ds;
    }
    return exp(-tau);
}
float lightTransmission(vec3 p,Lamp lamp){
    return marchLight(p,lamp,uReference!=0?32:12);
}
// ACES fit by Krzysztof Narkowicz
vec3 mapColor(vec3 x){
    return pow(clamp(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 eye=vec3(2.52,.94,3.43), target=vec3(0.,.004,0.);
    if(uCamMode==1)target=vec3(-.54,.31,0.);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    uv=rotate(.35)*uv;
    vec3 rd=normalize((uCamMode==1?8.6:3.52)*f+uv.x*right+uv.y*cross(right,f));
    vec2 span=volumeSpan(eye,rd);
    float floorT=rd.y<-.0001?(-1.-eye.y)/rd.y:1.e4;
    vec3 bg=vec3(.006,.012,.023)+vec3(.012,.018,.025)*exp(-dot(uv+.6,uv+.6));
    Lamp lamp=lighting(eye);
    if(floorT<10.){
        vec3 x=eye+floorT*rd;
        float shadow=marchLight(x,lamp,24);
        vec3 floorColor=vec3(.022,.031,.041)*(.28+.82*shadow)*(.95+.1*grain(x*26.));
        bg=mix(floorColor,bg,smoothstep(3.6,8.,floorT));
    }
    float lo=max(0.,span.x),hi=min(floorT,span.y),T=1.;
    vec3 scatter=vec3(0.);
    if(hi>lo){
        lo=max(lo,(.49-eye.z)/rd.z);
        hi=min(hi,(-.49-eye.z)/rd.z);
        if(hi<=lo)hi=lo;
        // Keep the step independent of interval rounding across adjacent rays.
        float ds=1./(uReference!=0?390.:210.);
        int count=int(ceil((hi-lo)/ds));
        vec3 key=lamp.irradiance*phaseHG(dot(rd,lamp.dir),anisotropy);
        for(int i=0;i<count;i++){
            float start=lo+float(i)*ds;
            float width=min(ds,max(0.,hi-start));
            vec3 p=eye+rd*(start+.5*width);
            float sigma=extinction(p);
            if(sigma<.00001)continue;
            float stepT=segmentTransmission(sigma,width);
            float skyT=marchLight(p,distant(vec3(.6,.83,.31),vec3(1)),uReference!=0?16:6);
            vec3 source=ambient*(.12+.68*skyT)+key*lightTransmission(p,lamp);
            scatter+=T*(1.-stepT)*albedo*source;
            T*=stepT;
            if(T<.015 && uDebug!=1)break;
        }
    }
    vec3 c=mapColor(scatter+T*bg);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(uDebug==1?vec3(T):c,1.);
}
