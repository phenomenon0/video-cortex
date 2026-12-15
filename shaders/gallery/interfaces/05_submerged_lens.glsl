#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
uniform int uLightMode, uCamMode;
const float tau=6.283185307;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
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
    float outer = shellBand(p, r, slope, .0, h, .023);
    float cavity = shellBand(p, r - wall, slope, base, h + .30, .016);
    return Vessel(max(outer, -cavity), cavity, r - wall + slope * p.y - length(p.xz));
}
Media filled(Vessel v, vec3 p, float level, float rise) {
    return Media(vec3(v.glass, max(v.cavity, wetSurface(p.y, level, v.wallGap, rise, .055)), miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-05-submerged-lens
// Submerged Lens
const vec3 cameraSetup = vec3(0.71, 3.30, 1.66); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.64;
const vec3 liquidAbsorption = vec3(0.033, 0.022, 0.009);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
Media regions(vec3 p) {
    Vessel v = cup(p, .78, 0., 1.42, .041, .082);
    Media m = filled(v, p, 1.18, .023);
    vec3 q=p-vec3(0,.675,0);
    float curved=length(vec3(q.xy,abs(q.z)+.53))-.72;
    float edge=length(q.xy)-.395;
    // Ground seat and a narrow polished bevel around each optical face.
    float lens=max(max(curved,edge),max((curved+edge+.009)*.55,-q.y-.375));
    float foot=shellBand(p,.228,0.,.082,.123,.009);
    float stem=shellBand(p,.061,0.,.108,.305,.005);
    m.field.z=min(lens,min(foot,stem));
    return m;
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
bool crossing(vec3 o, vec3 d, int before, out float travel, out int after, out vec3 n) {
    // Every study fits in this sphere. Skip the air before it analytically.
    vec3 q = o - vec3(0., .95, 0.);
    float b = dot(q, d), h = b * b - dot(q, q) + 1.72 * 1.72;
    if (h <= 0.)
        return false;
    float root = sqrt(h), end = -b + root;
    if (d.y < -.00001)
        end = min(end, (.0 - o.y) / d.y + .001);
    float t = max(0., -b - root), previous = t;
    for (int k = 0; k < 180 && t < end; k++) {
        vec3 f = regions(o + t * d).field;
        int id = mediumAt(f);
        if (id != before) {
            float lo = previous, hi = t;
            for (int j = 0; j < 6; j++) {
                float m = .5 * (lo + hi);
                if (mediumAt(regions(o + m * d).field) == before)
                    lo = m;
                else
                    hi = m;
            }
            travel = .5 * (lo + hi);
            after = id;
            // For coincident cavity walls both fields share the same tangent.
            n = boundaryNormal(o + travel * d, max(before, after));
            if (dot(n, d) > 0.)
                n = -n;
            return true;
        }
        previous = t;
        vec3 dist = abs(f);
        t += max(.00065, .82 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 chartSky(vec3 d){
    float a=atan(d.x,d.z+1e-7)-uLightAzimuth+(uLightMode==2?-.29:0.); a=mod(a+tau*.5,tau)-tau*.5;
    float h=smoothstep(-.55,.02,d.y)*(1.-smoothstep(.6,.89,d.y));
    float key=1.-smoothstep(.079,.158,abs(a+1.03));
    float strip=1.-smoothstep(.027,.055,abs(a-1.45));
    float edge=1.-smoothstep(.05,.09,abs(a+2.14));
    vec3 c=vec3(.006,.013,.024)+vec3(.038,.077,.11)*bell((d.y-.34)/.24)+vec3(.5,.72,.9)*smoothstep(.68,1.,d.y);
    return c+h*(key*vec3(6.,5.6,4.9)*(uLightMode==3?.15:1.)+
           (strip+edge*.6)*vec3(7.,12.,16.)*(uLightMode==2?1.18:1.));
}
float ink(float x,float w){return 1.-smoothstep(w,w+.003,abs(x));}
vec3 chart(vec2 p){
    float r=length(p);
    float a=atan(p.y,p.x+1e-7)/tau;
    float spoke=abs(fract(a*60.+.5)-.5)*r*.10472;
    float major=1.-step(.1,abs(fract(a*12.+.5)-.5));
    float tick=ink(spoke,.002+.002*major)*smoothstep(.376,.38,r)*(1.-smoothstep(.415+.04*major,.419+.04*major,r));
    float ring=max(ink(r-.37,.002),ink(r-.26,.002));
    float axes=ink(min(abs(p.x),abs(p.y)),.002)*smoothstep(.07,.08,r)*(1.-smoothstep(.33,.35,r));
    vec3 c=vec3(.016,.058,.079)*(.12+1.3*exp(-.14*sq(p.x+1.6)-.25*sq(p.y-.7)));
    c=mix(c,vec3(.157,.315,.36),max(tick,max(ring,axes)));
    return mix(c,vec3(.94,.205,.029),max(ink(r-.096,.007),ink(r,.017)));
}
vec3 studio(vec3 o,vec3 d){
    float floorT=d.y<-.0001?max(0.,-o.y/d.y):1e5;
    float wallT=d.z<-.0001?(-.84-o.z)/d.z:1e5;
    if(wallT<floorT){
        vec3 p=o+d*wallT;
        return chart((p.xy-vec2(-.17,.51))*2.75)*(uLightMode==3?2.:1.)+chartSky(d)*.6;
    }
    if(floorT>100.)return chartSky(d);
    vec2 p=o.xz+d.xz*floorT;
    vec2 l=sunDirection().xz/sunDirection().y;
    float t=clamp(-dot(p,l)/dot(l,l),0.,1.42);
    float R=length(p),dist=length(p+t*l);
    float shade=smoothstep(.69,.9,dist);
    float focus=length(p+1.24*l);
    float caustic=bell((focus-.55)/.042)+.56*bell((focus-.63)/.017);
    vec2 uv=p/5.6+.5;
    vec3 energy=vec3(.32+.68*shade);
    if(uHasReceiver&&all(lessThan(abs(uv-.5),vec2(.5))))
        energy+=texture(uReceiver,uv).rgb;
    else energy+=vec3(.56,1.,1.22)*caustic*(.3+1.9*bell((p.y+.34)/.32));
    float rule=ink(min(abs(fract(p.x*2.+.5)-.5),abs(fract(p.y*2.+.5)-.5)),.009);
    vec3 slate=vec3(.042,.085,.115)+vec3(.054)*rule*exp(-.35*R*R);
    return mix(slate*energy*(.63+.37*smoothstep(.72,.87,R))*exp(-.16*R*R),chartSky(d),smoothstep(2.,6.,R));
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
            o = p + n * .00075;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00075;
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
                radiance += weight * studio(o, d);
            break;
        }
        count++;
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        // Fine ground cylindrical rim scatters some of the incident light.
        if(max(next,medium)==3 && p.y>.299){
            float rim=smoothstep(.385,.394,length(p.xy-vec2(0,.675)));
            float diffuse=.22+.7*max(dot(n,sunDirection()),0.);
            if(uDebug!=2)radiance+=weight*rim*diffuse*vec3(.32,.49,.54);
            weight*=1.-.63*rim;
        }
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00075 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00075 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00075 * n;
        }
    }
    return radiance;
}
// Filmic curve adapted from Krzysztof Narkowicz.
void main(){
    float phase=tau*fract(uTime/3.);
    float angle=.19+.093*sin(phase+.45);
    vec3 eye=vec3(3.85*sin(angle),cameraSetup.z+.095*cos(phase+.45),3.85*cos(angle));
    vec3 f=normalize(vec3(0,uCamMode==1?.685:.605,0)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/uResolution.y;
    vec3 L=vec3(0); int count=0;
    for(int i=0;i<4;i++){
    vec2 offset=vec2(.375,.125); if(i==1)offset=vec2(-.125,.375); if(i==2)offset=vec2(-.375,-.125); if(i==3)offset=vec2(.125,-.375);
    vec2 xy=uv+2.*offset/uResolution.y;
    vec3 d=normalize(xy.x*right+xy.y*cross(right,f)+(uCamMode==1?6.8:3.37)*f);

    L+=.25*cameraPath(eye,d,1,count);}
    if(uDebug==1){fragColor=vec4(vec3(float(count)/18.),1);return;}
    L=max(L,vec3(.002));
    L=clamp(L*(2.51*L+.03)/(L*(2.43*L+.59)+.14),0.,1.);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(L,vec3(1./2.2)),1);
}
