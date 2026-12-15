#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// 09_weathered_terracotta_stucco_wash.glsl
// Mediterranean architectural wall block in hand-troweled terracotta-ochre
// mineral lime stucco with sweeping semicircular steel-trowel ridges, sandy
// lime-plaster micro-grit, sun-bleached chalky efflorescence, and vertical
// rainwater drip streaks descending from a weathered travertine sill coping.
// ============================================================================

const float PI = 3.14159265359;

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
float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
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
    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);
    return mix(nxy0, nxy1, u.z);
}
float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 5; i++) {
        s += a * vnoise2(p);
        p = m * p * 2.04 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return s;
}
float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Original study credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-urban-lib-09-weathered-terracotta-stucco-wash
// David Hoskins hashes, Inigo Quilez rounded box, Krzysztof Narkowicz ACES fit.
float age;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float n(vec2 p){return vnoise2(p)-.5;}
float f(vec2 p){return fbm2(p)-.48;}
vec2 wall(vec3 p){return vec2(p.x+max(.28-p.z,0.),p.y);}
vec2 model(vec3 p){
    float d=sdRoundBox(p-vec3(0,.757,0),vec3(.75,.757,.28),.014);
    if(d<.025){
        float wear=.003*(vnoise3(p*8.)-.5)+.0018*(vnoise3(p*46.)-.5);
        wear+=smoothstep(.70,.75,abs(p.x))*.012*smoothstep(.49,.82,vnoise3(p*17.));
        d+=wear*smoothstep(.001,.02,p.y)*(1.-smoothstep(1.49,1.51,p.y));
    }
    vec2 hit=vec2(d,0.);
    float bed=sdRoundBox(p-vec3(0,1.522,0),vec3(.744,.012,.273),.003);
    if(bed<hit.x)hit=vec2(bed,2.);
    vec3 q=p-vec3(0,1.605,0);
    q.y+=.028*p.z*smoothstep(-.04,.06,q.y);
    float stone=sdRoundBox(q,vec3(.815,.074,.342),.008);
    stone=max(stone,.005-abs(q.x-.18)+max(0.,max(abs(q.z)-.338,q.y-.070)));
    stone=max(stone,-sdRoundBox(p-vec3(0,1.531,.315),vec3(.84,.009,.006),.002));
    if(abs(stone)<.02)stone+=.003*(vnoise3(p*40.)-.5)+.002*(vnoise3(p*90.)-.5);
    if(stone<hit.x)hit=vec2(stone,1.);
    // Bed overlaps the underside of the recessed pointing by 2 mm.
    float grout=sdRoundBox(q+vec3(0,.0015,0),vec3(.811,.0715,.338),.002);
    grout=max(grout,abs(q.x-.18)-.008);
    if(grout<hit.x)hit=vec2(grout,2.);
    return hit;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0006;
    return normalize(k.xyy*model(p+k.xyy*e).x+k.yyx*model(p+k.yyx*e).x+
        k.yxy*model(p+k.yxy*e).x+k.xxx*model(p+k.xxx*e).x);
}
float shadow(vec3 p,vec3 L){
    float a=1.,t=.004;
    for(int i=0;i<56;i++){
        float h=model(p+t*L).x;
        a=min(a,12.*h/t);
        if(a<.002||t>3.||p.y+t*L.y>1.71)break;
        t+=max(.002,h*.77);
    }
    return smoothstep(0.,1.,a);
}
// Compress a swath of plaster, leaving a feathered burr at the blade tip.
void sweep(inout vec3 s,vec2 p,vec2 center,float radius,float angle,float span){
    vec2 v=p-center;
    float r=length(v),d=r-radius;
    float a=dot(v,vec2(cos(angle),sin(angle)))/max(r,.001);
    float pressure=smoothstep(span,span+.22,a)*smoothstep(-.19,-.07,d);
    float cover=(1.-smoothstep(-.003,.002,d))*pressure;
    float ridge=bell(d/.0035)+.34*bell((d+.006)/.012);
    float drag=n(vec2(r*166.,angle))*smoothstep(-.12,0.,d);
    s=mix(s,vec3(-.4+drag*.38,drag,angle*.14),cover*.88);
    float load=smoothstep(.19,.72,vnoise2(v*11.+angle)+.28*n(v*38.));
    s.x+=pressure*load*(ridge+.32*bell((d+.017)/.0018));
}
vec3 strokes(vec2 p){
    vec3 s=vec3(0);
    sweep(s,p,vec2(-.27,.13),.54,2.25,.63);
    sweep(s,p,vec2(-.49,.46),.47,1.12,.80);
    sweep(s,p,vec2(.28,.30),.64,2.54,.79);
    sweep(s,p,vec2(.89,.12),.59,2.36,.58);
    sweep(s,p,vec2(-.27,.83),.51,2.27,.5);
    sweep(s,p,vec2(.05,.64),.57,1.86,.62);
    sweep(s,p,vec2(.72,.63),.64,2.51,.82);
    sweep(s,p,vec2(.67,.92),.52,1.05,.63);
    sweep(s,p,vec2(-.33,1.12),.53,1.51,.38);
    sweep(s,p,vec2(1.49,.39),.6,2.76,.58);
    return s;
}
// xyz = linear reflectance, w = relief in metres
vec4 plaster(vec2 p){
    float cloud=f(p*3.1+5.);
    float broken=f(p*24.)+.5*f(p*94.);
    float grain=n(p*420.)+.47*n(p*810.);
    vec3 s=strokes(p+vec2(cloud*.03+broken*.005,broken*.006+f(p*5.)*.038));
    // A settling fracture starts at the bed joint. A short branch dies in the finish.
    float jitter=.018*f(p*21.)+.006*f(p*93.)+.0018*grain;
    float path=.18+.105*(1.514-p.y)+.034*n(vec2(p.y*5.,7.))+jitter;
    float fissure=bell((p.x-path)/.00155)*smoothstep(.81,1.42,p.y);
    float branch=bell((p.x-path+.48*(1.207-p.y))/.0011)*smoothstep(1.01,1.18,p.y)*(1.-smoothstep(1.205,1.208,p.y));
    fissure=max(fissure,branch);
    float down=1.514-p.y;
    float x=p.x+.022*f(p*7.)+.0027*broken;
    float source=bell((x-.18)/.055)+.63*bell((x+.564)/.068)+.65*bell((x-.74)/.053);
    float streams=.5+n(vec2(x*96.,1.2))+.6*n(vec2(x*231.,down*4.));
    float flow=(source*(.59+streams*.78)+.29+.48*n(vec2(x*19.,.3)));
    float trail=smoothstep(.07,.68,flow-down*(1.29-age*.53)+broken*.35);
    float damp=smoothstep(-.08,.13,.142+age*.13-p.y+.35*f(p*6.)+.19*broken);
    float edge=bell((p.x-.75)/.032)+bell((p.x+.75)/.043);
    float damage=.51*damp+.35*edge+.24*trail+cloud*.52+broken+.18*grain+.12*age;
    float loss=smoothstep(.58,.66,damage);
    float salt=smoothstep(.28,.64,damage+.24*f(p*12.));
    float pit=smoothstep(.30,.47,n(p*152.)+.31*grain);
    float tint=.67*cloud+.32*f(p*10.)+.47*broken+.14*s.x+.26*s.y+.52*s.z-.08;
    float lime=smoothstep(.14,.51,f(p*4.+9.)+.36*broken+.13*grain+.15*damp+.12*trail);
    vec3 clay=mix(vec3(.26,.051,.027),vec3(.64,.226,.119),smoothstep(-.42,.51,tint));
    clay=mix(clay,vec3(.78,.56,.34),min(.94,salt*.72+lime*.55));
    clay=mix(clay,vec3(.53,.41,.29)*(1.+broken),loss);
    clay*=(1.-.61*trail)*(1.-.35*damp)*(1.-.76*fissure);
    clay*=1.+.32*grain-.46*pit;
    float h=.00186*s.x-.001*fissure+.0027*broken+.00057*grain-.0015*pit-.004*loss+.005*cloud;
    return vec4(clay,h);
}
vec4 rock(vec3 p){
    float band=vnoise3(p*vec3(6,69,7));
    float vein=vnoise3(p*vec3(18,246,22)+band*1.3);
    float grit=vnoise3(p*345.);
    float hole=smoothstep(.69,.94,vnoise3(p*vec3(62,158,70))+.23*(grit-.5)+.46*(band-.5));
    vec3 c=mix(vec3(.38,.26,.16),vec3(.78,.69,.51),.55*band+.45*vein);
    c*=1.-.65*hole-.21*age*(1.-band);
    return vec4(c*(.87+.24*grit),.001*vein-.0018*hole+.00063*grit);
}
vec3 render(vec2 uv){
    float a=2.*PI*fract(uTime/3.);
    bool close=uCamMode==1;
    vec3 V=normalize(close?vec3(.2,-.115,1.):vec3(.47,.335,1.));
    vec3 U=normalize(cross(vec3(0,1,0),V));
    vec3 target=close?vec3(.12,1.383,.28):vec3(0,.846,0);
    vec3 ro=target+(U*uv.x+cross(V,U)*uv.y)*(close?.747:2.18)+V*3.;
    float t=1.68;
    vec2 hit=vec2(1.);
    for(int i=0;i<104;i++){
        hit=model(ro-t*V);
        if(hit.x<.00016||t>4.32)break;
        t+=hit.x*.72;
    }
    bool floorHit=hit.x>.00016;
    if(floorHit&&close)return vec3(.031,.028,.026);
    vec3 p=floorHit?ro-V*(ro.y/V.y):ro-t*V;
    vec3 N=floorHit?vec3(0,1,0):normalAt(p),B=N;
    vec3 color;
    float ao=1.;
    float e=close?.00086:.00185;
    vec2 k=vec2(e,0);
    if(floorHit){
        float d=length(max(abs(p.xz)-vec2(.75,.28),0.));
        ao=(1.-.73*exp(-d*24.))*(1.-.42*exp(-d*3.));
        color=vec3(.092,.087,.077)*(1.+.42*f(p.xz*3.)+.25*f(p.xz*45.)+.14*n(p.xz*310.));
    }else{
        vec3 g;
        if(hit.y<.5){
            vec2 q=wall(p);
            color=plaster(q).rgb;
            vec2 slope=vec2(plaster(q+k).w-plaster(q-k).w,plaster(q+k.yx).w-plaster(q-k.yx).w);
            g=vec3(slope,slope.x*-1.)/(2.*e);
            ao=(1.-.64*exp(-max(1.514-p.y,0.)*20.))*(1.-.68*exp(-p.y*23.));
        }else{
            color=hit.y<1.5?rock(p).rgb:vec3(.21,.17,.125);
            g=vec3(rock(p+k.xyy).w-rock(p-k.xyy).w,rock(p+k.yxy).w-rock(p-k.yxy).w,rock(p+k.yyx).w-rock(p-k.yyx).w)/(2.*e);
            if(hit.y>1.5)ao=.52;
        }
        B=normalize(N-(g-N*dot(g,N))*.79);
    }
    float az=.98*cos(a+.46);
    vec3 L=normalize(vec3(sin(az),.85+.31*sin(a),cos(az)));
    if(uLightMode==2)L=normalize(vec3(-1,.39+.25*sin(a),.19));
    if(uLightMode==3)L=normalize(vec3(.66*cos(a),.75,-.8));
    float sh=shadow(p+N*.003,L);
    float direct=max(dot(B,L),0.)*sh*smoothstep(-.08,.12,dot(N,L));
    float spec=pow(clamp(dot(B,normalize(L+V)),0.,1.),16.)*.026;
    vec3 fill=vec3(.23,.265,.32)*(.78+.31*B.y)+vec3(.095,.055,.031)*max(B.x,0.);
    vec3 c=color*fill*ao+vec3(1.29,1.12,.92)*direct*(color+spec);
    if(floorHit)c*=.17+.83*exp(-.34*dot(p.xz,p.xz));
    return c;
}
void main(){
    age=clamp(uOpen,0.,1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 offset=vec2(.19,.27)/uResolution.y;
    vec3 c=acesFilm(.5*(render(uv+offset)+render(uv-offset))*(1.12-.31*dot(uv,uv)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(1./2.2)),1.);
}
