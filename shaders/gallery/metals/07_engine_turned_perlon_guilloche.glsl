#version 300 es
// Engine-turned perlage | credit.md#shader-metals-lib-07-engine-turned-perlon-guilloche
// David Hoskins hash, Inigo Quilez distances, smooth blends and tetrahedral
// normal, Krzysztof Narkowicz filmic fit. See THIRD_PARTY_NOTICES.md.
precision highp float;
float phase, px;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Material IDs
// ============================================================================
const float PI = 3.14159265359;
const float TAU = 6.28318530718;

const int MAT_BENCH       = 0;
const int MAT_MAINPLATE   = 1; // Lower rhodium perlage deck
const int MAT_BRIDGE_TOP  = 2; // Upper rhodium perlage bridge top
const int MAT_ANGLAGE     = 3; // Mirror-polished 45-deg rhodium bevels & walls
const int MAT_GOLD_CHATON = 4; // 18k yellow gold jewel setting
const int MAT_RUBY        = 5; // Synthetic corundum ruby jewel bearing
const int MAT_BLUED_STEEL = 6; // Heat-blued steel screw
const int MAT_BRASS_WHEEL = 7; // Subtle gilt escapement wheel glimpse

// Key horological feature centers in XZ
const vec2 C_JEWEL  = vec2(-0.235, 0.006);
const vec2 C_SCREW1 = vec2( 0.40, -0.19);
const vec2 C_SCREW2 = vec2(-0.56, -0.34);
const vec2 C_WELL   = vec2( 0.44,  0.46);

// ============================================================================
// Math & Hashing Helpers
// ============================================================================
mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float valueNoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ============================================================================
// 2D & 3D Horological SDF Primitives
// ============================================================================
float sdExtrudeChamfer(float d2d, float y, float yMin, float yMax, float bevel) {
    float h = 0.5 * (yMax - yMin);
    float yc = y - 0.5 * (yMin + yMax);
    vec2 w = vec2(d2d, abs(yc) - h);
    float dBox = min(max(w.x, w.y), 0.0) + length(max(w, 0.0));
    // 45-degree chamfer on top edge
    float dChamfer = (d2d + (yc - h)) * 0.70710678 + bevel * 0.70710678;
    return max(dBox, dChamfer);
}

float sdCylinder(vec3 p, vec2 c, float r, float yMin, float yMax, float bevel) {
    float d2d = length(p.xz - c) - r;
    return sdExtrudeChamfer(d2d, p.y, yMin, yMax, bevel);
}

// Curved Swiss watch movement bridge silhouette in XZ
float sdBridge2D(vec2 xz) {
    float dOuter = length(xz) - 1.10;
    // Sweeping horological balance-cock cutaway on upper-right quadrant
    float dCut1 = length(xz - vec2(0.58, 0.54)) - 0.62;
    // Secondary graceful waist curve on upper-left
    float dCut2 = length(xz - vec2(-0.88, 0.72)) - 0.42;
    // Combine outer disc minus smooth cutaways
    float d = smax(dOuter, -dCut1, 0.09);
    d = smax(d, -dCut2, 0.08);
    // Subtle decorative curved extension lobe around primary screw
    float dLobe = length(xz - vec2(0.40, -0.19)) - 0.34;
    d = smin(d, dLobe, 0.14);
    return d;
}

// Mainplate outer silhouette in XZ
float sdMainplate2D(vec2 xz) {
    float d = length(xz) - 1.24;
    // Subtle movement casing notch on outer rim
    float dNotch = length(xz - vec2(-1.26, 0.0)) - 0.12;
    d = smax(d, -dNotch, 0.03);
    return d;
}

