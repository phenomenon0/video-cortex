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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-37-marble-relief
// Marble relief
uniform int uCamMode,uLightMode,uLoop;
uniform float uOpen;
float border(vec2 p){
    vec2 a=abs(p);
    return min(min(1.08-a.x,.71-a.y),(1.08+.71-.09-a.x-a.y)*.707107);
}
float stem(float x){return .153*sin(3.55*x);}
float joinH(float a,float b){
    float d=max(.017-abs(a-b),0.);
    return max(a,b)+smoothstep(0.,.007,min(a,b))*d*d/.068;
}
float leaf(vec2 p,float start,vec2 axis,float width,float bend){
    p-=vec2(start,stem(start));
    float t=dot(p,axis)/dot(axis,axis);
    if(t<=-.07||t>=1.)return 0.;
    float arch=4.*max(0.,t)*(1.-t);
    float v=(dot(p,vec2(-axis.y,axis.x))/length(axis)-bend*arch)/width;
    float w=arch*(1.16-.32*t);
    float petiole=.041*smoothstep(-.07,.013,t)*bell(v,.243)*(1.-smoothstep(.055,.32,t));
    // Shallow chisel cuts follow the curve of the blade.
    float u=t-(.09+.045*start)*abs(v)-.119*v*v+.019*v+.013*sin(15.*t+21.*start);
    float cuts=bell(u-.16,.015)+bell(u-.332,.017)+bell(u-.497,.015)+bell(u-.65,.012)+bell(u-.78,.011);
    float groove=cuts*smoothstep(.055,.24,abs(v))*.0034;

    float blade=max(w*w-v*v,0.);
    float h=.061*(sqrt(blade+.025)-.158114);
    float rib=.012*arch*bell(v,.098);
    return joinH(petiole,max(0.,h+rib-.009*abs(v)*blade-groove*smoothstep(0.,.22,blade)));
}
float relief(vec2 p){
    float b=border(p);
    float frame=.024*smoothstep(.012,.026,b)*(1.-smoothstep(.045,.065,b))
                 +.009*bell(b-.081,.006)-.004*bell(b-.097,.004);
    if(b<.112)return frame;
    float taper=1.-smoothstep(.64,.785,p.x);
    float h=(.037+.016*taper)*bell(p.y-stem(p.x),.014+.022*taper)*taper;
    h=joinH(h,leaf(p,.681,vec2(.249,-.097),.066,.01));
    h=joinH(h,leaf(p,-.85,vec2(.28,.39),.094,.043));
    h=joinH(h,leaf(p,-.82,vec2(.25,-.40),.077,-.021));
    h=joinH(h,leaf(p,-.59,vec2(.34,.5),.107,.052));
    h=joinH(h,leaf(p,-.56,vec2(.32,-.38),.095,-.047));
    h=joinH(h,leaf(p,-.31,vec2(.27,.62),.109,.038));
    h=joinH(h,leaf(p,-.29,vec2(.46,-.35),.108,-.051));
    h=joinH(h,leaf(p,-.035,vec2(.34,.55),.098,.044));
    h=joinH(h,leaf(p,.01,vec2(.40,-.41),.099,-.048));
    h=joinH(h,leaf(p,.24,vec2(.37,.37),.092,.036));
    h=joinH(h,leaf(p,.32,vec2(.30,-.57),.105,-.012));
    h=joinH(h,leaf(p,.49,vec2(.41,.19),.083,.031));
    h=joinH(h,leaf(p,.59,vec2(.28,-.46),.081,.023));
    return frame+h*smoothstep(.112,.155,b);
}
float thickness(vec2 q){
    vec2 p=q*vec2(1.08,.71);
    return .38+.235*q.x+5.*relief(p)-.052*(1.-smoothstep(.0,.013,border(p)));
}
float heightAt(vec2 p){return thickness(p/vec2(1.08,.71))*.2;}
float rock(vec2 p){
    float f=0.,a=.51;
    for(int i=0;i<7;i++){
        f+=a*(grain(vec3(p,2.4))-.5);
        p=mat2(1.72,1.22,-1.22,1.72)*p+2.48;
        a*=.52;
    }
    return f;
}
vec3 experiment(vec2 uv){
    float phase=2.*pi*fract(uTime/3.);
    vec2 p=uCamMode==1 ? uv*.395+vec2(.122,.035):uv*.955;
    float b=border(p);
    vec2 source=vec2(.685*sin(phase),.207*cos(phase));
    float dust=grain(vec3(p*419.,.6))-.5;
    vec3 wall=vec3(.021,.031,.039)*(.68+.39*p.y+.27*dust+.32*rock(3.*p));
    wall*=1.-.78*exp(min(0.,border(p+vec2(-.034,.043))*21.));
    if(b<-.003)return wall;
    vec2 e=vec2(uCamMode==1?.0011:.0021,0.);
    float h=heightAt(p);
    vec2 slope=vec2(heightAt(p+e.xy)-heightAt(p-e.xy),heightAt(p+e.yx)-heightAt(p-e.yx))/(2.*e.x);
    float cloud=rock(p*3.2);
    float fold=p.y+.53*p.x+.41*cloud+.09*rock(p*18.);
    float fault=min(abs(fold-.32),abs(fold+.45));
    float line=bell(fault,.008)+.54*bell(fault,.041)+.47*bell(fold-.245-.08*cloud,.005);
    float hair=bell(.67*p.y-p.x+rock(p*4.6)*.24-.37,.004);
    float traces=rock(p*8.5);
    float seam=bell(fold+.14+.28*traces,.003)+bell(fold-.65-.21*traces,.006);
    float mineral=(line+.36*hair+.37*seam)*(.64+1.25*rock(13.*p))+.55*traces+.15*rock(p*69.);
    vec3 n=normalize(vec3(-slope+.055*vec2(dust,grain(vec3(p*372.,3.))-.5),1.));
    vec3 l=normalize(vec3(-.84,.62,uLightMode==2?.085:.36));
    float vis=1.,ao=0.;
    for(int j=1;j<=56;j++){
        float t=.0038*float(j)+.000025*float(j*j);
        vis=min(vis,smoothstep(-.21,.24,(h+.002+t*l.z-heightAt(p+t*l.xy))/t));
        if(j==13){
            for(int k=0;k<8;k++){
                float a=float(k)*pi*.25;
                ao+=max(0.,heightAt(p+t*vec2(cos(a),sin(a)))-h);
            }
        }
    }
    vec3 light=vec3(0.);
    float total=0.;
    for(int j=0;j<64;j++){
        float r=.073*(float(j)+.5)/64.;
        float a=float(j)*2.39996323;
        vec2 q=p+r*vec2(cos(a),sin(a));
        float w=r*exp(-r/.017);
        total+=w;
        if(border(q)<0.)continue;
        vec2 d=q-source;
        float lamp=.095+2.35*exp(-4.6*dot(d,d));
        light+=w*lamp*exp(-vec3(2.35,4.15,7.5)*heightAt(q)*5.);
    }
    light*=exp(-vec3(1.5,1.32,1.16)*mineral+cloud*.76)/total;
    vec3 stone=vec3(.84,.81,.74)*exp(-vec3(1.2,1.07,.9)*mineral+cloud*.72);
    float lambert=max(dot(n,l),0.);
    float spec=pow(max(0.,dot(n,normalize(l+vec3(0,0,1)))),63.);
    vec3 front=stone*(vec3(.058,.079,.11)+vec3(.51,.52,.55)*lambert*vis)+.78*spec*vis;
    vec3 c=front*exp(-3.5*ao)*(uLightMode==3?.16:1.)+light*(uLightMode==2?.09:1.);
    return mix(wall,c*(1.+.117*dust),smoothstep(-.0012,.0012,b));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
// Filmic curve by Krzysztof Narkowicz.
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 x=max(experiment(uv),vec3(0.))*.82;
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    x=(x*(2.51*x+.03))/(x*(2.43*x+.59)+.14);
    fragColor=vec4(pow(clamp(x,0.,1.),vec3(1./2.2)),1.);
}
