#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-05-porous-travertine
// Porous travertine
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

const float TAU = 6.28318530718;
mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
// randCell uses the two multiply/xorshift rounds of Austin Appleby’s public-domain
// fmix32 from MurmurHash3: https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp
float randCell(vec2 id) {
    uvec2 k=uvec2(ivec2(floor(id)));
    uint b=(k.x*1664525u+1013904223u) ^ (k.y*747796405u);
    b=(b^(b>>16u))*2246822519u;
    b=(b^(b>>13u))*3266489917u;
    return float(b>>8u)*(1./16777216.);
}
float field(vec2 p) {
    vec2 k=floor(p), s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(randCell(k),randCell(k+vec2(1,0)),s.x),
               mix(randCell(k+vec2(0,1)),randCell(k+1.),s.x),s.y);
}
float stone(vec2 p) {
    mat2 octave=mat2(1.82,1.07,-1.07,1.82);
    float v=.55*field(p);
    p=octave*p+8.3; v+=.26*field(p);
    p=octave*p+5.7; v+=.13*field(p);
    return v+.06*field(octave*p);
}
float pixel() { return 2./min(uResolution.x,uResolution.y); }
float inside(float d,float w) { return 1.-smoothstep(-w,w,d); }

float noiseVolume(vec3 p){
    vec3 cell=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    vec2 k=cell.xy+cell.z*vec2(71.,113.);
    float a=mix(mix(randCell(k),randCell(k+vec2(1,0)),f.x),mix(randCell(k+vec2(0,1)),randCell(k+1.),f.x),f.y);
    k+=vec2(71.,113.);
    float b=mix(mix(randCell(k),randCell(k+vec2(1,0)),f.x),mix(randCell(k+vec2(0,1)),randCell(k+1.),f.x),f.y);
    return mix(a,b,f.z);
}
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
const vec3 sizeB=vec3(.99,.66,.218);
float bed(vec3 p){
    return p.z+.34*p.y+.052*p.x+.125*(stone(p.xy*1.85+8.)-.5)+.009*(field(p.xy*24.)-.5);
}
float hull(vec3 p){
    vec3 a=abs(p)-sizeB;
    float edge=max(min(a.x,a.y),min(max(a.x,a.y),a.z));
    float r=.006;
    if(edge>-.024)r+=.016*smoothstep(.53,.84,noiseVolume(p*45.))*smoothstep(-.024,-.007,edge);
    vec3 d=a+r;
    return length(max(d,0.))+min(max(d.x,max(d.y,d.z)),0.)-r;
}
// Interconnected vesicles elongated along precipitation surfaces.
float holes(vec3 p,float h){
    vec3 q=vec3(p.xy,h);
    float belt=field(vec2(p.x*2.7,h*18.+7.));
    float v=.46*noiseVolume(q*vec3(9.,12.,25.))+.28*noiseVolume(q*vec3(23.,32.,55.)+5.)
        +.17*noiseVolume(q*74.)+.09*noiseVolume(q*175.);
    float channels=(v-.682+.205*(belt-.5))*.047;
    float pinholes=(noiseVolume(q*vec3(88.,116.,153.)+8.)-.877+.09*(belt-.5))*.007;
    return max(channels,pinholes);
}
float surface(vec3 p){return max(hull(p),holes(p,bed(p)));}
// Soft projection of the full thickness, with a separate contact term.
vec3 ground(vec3 p,vec3 l){
    vec2 d=l.xy/l.z;
    vec2 a=abs(p.xy)-sizeB.xy;
    float contact=length(max(a,0.));
    // In inverse height the four projected edge clearances are affine.
    // Their maximum reaches its minimum at an endpoint or an edge crossing.
    vec4 m=vec4(p.xy,-p.xy)-sizeB.xyxy;
    vec4 b=vec4(d,-d);
    float clearance=100.;
    for(int i=0;i<7;i++){
        int j=i<3?0:(i<5?1:2);
        int k=i<3?i+1:(i<5?i-1:3);
        float den=m[j]-m[k];
        float u=1./.436;
        if(i<6 && abs(den)>.000001)u=max(u,(b[k]-b[j])/den);
        vec4 e=m*u+b;
        clearance=min(clearance,max(max(e.x,e.y),max(e.z,e.w)));
    }
    float visibility=smoothstep(-.34,.34,clearance);
    float f=.92+.13*stone(p.xy*6.)+.06*field(p.xy*300.);
    return vec3(.055,.065,.072)*f*(.24+.76*visibility)*(.17+.83*(1.-exp(-13.*contact)))*exp(-.24*dot(p.xy,p.xy));
}
vec3 study(vec2 uv){
    float phase=TAU*fract(uTime/3.)-2.513274;
    vec3 lamp=normalize(vec3(1.14*sin(phase-.57),-.47+.49*cos(phase),.94-.28*cos(phase)));
    if(uLightMode==2)lamp=normalize(vec3(-1.,-.36+.29*sin(phase),.18+.06*sin(phase)));
    if(uLightMode==3)lamp=normalize(vec3(.2+.68*sin(phase),1.,.62));
    vec3 eye=normalize(vec3(.41,-.87,.77));
    vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
    vec3 origin=right*uv.x+up*uv.y+eye*3.;
    vec3 ray=-eye;
    vec3 floorPos=origin+ray*((-sizeB.z-origin.z)/ray.z);
    vec3 v1=(-sizeB-origin)/ray,v2=(sizeB-origin)/ray;
    vec3 enter=min(v1,v2),leave=max(v1,v2);
    float t=max(enter.x,max(enter.y,enter.z)),end=min(leave.x,min(leave.y,leave.z));
    if(t>end)return ground(floorPos,lamp);
    float prev=t;
    for(int i=0;i<150;i++){
        float d=surface(origin+t*ray);
        if(d<.00018){
            if(d<0.)for(int k=0;k<5;k++){
                float m=.5*(prev+t);
                if(surface(origin+m*ray)>0.)prev=m;else t=m;
            }
            break;
        }
        prev=t;t+=.52*d;
        if(t>end)return ground(floorPos,lamp);
    }
    vec3 p=origin+t*ray;
    const vec2 k=vec2(1.,-1.);
    float e=.00065;
    vec3 n=normalize(k.xyy*surface(p+e*k.xyy)+k.yyx*surface(p+e*k.yyx)+
        k.yxy*surface(p+e*k.yxy)+k.xxx*surface(p+e*k.xxx)+1e-8);
    float h=bed(p),grain=noiseVolume(p*330.),crystal=noiseVolume(p*105.);
    h+=.006*(crystal-.5)+.0016*(grain-.5);
    vec2 q=vec2(p.x+.53*p.y,h);
    float band=stone(q*vec2(2.6,24.)+34.);
    float lam=stone(q*vec2(6.,125.));
    float film=field(q*vec2(15.,325.)+6.);
    float tone=clamp(.53+1.29*(band-.5)+.59*(lam-.5)+.25*(film-.5)+.3*(crystal-.5)+.22*(grain-.5),0.,1.);
    vec3 base=mix(vec3(.31,.163,.074),vec3(.94,.803,.596),tone);
    float pit=smoothstep(.69,.84,.67*crystal+.33*grain+.1*(.5-band));
    float spar=smoothstep(.59,.84,lam+.25*(film-.5));
    base=mix(base,vec3(1.,.92,.78),.47*spar);
    base*=1.-.25*pit;
    float depth=max(0.,-hull(p));
    float wall=smoothstep(.0003,.003,depth);
    base*=mix(vec3(1.),vec3(.88,.78,.63)*(.65+.72*grain),wall);
    float ao=.12+.88*exp(-depth*86.);
    float vis=1.;
    if(depth>.0002)for(int i=1;i<=9;i++){
        float s=float(i*i)*.0011;
        vis=min(vis,smoothstep(-.001,.0015,surface(p+n*.0012+lamp*s)));
    }
    vec3 ns=normalize(n+vec3(grain-.5,crystal-.5,lam-.5)*(.093+.21*pit+.4*wall));
    float nd=max(dot(lamp,ns),0.);
    vec3 fill=vec3(.24,.254,.28)+.13*n.z+.1*max(n.x,0.);
    float shine=pow(max(0.,dot(ns,normalize(lamp+eye))),38.);
    return (base*(fill+.97*nd*vis)+.12*shine*vis)*ao*(.54+.46*smoothstep(-.218,-.13,p.z));
}
// Narkowicz ACES filmic approximation.
vec3 displayColor(vec3 c){
    c*=.76;
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(1./2.2));
}
void main(){
    float dx=max(2.68/uResolution.x,1.96/uResolution.y);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*dx;
    if(uCamMode==1){p=p*.39+vec2(.045,-.13);dx*=.39;}
    vec2 o=dx*vec2(.26,-.2);
    vec3 rgb=.5*(displayColor(study(p+o))+displayColor(study(p-o)));
    if(uLightMode==1)rgb=vec3(dot(rgb,vec3(.2126,.7152,.0722)));
    fragColor=vec4(rgb,1.);
}
