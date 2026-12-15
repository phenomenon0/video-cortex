#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-06-closed-end-compression-spring
// Closed-end compression spring | ground seats and variable end pitch
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uLightMode, uCamMode;
vec3 lamp;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
float fast;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., ALLOY=4., RUBBER=5., ENAMEL=6., GROUND=7., POLISHED=8.;
float pixel;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float azimuth(vec2 p){return atan(p.y,p.x+1.e-8);}
float squared(float v){return v*v;}
float box2(vec2 p,vec2 b){vec2 v=abs(p)-b;return length(max(v,0.))+min(max(v.x,v.y),0.);}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
const float ROLL=0.700;
const vec3 CAMERA=vec3(2.45,-3.2,1.79),TARGET=vec3(0,0,.70);
const vec3 BOUNDS_MIN=vec3(-1.54,-.73,0.),BOUNDS_MAX=vec3(1.54,.73,1.43);
const vec2 FRAME=vec2(3.74,2.55);
const vec3 FLOOR_TINT=vec3(.209,.231,.207);
const float turns=7.75,coil=.596,wire=.102,slow=.198;
float axial(float t){
    return -1.469+.5*(.442-fast)*(turns-2.)+slow*t+(fast-slow)*(max(t-1.,0.)-max(t-(turns-1.),0.));
}
vec2 scene(vec3 p){
    p.z-=coil+wire;
    float angle=azimuth(p.yz)/TAU;
    // Find the nearest point on each neighbouring continuous helical turn.
    float guess=1.+(p.x-axial(1.))/fast;
    if(p.x<axial(1.))guess=(p.x-axial(0.))/slow;
    if(p.x>axial(turns-1.))guess=turns-1.+(p.x-axial(turns-1.))/slow;
    // Beyond a moving seat, keep the last complete turn in the search.
    // Otherwise all three samples can collapse onto the same wire tip.
    guess=clamp(guess,0.,turns);
    float winding=floor(guess-angle+.5);
    float d=5.;
    for(int k=-1;k<=1;k++){
        float t=clamp(winding+angle+float(k),0.,turns);
        float speed=(t<1. || t>turns-1.)?slow:fast;
        // One tangent projection removes the axial error of the polar estimate.
        vec3 tangent=vec3(speed,TAU*coil*vec2(-sin(TAU*t),cos(TAU*t)));
        vec3 centre=vec3(axial(t),coil*vec2(cos(TAU*t),sin(TAU*t)));
        t=clamp(t+dot(p-centre,tangent)/dot(tangent,tangent),0.,turns);
        centre=vec3(axial(t),coil*vec2(cos(TAU*t),sin(TAU*t)));
        d=min(d,length(p-centre)-wire);
    }
    float seat=max(axial(0.)+.040-p.x,p.x-axial(turns)+.040);
    // Ease the arris of the ground land.
    float fillet=max(.009-abs(d-seat),0.);
    return vec2(max(d,seat)+fillet*fillet/.036,seat>d-.002?STEEL:OXIDE);
}
float toolPhase(vec3 p,float m){return m==STEEL?(p.y+p.z*.22)*228.:p.x*97.+azimuth(p.yz-vec2(0,coil+wire))*26.;}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}

