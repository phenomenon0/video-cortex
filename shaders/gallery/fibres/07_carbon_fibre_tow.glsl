#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-fibres-lib-07-carbon-fibre-tow
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;
precision highp int;
uniform int uLightMode,uCamMode;
uniform vec2  uResolution;
uniform float uTime;
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uInternalLight;
uniform float uExposure;
uniform int   uLightMask;
uniform float uSeed;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}
vec3 hash31(float p) {
    vec3 p3 = fract(vec3(p) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}
struct LightRig {
    vec3 keyDir;  vec3 keyCol;
    vec3 fillDir; vec3 fillCol;
    vec3 rimDir;  vec3 rimCol;
};

LightRig getLightRig() {
    LightRig rig;
    float mKey  = ((uLightMask & 1) != 0) ? 1.0 : 0.0;
    float mFill = ((uLightMask & 2) != 0) ? 1.0 : 0.0;
    float mRim  = ((uLightMask & 4) != 0) ? 1.0 : 0.0;
    float rimBoost = clamp(uInternalLight, 0.0, 2.0);

    if (uLightMode==0 && uLightPreset == 1) {
        // Front / Key: crisp cross-tow sheen band centered on the mid-twist
        rig.keyDir  = normalize(vec3(0.28, 0.62, 0.73));
        rig.keyCol  = vec3(1.00, 0.98, 0.96) * 3.6 * mKey;
        rig.fillDir = normalize(vec3(-0.68, 0.32, 0.66));
        rig.fillCol = vec3(0.55, 0.68, 0.88) * 0.55 * mFill;
        rig.rimDir  = normalize(vec3(0.0, 0.2, -1.0));
        rig.rimCol  = vec3(0.0);
    } else if (uLightMode==2 || uLightPreset == 2) {
        // Grazing / Raking: light crosses along the tow length -> dramatic shift of gloss band!
        rig.keyDir  = normalize(vec3(0.94, 0.24, 0.24));
        rig.keyCol  = vec3(1.00, 0.94, 0.86) * 4.2 * mKey;
        rig.fillDir = normalize(vec3(-0.75, 0.35, 0.55));
        rig.fillCol = vec3(0.42, 0.56, 0.78) * 0.35 * mFill;
        rig.rimDir  = normalize(vec3(-0.88, 0.22, -0.42));
        rig.rimCol  = vec3(0.85, 0.92, 1.00) * 0.65 * mRim;
    } else if (uLightMode==3 || uLightPreset == 3) {
        // Backlit: dark graphite silhouette with bright steel-silver grazing rim on twisted edges & split ends
        rig.keyDir  = normalize(vec3(-0.20, 0.42, -0.88));
        rig.keyCol  = vec3(0.95, 0.98, 1.00) * (3.8 + 1.4 * rimBoost) * mKey;
        rig.fillDir = normalize(vec3(0.35, 0.35, 0.86));
        rig.fillCol = vec3(0.45, 0.56, 0.72) * 0.30 * mFill;
        rig.rimDir  = normalize(vec3(0.42, -0.25, -0.87));
        rig.rimCol  = vec3(0.92, 0.95, 1.00) * (1.8 + 0.9 * rimBoost) * mRim;
    } else if (uLightPreset == 4) {
        vec3 ld = length(uLightDir) > 0.01 ? normalize(uLightDir) : normalize(vec3(0.35, 0.6, 0.7));
        rig.keyDir  = ld;
        rig.keyCol  = vec3(1.00, 0.98, 0.96) * 3.8 * mKey;
        rig.fillDir = normalize(vec3(-ld.x, 0.38, 0.58));
        rig.fillCol = vec3(0.50, 0.64, 0.86) * 0.45 * mFill;
        rig.rimDir  = normalize(vec3(-ld.x * 0.5, 0.35, -0.85));
        rig.rimCol  = vec3(0.90, 0.95, 1.00) * (1.4 * rimBoost) * mRim;
    } else {
        // Hero: cool-white overhead-front key + opposite steel rim to reveal twist & split ends
        rig.keyDir  = normalize(vec3(0.38, 0.66, 0.64));
        rig.keyCol  = vec3(1.00, 0.97, 0.94) * 3.5 * mKey;
        rig.fillDir = normalize(vec3(-0.72, 0.25, 0.64));
        rig.fillCol = vec3(0.48, 0.62, 0.86) * 0.48 * mFill;
        rig.rimDir  = normalize(vec3(-0.32, 0.48, -0.82));
        rig.rimCol  = vec3(0.88, 0.94, 1.00) * (2.2 + 1.2 * rimBoost) * mRim;
    }
    return rig;
}

vec3 acesToneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// PAN carbon tow. Each curve represents a narrow packet of parallel filaments.
// Axis x lies along the sample. Positive y across the ribbon, z toward viewer.
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float x){return x*x;}