// ============================================================================
// Hero Assembly SDF (Watch Movement Mainplate, Bridge, Jewel, Chaton, Screws)
// ============================================================================
float mapMainplate(vec3 p) {
    float d2d = sdMainplate2D(p.xz);
    float d = sdExtrudeChamfer(d2d, p.y, 0.0, 0.105, 0.014);
    // Recessed escapement bearing well on exposed lower mainplate
    float rWell = length(p.xz - C_WELL);

    float well=max(.034-p.y,rWell-.229-clamp(p.y-.09,0.,.015));
    d=max(d,-well);
    return max(d,.017-rWell);
}
float seat(float r,float y,float radius,float depth,float bevel){
    return max(depth-y,r-radius-clamp(y-.225+bevel,0.,bevel));
}
float mapBridge(vec3 p){
    float d=sdExtrudeChamfer(sdBridge2D(p.xz),p.y,.105,.225,.026);
    float r=length(p.xz-C_JEWEL);
    d=max(d,-seat(r,p.y,.177,.147,.019));
    d=max(d,.072-r);
    d=max(d,-seat(length(p.xz-C_SCREW1),p.y,.149,.154,.016));
    return max(d,-seat(length(p.xz-C_SCREW2),p.y,.101,.16,.013));
}
float mapGoldChaton(vec3 p){
    float r=length(p.xz-C_JEWEL);
    float d=sdExtrudeChamfer(max(r-.176,.111-r),p.y,.147,.215,.007);
    d=max(d,.0025-length(vec2(r-.156,p.y-.215)));
    return min(d,length(vec2(r-.126,p.y-.213))-.009);
}
float mapRuby(vec3 p){
    float r=length(p.xz-C_JEWEL);
    float d=sdExtrudeChamfer(r-.111,p.y,.147,.212,.012);
    return max(max(d,.019-r),.093-length(vec2(r,p.y-.277)));
}
float mapPivot(vec3 p){
    return min(sdCylinder(p,C_WELL,.028,.034,.037,.001),min(sdCylinder(p,C_JEWEL,.017,.105,.197,.003),
               sdCylinder(p,C_WELL,.017,.005,.106,.004)));
}
float screw(vec3 p,vec2 center,float r,float base,float a){
    vec2 q=rot2(a)*(p.xz-center);
    float d=sdExtrudeChamfer(length(q)-r,p.y,base,.232,.156*r);
    d=max(d,length(vec3(q,p.y-.232+4.*r))-4.*r);
    float lip=clamp(p.y-.228+q.x*q.x/(8.*r),0.,.004);
    float slot=max(abs(q.y)-.116*r-lip,.191-p.y);
    return max(d,-slot);
}
float mapBluedScrews(vec3 p){
    return min(screw(p,C_SCREW1,.14,.154,.76),screw(p,C_SCREW2,.092,.16,-.68));
}
float mapBrassWheel(vec3 p){
    vec2 q=p.xz-C_WELL;
    float a=atan(q.y,q.x+1e-8)-phase*.2;
    float r=length(q);
    float flank=abs(fract(a*20./TAU+.5)-.5);
    float tooth=.21-.024*smoothstep(.12,.38,flank);
    float rim=max(.148-r,(r-tooth)*.38);
    float spoke=r*abs(sin((fract(a*5./TAU+.5)-.5)*TAU/5.))-.011;
    float shape=smin(min(r-.048,rim),max(spoke,r-.17),.008);
    float d=sdExtrudeChamfer(shape,p.y,.052,.083,.003);
    d=min(d,sdCylinder(p,C_WELL,.036,.037,.096,.005));
    return max(d,.017-r);
}
float mapHero(vec3 p) {
    float d = mapMainplate(p);
    d = min(d, mapBridge(p));
    d = min(d, mapGoldChaton(p));
    d = min(d, mapRuby(p));
    d = min(d, mapPivot(p));
    d = min(d, mapBluedScrews(p));
    d = min(d, mapBrassWheel(p));
    return d;
}

float mapScene(vec3 p) {
    return min(mapHero(p), p.y);
}

// ============================================================================
// Unit-Weight Tetrahedral Normals (Zero-Bug Rule #1)
// ============================================================================
vec3 calcNormal(vec3 p) {
    const float e = 0.00032;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * e) +
        k.yyx * mapScene(p + k.yyx * e) +
        k.yxy * mapScene(p + k.yxy * e) +
        k.xxx * mapScene(p + k.xxx * e)
    );
}

// ============================================================================
// Hero-Only Soft Shadow (Zero-Bug Rule #3: clean res = min(res, k*h/t), no ph!)
// ============================================================================
float calcSoftShadow(vec3 ro, vec3 rd, float k) {
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 48; i++) {
        float h = mapHero(ro + rd * t);
        if (h < 0.0005) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > 4.5) break;
    }
    return clamp(res, 0.0, 1.0);
}

float calcAO(vec3 p, vec3 n) {
    float occ = 0.0;
    float sca = 1.0;
    for (int i = 0; i < 5; i++) {
        float h = 0.012 + 0.045 * float(i);
        float d = mapScene(p + n * h);
        occ += (h - d) * sca;
        sca *= 0.68;
    }
    return clamp(1.0 - 2.6 * occ, 0.15, 1.0);
}