float grit(vec2 q){
    uvec2 i=uvec2(ivec2(q));
    uint x=i.x*1597334677u+i.y*3812015801u;
    x=(x^(x>>16))*2246822519u;
    x=(x^(x>>13))*3266489917u;
    return float(x^(x>>16))*(1./4294967296.);
}
float field(vec2 q){
    vec2 i=floor(q),f=fract(q);
    f=f*f*(3.-2.*f);
    return mix(mix(grit(i),grit(i+vec2(1,0)),f.x),
               mix(grit(i+vec2(0,1)),grit(i+1.),f.x),f.y)-.5;
}
vec3 studio(vec3 r,float rough){
    float b=.032+rough*rough*1.6;
    vec3 c=mix(vec3(.042,.044,.04),vec3(.13,.19,.27),smoothstep(-.18,.94,r.z));
    c*=1.-.88*card(r,vec3(.35,-.8,.25),vec2(1.2,.49),b);
    c+=vec3(4.5,4.05,3.6)*card(r,lamp,vec2(1.04,.245),b);
    c+=vec3(1.62,2.05,2.58)*card(r,vec3(.56,.76,.73),vec2(.16,1.35),b);
    c+=vec3(1.45,1.7,2.)*card(r,vec3(-.74,.36,.28),vec2(.115,1.1),b);
    c+=vec3(1.26,1.05,.84)*card(r,vec3(.15,-1.,.03),vec2(1.2,.075),b);
    c+=vec3(.32,.38,.45)*exp(-squared((r.z+.32)/(.08+b)));
    c+=vec3(.42,.46,.50)*card(r,vec3(-.7,-.7,-.54),vec2(1.2,.095),b);
    return c;
}
vec3 normalAt(vec3 p){
    const vec2 e=vec2(.0011,0.);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,
        scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
float visibility(vec3 p){
    vec3 light=lamp;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,2.9*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return smoothstep(-.04,1.,shadow);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.68,.35,.11);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,lamp),0.);
            vec3 bounce=albedo*(.16+.35*key+.45*studio(reflect(ray,n),.38));
            return mix(environment,bounce,.78*(1.-smoothstep(.35,1.35,t)));
        }
        t+=max(.004,h.x*.87);
        if(t>1.35)break;
    }
    return environment;
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=TARGET+(uCamMode==1?vec3(1.06-.5*(.442-fast)*(turns-2.),-.21,.09):vec3(0))+eye*6.5+right*uv.x+up*uv.y;
    vec3 ray=-eye;
    float floorT=-origin.z/ray.z;
    // Slab intersection bounds both the primary march and the empty background.
    // Enter just outside the moving end faces, even at full compression.
    vec3 lower=BOUNDS_MIN,upper=BOUNDS_MAX;
    lower.x=axial(0.)+.036;
    upper.x=axial(turns)-.036;
    vec3 a=(lower-origin)/ray,b=(upper-origin)/ray;
    vec3 enter=min(a,b),leave=max(a,b);
    float t=max(0.,max(enter.x,max(enter.y,enter.z)));
    float stop=min(floorT,min(leave.x,min(leave.y,leave.z)));
    vec2 hit=vec2(1.,0.);
    for(int k=0;k<140;k++){
        if(t>stop)break;
        hit=scene(origin+ray*t);
        if(hit.x<.00065)break;
        t+=max(hit.x*.85,.0003);
    }
    bool object=t<=stop && hit.x<.00065;
    vec3 p=origin+ray*(object?t:floorT);
    vec3 n=object?normalAt(p):vec3(0,0,1);
    float shadow=visibility(p+n*.004);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.055*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.22/float(j));
    }
    ao=clamp(ao,.32,1.);
    float key=max(0.,dot(n,lamp));

    if(!object){
        vec2 q=turn(.51)*p.xy;
        float textureLevel=.26*field(q*4.)+.16*field(q*24.)+.14*field(q*153.)
                          +.12*field(q*vec2(6.,286.));
        // Shallow scoring of the work surface.
        vec2 score=turn(-.84)*q;
        float nick=field(score*vec2(.85,43.));
        textureLevel+=.19*smoothstep(.31,.46,nick)+.095*field(q*343.);
        float contact=scene(p).x;
        float pool=exp(-.135*dot(p.xy+vec2(.7,.85),p.xy+vec2(.7,.85)));
        vec3 bench=vec3(.079,.095,.092)*(.34+.92*pool)*(1.+textureLevel);
        return exposure(bench*(.28+.72*shadow)*ao*mix(.24,1.,smoothstep(0.,.21,contact)));
    }

    // Local frame of the drawn wire. Index the winding from the axial pitch.
    vec2 yz=p.yz-vec2(0,coil+wire);
    vec3 radial=vec3(0,normalize(yz));
    float angle=azimuth(yz)/TAU;
    float index=1.+(p.x-axial(1.))/fast;
    index+=min(0.,p.x-axial(1.))*(1./slow-1./fast)
          +max(0.,p.x-axial(turns-1.))*(1./slow-1./fast);
    float tWire=angle+floor(index-angle+.5);
    float pitch=tWire<1.||tWire>turns-1.?slow:fast;
    vec3 along=normalize(vec3(pitch,TAU*coil*vec2(-radial.z,radial.y)));
    vec3 across=cross(radial,along);
    float side=(p.x-axial(tWire))*across.x;
    float roll=atan(side,length(yz)-coil+1.e-7);
    float run=tWire*TAU*coil+(p.x-axial(tWire))*along.x;
    vec2 uvWire=vec2(run,wire*roll);
    float fine=1.-smoothstep(.45,1.55,pixel*255.);
    float draw=field(uvWire*vec2(5.,115.))+.72*fine*field(uvWire*vec2(14.,255.));
    float peen=field(uvWire*179.);
    float oxide=field(uvWire*vec2(2.2,11.))+.45*field(uvWire*39.);
    float wear=smoothstep(.18,.56,oxide+.18*draw+.16*peen);
    vec3 tint=mix(vec3(.144,.18,.215),vec3(.29,.25,.19),wear*.73);
    float rough=.285+.070*draw+.052*peen+.060*oxide;
    vec3 slope=cross(n,along)*(.032*draw+.025*peen)+along*.024*field(uvWire*211.);
    float grain=1.+.42*draw+.22*peen+.12*oxide;
    // The face grinder leaves shallow arcs across the exposed crescent.
    float seat=max(axial(0.)+.040-p.x,p.x-axial(turns)+.040);
    float land=smoothstep(-.008,-.0005,seat);
    vec2 wheel=yz-vec2(1.62,-.81);
    float radius=length(wheel);
    float grooves=field(vec2(132.*radius,yz.x*5.))+
                  fine*field(vec2(radius*294.,yz.y*12.));
    float tooth=field(yz*225.);
    float burnish=smoothstep(.02,.34,field(yz*6.)+.33*tooth);
    tint=mix(tint,vec3(.63,.64,.65),land);
    slope=mix(slope,vec3(0,normalize(wheel))*(grooves*.14+.04*tooth),land);
    rough=mix(rough,.32+.11*grooves-.06*burnish,land);
    grain=mix(grain,1.+.55*grooves+.18*tooth+.16*burnish,land);
    vec3 ns=normalize(n+slope-n*dot(slope,n));
    vec3 r=reflect(ray,ns);
    vec3 reflected=studio(normalize(r+.32*(p-TARGET)),rough);
    float streak=exp(-squared((radius-1.91)/.18));
    reflected=mix(reflected,reflected*.52+vec3(1.04,.94,.82)*streak+.1,land);
    reflected=nearbyReflection(p+n*.005,r,reflected);
    float fresnel=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 spec=reflected*mix(tint,vec3(.89),fresnel);
    vec3 c=(spec*(.48+.52*shadow)+tint*(.032+.09*key*shadow))*grain*ao*ao;
    return exposure(c*(.48+.52*smoothstep(0.,.32,p.z)));
}
void main(){
    float cycle=fract(uTime/3.0);
    fast=.442-.080*(1.-cos(TAU*(cycle-.4)));
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y);
    if(uCamMode==1)pixel*=.4;
    lamp=normalize(uLightMode==2?vec3(-1.,-.64,.32):
                   uLightMode==3?vec3(-.32,1.,.65):vec3(-.64,-.51,1.2));
    vec3 a=render(gl_FragCoord.xy+vec2(-.24,.19));
    vec3 b=render(gl_FragCoord.xy+vec2(.24,-.19));
    vec3 col=(a+b)*.5;
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
