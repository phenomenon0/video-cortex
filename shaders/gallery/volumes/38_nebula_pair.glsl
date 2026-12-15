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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-common
// Series III: orthographic sections use scene units; angular views use radians.
vec3 domainExtent() {
    return vec3(1.);
}
const float pi = 3.14159265359;
float sq(float x) {
    return x * x;
}
float bell(float x, float width) {
    return exp(-sq(x / width));
}
float sphereMask(vec2 uv, float radius) {
    return 1. - smoothstep(radius - .003, radius + .003, length(uv));
}
vec3 nightSky(vec2 uv) {
    vec2 cell = uv * 105.;
    float seed = lattice(vec3(floor(cell), 3.));
    vec2 offset = vec2(fract(seed * 51.), fract(seed * 341.)) * .6 + .2;
    float star =
        exp(-55. * dot(fract(cell) - offset, fract(cell) - offset)) * smoothstep(.945, 1., seed);
    return vec3(.002, .004, .011) + star * vec3(.9, .94, 1.);
}
vec3 daylight(vec2 uv) {
    float haze = exp(-3. * max(uv.y + .38, 0.));
    float mist = billow(vec3(2.8 * uv + vec2(.013 * uTime, 0.), 2.));
    return mix(vec3(.070, .16, .33), vec3(.48, .50, .52), haze) * (.82 + .32 * mist);
}
vec3 wavelengthMicrons() {
    return vec3(.65, .55, .45);
}
float scatteringAngle(vec2 slope) {
    return atan(length(slope));
}
vec3 interfaceTransmission(vec3 cosI, vec3 cosT, vec3 index) {
    vec3 rs = (cosI - index * cosT) / max(cosI + index * cosT, vec3(1.e-8));
    vec3 rp = (index * cosI - cosT) / max(index * cosI + cosT, vec3(1.e-8));
    return 1. - .5 * (rs * rs + rp * rp);
}
// Prism deviation distribution: uniform incident flux sampled in impact parameter.
vec3 iceRefraction(float angle, float blur) {
    vec3 index = vec3(1.307, 1.311, 1.317), sum = vec3(0.);
    for (int j = 0; j < 256; j++) {
        float incidence = asin((float(j) + .5) / 256.);
        vec3 exitSine = index * sin(pi / 3. - asin(sin(incidence) / index));
        vec3 deviation = incidence + asin(clamp(exitSine, -1., 1.)) - pi / 3.;
        vec3 weight = exp(-pow(abs((angle - deviation) / blur), vec3(2.)));
        vec3 entry = asin(sin(incidence) / index), exitAngle = pi / 3. - entry;
        vec3 cosOut = sqrt(max(vec3(0.), 1. - exitSine * exitSine));
        vec3 transmission = interfaceTransmission(vec3(cos(incidence)), cos(entry), index) *
                            interfaceTransmission(cos(exitAngle), cosOut, 1. / index);
        sum += weight * transmission * (1. - step(vec3(1.), exitSine));
    }
    return sum / (256. * blur);
}

