#version 300 es
precision highp float;
precision highp int;
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-00-common
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
// Shared constants, hashes, noise, Voronoi, and signed distance functions.
// Every lib/NN_*.glsl file depends on this one and on nothing else unless it
// says so in its header.

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// ------------------------------------------------------------------ support
float hash11(float p) { p = fract(p * .1031); p *= p + 33.33; p *= p + p; return fract(p); }
float hash12(vec2 p) { vec3 q = fract(vec3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
float hash13(vec3 q) { q = fract(q * .1031); q += dot(q, q.zyx + 31.32); return fract((q.x + q.y) * q.z); }
vec2  hash22(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
vec3  hash32(vec2 p) { vec3 q = fract(vec3(p.xyx) * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yzz) * q.zyx); }
vec3  hash33(vec3 q) { q = fract(q * vec3(.1031, .1030, .0973)); q += dot(q, q.yxz + 33.33); return fract((q.xxy + q.yxx) * q.zyx); }

float vnoise(vec2 p) {
    vec2 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(hash12(i), hash12(i + vec2(1, 0)), f.x),
               mix(hash12(i + vec2(0, 1)), hash12(i + vec2(1, 1)), f.x), f.y);
}
float vnoise(vec3 p) {
    vec3 i = floor(p), f = p - i; f = f * f * (3. - 2. * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1, 0, 0)), f.x),
                   mix(hash13(i + vec3(0, 1, 0)), hash13(i + vec3(1, 1, 0)), f.x), f.y),
               mix(mix(hash13(i + vec3(0, 0, 1)), hash13(i + vec3(1, 0, 1)), f.x),
                   mix(hash13(i + vec3(0, 1, 1)), hash13(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}
float fbm(vec2 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = mat2(1.6, 1.2, -1.2, 1.6) * p; a *= .5; } return s; }
float fbm(vec3 p) { float a = .5, s = 0.; for (int i = 0; i < 5; i++) { s += a * vnoise(p); p = p * 2.02 + vec3(3.1, 1.7, 5.3); a *= .5; } return s; }

mat2  rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }
float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.) / k; return min(a, b) - h * h * k * .25; }
float smax(float a, float b, float k) { return -smin(-a, -b, k); }
// Box and capped cylinder formulas by Inigo Quilez (MIT). See THIRD_PARTY_NOTICES.md.
float sdBox(vec3 p, vec3 b) { vec3 q = abs(p) - b; return length(max(q, 0.)) + min(max(q.x, max(q.y, q.z)), 0.); }
float sdCylinder(vec3 p, float r, float h) { vec2 d = vec2(length(p.xz) - r, abs(p.y) - h); return min(max(d.x, d.y), 0.) + length(max(d, 0.)); }

// 2D Voronoi with exact border distance. Returns (distance to cell border, F1, cell id).
vec3 voronoi2(vec2 x, float jitter) {
    vec2 n = floor(x), f = x - n, mg = vec2(0), mr = vec2(0);
    float md = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec2 g = vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0) continue;
        vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
        vec2 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec2 c0 = mg + .5 - f;
    for (int j = -2; j <= 2; j++) {
        float dy = max(abs(c0.y + float(j)) - hj, 0.), dy2 = dy * dy;
        if (dy2 >= t2) continue;
        for (int i = -2; i <= 2; i++) {
            if (abs(i) <= 1 && abs(j) <= 1) continue;
            float dx = max(abs(c0.x + float(i)) - hj, 0.);
            if (dx * dx + dy2 >= t2) continue;
            vec2 g = mg + vec2(i, j), r = g + .5 + jitter * (hash22(n + g) - .5) - f;
            vec2 dr = r - mr;
            float dr2 = dot(dr, dr);
            if (dr2 > 1e-5) {
                float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
            }
        }
    }
    return vec3(me, rmr, hash12(n + mg));
}

