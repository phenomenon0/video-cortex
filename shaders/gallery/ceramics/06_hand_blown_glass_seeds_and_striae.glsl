#version 300 es
// Hoskins hash, Quilez distance blends and normals, Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-06-hand-blown-glass-seeds-and-striae
// Hand-blown glass seeds and striae: 3D thick hand-blown soda-lime glass
// paperweight/block with gently slumped fire-polished edges grounded on a
// studio bench; clear pale-greenish-aqua refractive glass (IOR 1.52) enclosing
// elongated stretched micro-bubbles (seeds) with internal total-internal-
// reflection silver rims, swirling refractive-index cords (striae) along the
// gather twist, and bright refracted caustics on the bench below; uOpen (0..1)
// rotates/twists the internal gather striae.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;

const float PI  = 3.14159265;
const float FAR = 18.0;
const float IOR = 1.52;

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

float safeAtan(float z, float x) {
    return (abs(x) + abs(z) > 1e-6) ? atan(z, x) : 0.0;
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

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    // Smooth curvature transition out of the hot shoulder into the face.
    vec3 h=.5*(q+sqrt(q*q+.0034));
    return length(h)-r-.00465;
}

float sdRoundBox2(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// -----------------------------------------------------------------------------
// 3D Hand-Blown Slumped Fire-Polished Glass Paperweight SDF
// -----------------------------------------------------------------------------
const vec3 GLASS_CENTER = vec3(0.0, 0.31, 0.0);

// 2D grounded footprint for fast bench shadow/caustic bounds
float glassFootprint(vec2 xz) {
    vec2 q = rot2(-0.14) * xz;
    return sdRoundBox2(q, vec2(0.59, 0.48), 0.16);
}

// Distance-only outer glass paperweight SDF (grounded on studio bench y = 0.0)
float glassSDF(vec3 p) {
    // Rotate specimen gently so studio softbox catches both top crown and side bevel
    vec3 q = p - GLASS_CENTER;
    q.xz = rot2(-0.14) * q.xz;

    // Hot-shop gravity slump: base settles ~7% wider than upper crown
    float hNorm = clamp((p.y) / 0.62, 0.0, 1.0);
    float slump = mix(1.065, 0.945, smoothstep(0.0, 1.0, hNorm));
    vec3 qs = vec3(q.x / slump, q.y, q.z / slump);

    // Gently domed fire-polished crown
    float r2 = dot(qs.xz, qs.xz);
    float crownDome = 0.067 * exp(-2.2 * r2);
    // Subtle hand-gathered molten surface undulation
    float gatherWave = 0.0085 * sin(qs.x * 4.2 + 0.4) * cos(qs.z * 4.6 - 0.3)
                     + 0.0045 * sin(qs.x * 7.5 - qs.z * 6.2 + p.y * 5.0);

    vec3 boxHalf = vec3(0.55, 0.31, 0.445);
    float dBox = sdRoundBox(qs - vec3(0.0, crownDome * 0.5 - .016, 0.0), boxHalf, 0.177);
    dBox -= .00145*sin(14.*q.x+9.*q.y)*sin(19.*q.z+7.*q.y)+.00038*cos(31.*q.y-14.*q.x+24.*q.z);
    dBox -= (crownDome * 0.5 + .018 + gatherWave);

    // Crisp ground-and-polished flat base resting on studio bench y = 0.0
    float dBot = -p.y;
    float dGlass = smax(dBox, dBot, 0.009);

    // Subtle concave ground pontil recess in the underside center (catches internal TIR)
    float pontilR = length(q.xz);
    float pontilRecess = max(pontilR - 0.24, p.y - 0.016 * (1.0 - smoothstep(0.0, 0.24, pontilR)));
    dGlass = smax(dGlass, -pontilRecess, 0.014);

    return dGlass * 0.86;
}

// Primary raymarch map(p) — distance-only outer glass body
float map(vec3 p) {
    return glassSDF(p);
}

// -----------------------------------------------------------------------------
// Gather-Twist Coordinate Space, Swirling Striae Cords & Stretched Seed Bubbles
// -----------------------------------------------------------------------------
float traceGlass(vec3 ro, vec3 rd, float maxT) {
    float t = 0.002;
    for (int i = 0; i < 140; i++) {
        float d = glassSDF(ro + rd * t);
        if (d < 0.00008) return t;
        t += max(0.00003, d * 0.85);
        if (t > maxT) break;
    }
    return -1.0;
}

vec3 calcGlassNormal(vec3 p, float eps) {
    const vec2 k = vec2(1.0, -1.0);
    return safeNorm(
        k.xyy * glassSDF(p + k.xyy * eps) +
        k.yyx * glassSDF(p + k.yyx * eps) +
        k.yxy * glassSDF(p + k.yxy * eps) +
        k.xxx * glassSDF(p + k.xxx * eps)
    );
}

float fresnelDielectric(float cosI, float eta) {
    float sin2I = max(0.0, 1.0 - cosI * cosI);
    float sin2T = eta * eta * sin2I;
    if (sin2T >= 1.0) return 1.0; // Total Internal Reflection!
    float cosT = sqrt(max(0.0, 1.0 - sin2T));
    float rs = (eta * cosI - cosT) / max(eta * cosI + cosT, 1e-5);
    float rp = (cosI - eta * cosT) / max(cosI + eta * cosT, 1e-5);
    return clamp(0.5 * (rs * rs + rp * rp), 0.0, 1.0);
}

vec3 acesFilm(vec3 x) {
    // Soft highlight rolloff + normalized ACES curve (asymptote < 0.995 -> zero hard clip)
    vec3 y = x / (1.0 + 0.035 * x);
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp(((y * (a * y + b)) / max(y * (c * y + d) + e, vec3(1e-5))) * 0.96, 0.0, 0.995);
}

// Fixed gather inclusions. xyz center, w transverse radius.
const vec4 seeds[105]=vec4[105](
vec4(0.198169,0.435775,0.251258,0.016173),
vec4(0.065414,0.253923,-0.038836,0.015744),
vec4(0.086411,0.208901,-0.173776,0.012754),
vec4(0.029395,0.407002,0.013602,0.016083),
vec4(-0.344334,0.267397,-0.043775,0.009102),
vec4(-0.068054,0.145998,0.091510,0.016441),
vec4(0.274278,0.190118,0.150031,0.014746),
vec4(-0.211259,0.258005,-0.071012,0.013007),
vec4(-0.098193,0.421730,0.077302,0.008248),
vec4(-0.237092,0.414958,-0.085846,0.014069),
vec4(-0.172078,0.246580,0.048795,0.012838),
vec4(0.200279,0.470449,-0.167926,0.010989),
vec4(0.091157,0.342628,-0.046366,0.007861),
vec4(-0.109499,0.463664,0.106614,0.003805),
vec4(0.021227,0.406206,-0.158857,0.008173),
vec4(-0.175804,0.420356,0.165888,0.002697),
vec4(-0.005602,0.240349,-0.088491,0.007093),
vec4(0.095251,0.410750,-0.194789,0.004969),
vec4(-0.033931,0.265394,-0.103623,0.008502),
vec4(-0.103000,0.378260,0.262391,0.008240),
vec4(-0.235463,0.290976,-0.150491,0.003528),
vec4(0.268978,0.176116,0.075963,0.003240),
vec4(0.022873,0.355157,-0.260056,0.002833),
vec4(-0.089044,0.335913,0.224784,0.005112),
vec4(-0.003488,0.332559,0.106339,0.005998),
vec4(0.084324,0.459703,-0.104344,0.005329),
vec4(0.078828,0.316444,0.207718,0.008305),
vec4(-0.101964,0.177034,-0.065451,0.002227),
vec4(-0.239440,0.420216,0.249043,0.002814),
vec4(0.272530,0.236270,0.136458,0.002992),
vec4(0.011784,0.168191,-0.135882,0.005096),
vec4(0.127651,0.302083,-0.267212,0.007702),
vec4(0.152560,0.477985,-0.233161,0.006297),
vec4(0.213823,0.194537,-0.001849,0.006363),
vec4(0.141855,0.240727,0.156275,0.006336),
vec4(0.313055,0.531142,-0.048019,0.002649),
vec4(-0.025875,0.317152,-0.049301,0.008849),
vec4(-0.259658,0.178398,-0.160749,0.008826),
vec4(0.046061,0.503468,0.179626,0.005285),
vec4(-0.348627,0.402650,-0.017761,0.006311),
vec4(-0.095592,0.138257,-0.100351,0.002048),
vec4(0.008169,0.190791,-0.190973,0.003753),
vec4(-0.289987,0.195458,-0.084356,0.004653),
vec4(0.054577,0.252099,-0.177888,0.007119),
vec4(-0.027655,0.113566,-0.169307,0.003488),
vec4(0.246898,0.329534,0.185424,0.001844),
vec4(0.332887,0.218185,0.026481,0.001518),
vec4(0.036121,0.354120,0.129238,0.002483),
vec4(-0.366131,0.238445,-0.061651,0.001606),
vec4(0.126341,0.412100,-0.165402,0.001904),
vec4(-0.019895,0.512762,0.103964,0.002960),
vec4(-0.185427,0.135495,-0.053520,0.001944),
vec4(0.036305,0.389489,0.129026,0.001849),
vec4(0.109716,0.418140,0.171576,0.002017),
vec4(-0.241944,0.385401,-0.202691,0.001621),
vec4(-0.102130,0.293565,0.163703,0.002041),
vec4(-0.173984,0.331301,0.157517,0.002151),
vec4(0.112303,0.296236,-0.192128,0.001426),
vec4(0.352137,0.223468,0.110989,0.002866),
vec4(0.157873,0.248655,-0.053942,0.001346),
vec4(-0.040143,0.426982,-0.236753,0.001999),
vec4(-0.045758,0.099630,-0.183303,0.002733),
vec4(-0.167450,0.167191,-0.154893,0.002140),
vec4(0.177567,0.344532,-0.088241,0.001364),
vec4(0.145274,0.507030,-0.085800,0.001200),
vec4(0.225894,0.257187,-0.081604,0.002041),
vec4(-0.062098,0.391175,-0.104063,0.001911),
vec4(0.009975,0.384691,0.277263,0.001224),
vec4(-0.245716,0.179586,-0.266675,0.002345),
vec4(-0.254876,0.427023,0.179814,0.001702),
vec4(-0.180103,0.229540,-0.164575,0.002600),
vec4(-0.352391,0.456889,-0.055377,0.002737),
vec4(0.310596,0.256482,0.027570,0.002375),
vec4(0.300055,0.524416,-0.215978,0.002393),
vec4(0.073134,0.324145,0.026581,0.002237),
vec4(-0.279209,0.148044,0.137272,0.001958),
vec4(-0.032753,0.432126,0.246064,0.001630),
vec4(-0.071400,0.412906,0.200807,0.002196),
vec4(0.071520,0.323456,-0.259933,0.002966),
vec4(-0.097780,0.402078,0.054562,0.002544),
vec4(-0.103481,0.211261,0.064607,0.001726),
vec4(-0.172950,0.282675,0.005777,0.001224),
vec4(-0.147297,0.236022,0.281268,0.001965),
vec4(0.003276,0.434294,-0.068950,0.002986),
vec4(-0.274066,0.308397,0.160365,0.002635),
vec4(-0.189018,0.190136,0.221871,0.002102),
vec4(-0.173748,0.102512,0.075708,0.002617),
vec4(-0.252217,0.376049,-0.254726,0.001888),
vec4(0.166125,0.181573,0.251712,0.001239),
vec4(0.145020,0.235367,-0.284876,0.001198),
vec4(0.238256,0.242997,0.049143,0.002186),
vec4(-0.248441,0.315448,0.004348,0.002397),
vec4(0.224801,0.225372,-0.226621,0.001808),
vec4(-0.322484,0.347562,-0.121376,0.002159),
vec4(-0.114589,0.240328,0.284238,0.001972),
vec4(0.093808,0.469031,-0.279869,0.002686),
vec4(0.333646,0.470744,0.076290,0.002534),
vec4(0.172159,0.450837,0.033735,0.002695),
vec4(0.282850,0.475828,-0.105845,0.001773),
vec4(-0.236225,0.422451,-0.138410,0.001947),
vec4(0.271777,0.281400,0.029510,0.002003),
vec4(0.267094,0.265219,0.014154,0.002707),
vec4(-0.357228,0.199208,0.073508,0.002590),
vec4(0.104085,0.278700,0.038276,0.002840),
vec4(-0.281932,0.275978,0.048574,0.002915));
const float elong[105]=float[105](1.4042,1.8454,2.0366,3.1384,2.6763,2.0098,2.6162,2.7138,2.2396,2.7626,2.6979,2.5581,3.0469,2.7045,3.1033,2.4369,1.5552,1.3156,1.4819,1.7754,1.2990,2.4762,2.6149,2.8001,3.1242,1.8163,2.4542,2.7808,2.7846,2.7335,1.3386,1.3353,1.6677,2.9642,1.3096,1.7512,1.4177,2.0952,1.1898,2.7549,2.2853,3.0328,3.1681,3.1099,1.8658,3.0152,2.9587,1.9556,2.6303,1.6515,2.5051,2.1207,1.5207,1.3950,3.0917,1.8110,2.0530,1.2338,2.0975,2.6984,2.2398,1.3257,3.0913,2.5383,2.1270,1.7157,2.0836,1.6486,3.1881,2.2295,2.1277,1.9166,1.8232,1.9794,2.8729,1.8279,1.8463,2.8330,2.6768,1.4356,2.2566,1.2959,1.8151,1.2006,3.0458,2.8210,1.3846,2.3423,2.9022,2.7731,1.8073,2.0631,2.9784,2.4907,1.5007,2.0418,1.2070,2.7454,1.6228,2.1582,2.3179,1.4722,2.1517,1.6598,2.7620);
float phase;
float bell(float x){return exp(-x*x);}
float strip(float x,float w,float b){return 1.-smoothstep(w-b,w+b,abs(x));}
vec3 studio(vec3 d,vec3 p){
    d=safeNorm(d+.18*p);
    float sweep=.86*sin(phase);
    float x=d.x+.42*d.z+sweep;
    vec3 c=vec3(.012,.019,.026)+vec3(.13,.155,.18)*bell((d.y-.21)*3.);
    float key=strip(x,.2,.075)*smoothstep(.21,.38,d.y)*smoothstep(.02,.2,-d.z);
    float slit=strip(x-.285,.034,.03)*smoothstep(.25,.4,d.y)*smoothstep(.02,.2,-d.z);
    float edge=strip(d.z-.16,.123,.044)*smoothstep(-.12,.12,d.y)*smoothstep(.43,.65,-d.x);
    float warm=strip(d.z+.28,.25,.09)*smoothstep(-.15,.26,d.y)*smoothstep(.52,.74,d.x);
    c+=vec3(.89,.96,1.)*(key*1.35+slit*2.9+edge*8.)+vec3(3.,2.1,1.35)*warm;
    c+=vec3(1.3,1.48,1.6)*bell((d.y-.1)*5.)*smoothstep(.45,.92,-d.z);
    if(uLightMode==2)c=.42*c+vec3(8.,6.,4.)*bell(9.*(d.y-.14))*smoothstep(.6,.97,-d.x);
    if(uLightMode==3)c=.45*c+vec3(3.,2.9,2.6)*smoothstep(.66,.95,-d.z);
    return c;
}
vec3 bench(vec2 p){
    vec2 q=rot2(-.14)*p;
    float contact=sdRoundBox2(q,vec2(.519,.409),.137);
    vec2 v=q-vec2(.29,-.025)*(uLightMode==2?1.6:1.);
    float shadow=sdRoundBox2(v,vec2(.635,.535),.25);
    float light=.046+.34*bell(.95*(q.x-.5*q.y+.45))*bell(.81*(q.y-.22));
    light*=.24+.76*smoothstep(-.11,.16,shadow);
    light*=.031+.969*smoothstep(-.011,.113,contact-.034);
    float grain=.55*vnoise2(q*82.)+.45*hash21(floor(q*540.));
    vec3 c=vec3(.68,.64,.58)*light;
    float lens=sdRoundBox2(v-vec2(.03,-.025),vec2(.49,.39),.24);
    lens+=.024*sin(14.*v.x+3.*v.y)+.018*sin(18.*v.y);
    float caust=.42*bell(lens/.084)+.92*bell(lens/.009)+.42*bell((lens+.05+.044*sin(v.x*12.))/.012);
    c+=vec3(.53,.88,.77)*caust*(.36+.41*bell((v.y-.18)*8.)+.7*bell((v.x-.28)*12.))*smoothstep(.06,.74,v.x+.26*v.y);
    c+=vec3(.09,.25,.2)*bell((contact+.16)/.084);
    return c*(.89+.22*grain);
}
vec3 outside(vec3 p,vec3 d){
    if(d.y>=0.)return studio(d,p);
    return mix(studio(d,p),bench(p.xz-d.xz*max(0.,p.y)/min(-.001,d.y)),smoothstep(0.,.13,-d.y));
}
// Compress the axis of each ellipsoid before intersecting the equivalent sphere.
float inclusion(vec3 p,vec3 d,float farT,out vec3 n,out vec3 through){
    float best=farT;
    n=vec3(0.); through=d;
    for(int i=0;i<105;i++){
        vec4 s=seeds[i];
        mat2 m=rot2(uOpen*PI);
        vec3 c=s.xyz;
        c.xz=m*c.xz;
        vec3 rel=p-c;
        vec3 off=rel-d*dot(rel,d);
        if(dot(off,off)>sq(s.w*elong[i]))continue;
        vec3 axis=normalize(vec3(1.,.41*cos(8.*s.x+4.*s.z),.34*sin(s.y*11.)-.65*s.x));
        axis.xz=m*axis.xz;
        float k=1./elong[i]-1.;
        vec3 v=d+axis*(k*dot(axis,d)), b=rel+axis*(k*dot(axis,rel));
        float t=-dot(b,v)/dot(v,v);
        vec3 h=b+t*v;
        float w=s.w*s.w-dot(h,h);
        if(w<=0.)continue;
        t-=sqrt(w/dot(v,v));
        if(t>0. && t<best){
            best=t; h=b+t*v;
            n=normalize(h+axis*(k*dot(axis,h)));
            vec3 air=refract(d,n,IOR);
            if(dot(air,air)>.1){
                vec3 av=air+axis*(k*dot(axis,air));
                vec3 h2=h-2.*dot(av,h)*av/dot(av,av);
                vec3 n2=-normalize(h2+axis*(k*dot(axis,h2)));
                through=refract(air,n2,1./IOR);
            }
        }
    }
    return best;
}
// Oblique sections through folded cords, each resolved on the internal ray.
vec2 cords(vec3 p,vec3 d,float farT){
    mat2 m=rot2(-PI*uOpen);
    p.xz=m*p.xz; d.xz=m*d.xz;
    vec2 res=vec2(0.);
    for(int i=0;i<7;i++){
        float f=float(i);
        float den=d.z+.25*d.x;
        if(abs(den)<.035)break;
        float t=(.28-.087*f-p.z-.25*p.x)/den;
        if(t<=0.||t>=farT)continue;
        vec3 q=p+t*d;
        float y=q.y-.32-.07*sin(q.x*7.+q.z*5.+uOpen*f*.36)-.032*cos(11.*q.x-1.7*f);
        float a=(y-.125*cos(f*2.6))*(277.+18.*f);
        float mask=(1.-smoothstep(.24,.426,length(vec3(q.x,q.z,y*1.55))))*smoothstep(.035,.3,abs(den));
        res+=mask*vec2(bell(a)+.58*bell(2.6*a-3.9)+.45*bell(3.*a+7.+sin(21.*q.x))+.25*bell(.32*a),bell(a-1.35));
    }
    return res;
}
vec3 glass(vec3 p,vec3 d){
    vec3 n=calcGlassNormal(p,.00055);
    float F=fresnelDielectric(sat(-dot(d,n)),1./IOR);
    vec3 col=F*outside(p,reflect(d,n));
    vec3 tr=vec3(1.-F);
    d=refract(d,n,1./IOR);
    p-=n*.001;
    for(int j=0;j<6;j++){
        float t=.001;
        for(int i=0;i<76;i++){
            float h=-glassSDF(p+t*d);
            if(h<.000075)break;
            t+=h*.91;
        }
        vec3 bn,through;
        float b=j<2?inclusion(p,d,t,bn,through):t;
        vec2 cord=j<2?cords(p,d,b):vec2(0.);
        tr*=exp(-vec3(1.14,.38,.48)*b-.22*cord.y);
        col+=tr*vec3(.65,.94,1.)*.146*cord.x;
        if(b<t){
            vec3 r=reflect(d,bn);
            float fr=fresnelDielectric(sat(-dot(d,bn)),IOR);
            vec3 bubble=studio(r,p+b*d)+vec3(.1,.16,.16)*smoothstep(.5,.95,-r.y);
            col+=tr*fr*bubble;
            col+=tr*(1.-fr)*(.38*studio(through,p+b*d)+.022);
            tr*=(1.-fr)*.36;
            if(fr>.998)break;
        }
        p+=d*t;
        n=-calcGlassNormal(p,.0005);
        F=fresnelDielectric(sat(-dot(n,d)),IOR);
        if(F<1.)col+=tr*(1.-F)*outside(p,refract(d,n,IOR));
        tr*=F;
        if(max(tr.g,tr.b)<.018)break;
        d=reflect(d,n);
        p+=.001*n;
    }
    return col;
}
vec3 sampleScene(vec2 pixel){
    vec3 ta=vec3(.018,.292,.0);
    vec3 ro=vec3(.99,1.27,2.3);
    float focal=3.42;
    if(uCamMode==1){ro=vec3(.2,.66,1.65);ta=vec3(0.,.31,.0);focal=5.6;}
    vec3 f=normalize(ta-ro),r=normalize(cross(f,vec3(0.,1.,0.)));
    vec2 uv=(2.*pixel-uResolution)/min(uResolution.y,.75*uResolution.x);
    vec3 d=normalize(f*focal+r*uv.x+cross(r,f)*uv.y);
    float floorT=-ro.y/min(-.001,d.y);
    float t=traceGlass(ro,d,floorT);
    return t>0.?glass(ro+d*t,d):bench(ro.xz+d.xz*floorT);
}
void main(){
    phase=2.*PI*fract(uTime/3.);
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 o=rot2(float(i)*PI*.5)*vec2(.125,.375);
        c+=.25*sampleScene(gl_FragCoord.xy+o);
    }
    c=pow(acesFilm(c+.003),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
