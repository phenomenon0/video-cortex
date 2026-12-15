#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-00-common
// Regions are negative inside. Priority is inclusion, liquid, glass, air.
// All lengths use the same scene units. Y=0 is the receiver plane.
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen; // No cutaway state in this study.
float sq(float x){return x*x;}
float phase(){return 6.28318530718*fract(uTime/3.);}

const float miss = 100.;
const float hitEps = .00022;
uniform float uLightAzimuth; // radians, shared by receiver and camera passes
vec3 sunDirection() {
    float c = cos(uLightAzimuth), s = sin(uLightAzimuth);
    vec2 h = mat2(c, s, -s, c) * (uLightMode==2?vec2(-1.2,-.31):uLightMode==3?vec2(-.18,-.94):vec2(-.44,.176));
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

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-lib-08-ripple-dish
// Ripple Dish
const vec3 cameraSetup = vec3(0.37, 3.62, 2.96); // target height, focal length, eye height
const float liquidIOR = 1.333, inclusionIOR = 1.0;
const vec3 liquidAbsorption = vec3(0.045, 0.013, 0.006);
const vec3 inclusionAbsorption = vec3(0.);
const bool dispersive = false;
// Smooth finite drivers and two dispersive sidebands in a damped tank.
float ripple(vec2 x) {
    float a=sqrt(dot(x-vec2(-.25,.12),x-vec2(-.25,.12))+.0025);
    float b=sqrt(dot(x-vec2(.36,-.19),x-vec2(.36,-.19))+.0018);
    float t=phase();
    float first=.022*exp(-1.75*a)*(cos(21.*a-3.*t)+.25*cos(30.*a-4.*t+.6));
    float second=.012*exp(-1.9*b)*(cos(29.*b-4.*t+1.7)+.22*cos(38.*b-5.*t+2.));
    return (first+second)*smoothstep(0.,.16,.907-length(x));
}
Media regions(vec3 p) {
    float r=length(p.xz);
    Vessel v=cup(p,.90,.14,.60,.048,.085);
    // Rolled lip with parallel sloping sides and a flat ground base.
    float outside=shellBand(p,.90,.14,0.,.60,.023);
    v.glass=max(outside,-v.cavity);
    if(p.y>.54)
        v.glass=capped(vec2(abs(r-.876-.14*p.y)*.99034-.003768,p.y-.58))-.020;
    float w=abs(p.y-.39)<.115?ripple(p.xz):0.;
    Media m=filled(v,p,.39+w,.026);
    m.field.y*=.69;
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
        end = min(end, -o.y / d.y+.002);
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
        t += max(.00032, .82 * min(dist.x, min(dist.y, dist.z)));
    }
    return false;
}
float strip(vec3 d,vec3 axis,vec2 size,float blur){
    vec3 w=normalize(axis),u=normalize(cross(w,vec3(0,1,0)));
    vec2 p=abs(vec2(dot(d,u),dot(d,cross(u,w))))/max(.001,dot(d,w))-size;
    return (1.-smoothstep(-blur,blur,max(p.x,p.y)))*smoothstep(.02,.12,dot(d,w));
}
vec3 chartSky(vec3 d) {
    vec3 base=mix(vec3(.008,.014,.026),vec3(.16,.28,.43),smoothstep(.05,1.,d.y));
    float a=uLightAzimuth+(uLightMode==2?.69:uLightMode==3?-1.3:0.);
    d.xz=mat2(cos(a),-sin(a),sin(a),cos(a))*d.xz;
    base+=vec3(6.,7.,8.)*strip(d,vec3(-.91,.67,-.58),vec2(.147,.51),.07);
    base+=vec3(4.,6.,8.)*strip(d,vec3(-.52,.35,-1.),vec2(.67,.048),.026);
    base+=vec3(8.,5.6,3.)*strip(d,vec3(.48,.52,-1.),vec2(.08,.83),.055);
    base+=vec3(3.,4.,5.)*strip(d,vec3(.92,.3,.02),vec2(.12,.8),.06);
    base+=vec3(3.,3.,3.)*strip(d,vec3(-.94,.21,.52),vec2(.064,.64),.04);
    base+=vec3(3.2,3.5,3.7)*strip(d,vec3(.05,.94,.17),vec2(.81,.075),.042);
    return .78*base;
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-interfaces-examples-render
uniform vec2 uResolution;
uniform sampler2D uReceiver;
uniform bool uHasReceiver;
uniform int uDebug;
out vec4 fragColor;
// Estimate convergence of a refracted pencil on the receiver from
// the curvature tensor, evaluated near the incident ray footprint.
vec2 slopeAt(vec2 p){
    vec2 h=vec2(.006,0.);
    return vec2(ripple(p+h)-ripple(p-h),ripple(p+h.yx)-ripple(p-h.yx))/.012;
}
float focus(vec2 p){
    vec2 q=p-.076*slopeAt(p);
    vec2 h=vec2(.018,0.);
    vec2 a=(slopeAt(q+h)-slopeAt(q-h))*(.091/.036);
    vec2 b=(slopeAt(q+h.yx)-slopeAt(q-h.yx))*(.091/.036);
    float det=(1.+a.x)*(1.+b.y)-a.y*b.x;
    return 1.15/sqrt(.010+det*det);
}
// David Hoskins, Hash without Sine, adapted. See THIRD_PARTY_NOTICES.md.
float grain(vec2 p){
    vec3 h=fract(p.xyx*vec3(.1031,.1030,.0973));
    h+=dot(h,h.yzx+33.33);
    return fract((h.x+h.y)*h.z);
}
float stone(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(grain(i),grain(i+vec2(1,0)),f.x),mix(grain(i+vec2(0,1)),grain(i+1.),f.x),f.y);
}
vec3 studio(vec3 o,vec3 d){
    if(d.y>=-.0001)return chartSky(d);
    vec2 p=o.xz-d.xz*(o.y/d.y);
    float r=length(p);
    vec2 light=sunDirection().xz/sunDirection().y;
    vec2 entry=p+light*.27;
    float lip=length(p+.60*light)-.98;
    vec2 projected=.60*light;
    float fraction=clamp(-dot(p,projected)/dot(projected,projected),0.,1.);
    float shadow=length(p+projected*fraction)-.90-.084*fraction;
    float window=1.-smoothstep(.76,.91,length(entry));
    float contact=1.-.78*exp(-sq((r-.876)/.048));
    float direct=smoothstep(-.052,.09,shadow);
    float lens=window>.001?focus(entry)*window:0.;
    float arc=exp(-sq((lip-.037)/.028))+ .48*exp(-sq((lip+.09)/.06));
    vec3 illum=vec3(.16,.23,.28)+direct*vec3(1.16,1.07,.92);
    illum+=vec3(.75,1.,1.03)*lens+vec3(.73,1.,1.12)*arc;
    vec2 uv=p/5.6+.5;
    if(uHasReceiver && all(greaterThan(uv,vec2(0))) && all(lessThan(uv,vec2(1))))
        illum+=texture(uReceiver,uv).rgb-vec3(.75,1.,1.03)*lens;
    float pool=.21+.79*exp(-.54*dot(p+vec2(.6,.24),p+vec2(.6,.24)));
    vec2 grid=abs(fract(p*2.+.5)-.5);
    float rule=1.-smoothstep(.002,.009,min(grid.x,grid.y));
    float textureScale=.78+.22*stone(p*6.)+.14*stone(p*54.)+.13*(stone(p*265.)-.5);
    vec3 tile=vec3(.043,.078,.097)*textureScale+rule*vec3(.099,.098,.088);
    return mix(tile*illum*pool*contact,chartSky(d),smoothstep(3.,10.,r));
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
            o = p + n * .00048;
        } else {
            result += throughput * F * chartSky(reflect(d, n));
            throughput *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - n * .00048;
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
        if (F >= 1.) {
            d = reflect(d, n);
            o = p + .00048 * n;
        } else {
            vec3 r = reflect(d, n);
            if (F > 0.) {
                vec3 reflected =
                    uFastReflection ? chartSky(r) : reflectedPath(p + .00048 * n, r, medium, band);
                radiance += weight * F * reflected;
            }
            weight *= 1. - F;
            d = refract(d, n, eta);
            medium = next;
            o = p - .00048 * n;
        }
    }
    return radiance;
}
vec3 sampleScene(vec2 pixel) {
    vec3 eye = vec3(1.42, cameraSetup.z+.68, 3.49), f = normalize((uCamMode==1?vec3(-.17,.39,.08):vec3(0.,cameraSetup.x-.105,0.)) - eye);
    vec3 right = normalize(cross(f, vec3(0, 1, 0)));
    vec2 uv = (2. * pixel - uResolution) / uResolution.y;
    vec3 d = normalize(uv.x * right + uv.y * cross(right, f) + cameraSetup.y * (uCamMode==1?3.2:1.23) * f);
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
    // Krzysztof Narkowicz ACES fit, see THIRD_PARTY_NOTICES.md.
    L=max(L,vec3(.0025));
    L=pow(clamp(L*(2.51*L+.03)/(L*(2.43*L+.59)+.14),0.,1.),vec3(1./2.2));
    if(uLightMode==1)L=vec3(dot(L,vec3(.2126,.7152,.0722)));
    return L;
}

void main(){
    vec3 col=vec3(0.);
    vec2 offset=vec2(.125,.375);
    for(int i=0;i<4;i++){
        col+=sampleScene(gl_FragCoord.xy+offset);
        offset=vec2(-offset.y,offset.x);
    }
    fragColor=vec4(col*.25,1.);
}