// 3D Voronoi with exact border distance. Returns (distance to cell wall, F1, cell id).
vec3 voronoi3(vec3 x, float jitter) {
    vec3 n = floor(x), f = x - n, mg = vec3(0), mr = vec3(0);
    float md = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        vec3 g = vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        float d = dot(r, r);
        if (d < md) { md = d; mr = r; mg = g; }
    }
    float me = 8.;
    for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
        if (i == 0 && j == 0 && k == 0) continue;
        vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
        vec3 dr = r - mr;
        float dr2 = dot(dr, dr);
        if (dr2 > 1e-5) me = min(me, .5 * (dot(r, r) - md) * inversesqrt(dr2));
    }
    float rmr = sqrt(md), hj = .5 * abs(jitter), thr = rmr + 2. * me, t2 = thr * thr;
    vec3 c0 = mg + .5 - f;
    for (int k = -2; k <= 2; k++) {
        float dz = max(abs(c0.z + float(k)) - hj, 0.), dz2 = dz * dz;
        if (dz2 >= t2) continue;
        for (int j = -2; j <= 2; j++) {
            float dy = max(abs(c0.y + float(j)) - hj, 0.), dyz2 = dz2 + dy * dy;
            if (dyz2 >= t2) continue;
            for (int i = -2; i <= 2; i++) {
                if (abs(i) <= 1 && abs(j) <= 1 && abs(k) <= 1) continue;
                float dx = max(abs(c0.x + float(i)) - hj, 0.);
                if (dx * dx + dyz2 >= t2) continue;
                vec3 g = mg + vec3(i, j, k), r = g + .5 + jitter * (hash33(n + g) - .5) - f;
                vec3 dr = r - mr;
                float dr2 = dot(dr, dr);
                if (dr2 > 1e-5) {
                    float cand = .5 * (dot(r, r) - md) * inversesqrt(dr2);
                    if (cand < me) { me = cand; thr = rmr + 2. * me; t2 = thr * thr; }
                }
            }
        }
    }
    return vec3(me, rmr, hash13(n + mg));
}

// ------------------------------------------------------------------ shaping
float sat(float x) { return clamp(x, 0., 1.); }
float linstep(float a, float b, float x) { return clamp((x - a) / (b - a), 0., 1.); }
float fallstep(float lo, float hi, float x) { return 1. - smoothstep(lo, hi, x); }      // 1 below lo, 0 above hi
float bias(float x, float b) { return x / ((1. / b - 2.) * (1. - x) + 1.); }             // Schlick; b = .5 is identity
float gain(float x, float g) { return x < .5 ? .5 * bias(2. * x, g) : 1. - .5 * bias(2. - 2. * x, g); }

// ------------------------------------------------------------------ noise with analytic gradient
// Quintic value noise. Each sample returns the value followed by its spatial derivatives.
vec3 noisePlaneSample(vec4 corners, vec2 weight, vec2 slope) {
    // Corners run left-to-right in the lower row, then left-to-right in the upper row.
    vec2 rows = mix(corners.xz, corners.yw, weight.x);
    float value = mix(rows.x, rows.y, weight.y);
    vec2 rowDifferences = corners.yw - corners.xz;
    float dx = mix(rowDifferences.x, rowDifferences.y, weight.y) * slope.x;
    return vec3(value, dx, (rows.y - rows.x) * slope.y);
}

vec3 noised(vec2 p) {
    vec2 base = floor(p);
    vec2 t = p - base;
    vec2 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec2 bell = t * (1. - t);
    vec4 samples = vec4(hash12(base), hash12(base + vec2(1, 0)),
                        hash12(base + vec2(0, 1)), hash12(base + vec2(1, 1)));
    return noisePlaneSample(samples, weight, 30. * bell * bell);
}

vec4 noised(vec3 p) {
    vec3 base = floor(p);
    vec3 t = p - base;
    vec3 weight = t * t * t * (10. + t * (6. * t - 15.));
    vec3 bell = t * (1. - t);
    vec3 slope = 30. * bell * bell;
    vec4 bottom = vec4(hash13(base), hash13(base + vec3(1, 0, 0)),
                       hash13(base + vec3(0, 1, 0)), hash13(base + vec3(1, 1, 0)));
    vec4 top = vec4(hash13(base + vec3(0, 0, 1)), hash13(base + vec3(1, 0, 1)),
                    hash13(base + vec3(0, 1, 1)), hash13(base + vec3(1, 1, 1)));
    vec3 lower = noisePlaneSample(bottom, weight.xy, slope.xy);
    vec3 upper = noisePlaneSample(top, weight.xy, slope.xy);
    return vec4(mix(lower, upper, weight.z), (upper.x - lower.x) * slope.z);
}

// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-lib-27-pinch-crease
// 27 · Pinch / crease — inverse surface warp plus a signed relief profile.
// x is signed transverse distance to a stroke. width is the HALF footprint.
// draw pulls existing surface detail towards the centre, in world units;
// ridge is crest height (negative for a crease). envelope [0,1] tapers
// the stroke along its length. sharpness blends a smooth and a pointed peak.
// Sample the ORIGINAL surface at x + sourceShift, then add height. Apply the
// same shift to grain/paint for visible compression. The warp is monotone
// for the clamped draw range. Both relief profiles integrate to zero across
// the strip so material raised at the centre has matching displaced shoulders.
// h(x) defines a height field, not a distance; bound slopes before marching.
struct PinchCrease {
    float sourceShift;
    float height;
};
PinchCrease pinchCrease(float x, float width, float draw, float ridge, float envelope, float sharpness) {
    if (width <= 0. || abs(x) >= width) return PinchCrease(0., 0.);
    float u = x / width, v = abs(u);
    float e = clamp(envelope, 0., 1.);
    float a = 1. - u * u, b = 1. - v;
    float shift = clamp(draw, 0., width) * e * u * a * a * a;
    float broad = a * a * (1. - 7. * u * u);
    float pointed = b * b * (1. - 4. * v);
    return PinchCrease(shift, ridge * e * mix(broad, pointed, clamp(sharpness, 0., 1.)));
}
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-sculpt-examples-tool-studies
// Assembly and render controls are in sculpt/TOOLS.md.
// This fragment-stage example uses the common library's noise for finishes.
uniform vec2 uResolution;
uniform int uView;           // 0 hero, 1 grazing, 2 cutaway, 3 close-up
uniform float uLightAzimuth; // radians around the vertical axis
uniform float uTime;
uniform int uLightMode,uCamMode;

