#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
uniform int uLightMode, uCamMode;
float phase(){return 6.28318530718*fract(uTime/3.);}
vec2 axis(float a){return vec2(cos(a),sin(a));}
const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth), s = sin(uLightAzimuth);
    vec2 h = mat2(c, s, -s, c) * vec2(-.48, -.25);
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-02-oil-over-water
// Oil Over Water
const vec3 cameraSetup = vec3(0.90, 3.47, 2.29); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.468;
const vec3 liquidAbsorption = vec3(0.015, 0.004, 0.002);
const vec3 inclusionAbsorption = vec3(.043, 1.06, 4.1);
const bool dispersive = false;
Media regions(vec3 p) {
    Vessel v = cup(p, .62, 0., 1.84, .036, .118);
    float r=length(p.xz);
    float heel = length(vec2(r-.582,p.y-.035))-.035;
    v.glass=min(v.glass,heel);
    // Antisymmetric slosh, with radial falloff to flatten the slope near glass.
    vec2 q=p.xz/.584;
    float a=phase()+.61, rr=min(dot(q,q),1.);
    vec2 mode=q*(1.54-.64*rr+.10*rr*rr);
    float h=.865+.102*dot(mode,axis(a+.9))+.014*(q.x*q.x-q.y*q.y)*sin(2.*a);
    float top=1.395+.036*dot(mode,axis(4.*a))-.01*dot(mode,axis(a+.9));
    // Weak secondary cross-waves have zero area integral on a disk.
    h+=.009*sin(7.*q.x+2.*q.y)*cos(4.*q.y)*sin(3.*a+.5);
    top+=.004*sin(5.*q.y-3.*q.x)*cos(6.*a);
    float lower=.70*wetSurface(p.y,h,v.wallGap,.026,.048);
    float upper=.85*wetSurface(p.y,top,v.wallGap,.023,.034);
    Media m=Media(vec3(v.glass,max(v.cavity,lower),max(v.cavity,max(-lower,upper))));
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
        end = min(end, -o.y / d.y);
    float t=max(0.,-b-root);
    float A=dot(d.xz,d.xz), B=dot(o.xz,d.xz);
    float disc=B*B-A*(dot(o.xz,o.xz)-.622*.622);
    if(disc<0.)return false;
    if(A>.000001){
        t=max(t,(-B-sqrt(disc))/A);
        end=min(end,(-B+sqrt(disc))/A);
    }
    float previous=t;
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
            // Subtle drawn-glass waviness on the external wall.
            vec3 hit=o+travel*d;
            if(length(hit.xz)>.6199 && abs(n.y)<.01){
                float az=atan(hit.x,hit.z);
                float slope=.0024*sin(37.*az+3.*hit.y)+.0015*sin(71.*az-5.*hit.y);
                n=normalize(n+vec3(n.z,0.,-n.x)*slope);
            }
            if (dot(n, d) > 0.)
                n = -n;
            return true;
        }
        previous = t;
        vec3 dist = abs(f);
        t += max(.00014, .95 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}