// ============================================================================
// Material Identification
// ============================================================================
int identifyMaterial(vec3 p, vec3 N, bool isBench) {
    if (isBench) return MAT_BENCH;

    float dMain  = mapMainplate(p);
    float dBrdg  = mapBridge(p);
    float dChat  = mapGoldChaton(p);
    float dRuby  = mapRuby(p);
    float dPiv   = mapPivot(p);
    float dScrew = mapBluedScrews(p);
    float dWheel = mapBrassWheel(p);

    float dMin = dMain;
    int mat = MAT_MAINPLATE;

    if (dBrdg < dMin)  { dMin = dBrdg;  mat = MAT_BRIDGE_TOP; }
    if (dChat < dMin)  { dMin = dChat;  mat = MAT_GOLD_CHATON; }
    if (dRuby < dMin)  { dMin = dRuby;  mat = MAT_RUBY; }
    if (dPiv  < dMin)  { dMin = dPiv;   mat = MAT_ANGLAGE; }
    if (dScrew < dMin) { dMin = dScrew; mat = MAT_BLUED_STEEL; }
    if (dWheel < dMin) { dMin = dWheel; mat = MAT_BRASS_WHEEL; }

    // Separate flat perlage top surfaces from mirror-polished 45-deg anglage bevels & walls
    if (mat == MAT_BRIDGE_TOP) {
        if (N.y < 0.965 || p.y < 0.219) {
            mat = MAT_ANGLAGE;
        }
    } else if (mat == MAT_MAINPLATE) {
        if (N.y < 0.965 || p.y < 0.099) {
            mat = MAT_ANGLAGE;
        }
    }

    return mat;
}

// ============================================================================
// Directional abrasive scatter, in the plane of the peg.

