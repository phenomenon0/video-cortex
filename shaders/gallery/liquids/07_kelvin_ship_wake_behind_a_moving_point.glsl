#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-07-kelvin-ship-wake-behind-a-moving-point
// An aerial tracking view of a pilot launch and its deep-water Kelvin wake.
// uResolution: framebuffer dimensions in pixels. Optional uTime: seconds (default 0).
// ACES fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.283185307;
float t,px;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float hash(vec2 p) {
    vec3 q=fract(p.xyx*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float terrain(vec2 p) {
    mat2 m=mat2(1.62,1.19,-1.19,1.62);
    return .54*noise2(p)+.27*noise2(m*p+7.1)+.13*noise2(m*m*p+19.)+
           .06*noise2(m*m*m*p-8.3);
}

// Two overlapping material parcels. Each is replaced only at zero weight.
float flow(vec2 p,vec2 travel){
    float a=fract(t+.5)-.5,b=t-.5;
    return mix(terrain(p+travel*a),terrain(p+travel*b),sq(sin(3.14159265*t)));
}
// Integrate the stationary deep-water spectrum in s = tan(theta).
// k = g/U^2 sec^2(theta). The two stationary points coalesce at x/aft = sqrt(1/8).
vec3 kelvin(vec2 q){
    float d=.153-q.y,x=abs(q.x);
    vec3 w=vec3(0);
    if(d<0. || x>.54*d+.17)return w;
    for(int i=0;i<80;i++){
        float s=(float(i)+.5)*.025;
        float k=24.*sqrt(1.+s*s);
        float a=k*(d-x*s),b=k*(d+x*s);
        float g=exp(-.32*sq(1.+s*s))*(.55+2.6*s*s);
        w+=g*vec3(s*(cos(b)-cos(a)),-cos(a)-cos(b),(sin(a)+sin(b))/k);
    }
    return w*.016*smoothstep(.02,.25,d)*(1.-smoothstep(.36*d+.045,.50*d+.16,x));
}
float box(vec2 p,vec2 b,float r){
    vec2 v=abs(p)-b+r;return min(max(v.x,v.y),0.)+length(max(v,0.))-r;
}
float hull(vec2 p){
    float width=.072-.011*sq(max(-p.y*5.,0.))-.072*sq(max((p.y+.01)/.24,0.));
    return max(abs(p.x)-width,-p.y-.194);
}
float mask(float d){return 1.-smoothstep(-.56*px,.56*px,d);}
vec3 launch(vec2 p,vec3 c){
    float h=hull(p);
    c*=1.-.69*(1.-smoothstep(-.01,.014,hull(p-(uLightMode==2?vec2(-.029,-.009):uLightMode==3?vec2(0,-.028):vec2(.019,-.013)))));
    if(h>px)return c;
    vec3 rubber=vec3(.047,.077,.091),ivory=vec3(.95,.922,.81),steel=vec3(.52,.61,.62);
    vec2 m=vec2(abs(p.x),p.y);
    vec3 b=mix(rubber,steel,mask(h+.004));
    b=mix(b,ivory,mask(h+.007));
    b=mix(b,vec3(.66,.533,.37)*(.91+.09*sin(p.x*930.)),mask(h+.013));
    b*=1.-.45*bell((h+.015)/.005);
    float hatch=box(p-vec2(0,.144),vec2(.019,.018),.005);
    b=mix(b,steel,mask(hatch));b=mix(b,rubber,mask(hatch+.004));
    float cleat=box(m-vec2(.046,-.161),vec2(.005,.012),.003);
    b=mix(b,rubber,mask(cleat));b=mix(b,ivory,mask(cleat+.002));
    b*=1.-.58*(1.-smoothstep(-.01,.008,box(p-vec2(.022,-.011),vec2(.054,.087),.015)));
    float cab=box(p-vec2(0,.011),vec2(.051,.084),.016);
    b=mix(b,ivory,mask(cab));
    b=mix(b,mix(rubber,vec3(.21,.38,.45),.28+.7*smoothstep(.067,.1,p.y)-2.*p.x),mask(cab+.005));
    b=mix(b,ivory,mask(min(abs(m.x-.023)-.0015,abs(abs(p.y)-.041)-.002))*mask(cab));
    vec2 r=p-vec2(-.003,.015);
    float roof=box(r,vec2(.043,.064),.008);
    b=mix(b,rubber,mask(roof-.003));
    b=mix(b,vec3(.935,.354,.064)*(.50+.46*mask(roof+.003)+.16*bell((roof+.004)/.0015))*(.96-2.4*r.x+.04*noise2(p*870.)),mask(roof));
    b=mix(b,ivory,mask(box(r-vec2(0,.025),vec2(.032,.004),.003)));
    b=mix(b,rubber,mask(length(r)-.011));
    b=mix(b,ivory,mask(length(r+.002)-.008));
    // Cambered wheelhouse, raised radar and two grab rails.
    vec2 a=vec2(abs(r.x),r.y);
    float rail=box(a-vec2(.036,0.),vec2(.0014,.051),.001);
    b*=1.-.44*mask(box(vec2(abs(r.x-.003),r.y+.002)-vec2(.036,0.),vec2(.002,.051),.001));
    b=mix(b,steel+vec3(.34)*mask(rail+.0007),mask(rail));
    b*=1.-.54*mask(box(r-vec2(.007,.019),vec2(.031,.0035),.003));
    b*=1.-.54*mask(length(r-vec2(.005,-.005))-.008);
    b=mix(b,ivory*(.83-22.*r.x+25.*r.y),mask(length(r)-.008));
    vec2 vent=r+vec2(.0,.036);
    float grille=box(vent,vec2(.016,.013),.003);
    b=mix(b,rubber,mask(grille-.002));
    b=mix(b,steel*(.8+.32*sin(vent.y*1560.)),mask(grille));
    // Ring buoy strapped down beside the engine cover.
    vec2 deck=p+vec2(0,.136);
    float lid=box(deck-vec2(.020,0),vec2(.018,.031),.003);
    b=mix(b,rubber,mask(lid));b=mix(b,steel*(.79+.09*sin(deck.y*880.)),mask(lid+.002));
    vec2 f=deck+vec2(.023,0);
    b*=1.-.61*mask(abs(length(f-vec2(.004,-.004))-.014)-.005);
    float tube=(length(f)-.014)/.005;
    vec3 canvas=mix(vec3(.98,.265,.048),ivory,mask(min(abs(f.x),abs(f.y))-.003));
    b=mix(b,canvas*(.82+.2*sqrt(max(0.,1.-tube*tube))+tube*(f.y-f.x)*21.),mask((abs(tube)-1.)*.005));
    b=mix(b,vec3(.11,.21,.28)+vec3(.19)*smoothstep(.13,.16,p.y),mask(hatch+.005));
    b=mix(b,ivory,mask(box(p-vec2(0,.19),vec2(.004,.01),.003)));
    return mix(c,clamp(b,.015,.985),mask(h));
}
vec3 aces(vec3 c){return sqrt(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.));}
void main(){
    t=fract(uTime/3.);
    float angle=TAU*t;
    vec2 uv=(2.*gl_FragCoord.xy-uResolution)/min(uResolution.x,uResolution.y);
    float zoom=uCamMode==1?.43:1.;
    px=2.*zoom/min(uResolution.x,uResolution.y);
    vec2 q=mat2(.8,.6,-.6,.8)*(zoom*uv-(uCamMode==1?vec2(.104,.115):vec2(.39,.515)));
    q.y-=.043*sin(angle);
    vec2 travel=vec2(.018,.763);
    float chop=flow(q*5.,travel*5.);
    vec2 p=q+vec2(.086,.106)*(chop-.5)+.012*vec2(flow(q*18.,travel*18.)-.5,flow(q*17.+4.,travel*17.)-.5);
    vec2 slope=vec2(0);
    for(int i=0;i<28;i++){
        float j=float(i),k=18.*exp(.115*j);
        vec2 dir=vec2(cos(j*13.73),sin(j*13.73));
        dir=normalize(dir+vec2(.28,.65));
        float speed=round((dot(dir,travel)*k-3.*sqrt(1.55*k))/TAU);
        slope+=dir*sin(k*dot(dir,p)+angle*speed+7.*j)*(.021+.009*cos(j))*exp(-.55*sq(speed/26.))*(.55+.95*chop)*
           exp(-.18*sq(px*k));
    }
    vec3 w=kelvin(p-.13*(p-q));
    float d=max(0.,-q.y-.19),x=abs(q.x);
    float bow=max(.0,.206-q.y);
    float rim=x-.151*sqrt(bow);
    float foamField=flow(q*vec2(80,54),vec2(0,44));
    float eddy=flow(q*vec2(26,18),vec2(0,14));
    float lace=flow(172.*q+vec2(4.*eddy,7.*foamField),vec2(0,135));
    foamField+=.43*(lace-.5);
    float jet=bell((q.x+.081*(eddy-.5)*sqrt(d))/(.041+.074*sqrt(d)))*exp(-1.37*d)*smoothstep(.17,.208,-q.y);
    float breaker=bell((rim+.021*(foamField-.5)+.06*(eddy-.5)*bow)/(.008+.03*bow))*smoothstep(.0,.09,bow)*exp(-1.48*bow);
    float crest=smoothstep(.003,.014,w.z);
    // Capillary roughness carried with the short wind waves.
    vec2 z=vec2(p.x+p.y*.43,p.y-p.x*.43)*vec2(96.,164.);
    vec2 v=vec2(33.,92.);
    float e=max(.085,px*73.);
    vec2 micro=vec2(flow(z+vec2(e,0),v)-flow(z-vec2(e,0),v),
                    flow(z+vec2(0,e),v)-flow(z-vec2(0,e),v))/(2.*e);
    slope+=.092*micro*exp(-sq(105.*px));
    vec2 grad=slope*(1.+.41*crest)+w.xy*(1.+clamp(19.*w.z,-.35,.48));
    vec3 n=normalize(vec3(-grad,1));
    vec3 r=reflect(normalize(vec3(.055,.10,-1)),n);
    vec2 sun=uLightMode==2?vec2(.56,.18):uLightMode==3?vec2(.04,.52):vec2(-.38,.32);
    vec2 delta=r.xy-sun-mat2(.8,.6,-.6,.8)*uv*.19*zoom;
    float l=dot(delta,delta);
    vec3 c=mix(vec3(.001,.009,.024),vec3(.003,.079,.094),chop);
    c+=vec3(.078,.133,.19)*sq(max(0.,.37+.87*r.y-.62*r.x));
    c+=vec3(1.,.86,.63)*(.12*exp(-13.*l)+1.68*exp(-140.*l));
    c+=vec3(.03,.315,.284)*(jet+breaker+.095*crest*(.5+foamField));
    float foam=smoothstep(.25,.96,(jet*1.37+breaker*1.48+crest*.43*(1.-.36*min(d,1.)))*(.23+foamField+1.7*(eddy-.42)));
    c=mix(c,vec3(.88,1.,.98)*(.31+foamField*.8),foam);
    c=launch(q,aces(c));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
