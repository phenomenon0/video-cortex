#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ceramics-lib-11-nerikomi-folded-colored-clay
// Study 11: Nerikomi Folded Colored Clay
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;

uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
const float TAU = 6.28318530;
float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// Hash without sine (David Hoskins)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p) {
    vec3 p3 = fract(p * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

// ACES Filmic Tone Mapping (Krzysztof Narkowicz)
vec3 acesToneMap(vec3 x) {
    x = max(x, vec3(0.0));
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / max(x * (c * x + d) + e, vec3(1e-5)), 0.0, 1.0);
}
// Rounded box distance and polynomial smooth unions after Inigo Quilez.
// Clay coordinates: x across the mold, y down the cane, z up the stack.
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float pixel;
vec2 sliceOrigin;
vec3 localPoint(vec3 p,bool slice){
    if(!slice)return p-vec3(-.47,-.06,.43);
    vec2 a=turn(.12)*(p.xy-sliceOrigin);
    return vec3(a.x,p.z-.135,-a.y);
}
float wire(vec3 q){
    return .005*sin(8.*q.z+1.2*q.x)+.003*cos(5.*q.x-4.*q.z);
}
float piece(vec3 q,bool slice){
    float x=q.x+.013*sin(6.*q.z+3.*q.y)+.006*sin(12.*q.y+2.);
    float width=.70+.017*cos(7.*q.z+q.y)+.007*sin(14.*q.z-5.*q.y);
    float top=.43+.012*sin(5.*x+3.*q.y)+.005*cos(13.*x-8.*q.y);
    vec3 b=vec3(abs(x)-width,slice?-.3:q.y-.94,max(q.z-top,-q.z-.43))+.076;
    float d=length(max(b,0.))+min(max(b.x,max(b.y,b.z)),0.)-.076;
    if(!slice){
        vec3 well=(q-vec3(-.04,.48,.62))*vec3(.66,.86,1.);
        d=smax(d,.32-length(well),.047);
    }
    float cut=q.y-wire(q);
    return smax(d,slice?max(cut,-q.y-.135):-cut,.019);
}
vec2 scene(vec3 p){
    float a=piece(localPoint(p,false),false),b=piece(localPoint(p,true),true);
    return a<b?vec2(a,0):vec2(b,1);
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00035;
    return normalize(k.xyy*scene(p+e*k.xyy).x+k.yyx*scene(p+e*k.yyx).x+
        k.yxy*scene(p+e*k.yxy).x+k.xxx*scene(p+e*k.xxx).x);
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.008;
    for(int i=0;i<36;i++){
        float h=scene(p+t*l).x;
        v=min(v,3.7*h/t);
        if(h<.0004||t>3.)break;
        t+=clamp(.85*h,.006,.23);
    }
    return smoothstep(-.03,1.,v);
}
const vec3 cream=vec3(.735,.602,.449),ink=vec3(.023,.013,.011),
    cobalt=vec3(.013,.039,.079),jade=vec3(.137,.234,.194),rust=vec3(.344,.084,.042);
