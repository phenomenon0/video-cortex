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
    float outer = shellBand(p, r, slope, .0001, h, .023);
    float cavity = shellBand(p, r - wall, slope, base, h + .30, .016);
    return Vessel(max(outer, -cavity), cavity, r - wall + slope * p.y - length(p.xz));
}
Media filled(Vessel v, vec3 p, float level, float rise) {
    return Media(vec3(v.glass, max(v.cavity, wetSurface(p.y, level, v.wallGap, rise, .055)), miss));
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-06-inverted-air-bell
// Inverted Air Bell
const vec3 cameraSetup = vec3(0.77, 3.19, 2.02); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(.91, .23, .165);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
uniform int uCamMode, uLightMode;
const float tau=6.283185307;
float sq(float x){return x*x;}
float ballast(vec3 p){
    vec2 q=abs(vec2(length(p.xz-vec2(.04,0.))-.431,p.y-.594)) - vec2(.035,.046);
    return capped(q+.006)-.006;
}
Media regions(vec3 p) {
    Vessel tank = cup(p, .81, 0., 1.48, .046, .085);
    Media m = filled(tank, p, 1.14, .026);
    vec3 q = p - vec3(.04, .84, 0.);
    float dome = max(length(q) - .49, -q.y - .20);
    float inner = max(length(q) - .46, -q.y - .24);
    m.field.x = min(m.field.x, max(dome, -inner));
    m.field.y = max(m.field.y, -max(dome, -inner));
    float bellGap = sqrt(max(0., .46 * .46 - q.y * q.y)) - length(q.xz);
    m.field.z = max(inner, -wetSurface(p.y, .74, bellGap, .031, .042));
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
        end = min(end, -o.y / d.y + .002);
    float t = max(0., -b - root), previous = t;
    if(before==0 && length(o.xz)>.811){
        float a=dot(d.xz,d.xz),v=dot(o.xz,d.xz);
        float delta=v*v-a*(dot(o.xz,o.xz)-.811*.811);
        if(delta<0. || v>0.)return false;
        t=max(t,(-v-sqrt(delta))/max(.000001,a));
        previous=t;
    }
    for (int k = 0; k < 180 && t < end; k++) {
        vec3 f = regions(o + t * d).field;
        int id = mediumAt(f);
        float brass=ballast(o+t*d);
        if(brass<.0001){
            vec3 P=o+t*d;
            vec2 e=vec2(.00012,0.);
            n=normalize(vec3(ballast(P+e.xyy)-ballast(P-e.xyy),ballast(P+e.yxy)-ballast(P-e.yxy),ballast(P+e.yyx)-ballast(P-e.yyx)));
            travel=t;after=4;return true;
        }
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
        t += max(.00065, .94 * min(brass,min(dist.x, min(dist.y, dist.z))));
    }
    return false;
}
vec3 chartSky(vec3 d){
    float a=atan(d.x,d.z+1e-7)-uLightAzimuth;
    float h=smoothstep(-.34,-.07,d.y)*(1.-smoothstep(.68,.85,d.y));
    if(uLightMode==2)a+=.62;
    float key=abs(sin(.5*(a+.83)));
    float strip=abs(sin(.5*(a-1.85)));
    float back=abs(sin(.5*(a+2.82)));
    vec3 base=mix(vec3(.012,.023,.045),vec3(.28,.43,.56),smoothstep(.12,.98,d.y));
    base+=vec3(.48,.61,.69)*exp(-21.*back*back-9.*sq(d.y-.27))*(uLightMode==3?4.:1.);
    base+=h*(vec3(6.,5.2,4.3)*(1.-smoothstep(.076,.10,key))+
            vec3(3.2,5.,6.3)*(1.-smoothstep(.018,.028,strip))*(uLightMode==2?3.:1.)
            +vec3(3.)*exp(-sq((key-.126)*160.)));
    return base+vec3(2.4)*smoothstep(.91,.98,d.y);
}
float grain(vec2 p){
    uvec2 v=floatBitsToUint(floor(p)+vec2(134.5,92.5));
    uint h=v.x*123456791u+v.y*312397321u; h=(h^(h>>15))*3266489917u;
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))/4294967296.-.5;
}
vec3 metal(vec3 p,vec3 d,vec3 n){
    float lathe=grain(vec2(p.y*570.,0.));
    vec3 r=reflect(d,n);
    vec3 c=chartSky(r)+vec3(.054,.065,.074)+.32*max(0.,dot(n,sunDirection()))+.26*exp(-sq((r.x-.36)*3.));
    return c*vec3(1.,.32,.078)*(1.+.09*lathe+.09*grain(p.xy*820.))*(1.-.58*exp(-sq((abs(p.y-.594)-.030)*310.)));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 studio(vec3 o, vec3 d){
    if(d.y>=-.0001)return chartSky(d);
    vec2 p=o.xz-d.xz*o.y/d.y;
    vec3 L=sunDirection();
    float r=length(p);
    vec2 q=vec2(dot(p,normalize(L.xz)),dot(p,normalize(L.zx*vec2(-1,1))));
    float shade=length(vec2(q.x+clamp(-q.x,0.,.76),q.y));
    float S=smoothstep(.67,.95,shade);
    float pool=exp(-.48*dot(p+vec2(.84,1.),p+vec2(.84,1.)));
    vec3 c=mix(vec3(.019,.036,.056),vec3(.27,.32,.33),pool)*(.58+.42*S);
    c*=1.-.78*exp(-sq((r-.78)*15.));
    float axis=-q.x;
    float focus=smoothstep(.65,1.,axis)*(1.-smoothstep(1.26,1.74,axis));
    float fold=abs(q.y)-.65*pow(max(0.,1.5-axis),1.5);
    c+=vec3(.38,.74,.72)*focus*(.32*exp(-sq(fold*24.))+.15*exp(-sq(fold*7.))+.37*exp(-sq(12.*q.y)-sq((axis-1.43)*11.)));
    c+=vec3(.11,.24,.25)*exp(-sq((r-.68)*32.));
    c*=1.+.08*grain(p*170.)+.04*grain(p*44.);
    vec2 uv=p/5.6+.5;
    if(uHasReceiver && all(greaterThan(uv,vec2(0))) && all(lessThan(uv,vec2(1))))c+=.25*texture(uReceiver,uv).rgb;
    return mix(c,chartSky(d),smoothstep(3.,12.,r));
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
        if(next==4)return result+throughput*metal(o+t*d,d,n);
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
    for (int i = 0; i < 24; i++) {
        float t;
        int next;
        vec3 n;
        if (!crossing(o, d, medium, t, next, n)) {
            if (medium == 0 && uDebug != 2)
                radiance += weight * studio(o, d);
            break;
        }
        // Fired enamel graduations along one generator of the outer wall.
        vec3 P=o+t*d;
        if(i==0 && P.y>.22 && P.y<1.355 && length(P.xz)>.809){
            float x=.81*(atan(P.x,P.z)-1.33);
            float mark=floor(P.y*20.+.5);
            float size=mod(mark,4.)==0.?.105:(mod(mark,2.)==0.?.065:.036);
            float ink=(1.-smoothstep(.0013,.0033,abs(P.y-mark*.05)))*(1.-smoothstep(-.001,.001,max(-x,x-size)));
            radiance+=weight*ink*vec3(.65,.71,.67);
            weight*=1.-ink;
        }
        count++;
        weight *= exp(-absorption(medium) * t);
        if(next==4)return radiance+weight*metal(o+t*d,d,n);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00075 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    (uFastReflection || i>3 || F<.012) ? chartSky(r) : reflectedPath(p + .00075 * n, r, medium, band);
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
vec3 sampleBell(vec2 offset){
    float t=tau*fract(uTime/3.);
    float a=.48+.31*sin(t), el=.235+.14*cos(t);
    vec3 target=vec3(0.,uCamMode==1?.76:.654,0.);
    vec3 eye=target+4.6*vec3(sin(a)*cos(el),sin(el),cos(a)*cos(el));
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/uResolution.y;
    vec3 d=normalize(uv.x*right+uv.y*cross(right,f)+(uCamMode==1?8.8:4.04)*f);
    int count;
    vec3 L=cameraPath(eye,d,1,count);
    if(uDebug==1)L=vec3(float(count)/24.);
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    // Narkowicz ACES fit
    L*=1.28;
    return pow(clamp(L*(2.51*L+.03)/(L*(2.43*L+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    vec2 a=vec2(.375,.125),b=vec2(-.125,.375);
    fragColor=vec4(.25*(sampleBell(a)+sampleBell(-a)+sampleBell(b)+sampleBell(-b)),1.);
}
