#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265359;
// David Hoskins hash and Krzysztof Narkowicz filmic curve, see THIRD_PARTY_NOTICES.md.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-05-crumpled-foil-developable-ridges

// -----------------------------------------------------------------------------
// Deterministic Hashes & Value Noise
// -----------------------------------------------------------------------------
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float crush,span,phase,px;
float sq(float x){return x*x;}
// Barycentric interpolation with a slight bow that vanishes on triangle edges.
float crease(float x){return sqrt(x*x+.00021);}
float facets(vec2 q){
    q.x+=.43*q.y;
    vec2 i=floor(q), f=q-i;
    float a=hash12(i), b=hash12(i+vec2(1,0));
    float c=hash12(i+vec2(0,1)),d=hash12(i+1.);
    float m=min(f.x,f.y);
    m+=.24*m*(1.-max(f.x,f.y))*abs(f.x-f.y);
    return a+(b-a)*f.x+(c-a)*f.y+(a+d-b-c)*m-.5;
}
vec2 warp(vec2 p){
    return p+.019*sin(p.yx*vec2(7.,6.)+p*3.)+.008*sin(16.*p.yx+4.*p);
}
float edge(vec2 p){
    vec2 d=abs(warp(p))-vec2(.78,.57);
    return max(d.x,d.y)+.004*(vnoise(p*45.)-.5);
}
// Buckle a smoothly varying patch in opposite directions about its yield lines.
float buckle(vec2 p){
    float a=.68*facets(p)+.32*(vnoise(p)-.5);
    return .75*(crease(a+.085)-.19)+.42*a;
}
float height(vec2 uv){
    // Continue the outer edge at constant height beyond the tracing domain.
    vec2 p=clamp(uv,vec2(-.812,-.602),vec2(.812,.602));
    vec2 q=warp(p);
    float a=facets(q*3.7+2.17);
    float b=buckle(rot2(.83)*q*7.6+11.3);
    float c=buckle(rot2(-.52)*q*16.1-5.8);
    float h=.056+.131*a+.058*b-.013*c-.055*crease(a+b*.44);
    float curl=3.31*sq(max(0.,dot(p,vec2(.65,-.76))-.551));
    curl*=.95+.05*cos(12.*dot(p,vec2(.76,.65)));
    // Local bearing valley opposite the diagonal between the two low corners.
    vec2 seat=(p-vec2(.32,-.23))*vec2(5.5,7.5);
    h-=.081*exp(-dot(seat,seat));
    h=mix(h,.053+.17*h,smoothstep(.087,.32,curl));
    float lip=1.45*sq(max(0.,dot(p,vec2(-.6,.8))-.62));
    return span*(max(0.,h)*(1.+.63*crush)+curl+lip)+.00018;
}
float relief(vec2 p){
    vec2 q=warp(p);
    float d=buckle(rot2(.29)*q*34.+21.);
    float e=buckle(rot2(1.2)*q*76.+4.);
    float stress=.19+1.12*smoothstep(.0,.34,abs(facets(q*3.7+2.17)));
    return height(p)+span*stress*(.0032*d-.0011*e+.0004*crease(e+d));
}
// Trace in descending height, bracketing either orientation of the membrane.
bool trace(vec2 base,vec2 slope,out vec3 pos,out bool reverseSide){
    float z=.92,prev=1.,last=z;
    for(int i=0;i<140;i++){
        vec2 q=(base+slope*z)/span;
        float f=z-height(q);
        if(f*prev<=0.){
            float lo=z,hi=last;
            for(int j=0;j<10;j++){
                float t=.5*(lo+hi);
                if((t-height((base+slope*t)/span))*prev>0.)hi=t;else lo=t;
            }
            float t=.5*(lo+hi);
            vec2 p=(base+slope*t)/span;
            if(edge(p)<0.){pos=vec3(p,t);reverseSide=prev<0.;return true;}
        }
        if(z<=0.)break;
        last=z;prev=f;
        z=max(0.,z-max(.00145,.21*abs(f)));
    }
    return false;
}
float card(vec3 r,vec3 l,vec2 size,float w){
    vec3 a=normalize(cross(vec3(0,0,1),l)),b=cross(l,a);
    vec2 d=abs(vec2(dot(r,a),dot(r,b)))/max(.01,dot(r,l))-size;
    return 1.-smoothstep(-w,w,max(d.x,d.y));
}
vec3 key(){
    vec3 l=vec3(-.31+.94*sin(phase),.83,.96+.42*cos(phase));
    if(uLightMode==2)l=vec3(1.,.42*sin(phase),.21);
    if(uLightMode==3)l=vec3(.52*sin(phase),1.,.32);
    return normalize(l);
}
vec3 studio(vec3 r,vec3 p,float w){
    vec3 d=normalize(r+p*.36);
    vec3 col=mix(vec3(.023,.027,.035),vec3(.25,.272,.31),smoothstep(-.06,.82,d.z));
    col*=1.-.93*card(d,normalize(vec3(.36,.62,.92)),vec2(.37,.91),.11);
    col+=vec3(1.65,1.59,1.47)*card(d,key(),vec2(.37,.21),w)*(.28+.72*smoothstep(.73,1.,dot(d,key())));
    col+=vec3(.94,1.22,1.65)*card(d,normalize(vec3(-1,.21,.43)),vec2(.19,.83),w);
    col+=vec3(1.45,1.13,.86)*card(d,normalize(vec3(1,-.19,.37)),vec2(.39,.15),w);
    col+=vec3(.56,.66,.78)*card(d,normalize(vec3(.2,-1,.48)),vec2(.68,.44),.26);
    return col;
}
vec3 table(vec2 b){
    vec2 q=b/span;
    float h=height(clamp(q,vec2(-.78,-.57),vec2(.78,.57)));
    // A narrow lifted tip covers only a fraction of the extended source.
    float effective=h/(1.+3.8*h);
    float ao=smoothstep(-.95*effective,.055+effective,edge(q));
    vec3 l=key();
    vec2 s=q+l.xy*effective/(span*max(.43,l.z));
    float shadow=smoothstep(-.009-.8*effective,.009+.8*effective,edge(s));
    float grain=.77+.18*vnoise(b*412.)+.1*vnoise(b*104.)+.1*vnoise(b*13.);
    return vec3(.085,.095,.109)*grain*(.09+.39*ao+.52*shadow)*exp(-.52*dot(b+.35,b+.35));
}
vec3 render(vec2 uv){
    vec3 eye=normalize(vec3(.36,-.93,uCamMode==1?.76:1.09));
    vec3 side=normalize(vec3(-eye.y,eye.x,0)),up=cross(eye,side);
    vec3 target=uCamMode==1?vec3(.46,-.34,.107):vec3(0,0,.067);
    vec3 o=target+side*uv.x+up*uv.y;
    vec2 slope=eye.xy/eye.z,base=o.xy-o.z*slope;
    vec3 p;
    bool back;
    if(!trace(base,slope,p,back))return table(base);
    vec2 q=p.xy,e=vec2(max(.00065,.72*px)/span,0);
    vec2 g=vec2(relief(q+e)-relief(q-e),relief(q+e.yx)-relief(q-e.yx))/(2.*e.x*span);
    float roll=vnoise(q*vec2(43,610))-.5;
    g.y+=.044*roll;
    vec3 n=normalize(vec3(-g,1));

    if(back)n=-n;
    vec3 r=reflect(-eye,n);
    vec3 f=mix(back?vec3(.94,.34,.135):vec3(.91,.935,.96),vec3(1),pow(1.-clamp(dot(n,eye),0.,1.),5.));
    vec3 c=studio(r,p,.185+.085*roll);
    if(back){
        // Diffuse bounce from the worktop and a low strip on the open side.
        c=.36*c+vec3(.068,.051,.039)+vec3(.81,.68,.59)*exp(-sq((r.x+.33)/.26));
    }
    float occ=0.;
    for(int i=0;i<6;i++){
        vec2 v=rot2(float(i)*2.4)*vec2(.054+.018*float(i),0);
        occ+=(1.-smoothstep(-.02,0.,edge(q+v)))*max(0.,(height(q+v)-p.z)/length(v));
    }
    return (c+.012)*f*exp(-.28*min(occ,4.));
}
void main(){
    crush=clamp(uOpen,0.,1.);
    span=1.-.11*crush;
    phase=2.*PI*fract(uTime/3.);
    px=(uCamMode==1?.59:1.55)/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 off=rot2(float(i)*1.570796)*vec2(.125,.375);
        c+=.25*render(uv+off*px);
    }
    c=pow(acesToneMap(c*.82),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
