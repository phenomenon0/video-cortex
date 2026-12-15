#version 300 es
// Hash: David Hoskins. Distance blends and tetrahedral normals: Inigo Quilez.
// Filmic curve: Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-05-bubbling-broiled-cheese-crust
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Material IDs
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const int MAT_BENCH   = 0;
const int MAT_CERAMIC = 1;
const int MAT_CHEESE  = 2;
const int MAT_OIL     = 3;

// -----------------------------------------------------------------------------
// Safe Math & Hash / Noise Utilities
// -----------------------------------------------------------------------------
float safeSqrt(float x) {
    return sqrt(max(x, 0.0));
}

float safePow(float x, float y) {
    return pow(max(x, 1e-6), y);
}

vec3 safePow3(vec3 v, vec3 p) {
    return pow(max(v, vec3(1e-6)), p);
}

vec3 safeNorm(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = m * p * 2.04 + vec2(13.7, 7.3);
        a *= 0.5;
    }
    return s;
}

float fbm2Fast(vec2 p) {
    float s = 0.0;
    float a = 0.55;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        s += a * vnoise(p);
        p = m * p * 2.07 + vec2(5.2, 9.1);
        a *= 0.48;
    }
    return s;
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / max(k, 1e-5), 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// -----------------------------------------------------------------------------
float sdCeramicDish(vec3 p) {
    float r = length(p.xz);
    float ang = (r > 1e-4) ? atan(p.z, p.x) : 0.0;

    // Tapered outer bowl profile: foot at y=0, flares from r=1.06 to r=1.30 at y=0.53
    float tY = clamp((p.y - 0.04) / 0.49, 0.0, 1.0);
    float outerR = mix(1.06, 1.30, smoothstep(0.0, 1.0, tY));

    // Classic French fluted ceramic exterior ribs on the curved side wall
    float fluteMask = smoothstep(0.08, 0.19, p.y) * (1.-smoothstep(0.39, 0.49, p.y));
    float flute = 0.015 * cos(ang * 32.0) * fluteMask;

    // Outer solid dish body
    vec2 qOut = vec2(r - (outerR + flute), abs(p.y - 0.285) - 0.235);
    float dOuter = length(max(qOut, 0.0)) + min(max(qOut.x, qOut.y), 0.0) - 0.030;

    // Unglazed stoneware foot ring resting cleanly at y = 0.0
    vec2 qFoot = vec2(r - 0.99, p.y - 0.033);
    float dFoot = length(max(abs(qFoot) - vec2(0.05, 0.025), 0.0)) - 0.008;
    dOuter = smin(dOuter, dFoot, 0.02);

    // Rolled glazed ceramic lip rim at top (y = 0.535, r = 1.269)
    vec2 qRim = vec2(r - 1.269, p.y - 0.535);
    float dRim = length(qRim) - 0.063;
    dOuter = smin(dOuter, dRim, 0.035);

    // Sculpted side ear handles at x = +-1.39, y = 0.46, z = 0
    vec3 ph = vec3(abs(p.x) - 1.39, p.y - 0.455, p.z);
    ph.y -= ph.x * .19 + .27*ph.x*ph.x;
    vec3 eh = abs(ph) - vec3(0.119, 0.012, 0.21);
    float dHandle = length(max(eh, 0.0)) + min(max(eh.x, max(eh.y, eh.z)), 0.0) - 0.044;
    dOuter = smin(dOuter, dHandle, 0.045);

    // Inner cavity strictly inside the fluted outer wall (generous wall thickness at lip)
    float innerR = mix(0.94, 1.207, smoothstep(0.0, 1.0, clamp((p.y - 0.09) / 0.46, 0.0, 1.0)));
    vec2 qInCorner = max(vec2(r - (innerR - 0.07), -(p.y - 0.17)), 0.0);
    float dInner = length(qInCorner) + min(max(r - (innerR - 0.07), -(p.y - 0.17)), 0.0) - 0.07;

    float dDish = smax(dOuter, -dInner, 0.022);
    return dDish * 0.85;
}

// -----------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}

