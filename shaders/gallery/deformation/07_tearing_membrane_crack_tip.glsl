#version 300 es
// Tearing membrane crack tip | cyclic tensile test
// David Hoskins hash, Inigo Quilez distance formulations and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md and
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-07-tearing-membrane-crack-tip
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
// Hash & Procedural Micro-Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash12(i + vec2(0.0, 0.0)), hash12(i + vec2(1.0, 0.0)), u.x),
        mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x),
        u.y
    );
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * noise2D(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Primitives
// -----------------------------------------------------------------------------
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float tension, jaw, tip, opening;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float center(float z){return .021*sin(6.*z)+.007*sin(17.*z+.4)+.002*sin(51.*z);}
float hexagon(vec2 q){
    q=abs(q);
    return max(q.x,dot(q,vec2(.5,.8660254)));
}
// A pre-slit coupon. The opening displacement approaches sqrt(distance)
// outside the small rounded root. The lips twist in opposite directions.
float widthAt(float s){
    return opening*(.36+.64*smoothstep(-.1,.84,s));
}
float sheet(vec3 p){
    float z=clamp(p.z,-.93,.93);
    float x=p.x-center(z), a=abs(x);
    float s=z-tip;
    float free=1.-smoothstep(.35,jaw,abs(p.x));
    float edge=.93-free*(.025+.08*tension);
    float k=widthAt(s);
    float d=k*sqrt(max(s,0.)+.0001);
    float u=a-d;
    float r=length(vec2(x,s));
    float lift=smoothstep(0.,.54,s)*(.072+.112*tension);
    float roll=lift*exp(-max(u,-.004)*7.)*clamp(x/max(.001,d),-1.,1.);
    float fan=sqrt(x*x+.002);
    float b=s+.012*sin(11.*x)-.018*x;
    float fold=(.014+.028*tension)*exp(-1.32*fan)*(
        exp(-sq((b-.56*fan)/(.044+.13*fan)))
       -.55*exp(-sq((b-.93*fan)/(.05+.16*fan)))
       +.46*exp(-sq((b-1.48*fan)/(.035+.14*fan)))
       -.38*exp(-sq((b-.12*fan)/(.034+.095*fan))));
    fold+=.008*sin(10.*z+3.*p.x)*smoothstep(.22,.78,a);
    float y=p.y-.40-free*(roll+fold-.024*(1.-.65*tension));
    float thin=free*exp(-r*5.2);
    float h=.012*(1.-.48*tension*thin);
    float slit=(sq(k)*s-x*x)/max(.001,length(vec2(2.*max(d,a),sq(k))));
    float bound=max(abs(p.z)-edge,abs(p.x)-jaw-.095);
    vec2 bevel=vec2(abs(y)-h,max(slit,bound))+.003;
    return (length(max(bevel,0.))+min(0.,max(bevel.x,bevel.y))-.003)*.43;
}
vec2 rig(vec3 p){
    vec3 q=vec3(abs(p.x)-jaw,p.y-.4,p.z);
    float plate=sdRoundBox(vec3(q.x-.172,abs(q.y)-.071,q.z),vec3(.172,.059,.978),.009);
    // Recessed shoulders on each grip flank.
    plate=max(plate,.007-length(vec2(abs(q.x-.172)-.14,q.y-.13)));
    float spine=sdRoundBox(q-vec3(.25,0,0),vec3(.085,.04,.966),.007);
    float block=sdRoundBox(q-vec3(.205,-.2235,0),vec3(.131,.0935,.63),.012);
    float rail=sdRoundBox(vec3(abs(p.x)-1.56,p.y-.035,p.z),vec3(.47,.035,.72),.009);
    float dark=min(min(plate,spine),min(block,rail));
    vec3 b=q-vec3(.213,.154,clamp(round(q.z/.411),-2.,2.)*.411);
    float steel=max(sdCylinderY(b,.057,.024),length(b.xz)+abs(b.y)-.076);
    steel=max(steel,min(b.y-.004,.026-hexagon(b.xz)));
    float guide=sdRoundBox(vec3(abs(p.x)-1.56,p.y-.076,abs(p.z)-.46),vec3(.456,.007,.076),.003);
    steel=min(steel,guide);
    return dark<steel?vec2(dark,2):vec2(steel,3);
}
vec2 scene(vec3 p){
    vec2 h=rig(p);
    float m=sheet(p);
    return m<h.x?vec2(m,1):h;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00065;
    return normalize(k.xyy*scene(p+e*k.xyy).x+k.yyx*scene(p+e*k.yyx).x+
                     k.yxy*scene(p+e*k.yxy).x+k.xxx*scene(p+e*k.xxx).x);
}
float shadow(vec3 p,vec3 l){
    float t=.016,v=1.;
    for(int i=0;i<55;i++){
        float h=scene(p+t*l).x;
        v=min(v,8.*h/t);
        t+=max(.009,h);
        if(v<.005||p.y+t*l.y>.69)break;
    }
    return smoothstep(.02,.91,v);
}
vec3 studio(vec3 r,vec3 p){
    vec3 s=normalize(r+.24*p);
    return vec3(.033,.044,.058)+vec3(.48,.59,.78)*smoothstep(-.2,.9,s.y)
      +vec3(5.,5.,5.4)*exp(-sq((s.x+.55)/.17)-sq((s.y-.71)/.46))
      +vec3(2.8,2.7,2.5)*exp(-sq((s.z+.82)/.075)-sq(s.x/.55))
      +vec3(3.,2.8,2.45)*exp(-sq((s.x-.92)/.06));
}
vec3 shade(vec3 p,vec3 v,float id){
    vec3 n=id==0.?vec3(0,1,0):normalAt(p);
    vec3 l=normalize(uLightMode==2?vec3(-1,.24,.24):uLightMode==3?vec3(.12,.42,-1):vec3(-.62,.95,-.54));
    float sh=shadow(p+.009*n,l);
    if(id==0.){
        vec3 dl=vec3(.08,0.,-.064);
        sh=.4*sh+.3*(shadow(p+.009*n,l+dl)+shadow(p+.009*n,l-dl));
    }
    float nl=max(dot(n,l),0.);
    float ao=.4+.6*sat(scene(p+.085*n).x/.042);
    if(id==0.){
        float g=fbm2(p.xz*5.);
        vec3 c=vec3(.043,.061,.079)*(.62+.65*g+.09*noise2D(p.xz*235.));
        return c*(.32+1.26*sh*nl)*ao*exp(-.14*dot(p.xz,p.xz))+.004;
    }
    if(id==1.){
        float x=p.x-center(p.z), s=p.z-tip;
        float r=length(vec2(x,s));
        float u=abs(x)-widthAt(s)*sqrt(max(s,0.));
        float strain=exp(-r*6.)*(.5+.5*tension);
        float lip=exp(-abs(u)*38.)*smoothstep(0.,.22,s);
        float w=sat(1.45*strain+.45*lip);
        // Approximate material coordinates. Strain gauge ink follows both lips.
        float a=abs(x),k=widthAt(s);
        float ahead=.5*(s+sqrt(s*s+.22*sq(max(u,0.))));
        float shift=min(a,k*sqrt(ahead));
        float distanceToLip=a-shift;
        float stretch=.41*k/sqrt(.022+abs(s)+distanceToLip);
        float dx=shift+distanceToLip*stretch/(1.+stretch);
        float pull=1.-smoothstep(.22,jaw,abs(p.x));
        vec2 uv=vec2((p.x-sign(x)*dx*pull)*1.25/jaw,p.z*.93/(.93-(.025+.08*tension)*(1.-smoothstep(.35,jaw,abs(p.x)))));
        vec2 cell=abs(fract(uv/.126+vec2(0.,.5))-.5)*.126;
        float ink=(1.-smoothstep(.004,.008,length(cell)))*(1.-smoothstep(.82,1.,abs(uv.x)));
        float fuzz=fbm2(uv*vec2(36.,210.)+p.y*37.);
        float scar=noise2D(vec2(p.z*375.,p.y*167.));
        float exposed=1.-smoothstep(.23,.65,abs(n.y));
        fuzz=mix(fuzz,scar,exposed);
        ink*=1.-exposed;
        w=sat(w*(.79+.47*fuzz)+lip*.21*fuzz+exposed*.16);
        float g=noise2D(uv*146.)-.5;
        n=normalize(n+.022*vec3(g,0,noise2D(uv*103.)-.5));
        vec3 trans=exp(-vec3(.54,3.7,6.8)*(1.-.79*w));
        vec3 rubber=mix(vec3(.34,.023,.005),vec3(.96,.72,.44),w*w);
        vec3 c=rubber*(.21+.67*nl*sh)+trans*(uLightMode==3?1.15:.27)*(.42+.58*sh);
        c*=1.-ink*.78;
        c*=1.+(.08+.46*w)*(fuzz-.5);
        vec3 refl=studio(reflect(-v,n),p);
        float f=.021+.56*pow(1.-sat(dot(n,v)),5.);
        return (c*(1.+.04*g)+refl*f*(.45+.55*sh))*ao;
    }
    vec3 r=reflect(-v,n);
    float grain=noise2D(vec2((abs(p.x)-jaw)*312.+p.y*233.,p.z*9.));
    vec3 metal=id==2.?vec3(.036,.046,.062):vec3(.38,.42,.47);
    float socket=1.-smoothstep(.025,.029,hexagon(vec2(abs(p.x)-jaw-.213,p.z-clamp(round(p.z/.411),-2.,2.)*.411)));
    float recess=1.-.96*socket*(1.-smoothstep(.565,.578,p.y))*smoothstep(.54,.55,p.y);
    float seating=length(vec2(abs(p.x)-jaw-.213,p.z-clamp(round(p.z/.411),-2.,2.)*.411));
    if(id==2.&&p.y>.52)recess*=.33+.67*smoothstep(.054,.082,seating);
    return recess*(.048+studio(r,p)*(.78+.39*grain))*metal*ao*(.22+.78*sh);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
vec3 render(vec2 pixel){
    bool macro=uCamMode==1;
    vec3 target=macro?vec3(0,.415,tip+.15):vec3(0,.30,.04);
    vec3 ro=target+(macro?vec3(-.34,1.45,1.01):vec3(1.28,4.96,4.32));
    vec3 f=normalize(target-ro),right=normalize(cross(f,vec3(0,1,0)));
    vec2 uv=(pixel-.5*uResolution)/uResolution.y;
    vec3 rd=normalize(f*(macro?1.86:1.91)+uv.x*right+uv.y*cross(right,f));
    float floorT=-ro.y/rd.y;
    float t=(.69-ro.y)/rd.y;
    vec2 hit=vec2(0);
    for(int i=0;i<260;i++){
        hit=scene(ro+t*rd);
        if(hit.x<.00023||t>=floorT)break;
        t+=hit.x;
    }
    if(t>=floorT||hit.x>=.00023){t=floorT;hit.y=0.;}
    vec3 c=shade(ro+t*rd,-rd,hit.y);
    if(uLightMode==1)c=vec3(dot(c,vec3(.299,.587,.114)));
    return pow(acesToneMap(max(c,vec3(.003))),vec3(.454545));
}
void main(){
    tension=.5-.5*cos(2.*PI*fract(uTime/3.));
    jaw=1.21+.215*tension;
    tip=mix(.082,-.56,sat(uOpen));
    opening=(.112+.336*tension)*(1.+.12*sat(uOpen));
    vec2 p=gl_FragCoord.xy;
    vec3 color=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=vec2(.125,.375);
        if(i>=2)offset=vec2(-offset.y,offset.x);
        color+=render(p+(i%2==0?offset:-offset));
    }
    fragColor=vec4(color*.25,1.);
}
