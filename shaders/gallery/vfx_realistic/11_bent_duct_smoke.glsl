#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-vfx-realistic-lib-11-bent-duct-smoke
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 11_bent_duct_smoke.glsl
// Physically grounded volumetric study: divergence-controlled smoke flowing
// through a transparent 90-degree borosilicate glass elbow duct with machined
// flanges and an interior metallic baffle inside the bend.
//
// Canonical Elbow-Duct Geometry (duct-local XY extruded along Z in [-0.30, 0.30]):
//   - World offset: DUCT_OFFSET = (0.0, 1.00, 0.0) resting on lab bench y = 0.0
//   - Bend center C = (-0.15, 0.15), centerline radius R_bend = 0.70
//   - Channel inner width W = 0.60 (r_in = 0.30, R_inner = 0.40, R_outer = 1.00)
//   - Glass wall thickness t_wall = 0.045, cross-section corner radius 0.055
//   - Inlet leg: horizontal along +x, x in [-0.91, -0.15], centerline y = -0.55
//   - Outlet leg: vertical along +y, y in [0.15, 0.91], centerline x = +0.55
//   - Interior baffle: anchored at outer wall (r = 1.00) at theta = -PI/4,
//     protruding radially inward to r = 0.70 (length 0.30, thickness 0.05)
//
// Controls:
//   - uTime: elapsed seconds, seamless 3.0s loop (hero sampled at t = 1.2)
//   - uOpen: 0.0 = enclosed transparent glass duct;
//            0.0..0.5 = opens front glass/flange/baffle cutaway along z = 0.06;
//            0.5..1.0 = thins smoke veil and overlays mean-flow
//                       streamlines & speed contours for flow inspection
//   - uLightMode: 0 = Hero studio-lab volumetric lighting
//                 1 = Neutral grayscale study (strict R == G == B)
//                 2 = Grazing raking key light
//                 3 = Strong backlit scattering rim light
//   - uCamMode:   0 = Hero framing (full elbow duct, bench & outlet plume)
//                 1 = ~2.5x Macro close-up on interior baffle tip & wake eddies
// ============================================================================

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

const vec3  DUCT_OFFSET = vec3(0.0, 1.00, 0.0);
const vec2  BEND_C      = vec2(-0.15, 0.15);
const float R_BEND      = 0.70;
const float W_HALF      = 0.30;
const float T_WALL      = 0.045;
const float CORNER_R    = 0.055;
const float S_BAFFLE    = 0.70 + 0.70 * (0.25 * PI); // ~1.24978
const float THETA_BAF   = -0.25 * PI;

// Opaque material IDs
const int MAT_BENCH   = 0;
const int MAT_FLANGE  = 1;
const int MAT_BAFFLE  = 2;
const int MAT_CRADLE  = 3;

// ----------------------------------------------------------------------------
// NaN-Safe Math & Hashing Utilities
// ----------------------------------------------------------------------------

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }

float safePow(float x, float e) {
    return pow(max(x, 1e-6), e);
}

vec3 safeNorm(vec3 v) {
    float l2 = dot(v, v);
    return l2 > 1e-12 ? v * inversesqrt(l2) : vec3(0.0, 1.0, 0.0);
}

mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

// David Hoskins — Hash without Sine (MIT)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