float band(float x,float c,float w,float blur){
    return 1.-smoothstep(w-blur,w+blur,abs(x-c));
}
vec3 clay(vec3 q){
    vec2 p=q.xz;
    p+=vec2(.065*sin(5.*p.y+2.*q.y),.062*sin(6.*p.x-2.*q.y)+.066*q.y);
    p+=.066*(vec2(vnoise3(q*4.),vnoise3(q*4.+12.))-.5)
      +.014*(vec2(vnoise3(q*16.),vnoise3(q*16.+8.))-.5)
      +.003*(vec2(vnoise3(q*73.),vnoise3(q*73.+8.))-.5);
    vec2 a=(p-vec2(-.205,.015))*vec2(.81,1.12);
    vec2 b=(p-vec2(.247,-.022))*vec2(1.14,.94);
    float ra=length(a),rb=length(b);
    // Compress sheets around the inserted rolls, then fold back at the midline.
    float z=p.y-.78*a.y*exp(-5.*max(ra-.205,0.))-.74*b.y*exp(-6.*max(rb-.146,0.));
    z+=.31*sqrt(sq(sqrt(sq(p.x+.14*q.y)+.001)-.39)+.003)-.074+.084*sin(6.*p.x+2.8*q.y+4.*z)+.095*q.y;
    float f=fract(3.9*sqrt(z*z+.00045)+.24*q.y+.12);
    float w=min(.055,.004+pixel*2.6);
    vec3 c=mix(cream,cobalt,band(f,.215,.156,w));
    c=mix(c,cream,band(f,.128,.014,w));
    c=mix(c,jade,band(f,.46,.069,w));
    c=mix(c,ink,band(f,.56,.019,w));
    c=mix(c,rust,band(f,.758,.106,w));
    c=mix(c,cream,band(f,.812,.013,w));
    c=mix(c,ink,band(f,.93,.015,w));
    bool left=ra-.21<rb-.148;
    vec2 d=left?a:b;
    float r=length(d),radius=left?.21:.148;
    float s=fract(r*(left?10.8:12.8)+(left?1.:-1.)*atan(d.y,d.x+.000001)/TAU+.21*q.y);
    w=min(.073,.009+pixel*7.);
    vec3 roll=mix(cream,left?cobalt:rust,band(s,.28,.204,w));
    roll=mix(roll,left?rust:ink,band(s,.588,.044,w));
    roll=mix(roll,jade,band(s,.779,.092,w));
    roll=mix(left?cobalt:rust,roll,smoothstep(.006,.014,r));
    roll=mix(roll,cream,smoothstep(radius-.015,radius-.011,r));
    return mix(roll,c,smoothstep(radius-.002,radius+.002,r));
}
vec3 render(vec2 offset,vec3 eye,vec3 target,vec3 light){
    vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)*pixel;
    vec3 ro=target+eye*4.+right*uv.x+up*uv.y;
    float floorT=ro.z/eye.z,t=(ro.z-.91)/eye.z;
    vec2 h=vec2(1.);
    for(int i=0;i<100;i++){
        if(t>floorT)break;
        h=scene(ro-eye*t);
        if(h.x<.00015)break;
        t+=h.x*.78;
    }
    bool hit=t<floorT&&h.x<.00015;
    vec3 p=ro-eye*(hit?t:floorT);
    vec3 n=hit?normalAt(p):vec3(0,0,1);
    float vis=shadow(p+.002*n,light);
    float ao=1.;
    for(int j=1;j<=4;j++){
        float f=.026*float(j*j);
        ao-=.19*sat(1.-scene(p+f*n).x/f);
    }
    float pool=exp(-.38*dot(p.xy+vec2(.63,.15),p.xy+vec2(.63,.15)));
    if(!hit){
        vec2 v=p.xy;
        v=turn(.38)*v;
        float grain=.38*vnoise2(v*3.)+.29*vnoise2(v*29.)+.33*vnoise2(v*146.);
        float chalk=smoothstep(.6,.87,vnoise2(v*6.)*.63+.37*vnoise2(v*63.));
        grain+=.22*chalk+.1*(vnoise2(v*vec2(7,258))-.5);
        float contact=smoothstep(0.,.22,scene(p).x);
        return vec3(.072,.068,.064)*(.48+.94*grain+.32*(vnoise2(v*251.)-.5))*
          (.21+.79*pool)*(.28+.72*vis)*ao*(.56+.44*contact);
    }
    bool slice=h.y>.5;
    vec3 q=localPoint(p,slice);
    float raw=1.-smoothstep(.001,.012,abs(q.y-wire(q)));
    float dust=vnoise3(q*199.);
    float pore=smoothstep(.805,.967,vnoise3(q*142.+vec3(45.3,1.7,6.1)));
    float drag=vnoise2(vec2(q.x*5.,(q.z+.043*q.x*q.x)*150.))-.5;
    vec3 body=clay(q);
    body*=1.+.31*(vnoise3(q*14.)-.5)+.17*(vnoise3(q*51.)-.5)+(.18+.52*raw)*(dust-.5)+.16*drag*raw;
    body*=1.-.79*pore;
    float fleck=smoothstep(.861,.963,vnoise3(q*85.+vec3(24.2,12.4,8.7)));
    body=mix(body,vec3(.043,.018,.006),fleck*.94);
    vec3 bump=vec3(dust,vnoise3(q*134.+8.),vnoise3(q*86.))-.5;
    bump*=mix(.036,.49,raw);
    bump.z+=.24*drag*raw;
    if(slice){bump.yz=vec2(-bump.z,bump.y);bump.xy=turn(-.12)*bump.xy;}
    vec3 m=normalize(n+bump);
    float facing=sat(dot(m,eye));
    vec3 refl=reflect(-eye,m);
    vec3 key=vec3(1.13,1.,.85)*vis*max(0.,dot(m,light))*(.55+.59*pool);
    vec3 fill=vec3(.145,.172,.218)*(.78+.46*n.z)+vec3(.096,.054,.031)*exp(-5.*p.z);
    vec3 color=body*(key+fill)*ao*(.32+.68*smoothstep(0.,.108,p.z));
    vec3 r=normalize(refl+.37*p);
    // Skylight and a thinner reflected strip along the rounded shoulders.
    vec2 panel=abs(r.xy-vec2(.18,.746));
    float sky=(1.-smoothstep(.19,.27,panel.x))*(1.-smoothstep(.043,.102,panel.y))*smoothstep(.08,.39,r.z);
    float strip=exp(-sq((r.z-.28)/.064))*smoothstep(.28,.6,-r.x);

    float window=exp(-sq((r.x+.42)/.48)-sq((r.y-.69)/.17))*smoothstep(.05,.35,r.z);
    float rim=exp(-sq((r.x-.8)/.13)-sq((r.z-.42)/.51));
    color+=mix(.046,1.,pow(1.-facing,5.))*(.13+2.7*window+3.7*rim+6.*sky+5.*strip)*(1.-.998*raw)*ao;
    color+=.016*raw*vis*pow(sat(dot(m,normalize(eye+light))),11.);
    return color;
}
void main(){
    float phase=TAU*fract((uTime-1.2)/3.);
    bool macro=uCamMode==1;
    sliceOrigin=vec2(.55,-.82)-vec2(0,.18)*sat(uOpen);
    float yaw=-.43+.24*sin(phase),el=.65+.104*cos(phase);
    if(macro){yaw=-.255+.16*sin(phase);el=.48+.102*cos(phase);}
    vec3 eye=vec3(sin(yaw)*cos(el),-cos(yaw)*cos(el),sin(el));
    vec3 target=macro?vec3(-.51,-.06,.564):vec3(0,-.12-.09*sat(uOpen),.343);
    pixel=max(3.46/uResolution.x,2.595/uResolution.y)*(macro?.301:1.+.05*sat(uOpen));
    vec3 light=normalize(uLightMode==3?vec3(.5,1.,.68):uLightMode==2?vec3(-1.,-.26,.19):vec3(-.86,-.61,1.18));
    vec3 c=.5*(render(vec2(.24,-.18),eye,target,light)+render(vec2(-.24,.18),eye,target,light));
    c=pow(acesToneMap(c),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    fragColor=vec4(c,1.);
}