float bell(float x){return exp(-x*x);}
float panel(float x,float w,float b){return 1.-smoothstep(w-b,w+b,abs(x));}
vec3 chartSky(vec3 d) {
    float a=atan(d.x,d.z+1.e-8)-uLightAzimuth;
    a=mod(a+3.14159265,6.28318531)-3.14159265;
    float key=panel(a+1.38,.094,.045)+.6*panel(a+1.19,.022,.013);
    float edge=panel(a-1.69,.064,.022);
    float height=panel(d.y-.14,.62,.10)*(.12+.88*bell((d.y-.26)*2.8));
    if(uLightMode==2)edge*=4.;
    vec3 base=vec3(.034,.042,.053)+vec3(.22,.32,.44)*smoothstep(.2,1.,d.y);
    base+=height*(key*vec3(6.,6.5,7.5)+edge*vec3(8.,9.,10.));
    base+=vec3(2.8,2.45,2.)*smoothstep(.76,.92,d.y);
    return base;
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
vec3 studio(vec3 o, vec3 d) {
    // Seamless diffusing sweep, measured in world space so rays leaving
    // different points on the wall see different parts of the light field.
    float z=max(.001,-d.z);
    vec3 wall=o+d*((o.z+3.)/z);
    float halo=bell((wall.x+.38)*.53)*bell((wall.y-1.)*.61);
    vec3 bg=mix(vec3(.015,.033,.059),vec3(.21,.39,.58),halo*halo);
    bg+=vec3(1.35,1.27,1.13)*bell((wall.x-1.58)*.98)*bell((wall.y-.52)*1.23);
    bg+=vec3(.43,.57,.72)*bell((wall.x+1.97)*1.45)*bell((wall.y-.38)*.87);
    if(uLightMode==3)bg*=2.;
    if(uLightMode==2)bg*=.46;
    bg+=vec3(.45,.48,.5)*bell((wall.y+.92)*1.5)*bell(wall.x*.63);
    vec3 sky=mix(chartSky(d),bg,smoothstep(.43,.76,-d.z));
    if(d.y>=-.00001)return sky;
    vec3 p=o-d*(o.y/d.y);
    vec2 light=normalize(sunDirection().xz);
    float x=-dot(p.xz,light), y=dot(p.xz,vec2(-light.y,light.x));
    float r=length(p.xz);
    float shadow=panel(y,.59,.055+.14*abs(x))*smoothstep(-.46,.14,x)*(1.-smoothstep(.96,1.56,x));
    // Two folds of a cylindrical caustic, broadened by source extent.
    float spread=.029+.034*abs(x-.87);
    float fold=.36*pow(max(.98-x,0.),1.5);
    float focus=(.62*bell((y-fold)/spread)+.85*bell((y+fold)/spread))*bell((x-.85)*3.4);
    focus+=.32*bell(y/(.08+.26*abs(x-.92)))*bell((x-.94)*2.1);
    vec3 illum=vec3(1.-.74*shadow)+vec3(14.,6.34,1.42)*focus;
    float arc=abs(length(vec2((x-.25)*.63,y))-.49);
    float band=length(vec2((x-.33)*.69,y+.045))-.463;
    illum+=vec3(2.65,1.72,.63)*bell(band/.013)*bell((x-.76)*4.1);
    illum+=vec3(.67,1.07,1.22)*bell((r-.62)/.029)*bell((x-.35)*3.1);
    illum+=vec3(1.1,1.06,.93)*bell(arc/.024)*bell((x-.58)*2.6);
    illum*=.31+.69*smoothstep(.56,.74,r);
    // Matte, finely ground receiver.
    vec2 grain=floor(p.xz*255.);
    uvec2 bits=uvec2(ivec2(grain));
    uint seed=bits.x*1597334677u+bits.y*3812015801u;
    seed=(seed^(seed>>16u))*2246822519u;
    float tooth=.946+.108*float(seed&65535u)/65535.;
    illum*=mix(tooth,1.,smoothstep(1.3,2.1,r));
    vec3 stone=vec3(.11,.19,.27)*(.14+1.28*bell((p.x+.5)*.81)*bell((p.z+1.36)*.93));
    vec2 uv = p.xz / 5.6 + .5;
    if (uHasReceiver && all(greaterThan(uv, vec2(0))) && all(lessThan(uv, vec2(1))))
        illum += vec3(1.22, 1.10, .91) * texture(uReceiver, uv).rgb;
    // A frosted light well under the foot provides transmitted fill.
    vec3 well=vec3(.63,.48,.24)*(.13+1.6*bell((p.x+.27)*3.1)*bell((p.z+.27)*3.));
    well+=vec3(.14,.22,.29)*bell((p.x-.38)*6.);
    stone=stone*illum+well*(1.-smoothstep(.43,.58,r));
    return mix(stone,sky,smoothstep(1.65,3.1,r));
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
            o = p + n * .00026;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00026;
        }
    }
    return result;
}
// Small gas caps pinned to the wet inner wall. Approximate the reflected
// strips and dark critical-angle rim locally on the glass-to-water hit.
vec3 caps(vec3 p,vec3 L,float scale){
    vec2 st=vec2(.584*atan(p.x,p.z),p.y)*scale;
    vec2 cell=floor(st);
    uvec2 h=uvec2(ivec2(cell));
    h=(h*1664525u+h.yx*1013904223u)^((h.yx+739u)*2246822519u);
    h=(h^(h>>16u))*3266489917u;
    vec2 offset=vec2(h&65535u)/65535.;
    float size=float(h.x>>16u)/65535.;
    float occupied=float(h.y>>16u)/65535.;
    float coverage=.09+.22*smoothstep(.36,.76,p.y)+.07*cos(p.x*24.+p.y*12.);
    if(occupied>coverage)return L;
    float radius=.054+.19*size*size*size;
    vec2 q=(fract(st)-.5-.51*(offset-.5))/radius;
    float r=length(q);
    float w=clamp(scale*2.35/uResolution.y/radius,.06,1.);
    float mask=(1.-smoothstep(1.-w,1.+w,r))*smoothstep(.157,.198,p.y)*(1.-smoothstep(.692,.744,p.y));
    vec3 lens=L*(.22+.51*bell(2.*r))+.005;
    lens+=vec3(1.,1.12,1.3)*(1.6*bell(length(q-vec2(-.34,.43))/.31)+.57*bell((r-.76)/.15)*max(0.,-q.y));
    return mix(L,lens,mask);
}
vec3 cameraPath(vec3 o, vec3 d, int band, out int count) {
    int medium = 0;
    vec3 weight = vec3(1.), radiance = vec3(0.);
    vec3 wet=vec3(0.);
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
        if(count==2 && medium==1 && next==2 && abs(n.y)<.1)wet=o+t*d;
        weight *= exp(-absorption(medium) * t);
        float ct, eta = ior(medium, band) / ior(next, band);
        float F = fresnelPair(clamp(-dot(d, n), 0., 1.), eta, ct);
        vec3 p = o + t * d;
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00026 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00026 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00026 * n;
        }
    }
    if(wet.y>.16 && wet.y<.748){
        radiance=caps(wet,radiance,16.);
        radiance=caps(wet,radiance,38.);
    }
    return radiance;
}
vec3 sampleGlass(vec2 pos) {
    vec3 eye = vec3(0.,cameraSetup.z,4.15), f = normalize(vec3(0., cameraSetup.x+(uCamMode==1?.095:0.), 0.) - eye);
    vec3 right = normalize(cross(f, vec3(0, 1, 0)));
    vec2 uv = (2. * pos - uResolution) / uResolution.y;
    vec3 d = normalize(uv.x * right + uv.y * cross(right, f) + cameraSetup.y * (uCamMode==1?2.12:1.) * f);
    int count;
    vec3 L = cameraPath(eye, d, 1, count);
    if (dispersive) {
        int nr, nb;
        L.r = cameraPath(eye, d, 0, nr).r;
        L.b = cameraPath(eye, d, 2, nb).b;
    }
    if (uDebug == 1) {
        return vec3(float(count)/18.);
    }
    // ACES fit, Krzysztof Narkowicz.
    L=max(L,vec3(.003));
    return pow(clamp(L*(2.51*L+.03)/(L*(2.43*L+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=(i<2?vec2(-.375,.125):vec2(.125,.375))*(i%2==0?1.:-1.);
        c+=.25*sampleGlass(gl_FragCoord.xy+offset);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
