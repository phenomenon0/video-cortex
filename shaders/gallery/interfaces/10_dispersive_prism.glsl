#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth), s = sin(uLightAzimuth);
    vec2 h = mat2(c, s, -s, c) * vec2(-.44, .176);
    return normalize(vec3(h.x, .88, h.y));
}
struct Media {
    vec3 field;
};
float roundBox(vec3 p, vec3 halfSize, float radius) {
    vec3 q = abs(p) - halfSize + radius;
    return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.) - radius;
}
float capped(vec2 q) {
    return length(max(q, 0.)) + min(max(q.x, q.y), 0.);
}
float cylinder(vec3 p, float r, float bottom, float top) {
    return capped(vec2(length(p.xz) - r, max(bottom - p.y, p.y - top)));
}
// Cone taper is dr/dy. The slope correction bounds the radial gradient.
float shellBand(vec3 p, float radius, float slope, float bottom, float top, float rounding) {
    float side = (length(p.xz) - (radius + p.y * slope)) / sqrt(1. + slope * slope);
    return capped(vec2(side, max(bottom - p.y, p.y - top)) + rounding) - rounding;
}
// Exponential capillary-rise profile. Parameters describe an illustrative
// wetting surface, rather than a solved Young-Laplace boundary problem.
float wetSurface(float y, float level, float wallGap, float rise, float falloff) {
    return (y - level - rise * exp(-max(0., wallGap) / falloff)) /
           sqrt(1. + rise * rise / (falloff * falloff));
}
struct Vessel {
    float glass;
    float cavity;
    float wallGap;
};
Vessel cup(vec3 p, float r, float slope, float h, float wall, float base) {
    float outer = shellBand(p, r, slope, .005, h, .023);
    float cavity = shellBand(p, r - wall, slope, base, h + .30, .016);
    return Vessel(max(outer, -cavity), cavity, r - wall + slope * p.y - length(p.xz));
}
Media filled(Vessel v, vec3 p, float level, float rise) {
    return Media(vec3(v.glass, max(v.cavity, wetSurface(p.y, level, v.wallGap, rise, .055)), miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-10-dispersive-prism
// Dispersive Prism
const vec3 cameraSetup = vec3(0.67, 3.40, 1.70); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.01, 0.01, 0.01);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = true;

// Support planes in centroid coordinates. The three short flats and six
// end bevels are part of the same convex solid as the five optical faces.
const vec3 leftN=vec3(-.8660254,.5,0.), rightN=vec3(.8660254,.5,0.), baseN=vec3(0,-1,0);
const vec3 center=vec3(0,.5,0);
Media regions(vec3 p){
    p-=center;
    vec3 side=vec3(dot(p,leftN),dot(p,rightN),-p.y);
    float s=max(max(side.x,side.y),side.z);
    float end=abs(p.z);
    float tip=-min(min(side.x,side.y),side.z);
    return Media(vec3(max(max(s-.5,end-.47),max(tip-.969,(s+end-.946)*.70710678)),miss,miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-transport
// Shared by camera and light paths, after the chosen scene module.
int mediumAt(vec3 f) {
    return f.z < 0. ? 3 : (f.y < 0. ? 2 : (f.x < 0. ? 1 : 0));
}
float ior(int id, int band) {
    if (id == 1)
        return dispersive ? (band == 0 ? 1.510 : (band == 1 ? 1.522 : 1.541)) : 1.515;
    return id == 2 ? liquidIOR : (id == 3 ? inclusionIOR : 1.);
}
vec3 absorption(int id) {
    return id == 1 ? vec3(.038, .010, .015)
                   : (id == 2 ? liquidAbsorption : (id == 3 ? inclusionAbsorption : vec3(0.)));
}
float boundaryValue(vec3 p, int id) {
    return regions(p).field[id - 1];
}
vec3 boundaryNormal(vec3 p, int id) {
    vec2 e = vec2(.00024, 0.);
    vec3 g = vec3(boundaryValue(p + e.xyy, id) - boundaryValue(p - e.xyy, id),
                  boundaryValue(p + e.yxy, id) - boundaryValue(p - e.yxy, id),
                  boundaryValue(p + e.yyx, id) - boundaryValue(p - e.yyx, id));
    return g * inversesqrt(max(dot(g, g), 1.e-20));
}
float fresnelPair(float ci, float eta, out float ct) {
    if (eta == 1.) {
        ct = ci;
        return 0.;
    }
    float sin2 = eta * eta * max(0., 1. - ci * ci);
    ct = sqrt(max(0., 1. - sin2));
    if (sin2 >= 1.)
        return 1.;
    float rs = (eta * ci - ct) / max(eta * ci + ct, 1.e-8);
    float rp = (ci - eta * ct) / max(ci + eta * ct, 1.e-8);
    return .5 * (rs * rs + rp * rp);
}

uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug, uCamMode, uLightMode;
out vec4 fragColor;
float phase;
float sq(float x){return x*x;}
void plane(vec3 o,vec3 d,vec3 normal,float offset,inout vec2 range,inout vec3 front,inout vec3 back){
    float v=dot(d,normal), h=offset-dot(o,normal);
    float t=h/(abs(v)<1.e-8?1.e-8:v);
    if(abs(v)<1.e-8){if(h<0.)range.y=-1.;}
    else if(v<0.){if(t>range.x){range.x=t;front=normal;}}
    else if(t<range.y){range.y=t;back=-normal;}
}
bool crossing(vec3 o,vec3 d,int before,out float travel,out int after,out vec3 n){
    o-=center;
    vec2 bounds=vec2(-miss,miss);
    vec3 a=baseN,b=baseN;
    vec3 z=vec3(0,0,1);
    plane(o,d,z,.47,bounds,a,b);
    plane(o,d,-z,.47,bounds,a,b);
    for(int i=0;i<3;i++){
        vec3 m=i==0?leftN:(i==1?rightN:baseN);
        plane(o,d,m,.5,bounds,a,b);
        plane(o,d,-m,.969,bounds,a,b);
        plane(o,d,(m+z)*.70710678,.946*.70710678,bounds,a,b);
        plane(o,d,(m-z)*.70710678,.946*.70710678,bounds,a,b);
    }
    travel=before==0?bounds.x:bounds.y;
    after=1-before;
    n=before==0?a:b;
    return bounds.x<bounds.y && travel>0. && travel<miss;
}
// Light sheet, collimated in XY and extended parallel to the ridge.
vec3 entry, incident;
void setup(){
    phase=6.28318530718*fract(uTime/3.);
    float height=.768+.128*cos(phase-2.1);
    entry=vec3((height-1.5)*.57735027,height,0);
    float angle=radians(7.6+1.9*sin(phase-2.1));
    incident=vec3(cos(angle),sin(angle),0);
}
const int samples=15;
vec3 spectrum(float t){
    return vec3(exp(-sq((t-.151)/.159))+.20*exp(-sq((t-.98)/.10)),
                .81*exp(-sq((t-.479)/.146)),1.04*exp(-sq((t-.807)/.156)));
}
void path(float w,out vec3 inner,out vec3 exitPoint,out vec3 outgoing){
    float index=1.510+.031*w;
    inner=refract(incident,leftN,1./index);
    exitPoint=entry+inner*((.75-dot(entry,rightN))/dot(inner,rightN));
    outgoing=refract(inner,-rightN,index);
}
// Approximate the integral through the finite depth of the slit by
// convolving the projected top hat with the transverse beam profile.
float ribbon(vec3 o,vec3 d,float farT,vec3 p,vec3 axis,float width){
    float t=clamp(dot(p-o,d-axis*dot(axis,d))/max(.00001,1.-sq(dot(axis,d))),0.,farT);
    vec3 q=o+t*d-p;
    vec2 norm=vec2(-axis.y,axis.x);
    float slope=dot(d.xy,norm);
    float dz=max(.01,abs(d.z));
    float r=abs(dot(q.xy,norm)-slope*q.z*d.z/(dz*dz));
    float spread=.049*abs(slope)/dz;
    float h=max(width,spread),k=min(width,spread);
    float edge=.002+k;
    float shape=1.-smoothstep(h-edge,h+edge,r);
    float aperture=1.-smoothstep(.038,.061,abs(q.z));

    return shape*width/h*aperture+.018*exp(-sq(r/(.038+spread))-sq(q.z/.081));
}
vec3 scatterBeam(vec3 o,vec3 d,float limit,int medium){
    if(abs(d.z)<.12)return vec3(0);
    if(d.y<-.0001)limit=min(limit,max(0.,-o.y/d.y));
    float t=-o.z/d.z;
    if(t<-.5||t>limit+.5)return vec3(0);
    vec3 mid=o+d*t;
    if(medium==0 && mid.x<0.)return (1.-smoothstep(-.02,.015,mid.x-entry.x))* vec3(.86,.94,1.)*ribbon(o,d,limit,entry,incident,.009);
    vec3 sum=vec3(0);
    for(int i=0;i<samples;i++){
        float w=float(i)/float(samples-1);
        vec3 a,b,c;
        path(w,a,b,c);
        float intensity=medium==1?ribbon(o,d,limit,entry,a,.008):ribbon(o,d,limit,b,c,.006);
        sum+=spectrum(w)*intensity*(medium==1?1.:smoothstep(-.015,.019,mid.x-b.x));
    }
    return sum*(medium==1?.16:.35);
}
vec3 receiver(vec3 p){
    vec3 sum=vec3(0);
    if(p.x<.88||p.x>2.5||abs(p.z)>.45)return sum;
    for(int i=0;i<samples;i++){
        float w=float(i)/float(samples-1);
        vec3 a,b,c;
        path(w,a,b,c);
        float dist=dot((p-b).xy,vec2(-c.y,c.x));
        sum+=spectrum(w)*(1.02*exp(-sq(dist/.012))*(1.-smoothstep(.041,.058,abs(p.z)))+
                              .042*exp(-sq(dist/.039)-sq(p.z/.125)));
    }
    return sum;
}
vec3 chartSky(vec3 d){
    float x=atan(d.x,d.z+.000001);
    float shift=.18*sin(phase)+uLightAzimuth+(uLightMode==2?.69:uLightMode==3?-1.2:0.);
    float a=sin(.5*(x-shift+1.04)), b=sin(.5*(x-shift-1.93));
    vec3 sky=mix(vec3(.008,.014,.032),vec3(.24,.36,.51),smoothstep(-.19,.83,d.y));
    sky+=vec3(.64,.85,1.)*(4.*exp(-sq(a/.12))+8.*exp(-sq((a-.17)/.014)))*smoothstep(-.1,.2,d.y);
    sky+=vec3(1.,.81,.59)*(3.*exp(-sq(b/.052))+1.7*exp(-sq((b+.087)/.012)))*smoothstep(-.3,.02,d.y);
    float softbox=sin(.5*(x+.34-.28*sin(phase)));
    sky+=vec3(.50,.82,1.)*(.68*exp(-sq((softbox-.066)/.11))+1.55*exp(-sq((softbox-.045)/.012)))*exp(-sq((d.y+.21)/.39));
    sky+=vec3(.81,.95,1.)*.89*exp(-sq((d.z+.93)/.041)-sq((d.y-.115)/.047));
    return sky+vec3(.54,.7,1.)*3.*exp(-sq((d.y-.89)/.042));
}
vec3 studio(vec3 o,vec3 d){
    if(d.y>=-.0001)return chartSky(d);
    // A long strip just outside the camera field, seen in front-face reflections.
    vec3 card=vec3(0);
    if(d.z>.05 && o.z<1.34){
        vec3 hit=o+d*((1.34-o.z)/d.z);
        float s=hit.x+.37*hit.y+.50+.09*sin(phase);
        card=vec3(.61,.85,1.)*smoothstep(.04,.92,hit.y)*
             (.96*exp(-sq(s/.25))+.86*exp(-sq((s-.26)/.023)));
    }
    vec3 p=o-d*(max(o.y,0.)/d.y);
    vec2 q=p.xz;
    float gap=length(max(abs(q)-vec2(.848,.446),0.));
    vec2 light=sunDirection().xz;
    float shadow=length(max(abs(q+light*.43)-vec2(.66,.4),0.));
    float pool=exp(-.56*dot(q+vec2(.42,1.36),q+vec2(.42,1.36)));
    vec3 stone=vec3(.005,.009,.018)+vec3(.038,.083,.125)*pool*(uLightMode==3?2.4:1.);
    stone+=vec3(.043,.032,.023)*exp(-sq((q.x-1.6)*.94)-sq(q.y+.32));
    // Graduation marks on the front rule of the calibration plate.
    float tick=abs(fract(12.5*q.x+.5)-.5)*.08;
    float major=1.-smoothstep(.01,.03,abs(fract(q.x*2.5+.5)-.5));
    float ticks=(1.-smoothstep(.0006,.0027,tick))*
        (1.-smoothstep(.013+.012*major,.018+.012*major,abs(q.y-.821)));
    stone+=vec3(.045,.055,.065)*ticks*(1.-smoothstep(1.15,1.7,abs(q.x)));
    vec2 line=abs(fract(q*1.25+.5)-.5);
    stone+=vec3(.023,.031,.04)*(1.-smoothstep(.001,.005,min(line.x,line.y)))*exp(-.18*dot(q,q));
    // Fine matte grain in receiver coordinates, fading with distance.
    vec2 cell=floor(q*335.);
    uvec2 ui=uvec2(ivec2(cell));
    uint h=(ui.x*1597334677u)^(ui.y*3812015801u);
    h=(h^(h>>16u))*2246822519u;
    stone*=1.+.15*(float(h>>8u)/16777216.-.5)*exp(-.29*dot(q,q));
    stone*=(1.-.49*exp(-sq(shadow/.29)))*(1.-.68*exp(-gap*17.));
    vec2 uv=q/5.6+.5;
    if(uHasReceiver && all(greaterThan(uv,vec2(0))) && all(lessThan(uv,vec2(1))))
        stone+=texture(uReceiver,uv).rgb*vec3(.15,.18,.21);
    return card+mix(stone+receiver(p),chartSky(d),smoothstep(3.,9.,length(q)));
}

// Follow a first-generation reflected branch through the actual specimen.
// Later ordinary reflections in this secondary path use the studio environment;
// total internal reflections continue on the same path without losing energy.
uniform bool uFastReflection;
vec3 reflectedPath(vec3 o, vec3 d, int medium, int band) {
    vec3 throughput = vec3(1.), result = vec3(0.);
    for (int j = 0; j < 12; j++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0)
                result += throughput * studio(o, d);
            break;
        }
        throughput *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + n * .00003;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00003;
        }
    }
    return result;
}
vec3 cameraPath(vec3 o, vec3 d, int band, out int count) {
    int medium = 0;
    vec3 weight = vec3(1.), radiance = vec3(0.);
    count = 0;
    for (int i = 0; i < 18; i++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0 && uDebug != 2)
                radiance += weight * (studio(o, d)+scatterBeam(o,d,miss,0));
            break;
        }
        count++;
        if(uDebug != 2) radiance += weight * scatterBeam(o,d,t,medium);
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00003 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00003 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00003 * n;
        }
    }
    return radiance;
}

// ACES filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
vec3 render(vec2 pixel){
    vec3 target=uCamMode==1?vec3(.44,.72,0):vec3(.32,.64,0);
    float a=.31+.075*sin(phase+.6);
    vec3 eye=target+vec3(5.*sin(a),1.54,5.*cos(a));
    vec3 f=normalize(target-eye), right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*pixel-uResolution)/uResolution.y;
    vec3 d=normalize(uv.x*right+uv.y*cross(right,f)+(uCamMode==1?9.6:4.15)*f);
    int count,nr,nb;
    vec3 L=cameraPath(eye,d,1,count);
    if(uDebug==1)return vec3(float(count)/18.);
    L.r=cameraPath(eye,d,0,nr).r;
    L.b=cameraPath(eye,d,2,nb).b;
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722))*.71);
    L=max(L,vec3(.003));
    return pow(clamp((L*(2.51*L+.03))/(L*(2.43*L+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    setup();
    vec2 p=gl_FragCoord.xy;
    fragColor=vec4(.25*(render(p+vec2(.375,.125))+render(p-vec2(.375,.125))
                       +render(p+vec2(-.125,.375))+render(p-vec2(-.125,.375))),1.);
}
