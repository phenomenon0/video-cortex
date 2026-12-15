#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-09-hertzian-indentation-rim-pileup
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// 09_hertzian_indentation_rim_pileup.glsl
// Brinell hardness / Hertzian indentation test specimen grounded on a studio bench:
// mirror-polished tungsten-carbide steel indenter sphere pressing vertically into
// a thick ductile matte-terracotta modeling-clay / soft-copper block, displacing
// volume outward into a proud annular pile-up rim with radial micro-stretch marks.
// -----------------------------------------------------------------------------

const float PI = 3.14159265359;
const float TAU = 6.28318530718;

// Original study cc20639, glsl-studies, deformation/lib/09.
// Hash: David Hoskins. ACES fit: Krzysztof Narkowicz.
// Rounded box and tetrahedral normals: Inigo Quilez. See THIRD_PARTY_NOTICES.md.
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float sdRoundedBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
float opSmoothSubtraction(float dSub, float dBase, float k) {
    float h = clamp(0.5 - 0.5 * (dBase + dSub) / k, 0.0, 1.0);
    return mix(dBase, -dSub, h) + k * h * (1.0 - h);
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float depth, a, cy, pixel;
vec3 key, edge;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
float grain(vec2 p){return noise2(p)-.5;}
void setup(){
    float t=3.*fract(uTime/3.);
    float approach=smoothstep(.04,.75,t)*(1.-smoothstep(2.02,2.86,t));
    float load=smoothstep(.75,1.22,t)*(1.-smoothstep(1.51,2.02,t));
    float lift=mix(.495*(1.-approach)+.155*(1.-load),.84,smoothstep(0.,1.,uOpen));
    cy=1.045+lift;
    depth=max(.12,.275-lift);
    a=sqrt(depth*(1.2-depth));
    key=normalize(uLightMode==2?vec3(-1,.18,.2):uLightMode==3?vec3(-.25,.55,-1):vec3(-.85,.84,.35));
    edge=normalize(vec3(.6,.51,-.86));
}
// Plastic shoulder scaled by instantaneous intersection circle.
// The tool itself limits the inside of the rising bank.
float block(vec3 p){
    float r=length(p.xz);
    float u=r/a;
    float h=(.502+.012*exp(-24.*(depth-.12)))*depth*exp(-sq((u-1.215)/.316));
    if(u>.93 && u<2.){
        vec2 ray=p.xz/r;
        float wrinkle=grain(ray*9.)+.44*grain(ray*26.+u);
        h*=1.+.106*wrinkle*smoothstep(.93,1.18,u)*(1.-smoothstep(1.62,2.,u));
    }
    h*=1.-smoothstep(.95,1.11,r);
    vec3 q=p-vec3(0,.36+h*smoothstep(.27,.64,p.y),0);
    float b=sdRoundedBox(q,vec3(1.18,.36,1.18),.045);
    float cup=length(vec2(r,p.y-1.32+depth))-.6;
    return opSmoothSubtraction(cup,b,.032);
}
// Turned ram. Lower section is bored to the same spherical seat.
float envelope(vec3 p){
    float r=length(p.xz), y=p.y-cy;
    float wall=r-.448+clamp(.462-y,0.,.05)*.88;
    wall+=.013*(1.-smoothstep(.005,.011,abs(y-.534)));
    wall+=.008*(1.-smoothstep(.003,.009,abs(y-.57)));
    float collar=max(wall,abs(y-.61)-.19);
    collar=max(collar,r-.448+max(y-.762,0.));
    return min(collar,max(r-.326,.77-y));
}
float ball(vec3 p){return length(p-vec3(0,cy,0))-.6;}
float ram(vec3 p){return max(envelope(p),-ball(p));}
float field(vec3 p){return min(block(p)*.79,min(ball(p),envelope(p)*.54));}
float surface(vec3 p,int id){return id==1?block(p):ram(p);}
vec3 normalAt(vec3 p,int id){
    vec2 k=vec2(1,-1); float e=.00038;
    return normalize(k.xyy*surface(p+e*k.xyy,id)+k.yyx*surface(p+e*k.yyx,id)
        +k.yxy*surface(p+e*k.yxy,id)+k.xxx*surface(p+e*k.xxx,id));
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.018;
    for(int i=0;i<48;i++){
        float h=field(p+l*t);
        s=min(s,5.*h/t);
        if(s<.001||t>3.6) break;
        t+=max(h,.012);
    }
    return sat(s);
}
float panel(vec3 d,vec3 axis,vec2 size,float blur){
    vec3 x=normalize(cross(vec3(0,1,0),axis));
    vec2 q=abs(vec2(dot(d,x),dot(d,cross(axis,x))))/max(.001,dot(axis,d))-size;
    return 1.-smoothstep(-blur,blur,length(max(q,0.))+min(max(q.x,q.y),0.));
}
vec3 studio(vec3 d,float w){
    vec3 c=vec3(.009,.014,.023)+vec3(.19,.23,.3)*smoothstep(-.16,.94,d.y);
    c+=vec3(3.6,3.35,3.)*panel(d,key,vec2(.26,.74),w)*(.72+.28*d.y);
    c+=vec3(1.6,2.,2.6)*panel(d,edge,vec2(.15,.79),w);
    c+=vec3(.92,1.,1.12)*panel(d,normalize(vec3(.94,.13,.18)),vec2(.055,.83),w);
    c+=vec3(.11,.13,.17)*exp(-sq((d.x-.26)*2.1)-sq((d.y-.58)*3.)) * smoothstep(0.,.45,d.z);
    return c;
}
vec3 clay(vec3 p,vec3 n,vec3 v,bool secondary){
    float r=length(p.xz);
    vec2 dir=p.xz/max(.001,r);
    float bank=exp(-sq((r/a-1.28)/.35))*smoothstep(.62,.78,p.y);
    float rub=1.-smoothstep(.002,.026,abs(length(vec2(r,p.y-1.32+depth))-.6));
    vec2 uv=p.xz+vec2(.62,.83)*p.y-dir*bank*.035;
    float body=grain(uv*4.)+.54*grain(uv*14.)+.24*grain(uv*39.);
    float grit=grain(uv*177.);
    vec2 polar=dir*(31.+r*5.)+grain(uv*10.)*.29;
    float flow=grain(polar)+.53*grain(polar*2.73);
    vec3 tangent=vec3(-dir.y,0,dir.x);
    // Fissures in hoop tension. Each angular cell has its own origin and runout.
    float arc=(atan(dir.y,dir.x+1.e-7)/TAU+.5)*71.;
    float id=floor(arc);
    float seed=hash12(vec2(id,1.));
    float across=(fract(arc)-.23-.54*hash12(vec2(id,6.))+.153*grain(uv*48.)+.057*grain(uv*98.))*r*TAU/71.;
    float taper=1.-smoothstep(.028,.045+.14*seed,abs(r-1.26*a+.022*grain(uv*29.)));
    float width=.0018*taper*smoothstep(.28,.97,seed);
    float crack=bank*taper*.72*smoothstep(.31,.81,seed)*smoothstep(.11,.247,depth)*(1.-smoothstep(width,width+min(pixel,.0035),abs(across)));
    float pore=smoothstep(.31,.49,grit+.19*grain(uv*67.));
    vec3 bump=vec3(grit,grain(uv*123.),grain(uv*162.+17.))*.153;
    bump+=tangent*bank*flow*.42+tangent*sign(across)*crack*.52;
    vec3 m=normalize(n+bump*(1.-.87*rub));
    vec3 tint=vec3(.44,.104,.047)*(1.+.21*body+.19*grit+.16*bank*flow-.19*rub-.43*crack-.36*pore);
    float ao=.23+.77*smoothstep(0.,.20,ball(p));
    float sh=secondary?ao:shadow(p+n*.005,key);
    float rim=secondary?ao:shadow(p+n*.005,edge);
    vec3 c=tint*(vec3(.115,.135,.17)*(.7+.3*n.y)*ao+
        max(dot(m,key),0.)*sh*1.16+vec3(.65,.79,1.)*max(dot(m,edge),0.)*rim*.82);
    vec3 refl=reflect(-v,m);
    c+=studio(refl,.48-.32*rub)*(.036+.055*rub)*ao*(.23+.77*sh);
    c+=.28*rim*pow(max(dot(m,normalize(v+edge)),0.),35.);
    return c*(1.-.46*crack);
}
vec3 bounce(vec3 p,vec3 d){
    float t=.003;
    for(int i=0;i<58;i++){
        vec3 q=p+t*d;
        float b=block(q), s=ram(q);
        if(b<.0006)return clay(q,normalAt(q,1),-d,true);
        if(s<.0006)return vec3(.032,.041,.053);
        if(q.y<0.)break;
        t+=min(.78*b,.54*s);
        if(t>5.)break;
    }
    float floorT=p.y/max(.001,-d.y);
    return mix(vec3(.028,.039,.052),studio(d,.042),smoothstep(1.7,5.,floorT));
}
vec3 sampleRay(vec2 uv){
    vec3 v=normalize(vec3(.46,.72,1.));
    vec3 x=normalize(cross(vec3(0,1,0),v)), y=cross(v,x);
    vec3 target=uCamMode==1?vec3(.19,.84,.41):vec3(0,.61,0);
    vec3 o=target+v*5.+pixel*(uv.x*x+uv.y*y);
    float floorT=o.y/v.y,t=1.;
    for(int i=0;i<160;i++){
        vec3 p=o-v*t;
        float h=field(p);
        if(h<.00015)break;
        t+=h;
        if(t>=floorT)break;
    }
    vec3 p=o-v*min(t,floorT);
    if(t>=floorT){
        float gap=length(max(abs(p.xz)-1.14,0.));
        float sh=shadow(p+vec3(0,.005,0),key);
        return vec3(.045,.064,.081)*(.32+.68*sh)*(.16+.84*smoothstep(.0,.36,gap))
            *(1.+.18*grain(p.xz*96.)+.23*grain(p.xz*3.))*exp(-.085*dot(p.xz,p.xz));
    }
    if(ball(p)<.00018){
        vec3 n=normalize(p-vec3(0,cy,0));
        return bounce(p+.00055*n,reflect(-v,n))*vec3(.66,.71,.78)
            *(.12+.88*smoothstep(.0,.105,block(p)));
    }
    if(ram(p)<.00031){
        vec3 n=normalAt(p,2);
        float cut=grain(vec2(p.y-cy,p.x)*vec2(310.,3.))*(1.-smoothstep(.002,.009,pixel));
        n=normalize(n+vec3(0,.068*cut,0));
        float bright=smoothstep(.12,.5,abs(n.y));
        vec3 d=reflect(-v,n);
        vec3 side=normalize(vec3(d.x,.17,d.z));
        float line=grain(vec2((p.y-cy)*108.,p.x*1.4));
        vec3 steel=studio(side,.27)*.54+studio(d,.19)*.4;
        steel+=vec3(.064,.078,.1)*(.7+.3*n.z);
        float collar=smoothstep(.79,.81,p.y-cy);
        float groove=smoothstep(.006,.014,abs(p.y-cy-.534));
        float occ=.35+.65*smoothstep(.0,.083,ball(p));
        occ*=1.-.53*exp(-length(vec2(length(p.xz)-.326,p.y-cy-.8))*31.);
        return (.95+.38*cut+.19*line)*mix(steel,studio(d,.12)+.12,bright)
            *mix(vec3(.18,.2,.225)+.21*collar,vec3(.49),bright)*occ*(.39+.61*groove)+.004;
    }
    return clay(p,normalAt(p,1),v,false);
}
void main(){
    setup();
    pixel=(uCamMode==1?1.12:2.98)/min(uResolution.y,uResolution.x*.75);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 off=vec2(.24,-.19);
    vec3 c=.5*(sampleRay(uv+off)+sampleRay(uv-off));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(acesFilm(c+.002),vec3(1./2.2)),1.);
}