// -----------------------------------------------------------------------------
// Each pocket has a fixed footprint. Steam stretches the cap, vents,
// then leaves a shallow depression inside the set protein collar.
vec3 pockets(vec2 p){
    vec3 outp=vec3(0.);
    for(int j=-1;j<=1;j++)for(int i=-1;i<=1;i++){
        vec2 id=floor(p)+vec2(i,j);
        vec2 a=hash22(id+22.3),b=hash22(id-12.1);
        vec2 q=(p-id-.10-.80*a)/(.23+.43*b.x);
        float d=dot(q,q);
        if(d>=1.)continue;
        float age=fract(uTime/3.+b.y);
        float swell=smoothstep(.05,.69,age)*(1.-smoothstep(.69,.85,age));
        float vent=smoothstep(.66,.81,age)*(1.-smoothstep(.82,1.,age));
        float cap=(1.-d)*(1.-d)* (1.+1.4*d);
        float mass=(.32+.68*b.x)*(.6+.4*a.x);
        float lift=cap*mass*(.23+.90*swell-.55*vent*exp(-10.*d));
        outp.x=sqrt(outp.x*outp.x+lift*lift);
        outp.y=max(outp.y,cap*mass);
        outp.z=max(outp.z,vent*exp(-12.*d)*cap);
    }
    return outp;
}
vec4 curd(vec2 x){
    float r=length(x);
    vec2 p=x+.077*(vec2(fbm2Fast(x*3.4),fbm2Fast(x*3.4+12.))-.5);
    vec3 a=pockets(p*2.84+4.71),b=pockets(mat2(.8,.6,-.6,.8)*p*6.95-3.6);
    float fold=fbm2(p*6.8+3.);
    float edge=smoothstep(1.,1.21,r);
    float base=.499+.048*(vnoise(p*3.)-.5)+.115*(fold-.45)+edge*.037;
    float h=base-.008*(a.z+.5*b.z)+(.105*a.x+.044*b.x)*(1.+.29*uOpen)*(1.-edge*.81);
    float oil=.478+.008*vnoise(4.*x);
    return vec4(smax(h,oil,.012),a.y+.63*b.y,fold,oil-h);
}
// Extend into the ceramic by a small buried overlap. Follow its taper
// all the way down, so the filling cannot protrude through a flute.
float fillRadius(float y){
    return .955+.267*smoothstep(.09,.55,y);
}
float scene(vec3 p){
    float d=sdCeramicDish(p);
    float r=length(p.xz);
    if(r>1.23 || p.y>.82 || p.y<.28)return min(d,max(max(r-1.222,p.y-.78),.39-p.y));
    return min(d,max(r-fillRadius(p.y),(p.y-curd(p.xz).x)*.36));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0008;
    return safeNorm(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)+
                    k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float t=.015,sh=1.;
    for(int i=0;i<25;i++){
        vec3 q=p+t*l;
        if(q.y>.82)break;
        float h=sdCeramicDish(q);
        if(length(q.xz)<1.23 && q.y>.28)
            h=min(h,max(length(q.xz)-fillRadius(q.y),.64*(q.y-curd(q.xz).x)));
        sh=min(sh,3.4*h/t);
        if(sh<.01)break;
        t+=clamp(.72*h,.014,.11);
    }
    return smoothstep(0.,1.,sh);
}
float skin(vec2 p){
    return fbm2(p*24.+1.6*vnoise(p*9.))+.36*fbm2Fast(p*115.);
}
float lobe(vec3 n,vec3 h,float width){
    float v=max(0.,dot(n,h));
    float den=1.+(width-1.)*v*v;
    return width*width/(den*den);
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool close=uCamMode==1;
    vec3 target=close?vec3(-.06,.525,.06):vec3(.043,.39,-.024);
    vec3 eye=close?vec3(.35,1.47,1.45):vec3(2.05,3.91,3.61);
    vec3 f=normalize(target-eye),right=normalize(cross(f,vec3(0,1,0)));
    vec3 rd=normalize((close?2.1:2.05)*f+right*uv.x+cross(right,f)*uv.y);
    vec3 L=normalize(vec3(-.76,.74,-.38));
    if(uLightMode==2)L=normalize(vec3(-1,.21,.16));
    if(uLightMode==3)L=normalize(vec3(-.1,.43,-1));
    float t=max(0.,(.83-eye.y)/rd.y);
    float floorT=-eye.y/rd.y;
    vec3 p;
    for(int i=0;i<160;i++){
        p=eye+rd*t;
        float d=scene(p);
        if(d<.00018||t>=floorT)break;
        t+=d;
    }
    vec3 c;
    if(t>=floorT){
        p=eye+rd*floorT;
        vec2 stone=p.xz*vec2(2.,6.)+fbm2(p.xz*2.);
        float grain=.2+.49*fbm2(stone)+.48*fbm2(stone*16.)+.25*vnoise(p.xz*240.);
        float v=shadow(p,L);
        float oc=smoothstep(.99,1.62,length(p.xz));
        c=vec3(.028,.031,.035)*(.13+grain)*(.11+.52*oc+v*.95);
    }else{
        float r=length(p.xz);
        vec3 n=normalAt(p);
        float vis=shadow(p+n*.007,L);
        vec3 albedo;
        float gloss=.9,rough=.012,occ=1.;
        if(sdCeramicDish(p)<.00065){
            float grain=fbm2(p.xz*31.+p.y*52.);
            albedo=vec3(.63,.655,.64)*(.89+.23*grain);
            float stain=smoothstep(.43,.50,p.y)*(1.-smoothstep(1.209,1.25,r))*smoothstep(.48,.71,fbm2(p.xz*11.)+.25*grain-5.*(p.y-.53));
            albedo=mix(albedo,vec3(.32,.098,.009),stain);
            occ=.09+.91*smoothstep(.01,.46,p.y);
            // Grazing reflections of the long window on the rolled lip and flutes.
            vec3 refl=reflect(rd,n);
            float card=smoothstep(.79,.99,dot(refl,normalize(vec3(-.46,.12,.9))));
            float line=1.-smoothstep(.017,.09,abs(refl.y-.22));
            albedo+=occ*(vec3(1.3,1.45,1.65)*card+line*.39);
            albedo*=1.-.37*smoothstep(.71,.81,grain);
            n=normalize(n+.012*(vec3(grain,vnoise(p.xz*78.),vnoise(p.xy*63.))-.5));
        }else{
            vec4 a=curd(p.xz);
            vec2 e=vec2(.002,0.);
            float m=skin(p.xz);
            float pores=fbm2(p.xz*96.+m*2.);
            float pits=smoothstep(.595,.76,pores);
            float lace=fbm2(p.xz*39.+m*3.);
            m+=.32*(pores-.46)+.45*(lace-.46)-.073*pits;
            float wet=smoothstep(-.006,.012,a.w);
            float toast=.10+.608*a.y+.87*(a.z-.4)+.85*(m-.66)+.26*(fbm2(p.xz*4.)-.5)+.29*smoothstep(1.02,1.2,r)+.17*uOpen;
            albedo=mix(vec3(1.,.76,.36),vec3(.94,.38,.047),smoothstep(.04,.33,toast));
            albedo=mix(albedo,vec3(.37,.061,.008),smoothstep(.26,.55,toast));
            albedo=mix(albedo,vec3(.047,.008,.003),smoothstep(.51,.79,toast));
            albedo=mix(albedo,vec3(.99,.42,.033)*exp(-max(a.w,0.)*vec3(9,22,30)),wet);
            float dry=smoothstep(.33,.7,toast)*(1.-wet);
            vec2 slope=vec2(skin(p.xz+e)-skin(p.xz-e),skin(p.xz+e.yx)-skin(p.xz-e.yx));
            n=normalize(n-vec3(slope.x,0,slope.y)*(.48+.57*dry)*(1.-wet*.95));
            albedo*=1.-(.26*pits+.1*lace)*(1.-wet);
            gloss=(1.45-1.28*dry)*(1.-.72*pits);
            rough=.012+.032*dry-.007*wet;
            occ=.53+.47*smoothstep(.474,.564,p.y);
            occ*=1.-.45*smoothstep(1.145,1.21,r);
        }
        vec3 h=normalize(L-rd);
        float lambert=max(0.,dot(n,L)*.84+.16);
        c=albedo*(vec3(.246,.227,.205)*occ+vec3(1.05,.96,.85)*lambert*vis);
        c+=gloss*(lobe(n,h,rough)*vis+.25*lobe(n,normalize(vec3(.8,.48,-.2)-rd),rough*1.5));
        c+=.07*occ*gloss*pow(max(0.,1.-abs(dot(rd,n))),3.);
    }
    c=pow(acesToneMap(c*.86*(1.-.33*dot(uv,uv))),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1.);
}
