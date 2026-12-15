#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-15-feather-barbule-hooklets
// Feather barbule hooklets (Pennaceous avian vane interlock mechanism)
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI  = 3.14159265359;
const float TAU = 6.28318530718;

// Material IDs
const float MAT_STAGE    = 0.0;
const float MAT_BARB     = 1.0; // Primary feather barb (ramus) with fibrous iridescent cortex
const float MAT_PROXIMAL = 2.0; // Tapered scrolled proximal bow-barbule (parchment-pearl rail)
const float MAT_DISTAL   = 3.0; // Segmented cellular distal hook-barbule & dorsal cilia
// Hash & Procedural Noise (David Hoskins)
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}
float noise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i);
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    return mix(
        mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
        mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
        f.z
    );
}
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
// Smooth union and tetrahedral normals after Inigo Quilez. ACES fit: K. Narkowicz.
float phase,slide,releaseX,lift;
float sq(float x){return x*x;}
float rnd(float i){return hash13(vec3(i,3.1,8.7));}
vec3 frame(vec3 p){
    p.y-=.16*sin(.83*p.x+.52*p.z-phase)+.08*cos(1.35*p.z-.4*p.x);
    p.x-=.18*sin(.9*p.z+.37*p.x)+.09*p.z;
    p.z-=.11*cos(1.05*p.x+.32*p.z)+.13*p.x;
    return p;
}
// Return distance, tissue, longitudinal and transverse coordinates.
vec4 vane(vec3 v){
    vec3 p=frame(v);
    float g=p.x-p.z;
    float b=g<0.?g+3.34:g-3.34-releaseX+slide;
    float y=p.y-(g<0.?-.18:.12+lift);
    vec4 h=vec4(length(vec2(.70*b*(1.+.32*clamp(y,-.6,.6)),y*.52))-.263,1.,p.x+p.z,y);
    float j=floor(p.x+.5);
    float x=p.x-j-.135*(rnd(j)-.5);
    float s=p.z-j;
    float tail=2.14+.35*rnd(j+23.);
    float tip=1.-smoothstep(1.32,tail,-s);
    float height=.49*tip*(1.+.18*sin(s*1.64+j));
    float w=clamp(-p.y/max(height,.01),0.,1.);
    float web=max(abs(x+tip*(.148-.095*sq(1.-w)-.03*w*w))-.028*tip,max(-height-p.y,p.y));
    float lip=length(vec2(x,p.y*1.18))-.086*tip;
    float rail=max(smin(web,lip,.034*tip+.0001),max(s-3.34,-s-tail));
    float joinDist=g< -2.65?smin(h.x,rail,.074):min(h.x,rail);
    if(rail<h.x)h=vec4(rail,2.,s,p.y+.46*x);
    h.x=joinDist;
    p.x-=releaseX;p.z-=slide;p.y-=lift;
    float i=floor(p.z+.5);
    float z=p.z-i-.15*(rnd(i+41.)-.5);
    float a=p.x-i;
    float end=2.25+.28*rnd(i+52.);
    float t=1.-smoothstep(1.48,end,-a);
    float crown=.29+.043*sin(2.*a+i);
    float dy=p.y-crown;
    float cell=fract(1.72*a+.136*sin(3.*a+i)+i*.57+.87*z-.52*dy);
    float node=smoothstep(.49,.91,cell)*(1.-smoothstep(.91,1.,cell));
    float r=(.057+.011*a+.007*node+.009*sin(3.7*a+4.*i))*t;
    float shaft=max(length(vec2(z,dy*(.91-.15*sin(2.4*a+i))))-r,max(a-3.34,-a-end));
    // Tapered dorsal cilia swept back from the pennulum.
    float bud=floor(a+.59);
    float run=a-bud-.25-.16*rnd(bud+12.*i);
    float reach=.29+.24*rnd(31.*i+bud+5.);
    float q=clamp(-run/reach,0.,1.);
    float hair=length(vec3(run+reach*q,dy-.17*q*(1.4-.4*q),z-.082*q*q))-.019*(1.-.94*q);
    if(abs(bud)<=1.)shaft=smin(shaft,hair,.022);
    vec4 d=vec4(shaft,3.,a,z+.37*dy);
    j=floor(p.x+.5);
    x=p.x-j-.135*(rnd(j)-.5);
    if(abs(j-i)<=1. && abs(x)<.42){
        float root=.29+.043*sin(2.*(j-i+.243+.135*(rnd(j)-.5))+i);
        float f=clamp(p.y/root,0.,1.);
        float stem=length(vec3(x-.123-.12*f*f*f,max(max(-p.y,p.y-root),0.),z))-.036-.005*f*f;
        float angle=atan(max(.00001,-p.y),x);
        float curl=length(vec2(length(vec2(x,p.y))-.123,z))-(.036-.018*angle);
        curl=max(curl,-.024-x);
        float hook=p.y>0.?stem:curl;
        if(hook<shaft)d=vec4(hook,4.,f-angle,z+.37*dy);
        d.x=smin(hook,shaft,.045);
    }
    vec4 hit=h.x<d.x?h:d;
    if(g>2.65)hit.x=smin(h.x,d.x,.085);
    return hit;
}
float dist(vec3 p){return vane(p).x;}
vec3 shade(vec2 uv){
    bool macro=uCamMode==1;
    float az=.95+.30*cos(phase),el=(macro?.275:.47)+.085*sin(phase);
    vec3 eye=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 right=vec3(cos(az),0,-sin(az));
    vec3 up=cross(eye,right);
    vec3 aim=vec3(.09,.09,slide);
    aim.y+=.16*sin(.83*aim.x+.52*aim.z-phase)+.08*cos(1.35*aim.z-.4*aim.x);
    vec3 o=aim+eye*(macro?2.55:7.1);
    vec3 ray=normalize(-eye*2.42+right*uv.x+up*uv.y);
    float k=max(0.,(o.y-1.14)/max(.001,-ray.y));
    vec4 h;
    vec3 p;
    vec3 bg=vec3(.004,.009,.014)*(.85+.65*uv.y+.28*sin(uv.x*8.+uv.y*5.));
    for(int n=0;n<240;n++){
        p=o+k*ray;
        if(p.y< -1.1||k>13.)return bg;
        h=vane(p);
        if(h.x<.00062)break;
        k+=h.x*.62;
    }
    if(h.x>.00062)return bg;
    vec2 e=vec2(1,-1)*.00052;
    vec3 N=normalize(e.xyy*dist(p+e.xyy)+e.yyx*dist(p+e.yyx)+e.yxy*dist(p+e.yxy)+e.xxx*dist(p+e.xxx));
    vec3 L=normalize(uLightMode==3?vec3(-.3,.45,-1):uLightMode==2?vec3(-1,.12,.05):vec3(-.45,.86,.38));
    float sh=1.,u=.006;
    for(int l=0;l<30;l++){
        float m=dist(p+.004*N+L*u);
        sh=min(sh,6.*m/u);
        if(sh<.01||u>1.6)break;
        u+=.84*m;
    }
    sh=clamp(sh,0.,1.);
    float ao=clamp(.09+3.2*dist(p+N*.17)+5.3*dist(p+N*.058),.15,1.);
    vec3 local=frame(p);
    float along=h.z,across=h.w;
    if(h.y==2.)across=local.y+.57*local.x;
    if(h.y==3.){
        float row=floor(local.z-slide+.5);
        across=local.z-slide+.38*(local.y-lift-.043*sin(2.*along+row));
    }
    if(h.y==4.)across=local.z-slide;
    vec3 uvw=vec3(along*12.,across*282.,h.y*27.);
    float fibres=noise3(uvw*.48);
    uvw.y+=2.1*fibres;
    float grain=noise3(uvw)*.63+.37*noise3(uvw*2.37);
    float scale=noise3(vec3(along*63.,across*175.,h.y));
    vec3 tangent=h.y==2.?vec3(.17,.12,1.):h.y==4.?vec3(.27,1.,.13):vec3(1.,.05,.17);
    N=normalize(N+cross(N,tangent)*(.42*(grain-.5)+.18*(fibres-.5))+.062*(scale-.5));
    vec3 base=h.y==1.?vec3(.031,.107,.14):h.y==2.?mix(vec3(.034,.079,.104),vec3(.22,.39,.37),smoothstep(-.32,.06,local.y)):h.y==3.?vec3(.24,.075,.025):mix(vec3(.64,.257,.055),vec3(.24,.075,.025),smoothstep(.45,.89,h.z));
    base*=.21+.72*grain+.57*fibres+.3*scale;
    float pigment=noise3(vec3(local.x*1.8,local.z-slide,2.));
    if(h.y==3.)base*=mix(vec3(.38,.26,.24),vec3(1.54,1.98,2.2),pigment);
    if(h.y<2.5)base*=mix(vec3(.5,.56,.8),vec3(1.4,1.34,1.),noise3(vec3(local.z*.83,local.x*2.8,1.)));
    base*=.62+.59*noise3(local*2.6);
    float sheen=pow(max(0.,dot(N,normalize(vec3(.52,.31,-.86)-ray))),14.);
    float trans=max(0.,dot(N,-L));
    float rim=pow(1.-clamp(dot(-ray,N),0.,1.),3.);
    if(h.y==1.)base*=.95+.48*cos(vec3(1.2,-.5,-2.)+3.8*rim+.74*h.z);
    float spec=pow(max(0.,dot(N,normalize(L-ray))),42.);
    vec3 c=base*(vec3(.115,.153,.18)*ao+max(.0,dot(N,L))*(.06+.94*sh))+.25*spec*sh;
    c+=ao*(rim*(base+.16)*.99+sheen*vec3(.28,.37,.45)+base*trans*.16);
    c*=.6+.43*smoothstep(-.56,.19,local.y);
    return mix(bg,c,1.-smoothstep(1.1,4.5,length(p-aim)));
}
void main(){
    phase=TAU*fract(uTime/3.);
    slide=.176*sin(phase);
    releaseX=.29*smoothstep(.0,.53,uOpen);
    lift=.32*smoothstep(.53,1.,uOpen);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 pixel=vec2(.23,.29)/uResolution.y;
    vec3 c=pow(acesToneMap(.5*(shade(uv-pixel)+shade(uv+pixel))),vec3(.4545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