struct Strand { float w,h,endX; vec2 spread,loose; float id; };
Strand packet(int i){
    float id=float(i);
    vec3 a=hash31(id+4.7+uSeed*11.), b=hash31(id*1.72+8.2+uSeed);
    float w=(float(i%160)+.5-80.+.36*(a.x-.5))*.004;
    float h=(float(i/160)-1.)*.006+.003*(a.y-.5);
    float group=floor((w+.32)*12.+.15*sin(w*32.));
    vec3 g=hash31(group+18.31+uSeed);
    float fly=smoothstep(.85,1.,b.x);
    vec2 spread=vec2(w*.76+.16*(g.x-.5),.28*(g.y-.5));
    vec2 loose=(b.yz-.5)*(.061+.45*fly);
    return Strand(w,h,.97+.30*g.z+.25*(a.z-.5)+.11*fly,spread,loose,id);
}
vec2 path(Strand f,float x){
    float u=max(x+1.10,0.);
    float bend=smoothstep(-1.10,.67,x);
    float twist=1.85-1.62*bend;
    float release=max(0.,x+.32);
    float fan=release*release*.43;
    float wav=sin(u*5.+f.w*31.)*.006+sin(u*8.+f.w*85.)*.0031;
    vec2 wh=vec2(f.w,f.h+wav*smoothstep(0.,.45,u))+fan*f.spread+sq(u*.42)*f.loose;
    return rot(twist)*wh+vec2(.064*(cos(u*3.2)-1.),.132*(1.-cos(u*3.)));
}
float tape(vec3 p){
    vec2 q=rot(-1.85)*p.yz;
    vec3 d=abs(vec3(p.x+1.21,q))-vec3(.099,.318,.012);
    return length(max(d,0.))+min(0.,max(d.x,max(d.y,d.z)))-.013;
}
vec3 tapeNormal(vec3 p){
    vec2 e=vec2(.0003,-.0003);
    return normalize(e.xyy*tape(p+e.xyy)+e.yyx*tape(p+e.yyx)+e.yxy*tape(p+e.yxy)+e.xxx*tape(p+e.xxx));
}
// Longitudinal Gaussian reflection (Kajiya-Kay / Marschner), with
// broad scattering pedestal and narrower glint from the sizing.
vec3 reflectPacket(vec3 T, vec3 V, vec3 L, vec3 energy,float r){
    vec3 H=(L+V)/max(length(L+V),.0001);
    float d=dot(T,H);
    float f=.18+.82*pow(clamp(1.-dot(V,H),0.,1.),5.);
    float lobe=exp(-sq(d/(.046+.046*r)))+.11*exp(-sq(d/.17));
    return energy*(.0019+f*lobe)*sqrt(max(0.,1.-sq(dot(T,L))));
}
vec3 shadeCarbon(vec3 T,vec3 V,float id,float ao,LightRig rig){
    float r=hash11(id*3.37+uSeed);
    vec3 col=reflectPacket(T,V,rig.keyDir,rig.keyCol,r)
        +reflectPacket(T,V,rig.fillDir,rig.fillCol,r)
        +reflectPacket(T,V,rig.rimDir,rig.rimCol,r);
    return vec3(.002,.0024,.003)+ao*vec3(.88,.95,1.07)*(.10+.76*r)*col;
}
void main(){
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    bool fallback=length(uCamPos)<.001;
    vec3 ro=fallback?vec3(.3,1.05,3.45):uCamPos;
    vec3 target=fallback?vec3(.08,0.,0.):uCamTarget;
    if(uCamMode==1) target+=vec3(.29,.03,.13);
    vec3 fw=normalize(target-ro);
    vec3 right=normalize(cross(fw,abs(fw.y)>.999?vec3(0,0,1):vec3(0,1,0)));
    float scale=2.*tan(radians(uCamFov>1.?uCamFov:35.)*.5)/(uCamMode==1?2.4:1.);
    vec3 rd=normalize(fw+scale*(uv.x*right+uv.y*cross(right,fw)));
    float phase=TAU*fract(uTime/3.);
    LightRig rig=getLightRig();
    if(fallback && uLightMask==0){
        rig.keyCol=vec3(3.5,3.4,3.3);rig.fillCol=vec3(.23,.30,.4);rig.rimCol=vec3(2.,2.2,2.5);
    }
    if(uLightPreset==0 && uLightMode<2)
        rig.keyDir=normalize(vec3(.81*sin(phase-.75),.61+.32*cos(phase),.75));
    mat2 turn=rot(-.36);
    ro*=1.085; // model scale
    ro.xy=turn*ro.xy;rd.xy=turn*rd.xy;
    rig.keyDir.xy=turn*rig.keyDir.xy;
    rig.fillDir.xy=turn*rig.fillDir.xy;
    rig.rimDir.xy=turn*rig.rimDir.xy;
    vec3 bg=mix(vec3(.032,.042,.054),vec3(.26,.255,.24),exp(-2.5*dot(uv-vec2(.28,.28),uv-vec2(.28,.28))));
    vec3 col=bg;
    float depth=100.,chosen=-1.,alpha=0.;
    vec3 axis=vec3(0);
    float t=0.;
    for(int k=0;k<55;k++){
        vec3 p=ro+t*rd;
        float d=tape(p);
        if(d<.0001){
            vec3 n=tapeNormal(p);
            float grain=hash11(floor(p.x*670.)+floor(p.y*750.)*1.93);
            float nl=max(0.,dot(n,rig.keyDir));
            col=vec3(.86,.91,.98)*(.009+.002*grain+.013*max(0.,dot(n,rig.fillDir))+(.015+.009*grain)*nl+.13*pow(max(0.,dot(reflect(rd,n),rig.keyDir)),18.));
            depth=t;chosen=550.;axis=n;alpha=1.;break;
        }
        t+=d;if(t>10.)break;
    }
    vec4 depths=vec4(depth);
    vec4 red=vec4(col.r),green=vec4(col.g),blue=vec4(col.b);
    float inv=1./max(.00001,dot(rd.yz,rd.yz));
    float base=-dot(ro.yz,rd.yz)*inv;
    vec2 offset=ro.yz+rd.yz*base;
    float x0=ro.x+rd.x*base;
    if(length(offset)<1.5 && abs(x0)<1.6+1.5*abs(rd.x)*sqrt(inv)){
        for(int i=0;i<480;i++){
            Strand f=packet(i);
            float x=clamp(x0,-1.21,f.endX);
            for(int k=0;k<3;k++){
                vec2 q=path(f,x);
                x=clamp(x0+dot(q,rd.yz)*inv*rd.x,-1.21,f.endX);
            }
            vec3 c=vec3(x,path(f,x));
            vec3 T=normalize(vec3(.002,path(f,x+.001)-path(f,x-.001)));
            vec3 normal=cross(T,rd);
            float ds=dot(c-ro,normal)/max(length(normal),.00001);
            float px=scale*length(c-ro)/uResolution.y;
            float radius=.0021*(1.-.61*smoothstep(.64,f.endX,x));
            if(abs(ds)>radius+px)continue;
            float dt=dot(rd,T);
            float s=clamp(dot(c-ro,rd*dt-T)/max(1.-dt*dt,.00001),(-1.21-x)/T.x,(f.endX-x)/T.x);
            vec3 delta=c-ro+T*s;
            float z=dot(delta,rd);
            if(all(greaterThan(vec4(z),depths)) || z<0.)continue;
            vec3 error=delta-z*rd;
            vec2 screen=vec2(dot(error,vec3(turn*right.xy,right.z)),dot(error,vec3(turn*cross(right,fw).xy,cross(right,fw).z)));
            vec2 n=screen/max(length(screen),1.e-8);
            vec4 d=length(error)+px*(n.x*vec4(-.375,.125,-.125,.375)+n.y*vec4(-.125,-.375,.375,.125));
            vec4 cov=(1.-smoothstep(vec4(radius-.38*px),vec4(radius+.38*px),abs(d)))*step(vec4(z),depths);
            if(max(max(cov.x,cov.y),max(cov.z,cov.w))<.001)continue;
            float ao=(.42+.58*smoothstep(-1.1,-.97,x))*(.49+.51*smoothstep(-.008,.006,f.h));
            // Higher packing density shields the lower layers until the fan opens.
            ao*=mix(.61+.39*smoothstep(-.009,.009,f.h),1.,smoothstep(.12,.94,x));
            vec3 lit=shadeCarbon(T,-rd,f.id,ao,rig);
            // Resolve curvature of the packet and the dark narrow contact edges.
            vec4 side=clamp((ds<0.?-d:d)/max(radius,.42*px),-1.,1.);
            vec4 gloss=.32+.68*sqrt(max(vec4(0.),1.-side*side));
            float shift=.56*dot(normal,rig.keyDir)/max(.0001,length(normal));
            gloss+=.48*exp(-24.*(side-shift)*(side-shift));
            red=mix(red,lit.r*gloss,cov);
            green=mix(green,lit.g*gloss,cov);
            blue=mix(blue,lit.b*gloss,cov);
            depths=mix(depths,vec4(z),step(vec4(.86),cov));
            if(z<depth){depth=z;chosen=f.id;axis=T;alpha=dot(cov,vec4(.25));}
        }
    }
    col=vec3(dot(red,vec4(.25)),dot(green,vec4(.25)),dot(blue,vec4(.25)));
    col=pow(acesToneMap(max(col,0.)*(uExposure>.05?uExposure:1.)),vec3(1./2.2));
    if(uDebugMode==1)col=chosen<0.?vec3(.05):axis*.5+.5;
    if(uDebugMode==2)col=chosen<0.?vec3(.04):hash31(chosen+1.);
    if(uDebugMode==3)col=vec3(alpha,chosen>=0.?abs(dot(axis,rig.keyDir)):0.,.12);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