// Jorge Jimenez — Interleaved Gradient Noise
float ign(vec2 fragCoord) {
    vec3 magic = vec3(0.06711056, 0.00583715, 52.9829189);
    return fract(magic.z * fract(dot(fragCoord, magic.xy)));
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdRoundBox2(vec2 p, vec2 b, float r) {
    vec2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// Inigo Quilez rounded boxes; Narkowicz filmic curve below.
// All positions are duct local, with the bench at -1.
float cutZ, phase;
float crossDist(vec2 v){
    return (v.x>0. && v.y<0.) ? length(v)-.7 : max(v.x,-v.y)-.7;
}
float wall(vec3 p){
    return sdRoundBox2(vec2(crossDist(p.xy-BEND_C),p.z),vec2(.3),.055);
}
float shell(vec3 p){
    return max(max(-.81-p.x,p.y-.81),max(p.z-cutZ,abs(wall(p)-.0225)-.0225));
}
vec2 joinParts(vec2 a,vec2 b){return a.x<b.x?a:b;}
float hexagon(vec2 p){p=abs(p);return max(p.x,dot(p,vec2(.5,.8660254)));}
vec2 endCap(vec3 p){
    float bore=sdRoundBox2(p.xy,vec2(.3),.055);
    float outer=sdRoundBox2(p.xy,vec2(.42),.063);
    float plate=max(max(outer,abs(p.z-.86)-.05),-bore);
    plate=max(plate,max(outer,-bore)+abs(p.z-.86)-.041);
    plate=max(plate,min(.004-abs(p.z-.84),outer+.002));
    vec2 pin=abs(p.xy)-.354;
    float bolt=max(length(pin)-.031,abs(p.z-.924)-.014);
    bolt=max(bolt,length(pin)-.969+p.z);
    bolt=max(bolt,min(.015-hexagon(pin),p.z-.923));
    float gasket=max(max(outer+.044,-bore-.001),abs(p.z-.803)-.007);

    gasket=max(gasket,.045-bore);
    return joinParts(vec2(plate,1.),joinParts(vec2(bolt,2.),vec2(gasket,3.)));
}
vec2 parts(vec3 p){
    vec2 h=joinParts(endCap(vec3(p.y+.55,p.z,-p.x)),endCap(vec3(p.x-.55,p.z,p.y)));
    vec2 v=p.xy-BEND_C;
    vec2 b=vec2(v.x-v.y,v.x+v.y)*.70710678;
    float blade=sdRoundBox(vec3(b.x-.8375,b.y,p.z),vec3(.1625,.025,.30),.021);
    blade=max(blade,wall(p));
    h=joinParts(h,vec2(blade,4.));
    float shoe=sdRoundBox(vec3(b.x-1.061,b.y,p.z),vec3(.022,.071,.265),.011);
    h=joinParts(h,vec2(max(shoe,.045-wall(p)),1.));
    float base=sdRoundBox(p-vec3(-.23,-.988,0),vec3(.79,.012,.475),.007);
    float foot=sdRoundBox(p-vec3(-.86,-.973,0),vec3(.068,.003,.405),.004);
    float saddle=sdRoundBox(p-vec3(.061,-.873,0),vec3(.365,.103,.322),.014);
    float gap=wall(p)-.045;
    h=joinParts(h,vec2(min(base,max(saddle,.018-gap)),5.));
    h=joinParts(h,vec2(min(foot,max(saddle,-gap)),3.));
    h.x=max(h.x,p.z-cutZ);
    return h;
}
float distAt(vec3 p,bool glass){return glass?shell(p):parts(p).x;}
vec3 normalAt(vec3 p,bool glass){
    vec2 k=vec2(1,-1);
    float e=glass?.00075:.00165;
    return safeNorm(k.xyy*distAt(p+k.xyy*e,glass)+k.yyx*distAt(p+k.yyx*e,glass)
    +k.yxy*distAt(p+k.yxy*e,glass)+k.xxx*distAt(p+k.xxx*e,glass));
}
float strip(float x,float w,float r){return 1.-smoothstep(w,w+r,abs(x));}
vec3 studio(vec3 p,vec3 r,float blur){
    vec3 a=r+.28*p;
    if(uLightMode==2)a.xy=rot2(1.16)*a.xy;
    if(uLightMode==3)a.z=-a.z;
    vec3 c=vec3(.021,.035,.048)+vec3(.07,.094,.115)*sat(r.y+.3);
    c+=vec3(4.6,5.1,6.)*strip(a.y-.81,.105,blur)*strip(a.x+.35,.73,blur);
    c+=vec3(2.,3.6,5.)*strip(a.x-.82,.055,blur)*strip(a.y,.77,blur);
    c+=vec3(5.,3.4,1.9)*strip(a.x+.86,.055,blur)*strip(a.y-.08,.54,blur);
    c+=vec3(.86,1.1,1.45)*strip(a.y+.46,.032,blur);
    c+=vec3(1.1,1.35,1.5)*strip(a.x+.55,.026,blur)*strip(a.y-.27,.37,blur);
    if(uLightMode==3)c+=vec3(1.2,.94,.7)*smoothstep(.25,.95,a.z);
    return c;
}
vec3 bench(vec3 p){
    float d=sdRoundBox2(p.xz+vec2(.23,0),vec2(.79,.475),.02);
    float ao=.12+.88*smoothstep(-.02,.19,d);
    float shadow=exp(-5.*sq(p.z-.05)-1.35*sq(p.x+.02));
    float pool=exp(-.41*sq(p.x+1.3)-.32*sq(p.z+1.3));
    float grit=.84+.12*noise2(p.xz*13.)+.13*noise2(p.xz*222.);
    return mix(vec3(.009,.016,.026),vec3(.077,.102,.132),pool)*grit*ao*(1.-.82*shadow);
}
vec3 metal(vec3 p,vec3 rd,float id){
    vec3 n=normalAt(p,false);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float t=.011*float(i*i);
        ao-=.21*sat(1.-parts(p+n*t).x/t);
    }
    vec2 uv=p.xy+p.z*vec2(.73,.44);
    float grain=noise2(uv*390.)-.5;
    float brush=noise2(vec2((p.y>.6?p.y:p.x)*287.,p.z*8.))-.5;
    vec3 tint=id==4.?vec3(.86,.356,.085):id==5.?vec3(.135,.18,.21):id==3.?vec3(.025):vec3(.52,.59,.65);
    vec3 r=reflect(rd,safeNorm(n+vec3(.04*grain,.035*brush,0)));
    vec3 c=studio(p,r,id==2.?.053:.16);
    if(id==1.)c*=.57+.24*smoothstep(-.55,.45,p.y)+.18*cos(6.*p.z+3.*p.y);
    c+=vec3(.23,.26,.285)*sat(n.y+.4)*(.55+.45*cos(7.*p.x+4.*p.y));
    return (.009+tint*c*(1.+.23*grain+.24*brush))*ao*ao;
}
// Periodic lattice along the material travel coordinate.
float field(vec3 x,float period){
    vec3 a=floor(x),u=x-a;u=u*u*(3.-2.*u);
    vec2 s=mod(a.x+vec2(0,1),period);
    vec3 i=vec3(s.x,a.yz),j=vec3(s.y,a.yz);
    vec3 y=vec3(0,1,0),z=vec3(0,0,1);
    return mix(mix(mix(hash13(i),hash13(j),u.x),mix(hash13(i+y),hash13(j+y),u.x),u.y),
               mix(mix(hash13(i+z),hash13(j+z),u.x),mix(hash13(i+y+z),hash13(j+y+z),u.x),u.y),u.z)-.5;
}
vec2 frame(vec2 v){
    if(v.x<=0.)return vec2(.7+v.x,.7+v.y);
    if(v.y>=0.)return vec2(1.7995574+v.y,.7-v.x);
    return vec2(.7+.7*atan(v.x,-v.y),.7-length(v));
}
float pinch(float s){
    return smoothstep(.64,1.245,s)*(1.-smoothstep(1.27,2.17,s));
}
// Integrate available channel width to advance faster across the restriction.
float rampArea(float x,float w){
    float u=clamp(x/w,0.,1.);
    return w*u*u*u*(1.-.5*u)+max(x-w,0.);
}
float travel(float s){
    return s-(.338/.6)*(rampArea(s-.64,.605)-rampArea(s-1.27,.90));
}
float smoke(vec3 p,out float psi,out float speed){
    psi=0.;speed=0.;
    float h=max(p.y-.91,0.);
    float mask=smoothstep(-.91,-.77,p.x)*smoothstep(0.,.012,cutZ-p.z);
    mask*=1.-smoothstep(.02,.574,h);
    float d=wall(p);
    mask*=1.-smoothstep(-.045,.0,d-.42*h);
    if(mask<=.0001)return 0.;
    vec2 f=frame(p.xy-BEND_C);
    vec2 fromC=p.xy-BEND_C;
    float bladeD=length(vec2(dot(fromC,vec2(.70710678,-.70710678))-clamp(dot(fromC,vec2(.70710678,-.70710678)),.7,1.),dot(fromC,vec2(.70710678))))-.025;
    mask*=smoothstep(.0,.017,bladeD);
    float k=pinch(f.x),width=.6-.338*k;
    float y=f.y+.3-.338*k;
    psi=y/width;speed=.6/width;
    float a=travel(f.x)-1.92*phase;
    float wake=smoothstep(1.24,1.65,f.x);
    float z=p.z;
    y+=h*.24*sin((TAU*2./1.92)*a);
    for(int i=0;i<3;i++){
        float t=fract(phase+float(i)/3.);
        vec2 dp=vec2(f.x-1.24-1.88*t,y+.044-.035*sin(8.*t+9.*z));
        float r=.08+.11*t;
        float angle=5.2*smoothstep(0.,.12,t)*(1.-smoothstep(.74,1.,t))*exp(-dot(dp,dp)/(r*r));
        vec2 delta=rot2(-angle)*dp-dp;
        y+=delta.y;a+=delta.x;
    }
    vec3 q=vec3(a*4.1666667,y/width*3.,z*6.);
    float m=.44+.89*wake+1.3*h;
    q.z*=.46;
    q.y+=.185*sin(1.5707963*q.x+.65*q.y+q.z);
    q.y+=.078*sin(3.926991*q.x-1.6*q.y+2.*q.z);
    q.y+=.19*sin(4.*q.y+2.35619449*q.x+q.z);
    q.yz+=m*vec2(field(q+3.,8.),field(q-6.,8.));
    q+=.32*vec3(field(q*2.,16.),field(q*2.+11.,16.),field(q*2.-4.,16.));
    float n=field(q*2.+.35,16.)+.52*field(q*4.,32.)+.26*field(q*8.,64.)+.12*field(q*16.,128.);
    float v=q.y/3.+n*.088;
    float sub=field(q*12.+4.,96.);
    v+=.014*sub;
    float sheet=.71*exp(-sq((v-.48)/.137))+1.22*exp(-sq((v-.25)/.037))+.56*exp(-sq((v-.725)/.029));
    float veil=.65*exp(-sq((v-.135)/.023))+.35*exp(-sq((v-.607)/.016));
    float density=(sheet+veil)*smoothstep(-.26,.37,n+.11)*exp(-sq((z-.041*sin(q.x*1.5707963))/(.098+.083*h)));
    // A trapped shear eddy entrains tracer along the downstream face.
    vec2 lee=f-vec2(1.405,-.127);
    float radius=length(lee);
    vec2 curl=rot2(6.8*exp(-sq(radius/.129))-.68*sin(TAU*phase))*lee;
    float plume=field(vec3(curl*17.,z*7.),12.);
    float entrain=exp(-sq((curl.x+.031+.041*plume)/.023)-sq(z/.089)-sq(radius/.145));
    density+=.51*entrain*smoothstep(-.11,.021,curl.y+.16*plume);
    return mask*density;
}
vec3 shade(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(.24,.12,1.):vec3(-.34,.265,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 rd=-eye;
    vec3 ro=(macro?vec3(.36,-.15,0):vec3(-.045,.208,0))+eye*4.+(uv.x*right+uv.y*up)*(macro?1.04:2.94);
    float floorT=(-1.-ro.y)/rd.y;
    float nearT=(.49-ro.z)/rd.z,farT=min(floorT,(-.51-ro.z)/rd.z);
    vec3 color=bench(ro+rd*floorT);
    float t=nearT;
    for(int i=0;i<110;i++){
        if(t>farT)break;
        vec3 p=ro+t*rd;vec2 hit=parts(p);
        if(hit.x<.00038){color=metal(p,rd,hit.y);farT=t;break;}
        t+=hit.x*.91;
    }
    vec3 glint=vec3(0),tint=vec3(1);
    t=nearT;
    for(int i=0;i<90;i++){
        if(t>farT)break;
        vec3 p=ro+rd*t;
        float g=shell(p);
        if(g<.00033){
            vec3 n=normalAt(p,true);
            float cosI=sat(dot(n,eye));
            float fres=.063+.937*safePow(1.-cosI,5.);
            float edge=smoothstep(.222,.3,abs(crossDist(p.xy-BEND_C)));
            float caustic=exp(-sq((abs(crossDist(p.xy-BEND_C))-.332)/.009));
            glint=studio(p,reflect(rd,n),.046)*fres+edge*vec3(.002,.016,.019)*(.74+.33*cos(5.*p.x+4.*p.y));
            glint+=vec3(.03,.12,.122)*caustic*(.5+.49*sin(8.*p.y-3.*p.x));
            tint=exp(-vec3(.88,.32,.22)*(.105+edge*1.2))*(1.-fres);
            if(p.z<-.2){color=color*tint+glint;tint=vec3(1);glint=vec3(0);}
            break;
        }
        t+=g*.96;
    }
    // Return reflection from the far face and rounded rear corners.
    float back=(-.345-ro.z)/rd.z;
    if(back<farT&&t<back-.06){
        vec3 b=ro+back*rd;
        float x=crossDist(b.xy-BEND_C);
        if(abs(x)<.345&&b.x>-.81&&b.y<.81){
            float bevel=smoothstep(.225,.345,abs(x));
            vec2 n=safeNorm(vec3(max(b.x+.15,0.),min(b.y-.15,0.),0.)).xy;
            vec3 bn=safeNorm(vec3(n*sign(x)*bevel,-1.+bevel));
            vec3 refl=studio(b,reflect(rd,bn),.033);
            color=mix(color,color*vec3(.42,.84,.82)+vec3(.0,.023,.03),bevel);
            color+=refl*(.016+.18*bevel)+vec3(.2,.33,.33)*strip(abs(x)-.299,.0015,.004);
        }
    }
    nearT=max(nearT,(.297-ro.z)/rd.z);
    farT=min(farT,(-.297-ro.z)/rd.z);
    float stepSize=(farT-nearT)/122.;
    float offset=.5+.25*(ign(gl_FragCoord.xy)-.5);
    float T=1.;vec3 sum=vec3(0);
    float overlay=smoothstep(.5,1.,uOpen);
    vec3 key=normalize(uLightMode==2?vec3(-1,.15,.08):uLightMode==3?vec3(.1,.2,-1):vec3(-.62,.84,-.47));
    for(int i=0;i<122;i++){
        if(T<.02||stepSize<=0.)break;
        vec3 p=ro+rd*(nearT+stepSize*(float(i)+offset));
        float psi,speed;float rho=smoke(p,psi,speed);
        if(rho>.002){
            float l,s;
            float tau=.95*smoke(p+key*.046,l,s)+2.1*smoke(p+key*.143,l,s);
            float sh=exp(-tau);
            vec3 src=vec3(.066,.113,.181)+vec3(1.09,1.18,1.29)*sh*(uLightMode==3?2.:1.);
            float absorb=1.-exp(-9.*rho*stepSize*(1.-.7*overlay));
            sum+=T*absorb*src; T*=1.-absorb;
        }
        if(overlay>0.&&abs(p.z)<.016&&psi>.02&&psi<.98&&p.y<.91){
            float line=strip(fract(psi*7.+.5)-.5,.018,.052);
            float tracer=.4+.6*safePow(.5+.5*cos(TAU*(travel(frame(p.xy-BEND_C).x)*4.16666667-8.*phase)),3.);
            sum+=tracer*T*overlay*mix(vec3(.04,.68,.95),vec3(1,.32,.03),sat(speed-1.))*line*stepSize*32.;
        }
    }
    return (sum+T*color)*tint+glint;
}
void main(){
    cutZ=mix(.51,.06,smoothstep(.02,.5,uOpen));phase=fract(uTime/3.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 dx=vec2(.24,.19)/uResolution.y;vec3 c=.5*(shade(uv+dx)+shade(uv-dx));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),.0006,.985),vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
