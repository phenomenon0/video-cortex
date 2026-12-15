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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-lib-22-two-deck-lidar
// Two deck lidar
uniform int uCamMode, uLightMode;
float angle(){return 2.*pi*fract(uTime/3.);}
float upper(){return 2.81+.15*sin(angle());}
float backscatter(float z){
    return .85*bell(z-1.2,.14)+.7*bell(z-upper(),.23);
}
// Integrated Gaussian using Abramowitz & Stegun 7.1.26
float integral(float x){
    float t=1./(1.+.3275911*abs(x));
    float e=t*(.254829592+t*(-.284496736+t*(1.421413741+t*(-1.453152027+t*1.061405429))));
    return .886226925*(1.+sign(x)*(1.-e*exp(-x*x)));
}
float tau(float z){
    return .119*integral((z-1.2)/.14)+.161*integral((z-upper())/.23);
}
float returned(float z){
    return backscatter(z)*exp(-2.*tau(z))/max(.25,z*z);
}
float trace(float z){
    float s=0.,w=0.;
    for(int i=-3;i<=3;i++){
        float r=.033*float(i),a=bell(r,.065);
        s+=a*returned(max(0.,z+r)); w+=a;
    }
    return sqrt(s/w);
}
float field(vec3 p,bool high){
    vec3 q=p*vec3(high?1.52:2.23,3.1,1.65);
    q.y-=(high?upper():1.2)*3.1;
    q.x+=.25*cos(angle())+(high?5.62:0.);
    q.z+=.11*sin(angle());
    float warp=grain(q*2.54+9.)-.5;
    q+=vec3(.33,.25,-.41)*warp;
    float n=billow(q+vec3(.21,4.37,1.19));
    float b=grain(q*8.2+3.3*n)+.54*grain(q*18.3+warp)+.26*grain(q*35.3);
    float h=p.y-(high?upper():1.2);
    float profile=max(h/(high?.39:.27),-h/(high?.24:.135));
    float edge=max(profile,abs(p.z)*1.17)+.23*min(max(profile,0.),abs(p.z));
    float moisture=.67-edge*.7+2.28*(n-.5)+.24*(b-.9);
    return smoothstep(.115,.28,moisture)*(1.-smoothstep(1.16,1.63,profile));
}
vec3 sky(float x,float z,float gate){
    float h=z/4.;
    vec3 c=mix(vec3(1.5,.45,.128),vec3(.021,.062,.14),smoothstep(.0,.47,h));
    c=mix(c,vec3(.005,.013,.048),smoothstep(.27,1.,h));
    c*=.74+.52*smoothstep(-3.,0.,x);
    if(z<.85){
        for(int j=0;j<4;j++){
            float i=float(j);
            vec3 q=vec3(x*1.4,i*18.,2.);
            float r=.6-.115*i+.58*(billow(q)-.5)+.074*(billow(12.*q)-.5)+.024*(grain(99.*q)-.5);
            c=mix(c,mix(vec3(.29,.135,.124),vec3(.005,.012,.023),sqrt(i/3.))*(.68+.75*max(.6-.115*i-z,0.)+.54*billow(q*4.+vec3(z*4.,z*11.,0.))+.28*bell(z-.25+.085*i,.12)),1.-smoothstep(r-.004,r+.004,z));
        }
    }
    bool high=z>1.93;
    float y=z-(high?upper():1.2);
    float T=1.; vec3 sum=vec3(0.);
    if(abs(y)<(high?.82:.59)){
        vec3 L=uLightMode==2?vec3(-.96,.11,.14):uLightMode==3?vec3(.32,.38,.83):vec3(.88,.37,.31);
        for(int j=0;j<64;j++){
            vec3 p=vec3(x,z,(float(j)+.5)* .03125-1.);
            float d=field(p,high)*smoothstep(.0,.32,1.-abs(p.z));
            if(d>.001){
                float sh=1.21*field(p+L*.075,high)+1.7*field(p+L*.18,high)+2.1*field(p+L*.36,high);
                vec3 light=mix(vec3(.011,.019,.046),vec3(.108,.166,.29),smoothstep(-.3,.35,y));
                light+=vec3(2.15,1.07,.49)*exp(-sh)*(high?.85:1.2);
                float a=1.-exp(-.26*d);
                sum+=T*a*light;T*=1.-a;
                if(T<.02)break;
            }
        }
    }
    c=c*T+sum;
    float beam=x+1.23;
    float f=bell(z-gate,.105);
    float strength=(.27+backscatter(z)*1.85)*exp(-tau(z));
    c+=vec3(.11,1.,.65)*strength*((1.6+15.*f)*bell(beam,.006)+(.29+4.*f)*bell(beam,.021)+(.036+.6*f)*bell(beam,.084)*(.6+.8*billow(vec3(18.*beam,z*17.,3.))));
    return c;
}
float grid(float v,float period,float w){float a=max(w,2.6/uResolution.y);return (w/a)*bell(mod(v+.5*period,period)-.5*period,a);}
vec3 scope(float x,float z,float gate){
    float dx=x-.19;
    vec3 c=vec3(.003,.010,.019);
    vec3 phosphor=vec3(.105,1.,.68);
    float a=2.78*trace(z);
    float dy=z-gate;
    float slope=2.78*(trace(z+.003)-trace(z-.003))/.006;
    float d=abs(dx-a)/sqrt(1.+slope*slope);
    if(dx>.13 && abs(z-1.17)<.085){
        vec2 q=vec2(dx,z),v=vec2(2.78*trace(z-.03),z-.03);
        d=2.;
        for(int j=1;j<=10;j++){
            float t=z-.03+.006*float(j);
            vec2 w=vec2(2.78*trace(t),t),e=w-v;
            d=min(d,length(q-v-e*clamp(dot(q-v,e)/dot(e,e),0.,1.)));
            v=w;
        }
    }
    c+=vec3(.09,.21,.24)*(.14*grid(z,.5,.003)+.09*grid(dx,.278,.003)+.27*grid(z,.1,.003)*(1.-smoothstep(.02,.065,abs(dx))));
    float after=(1.-smoothstep(3.87,4.19,gate))*exp(-max(-dy,0.)*4.)*(1.-smoothstep(-.04,.06,dy));
    c+=phosphor*(.044+.085*after)*step(0.,dx)*step(dx,a);
    c+=phosphor*((1.+after+2.*bell(dy,.069))*bell(d,.006)+.14*bell(d,.022));
    c+=phosphor*(.34*bell(dy,.004)+.041*bell(dy,.079));
    c+=vec3(1.,.91,.52)*3.*bell(length(vec2(dx-2.78*trace(gate),dy)),.021);
    // Round trip time, c=1. Stroke masks run from top to bottom.
    int digit=int(floor(z*2.+.5));
    vec2 p=vec2(x-.078,z-.5*float(digit));
    if(digit>0 && digit<8 && abs(p.x)<.04 && abs(p.y)<.06){
        int mask=digit==1?36:digit==2?93:digit==3?109:digit==4?46:digit==5?107:digit==6?123:37;
        float dist=.1;
        for(int j=0;j<7;j++){
            if((mask & (1<<j))==0) continue;
            bool bar=j%3==0;
            vec2 mid=bar?vec2(0.,.033-.011*float(j)):vec2(j%3==1?-.017:.017,j<3?.0165:-.0165);
            dist=min(dist,length(max(abs(p-mid)-(bar?vec2(.015,0.):vec2(0.,.015)),0.)));
        }
        c+=vec3(.22,.39,.41)*bell(dist,.0045);
    }
    return c;
}
vec3 experiment(vec2 uv){
    // Slow the replay around the narrow near return.
    float t=fract(uTime/3.)-.4;
    float gate=1.17+4.6*t-.465*sin(2.*pi*t);
    float z=(uv.y+1.)*2.;
    if(uCamMode==1)return sky(uv.x*.83-1.23,1.2+uv.y*.83,gate);
    return uv.x<0.?sky(uv.x*2.666667*uResolution.y/uResolution.x,z,gate):scope(uv.x*2.666667*uResolution.y/uResolution.x,z,gate);
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-volumes-examples-experiment-render
out vec4 fragColor;
void main(){
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=max(experiment(uv),vec3(0.));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(L/(1.+L),vec3(1./2.2)),1.);
}