out vec4 fragColor;
float phase;
float sq(float a){return a*a;}
// xy: material-space coordinates; z: signed relief; w: burnishing
vec4 folds(vec2 q){
    vec4 result=vec4(q,0.,0.);
    for(int i=0;i<3;i++){
        float k=float(i-1);
        float a=3.35*q.x+.46*k+.056*sin(8.*q.x+k);
        float c=.353*k+.128*sin(a)-.065*q.x+.035*k*q.x;
        float slope=.128*(3.35+.448*cos(8.*q.x+k))*cos(a)-.065+.035*k;
        float norm=inversesqrt(1.+slope*slope);
        float x=(q.y-c)*norm;
        float width=.207-.018*k+.021*cos(4.5*q.x+2.*k);
        if(abs(x)>=width+.016)continue;
        float stroke=.5+.5*cos(phase-2.8-.52*k);
        float front=mix(-.78,1.53,stroke);
        float e=fallstep(.32,.98,abs(q.x+.115*k))*fallstep(front-.61,front,q.x);
        e*=fallstep(.70,.935,length(q/vec2(1.20,.87)));
        float h=i==1?-.094:.092+.013*k;
        h*=.94+.06*sin(11.*q.x+2.5*k);
        PinchCrease f=pinchCrease(x,width,.82*width,h,e,.29);
        // A finite tool nose softens the apex while preserving the signed area.
        float dx=.008;
        f.height=.40*f.height+.24*(pinchCrease(x-dx,width,0.,h,e,.29).height+
                                     pinchCrease(x+dx,width,0.,h,e,.29).height)
                +.06*(pinchCrease(x-2.*dx,width,0.,h,e,.29).height+
                       pinchCrease(x+2.*dx,width,0.,h,e,.29).height);
        result.xy+=vec2(-slope,1.)*norm*f.sourceShift;
        result.z+=f.height;
        result.w+=e*fallstep(.04,width,abs(x));
    }
    return result;
}
float wax(vec3 p){
    float r=length(p.xz/vec2(1.20,.87));
    float y=p.y;
    if(y>.12 && r<.94)y-=folds(p.xz).z*smoothstep(.12,.29,y);
    float d=(length(vec2(r*r,y/.50))-1.)*.42;
    d=smax(d,-.22-p.y,.048);
    if(uView==2)d=max(d,-p.z);
    return d;
}
vec3 normalAt(vec3 p){
    vec2 h=vec2(.0028,0);
    return normalize(vec3(wax(p+h.xyy)-wax(p-h.xyy),wax(p+h.yxy)-wax(p-h.yxy),wax(p+h.yyx)-wax(p-h.yyx)));
}
float shade(vec3 p,vec3 l){
    float t=.012,s=1.;
    for(int i=0;i<55;i++){
        float h=wax(p+t*l);
        s=min(s,4.2*h/t);
        if(h<.0002||t>3.)break;
        t+=clamp(.47*h,.006,.21);
    }
    return sat(s);
}
// Partial thumb impressions, different contact axes. Lines thin and break
// up as pressure falls off at the perimeter of each pad.
float printPad(vec2 q){
    float zone=fallstep(.48,1.,length(q/vec2(.47,.33)));
    if(zone<=0.)return 0.;
    float r=length((q+vec2(.04,.49))*vec2(.73,1.));
    float line=r*62.+.44*vnoise(q*10.)+.09*vnoise(q*39.);
    return zone*smoothstep(.19,.64,vnoise(q*17.))*
        smoothstep(-.62,.91,cos(TAU*line))*(.68+.32*vnoise(q*160.));
}
float skin(vec2 q){
    return printPad(rot2(.53)*(q-vec2(-.51,.27)))+
           printPad(rot2(-.37)*(q-vec2(.29,.38)))+
           printPad(rot2(-.87)*(q-vec2(.53,-.24)))+
           printPad(rot2(.19)*(q-vec2(-.22,-.32)));
}
vec3 waxLight(vec3 p,vec3 n,vec3 v,vec3 l,float px){
    vec4 f=folds(p.xz);
    bool cut=uView==2 && p.z<.0006;
    float top=cut?0.:smoothstep(.09,.31,p.y);
    vec2 q=mix(p.xz,f.xy,top);
    float film=top*f.w;
    vec3 pos=vec3(q,p.y-f.z*top);
    // Scraped sides retain fine curved streaks left by the shaping blade.
    vec3 scrapePos=vec3(pos.x*5.,(pos.z+.12*pos.x*pos.x)*7.,
                        155.*(pos.y+.045*pos.x+.028*pos.z+.026*vnoise(pos*4.)));
    vec4 scrape=noised(scrapePos);
    float track=fallstep(.16,.43,p.y)*smoothstep(.22,.74,vnoise(pos*6.));
    vec4 broad=noised(pos*12.), fine=noised(pos*117.);
    vec4 pore=noised(pos*273.);
    float view=sat(dot(n,v));
    float filterWidth=px/max(.08,view);
    vec3 bump=.029*broad.yzw+.042*fine.yzw+.069*pore.yzw*fallstep(.001,.005,filterWidth);
    if(cut)track=0.;
    bump.y+=.122*track*scrape.w;
    float ao=1.;
    for(int i=1;i<=5;i++){
        float t=.014*float(i*i);
        ao-=.143*sat(1.-wax(p+t*n)/(.82*t));
    }
    float sh=shade(p+.004*n,l);
    float imp=skin(q)*fallstep(.003,.009,filterWidth);
    float e=.0014;
    vec2 b=vec2(skin(q+vec2(e,0))-skin(q-vec2(e,0)),skin(q+vec2(0,e))-skin(q-vec2(0,e)));
    bump.xz+=.30*b*top*fallstep(.002,.009,filterWidth);
    n=normalize(n+bump*(1.-.55*film));
    vec3 tint=mix(vec3(.023,.071,.088),vec3(.086,.231,.24),.56*fbm(pos*4.)+.28*fine.x+.16*pore.x);
    tint*=1.+.24*track*(scrape.x-.5)-.16*film-.13*imp*top;
    float key=sat(dot(l,n)*.82+.18);
    vec3 diffuse=tint*(vec3(.36,.36,.35)*(.74+.5*n.y)+vec3(1.5,1.28,1.09)*key*(.12+.88*sh));
    vec3 R=reflect(-v,n);
    vec3 rim=normalize(vec3(.72,.49,-.62));
    rim.xz=rot2(uLightAzimuth)*rim.xz;
    float spec=pow(sat(dot(l,R)),10.+18.*film);
    float edge=pow(sat(dot(rim,R)),17.);
    vec3 refl=vec3(5.,4.65,4.3)*spec*sh+vec3(3.37,4.89,5.36)*edge+vec3(.09,.14,.19)*(.8+.7*R.y);
    float F=.047+.32*pow(1.-view,4.);
    vec3 soft=normalize(vec3(.45,.81,-.38));
    soft.xz=rot2(uLightAzimuth)*soft.xz;
    refl+=vec3(2.4,2.35,2.19)*pow(sat(dot(R,soft)),24.);
    return ao*ao*(diffuse+F*refl*(1.+.62*film)+tint*vec3(.12,.28,.31)*sq(sat(dot(n,rim))));
}
// Narkowicz filmic fit, see THIRD_PARTY_NOTICES.md
vec3 filmic(vec3 x){
    return pow(clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.),vec3(.45455));
}
vec3 renderWax(vec2 pixel){
    phase=TAU*fract(uTime/3.);
    vec2 uv=(2.*pixel-uResolution)/uResolution.y;
    vec3 target=vec3(0,-.033,0), eye=vec3(-1.43,3.08,2.55);
    if(uView==1)eye=vec3(1.2,.82,3.86);
    if(uView==2)eye=vec3(1.43,1.55,-3.62);
    if(uView==3||uCamMode==1){target=vec3(-.08,.41,.01);eye=target+vec3(-.73,1.31,1.01);}
    vec3 fw=normalize(target-eye),rt=normalize(cross(fw,vec3(0,1,0))),up=cross(rt,fw);
    vec3 dir=normalize(fw+.286*(rt*uv.x+up*uv.y));
    vec3 l=normalize(vec3(-.43,.69,-.83));
    if(uLightMode==2)l=normalize(vec3(-1,.21,.38));
    if(uLightMode==3)l=normalize(vec3(.08,.41,-1));
    l.xz=rot2(uLightAzimuth)*l.xz;
    float floorT=dir.y<0.?(-.22-eye.y)/dir.y:50.;
    float t=max(0.,length(eye)-1.4);
    bool hit=false;
    for(int i=0;i<370;i++){
        if(t>min(floorT,length(eye)+1.4))break;
        float h=wax(eye+t*dir);
        if(h<.00021){hit=true;break;}

        t+=h*.39;
    }
    // Rays nearly tangent to a shoulder can use up the distance budget
    // before hitting the next slope. Continue across subpixel gaps.
    for(int i=0;i<400;i++){
        if(hit||t>min(floorT,length(eye)+1.4))break;
        float h=wax(eye+t*dir);
        if(h<.00046){hit=true;break;}
        t+=.39*h;
    }
    vec3 col;
    if(hit){
        vec3 p=eye+t*dir;
        col=waxLight(p,normalAt(p),-dir,l,.572*t/uResolution.y);
    }else{
        vec3 p=eye+floorT*dir;
        float shadow=shade(p,l);
        float d=length(p.xz/vec2(1.2,.87))-.94;
        if(uView==2)d=max(d,-p.z);
        float occ=1.-.90*exp(-7.*max(0.,d));
        float grit=vnoise(p.xz*188.);
        col=vec3(.052,.056,.063)*(.4+.60*shadow)*occ*(.78+.15*grit+.27*fbm(p.xz*4.));
        col=mix(vec3(.052,.056,.063),col,fallstep(5.,14.,floorT));
    }
    col=filmic(col*1.45/(1.+.32*dot(uv,uv)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec2 offset=vec2(.19,.27);
    fragColor=vec4(.5*(renderWax(gl_FragCoord.xy-offset)+renderWax(gl_FragCoord.xy+offset)),1.);
}