float bell(float a){return exp(-a*a);}
vec3 key,fill;
vec3 pearls(vec2 p,vec3 v,float visibility,float pitch){
    vec2 h=normalize(v+key).xz, k=normalize(v+fill).xz;
    vec2 uv=p/pitch;
    vec3 color=vec3(.08);
    float fw=px/pitch;
    float row=floor(uv.y/.76);
    for(int j=-1;j<=1;j++){
        float y=row+float(j);
        float shift=.5*mod(y,2.);
        float x0=floor(uv.x-shift);
        for(int i=-1;i<=1;i++){
            vec2 id=vec2(x0+float(i),y);
            vec2 rand=hash22(id+17.);
            vec2 rel=uv-vec2(id.x+shift,id.y*.76)-.022*(rand-.5);
            float r=length(rel);
            float size=.717+.018*rand.x;
            float coverage=1.-smoothstep(size-fw,size+fw,r);
            if(coverage<.001)continue;
            vec2 b=rel/max(r,.00001),t=vec2(-b.y,b.x);
            float seed=91.*rand.x;
            float grain=valueNoise(vec2(65.*r,seed)+.34*b)-.5;
            float track=valueNoise(vec2(26.*r,seed)+.12*b)-.5;
            grain*=1.-smoothstep(.65,2.,fw*65.);
            float grit=valueNoise(vec2(143.*r,seed)+b*1.03)-.5;
            float g=grain+.64*track+.66*grit*(1.-smoothstep(1.,3.1,fw*143.));
            float width=.088+.047*g+.012*rand.y;
            float slope=.105*g;
            float a=bell(dot(t,h)/width)*bell((dot(b,h)-slope)/.41);
            float c=bell(dot(t,k)/.144)*bell((dot(b,k)-slope)/.48);
            vec3 l=vec3(.87,.77,.67)*a*visibility+vec3(.65,.78,1.)*c;
            l=mix(vec3(.136),l,smoothstep(0.,.07+fw,r));
            l+=vec3(.045,.054,.068)+vec3(.11,.109,.104)*bell(length(h)/.32);
            l*=(1.+.71*g)*(.87+.24*rand.y);
            l*=.94+.17*bell((r-size+.018)/(.009+fw));
            color=mix(color,l,coverage);
        }
    }
    return color*(.86+.45*valueNoise(p*361.));
}
vec3 studio(vec3 r,vec3 p){
    vec3 d=normalize(r+.37*p);
    vec3 e=vec3(.018,.024,.034)+vec3(.19,.21,.25)*smoothstep(.14,.86,d.y);
    e+=vec3(2.76,2.38,1.94)*smoothstep(.91,.998,dot(r,key));
    e+=vec3(1.1,1.59,2.2)*smoothstep(.88,.96,dot(r,fill));
    e+=vec3(1.7,1.8,2.)*bell((d.y-.095)/.084)*(.6+.4*sin(9.*d.x+4.*d.z));
    e+=vec3(.48,.41,.34)*bell((d.y+.64)/.14);
    e+=vec3(1.3)*bell((d.x-.53)/.048)*smoothstep(-.5,.5,d.z);
    return e;
}
vec3 shade(vec3 p,vec3 n,vec3 v){
    bool floorHit=p.y<.0004;
    int m=identifyMaterial(p,n,floorHit);
    float az=.67*sin(phase+.585)-1.69;
    if(uLightMode==2)az+=1.48;
    if(uLightMode==3)az-=.87;
    key=normalize(vec3(cos(az),uLightMode>=2?.32:1.,sin(az))-.59*p);
    fill=normalize(vec3(-1.,.87,-.08)-.43*p);
    float vis=calcSoftShadow(p+n*.004,key,4.);
    float ao=calcAO(p,n);
    if(floorHit){
        float fabric=.7*valueNoise(p.xz*87.)+.3*valueNoise(p.xz*395.);
        float edge=max(length(p.xz)-1.24,0.);
        return vec3(.027,.033,.041)*(.62+fabric*.68)*(.18+.82*vis)*(.51+.49*smoothstep(0.,.17,edge));
    }
    if(m==MAT_MAINPLATE || m==MAT_BRIDGE_TOP){
        float pitch=mix(.152,.34,clamp(uOpen,0.,1.));
        bool top=m==MAT_BRIDGE_TOP;
        vec3 l=pearls(p.xz,v,vis,pitch*(top?1.:.81));
        return l*ao*ao*(.42+.58*vis)*(top?1.:.79);
    }
    vec2 q=p.xz-C_JEWEL;
    if(m==MAT_BLUED_STEEL)q=p.xz-(p.x>0.?C_SCREW1:C_SCREW2);
    if(m==MAT_BRASS_WHEEL)q=p.xz-C_WELL;
    float r=length(q);
    float lathe=valueNoise(vec2(r*389.,2.7))-.5;
    if(m==MAT_ANGLAGE && n.y<.9)lathe=valueNoise(vec2(p.y*446.,2.7))-.5;
    float polish=valueNoise(p.xz*418.+p.y*217.)-.5;
    if(m==MAT_BRASS_WHEEL)polish=lathe;
    vec3 b=vec3(q.x,0.,q.y)/max(r,.00001);
    n=normalize(n+.044*b*lathe*n.y);
    vec3 refl=studio(reflect(-v,n),p);
    float f=pow(clamp(1.-dot(n,v),0.,1.),5.);
    vec3 metal=vec3(.79,.82,.88);
    // Shadowed seat below the spokes.
    if(m==MAT_ANGLAGE && p.y<.035 && length(p.xz-C_WELL)<.23)
        return vec3(.028,.031,.038)*(.35+.65*vis)*(1.+.18*polish);
    if(m==MAT_BRASS_WHEEL)refl=refl*.54+vec3(.145);
    if(m==MAT_GOLD_CHATON)refl*=.74;
    if(m==MAT_GOLD_CHATON || m==MAT_BRASS_WHEEL){
        metal=vec3(.93,.398,.073);
        refl+=vec3(.82)*bell(dot(cross(b,vec3(0,1,0)),normalize(key+v))/.12)*max(0.,n.y);
    }
    if(m==MAT_BLUED_STEEL){
        metal=vec3(.012,.042,.23);
        float sweep=dot(reflect(-v,n),normalize(vec3(-.56,.94,-.86)));
        refl+=vec3(.52,.78,.97)*smoothstep(.81,.99,sweep);
        refl+=vec3(.48,.66,.87)*bell(dot(cross(b,vec3(0,1,0)),normalize(key+v))/.21)*max(n.y,0.);
        if(p.y<.193) refl*=.21;
    }
    if(m==MAT_RUBY){
        vec3 ray=refract(-v,n,1./1.77);
        float path=(p.y-.147)/max(-ray.y,.18);
        float back=length(q+path*ray.xz);
        vec3 body=exp(-path*vec3(16.,102.,54.))*(.21+2.7*bell((back-.093)/.021));
        return (body+refl*(.077+.923*f))*ao;
    }
    return mix(metal,vec3(1.),f)*(refl+.023)*ao*ao*(.34+.66*vis)*(1.+.31*lathe+.24*polish);
}
vec3 render(vec2 uv){
    vec3 target=uCamMode==1?vec3(.028,.19,-.213):vec3(0,.10,0);
    vec3 eye=normalize(vec3(.46,1.12,.94));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 ro=target+eye*4.+uv.x*right+uv.y*cross(eye,right);
    float t=(ro.y-.235)/eye.y;
    for(int i=0;i<96;i++){
        float d=mapScene(ro-eye*t);
        if(d<.00008)break;
        t+=d*.89;
    }
    vec3 p=ro-eye*t;
    vec3 c=shade(p,calcNormal(p),eye);
    c*=.89;
    return pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455))*.955;
}
void main(){
    phase=TAU*fract(uTime/3.);
    px=(uCamMode==1?.898:2.24)/uResolution.y;
    vec2 p=gl_FragCoord.xy-.5*uResolution;
    vec3 col=.5*(render((p+vec2(.21,.26))*px)+render((p-vec2(.21,.26))*px));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
