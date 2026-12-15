#version 300 es
// Hash: David Hoskins. ACES fit: Krzysztof Narkowicz. Quadratic blends: Inigo Quilez.
// See credit.md#shader-ceramics-lib-05-unglazed-terracotta-with-grog
// Unglazed terracotta with grog: 3D wheel-thrown unglazed terracotta vessel
// rim/cylinder cutaway grounded on a studio bench; matte porous iron-oxide red
// clay body with concentric potter's finger-throwing ribs, exposed angular pale
// quartz/chamotte grog grains protruding subtly from the clay matrix, fine
// kiln-blush color variation, and a clean cutaway wall; uOpen (0..1) wets the
// lower half with dark capillary water absorption.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI = 3.14159265;
const float FAR = 18.0;

// -----------------------------------------------------------------------------
// Math & NaN-safe helpers
// -----------------------------------------------------------------------------
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, s, -s, c);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float hash21(vec2 p) {
    vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float hash31(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

vec3 hash33(vec3 p) {
    p = fract(p * vec3(0.1031, 0.1030, 0.0973));
    p += dot(p, p.yxz + 33.33);
    return fract((p.xxy + p.yxx) * p.zyx);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);
    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float s = 0.54 * vnoise3(p);
    s += 0.28 * vnoise3(p * 2.07 + vec3(13.1, 7.4, 5.2));
    s += 0.18 * vnoise3(p * 4.19 + vec3(3.7, 19.3, 11.8));
    return s;
}

// -----------------------------------------------------------------------------

const float VESSEL_H=.90;
const vec2 L=vec2(.927,.375), R=vec2(-.656,.755);
float wedge(vec2 p){return min(dot(p,L),dot(p,R));}
float safeAtan(float z,float x){return atan(z,x+1e-8);}
float map(vec3 p){
    float r=length(p.xz);
    float y=clamp(p.y,0.,.9);
    vec2 u=p.xz/max(.2,r);
    float warp=.005*u.x*u.y+.003*u.y*sin(6.*y);
    float h=y+warp;
    // Broad swell, pulled-in neck, turned bead and irregular hand pressure.
    float rad=.390+.209*sin(2.94*y)+.049*y-.040*smoothstep(.61,.84,y)
              +.035*smoothstep(.816,.897,y)+.006*(u.x*u.x-u.y*u.y)+.003*u.x;
    float a=h*48.+2.3*sin(h*9.)+.4*u.x;
    float pull=.0026*sin(a)+.0013*sin(78.*h+.6*u.y)+.00056*sin(138.*h+u.x);
    float mask=smoothstep(.08,.2,y)*(1.-smoothstep(.76,.86,y));
    rad+=mask*pull;
    float wall=.061+.027*(1.-smoothstep(.06,.36,y))+.019*smoothstep(.826,.89,y);
    float top=p.y-.90+warp;
    float outside=smax(r-rad,top,.055);
    float inside=smax(rad-wall-r+mask*.002*sin(h*57.+u.y),top,.055);
    float floorY=.101+.018*r*r+.0015*sin(88.*r)*smoothstep(.01,.08,r);
    float body=smin(inside,p.y-floorY,.088);
    body=smax(body,outside,.007);
    body=smax(body,.042-p.y,.046);
    float foot=smax(abs(r-.378)-.037,abs(p.y-.034)-.034,.012);
    return smax(smin(body,foot,.015),wedge(p.xz),.005);
}
vec2 evalCapillaryWetness(vec3 p) {
    float open = sat(uOpen);
    if (open <= 0.001) return vec2(0.0, 0.0);

    // Water wicks from y = 0 up to ~58% of vessel height as uOpen goes 0 -> 1
    float baseLevel = mix(-0.03, VESSEL_H * 0.59, open);
    // Organic porous wicking front: low + medium 3D noise + slight wicking along throwing ribs
    float theta = safeAtan(p.z, p.x);
    float nLow = fbm3(vec3(p.xz * 3.8, p.y * 2.2) + vec3(4.1, 1.7, 8.3)) - 0.5;
    float nMid = vnoise3(p * 18.0 + vec3(2.3, 9.1, 5.4)) - 0.5;
    float ribWick = 0.008 * sin(p.y * 54.0 + theta);
    float localLevel = baseLevel + (0.075 * nLow + 0.022 * nMid + ribWick) * smoothstep(0.0, 0.18, open);

    float distToLine = p.y - localLevel;
    // Soft capillary transition zone (~0.042 tall)
    float wet = 1.0 - smoothstep(-0.026, 0.028, distToLine);
    // Narrow damp fringe right at the advancing wicking tide-line
    float edgeBand = exp(-sq(distToLine / 0.024)) * smoothstep(0.02, 0.15, open);
    return vec2(sat(wet), sat(edgeBand));
}

// -----------------------------------------------------------------------------

float trace(vec3 ro,vec3 rd,float farT){
    vec3 q=ro-vec3(0,.45,0);
    float b=dot(q,rd),det=b*b-dot(q,q)+.84*.84;
    if(det<0.)return -1.;
    float t=max(.001,-b-sqrt(det));
    farT=min(farT,-b+sqrt(det));
    for(int i=0;i<320;i++){
        if(t>farT)break;
        float d=map(ro+t*rd);
        if(d<.00014)return t;
        t+=.68*d;
    }
    return -1.;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00046;
    return safeNorm(k.xyy*map(p+k.xyy*e)+k.yyx*map(p+k.yyx*e)+
                    k.yxy*map(p+k.yxy*e)+k.xxx*map(p+k.xxx*e));
}
float visibility(vec3 p,vec3 l){
    float t=.014,s=1.;
    for(int i=0;i<90;i++){
        vec3 x=p+t*l;
        if(x.y>1.45||t>3.2)break;
        float d=map(x);
        if(d<.0002)return .0;
        s=min(s,3.25*d/t);
        t+=clamp(.32*d,.013,.085);
    }
    return smoothstep(0.,1.,s);
}
float orenNayar(vec3 n, vec3 v, vec3 l, float rough) {
    float ndl = max(dot(n, l), 0.0);
    if (ndl <= 0.0) return 0.0;
    float ndv = max(dot(n, v), 0.001);
    float s2 = rough * rough;
    float A = 1.0 - 0.5 * (s2 / (s2 + 0.33));
    float B = 0.45 * (s2 / (s2 + 0.09));

    float cosPhiDiff = dot(safeNorm(l - n * ndl), safeNorm(v - n * ndv));
    float sinAlpha = sqrt(max(0.0, 1.0 - min(ndl, ndv) * min(ndl, ndv)));
    float tanBeta = sqrt(max(0.0, 1.0 - max(ndl, ndv) * max(ndl, ndv))) / max(max(ndl, ndv), 0.02);
    return ndl * (A + B * max(0.0, cosPhiDiff) * sinAlpha * tanBeta);
}

float ggxSpec(vec3 n, vec3 v, vec3 l, float rough) {
    vec3 h = safeNorm(v + l);
    float ndl = max(dot(n, l), 0.0);
    float ndv = max(dot(n, v), 0.02);
    float ndh = max(dot(n, h), 0.0);
    float a2 = max(0.004, safePow(rough, 4.0));
    float denom = PI * sq(ndh * ndh * (a2 - 1.0) + 1.0);
    return min(6.0, a2 * ndl / max(denom * 4.0 * (ndl + 0.14) * (ndv + 0.14), 1e-5));
}

// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// -----------------------------------------------------------------------------

// A volumetric mix of crushed fireclay, inclusions and burnout voids.
// Restrict the rotated fragment and its transition to the parent cell.
vec3 chip(vec3 p,float f,float aa){
    vec3 v=p*f,id=floor(v),seed=hash33(id+17.5);
    vec3 q=fract(v)-.36-.28*seed;
    q.xy=rot2(seed.z*6.28)*q.xy;
    q.yz=rot2(seed.x*6.28)*q.yz;
    vec3 b=abs(q)*vec3(.86,1.4,1.08);
    float d=max(max(b.x,b.y),max(b.z,.68*(b.x+b.y+b.z)));
    float size=.102+.116*hash31(id+43.);
    float edge=clamp(aa*f*.55,.016,.055);
    float m=1.-smoothstep(size-edge,size+edge,d);
    float t=hash31(id+3.);
    return vec3(m,t,max(0.,size-d)/f);
}
float relief(vec3 p,float cut,float aa){
    float slip=vnoise3(p*vec3(12,275,12)+2.*vnoise3(p*14.));
    vec3 a=chip(p,34.,aa),b=chip(p.zxy+7.,76.,aa);
    float grit=.00103*(vnoise3(p*119.)-.5)+.00078*(vnoise3(p*294.)-.5);
    return grit*(1.+cut*.7)+.00032*slip*(1.-cut)
           +(a.y<.2?-1.:.52)*a.z+(b.y<.33?-.9:.65)*b.z;
}
vec3 key;
vec3 clay(vec3 p,vec3 view,float aa){
    vec3 n=normalAt(p);
    float cut=1.-smoothstep(.0004,.004,abs(wedge(p.xz)));
    float e=max(aa*.78,.00055);
    vec2 k=vec2(e,0);
    vec3 g=vec3(relief(p+k.xyy,cut,aa)-relief(p-k.xyy,cut,aa),
                relief(p+k.yxy,cut,aa)-relief(p-k.yxy,cut,aa),
                relief(p+k.yyx,cut,aa)-relief(p-k.yyx,cut,aa))/(2.*e);
    vec2 damp=evalCapillaryWetness(p);
    vec3 N=safeNorm(n-(g-n*dot(g,n))*(1.-.29*damp.x));
    float tint=fbm3(p*3.7)+.33*(fbm3(p*17.)-.5);
    vec3 al=mix(vec3(.281,.062,.033),vec3(.481,.148,.074),smoothstep(.2,.82,tint));
    al*=.53+.47*vnoise3(p*207.)+.47*vnoise3(p*545.);
    al=mix(al,vec3(.47,.174,.086),.34*cut);
    vec3 a=chip(p,34.,aa),b=chip(p.zxy+7.,76.,aa);
    vec3 c=a.x>b.x?a:b;
    float m=c.x;
    vec3 fleck=c.y<.33?vec3(.046,.012,.006):mix(vec3(.36,.106,.042),vec3(.82,.652,.44),smoothstep(.5,.98,c.y));
    al=mix(al,fleck,m*(.62+.38*cut));
    al*=mix(vec3(1),vec3(.39,.31,.28)+.22*m,damp.x)*(1.-.10*damp.y);
    float occ=1.;
    for(int i=1;i<=5;i++){
        float h=.023*float(i*i);
        occ*=1.-.27*sat(1.-map(p+n*h)/h);
    }
    float sky=visibility(p+n*.005,key);
    float basin=(1.-smoothstep(.36,.6,length(p.xz)))*(1.-smoothstep(.14,.88,p.y));
    vec3 ambient=mix(vec3(.125,.108,.104),vec3(.23,.25,.30),.5+.5*N.y);
    ambient=mix(ambient,vec3(.21,.122,.087),basin);
    vec3 rim=normalize(vec3(.65,.72,-.82));
    float edge=sat(dot(N,rim))*visibility(p+n*.006,rim);
    float rough=.86-.32*damp.x-.15*m;
    vec3 direct=vec3(1.52,1.37,1.25)*sky;
    vec3 light=ambient*occ*(.45+.55*smoothstep(0.,.11,p.y))+direct*orenNayar(N,view,key,rough)
               +edge*vec3(.55,.57,.64);
    return .0018+al*light+(.012+.022*damp.x)*ggxSpec(N,view,key,rough)*direct;
}
vec3 render(vec2 offset){
    vec3 ta=vec3(.0,.421,0),ro=vec3(-.044,2.05,3.08);
    float focal=4.72;
    if(uCamMode==1){
        ta=vec3(.344,.537,.382);
        ro=vec3(-.066,.835,1.88);
        focal=6.72;
    }
    vec3 f=normalize(ta-ro),right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(2.*(gl_FragCoord.xy+offset)-uResolution)/uResolution.y;
    vec3 ray=normalize(f*focal+right*uv.x+cross(right,f)*uv.y);
    float floorT=ro.y/max(.001,-ray.y);
    float t=trace(ro,ray,floorT);
    if(t>0.)return clay(ro+ray*t,-ray,2.*t/(focal*uResolution.y));
    vec3 p=ro+floorT*ray;
    float contact=smoothstep(-.015,.23,map(p+vec3(0,.02,0)));
    float sh=visibility(p+vec3(0,.002,0),key);
    float grain=.76+.30*fbm3(p*9.)+.18*vnoise3(p*190.);
    float light=.22+.86*key.y*sh;
    return vec3(.074,.085,.088)*grain*light*(.17+.83*contact)*(.4+.6*exp(-.48*dot(p,p)))
        *(1.-.4*sat(uOpen)*(1.-contact))+.004;
}
void main(){
    float phase=2.*PI*fract(uTime/3.);
    float arc=1.26*cos(phase);
    float lift=1.08+.38*sin(phase);
    if(uLightMode==2) {arc-=.8;lift=.27;}
    if(uLightMode==3)arc+=PI;
    key=normalize(vec3(sin(arc),lift,cos(arc)));
    vec3 linear=.5*(render(vec2(.24,-.18))+render(vec2(-.24,.18)));
    if(uLightMode==1)linear=vec3(dot(linear,vec3(.299,.587,.114)));
    fragColor=vec4(pow(acesFilm(linear),vec3(1./2.2)),1);
}