// Equal-weight disk quadrature matching the radial second moment of a uniform disk.
vec2 diskOffset(int sampleIndex, float radius) {
    if (sampleIndex == 0)
        return vec2(0.);
    float phi = .5 * pi * float(sampleIndex - 1);
    return sqrt(5. / 8.) * radius * vec2(cos(phi), sin(phi));
}
float diskSampleAngle(vec2 slope, int sampleIndex, float radius) {
    vec3 view = normalize(vec3(slope, 1.)),
         source = normalize(vec3(diskOffset(sampleIndex, radius), 1.));
    return atan(length(cross(view, source)), dot(view, source));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-38-nebula-pair
// Nebula pair
uniform int uCamMode, uLightMode;
const vec3 hot=vec3(.33,.105,-.07), blue=vec3(-.46,-.145,.12);
const mat3 spin=mat3(.8,.6,0.,-.48,.64,.6,.36,-.48,.8);
float cloud(vec3 p){
    float a=0.,w=1.;
    for(int i=0;i<6;i++){
        a+=w*(grain(p)-.5);
        p=spin*p*2.09+4.7;
        w*=.62;
    }
    return a;
}
vec3 foldCloud(vec3 p){
    vec3 q=p*3.;
    return p+.28*(vec3(grain(q),grain(q+13.),grain(q-4.))-.5);
}
float mass(vec3 p){
    vec3 q=p-blue;
    float lane=q.y-.44*q.x+.12*sin(6.*q.x+3.*q.z);
    float core=bell(q.x,.54)*bell(lane,.29)*bell(q.z,.34);
    float veil=bell(q.x-.21,.77)*bell(lane-.025,.057)*bell(q.z-.31,.12);
    float seam=bell(q.x-.46,.54)*bell(lane+.165,.035)*bell(q.z-.47,.11);
    return (.86*core+6.*veil+4.*seam)*smoothstep(.08,.31,length(q));
}
// Resolve smaller curls inside the large cloud folds.
vec3 eddies(vec3 p){
    vec3 q=foldCloud(p);
    q+=.074*(vec3(grain(11.*p),grain(11.*p+8.),grain(11.*p+17.))-.5);
    return q+.027*(vec3(grain(32.*p+q*6.),grain(32.*p+2.),grain(32.*p-4.))-.5);
}
float dustDensity(vec3 p){
    vec3 q=eddies(p);
    return mass(q)*exp(6.4*cloud(q*vec3(6.,10.,4.)))*(1.-smoothstep(.82,1.,abs(p.z)));
}
vec3 extinction=vec3(.76,1.17,1.8);
vec3 illuminate(vec3 p,vec3 lamp){
    int n=uReference!=0?12:6;
    float c=0.;
    for(int k=0;k<n;k++){
        vec3 sampleP=mix(p,lamp,(float(k)+.5)/float(n));
        if(uReference!=0) c+=dustDensity(sampleP);
        else {
            // Low-pass the shadow column for the six-tap interactive view.
            vec3 q=foldCloud(sampleP);
            c+=mass(q)*exp(5.6*(billow(q*vec3(6.,10.,4.))-.5));
        }
    }
    return exp(-extinction*c*length(p-lamp)/float(n));
}
vec3 field(vec2 uv,float scale,float threshold,float power,float px){
    vec2 a=uv*scale;
    vec3 sum=vec3(0.);
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++){
    vec2 id=floor(a)+vec2(x,y);
    float h=lattice(vec3(id,scale));
    if(h<threshold) continue;
    vec2 d=(a-id-.17-.66*vec2(lattice(vec3(id,7.)),lattice(vec3(id,-6.))))/scale;
    float v=smoothstep(threshold,1.,h);
    float w=.00065+.0007*v*v;
    float s=w*w+.27*px*px;
    float r=dot(d,d);
    sum+=mix(vec3(.5,.73,1.),vec3(1.,.68,.42),lattice(vec3(id,8.)))*
        power*v*v*(exp(-r/s)*w*w/s+.027*exp(-r/(s*7.))*w*w/s);
    }
    return sum;
}
float beacon(vec2 d,float px){
    float r=length(d);
    vec2 b=abs(mat2(.96,.28,-.28,.96)*d);
    return 18.*bell(r,.0045+px*.4)+.6/(.03+sq(r/.021))+
        .36*bell(min(b.x,b.y),.0014+px*.45)*exp(-r*22.);
}
// Orthogonal projection onto the tilted image plane.
vec2 projectStar(vec3 p,vec2 slope,float secant){
    vec2 d=p.xy-p.z*slope;
    return d-slope*dot(slope,d)/(secant*(secant+1.));
}
vec3 experiment(vec2 uv){
    float t=2.*pi*fract(uTime/3.);
    vec2 slope=vec2(.32*sin(t),.18*cos(t));
    if(uLightMode==2) slope.x+=.47;
    if(uLightMode==3) slope.y-=.51;
    float zoom=uCamMode==1?.41:1.;
    uv=uv*zoom+(uCamMode==1?vec2(-.13,-.02):vec2(0.));
    float px=2.*zoom/uResolution.y;
    vec3 T=vec3(1.),L=vec3(0.),Tb=T,Th=T;
    int steps=uReference!=0?256:144;
    float secant=length(vec3(slope,1.));
    vec2 intercept=uv+slope*dot(slope,uv)/(secant+1.);
    float dz=2./float(steps),ds=dz*secant;
    for(int j=0;j<steps;j++){
        float z=1.-dz*(float(j)+.5);
        vec3 p=vec3(intercept+slope*z,z);
        vec3 q=eddies(p);
        float n=cloud(q*vec3(6.,10.,4.));
        float dust=mass(q)*exp(6.4*n)*(1.-smoothstep(.82,1.,abs(z)));
        vec3 k=dust*extinction;
        vec3 source=vec3(0.);
        if(dust>.0001 && uDebug!=3){
            float r=distance(p,blue);
            vec3 lit=illuminate(p,blue);
            if(uLightMode>=2){
                float mu=dot(blue-p,vec3(slope,1.))/(max(r,.001)*secant);
                lit*=12.56637*phaseHG(mu,uLightMode==3?-.48:.32);
            }
            source=dust*(vec3(.026,.09,.36)*lit/(.038+r*r)+vec3(.004,.004,.009));
        }
        {
            vec3 rel=p-hot;
            float r=length(rel*vec3(.9,1.06,1.));
            // A compressed ionized skin borders the cooler swept-up column.
            float front=r-.49-.33*(billow(p*3.4+5.)-.5)-.108*cloud(6.*p+7.);
            float clump=exp(5.9*n-1.13);
            float sheet=cloud(q*vec3(7.,11.,4.)+11.);
            float shock=bell(front+.018*sheet,.016);
            float swept=bell(front-.038,.032)*exp(6.*sheet);
            k+=extinction*.56*swept;
            float ion=(.25*bell(front,.052)+1.45*shock)*clump;
            if(uDebug!=2) source+=vec3(2.82,.179,.22)*ion+vec3(.19,.034,.094)*bell(front+.04,.12)*sqrt(clump)+vec3(1.6,.52,.23)*shock*sqrt(swept);
        }
        L+=T*segmentWeight(k,ds)*source;
        if(z+.5*dz>blue.z) Tb=T*exp(-k*ds*clamp(.5+(z-blue.z)/dz,0.,1.));
        if(z+.5*dz>hot.z) Th=T*exp(-k*ds*clamp(.5+(z-hot.z)/dz,0.,1.));
        T*=exp(-k*ds);
        if(T.r<.002 && z<hot.z) break;
    }
    if(uDebug==0){
        vec3 sky=field(uv,83.,.84,.29,px)+field(uv,33.,.86,2.5,px)+field(uv,13.,.92,12.,px);
        L+=T*(vec3(.001,.002,.005)+sky);
        L+=Tb*vec3(.64,.87,1.)*beacon(uv-projectStar(blue,slope,secant),px);
        L+=Th*vec3(1.,.85,.72)*beacon(uv-projectStar(hot,slope,secant),px);
    }
    return L;
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=max(experiment(uv),vec3(0.));
    if(uLightMode==1)L=vec3(dot(L,vec3(.28,.53,.19))*.72);
    fragColor=vec4(pow(L/(1.+L),vec3(1./2.2)),1.);
}
