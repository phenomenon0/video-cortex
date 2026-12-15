#version 300 es
// Corner-cube retroreflector
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-04-corner-cube-retroreflector
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uOpen;
uniform int uLightMode; // 0 studio, 1 neutral, 2 grazing, 3 backlit
uniform int uCamMode;   // 1 macro
out vec4 fragColor;
uniform float uTime;
float hashCell(ivec2 p) {
    uint h = uint(p.x)*2246822519u + uint(p.y)*3266489917u + 1597334677u;
    h ^= h >> 16u;
    h *= 2246822519u;
    return float(h ^ (h >> 13u)) / 4294967295.;
}

float noise2(vec2 p) {
    ivec2 i=ivec2(floor(p));
    vec2 f=fract(p);
    f *= f*(3.-2.*f);
    return mix(mix(hashCell(i),hashCell(i+ivec2(1,0)),f.x),
               mix(hashCell(i+ivec2(0,1)),hashCell(i+ivec2(1)),f.x),f.y);
}

const float H=.333;
const vec3 Z=vec3(0,0,1);
const vec3 axis=vec3(.577350269);
const vec3 X=vec3(-.707106781,.707106781,0);
const vec3 Y=vec3(-.408248290,-.408248290,.816496581);
vec3 cube(vec3 p){return X*p.x+Y*p.y+axis*p.z;}
vec3 local(vec3 p){return vec3(dot(X,p),dot(Y,p),dot(axis,p));}
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
float least(vec3 x){return min(min(x.x,x.y),x.z);}
vec3 eye;
vec2 shift;
vec3 key;
float card(vec2 p,vec2 b,float w){
    vec2 q=abs(p)-b;
    return 1.-smoothstep(-w,w,max(q.x,q.y));
}
// Finite strip banks around the optical bench, projected on a studio dome.
vec3 room(vec3 p,vec3 d,float w){
    vec3 r=normalize(d+.43*p);
    if(uLightMode==2) r.xy=vec2(-r.y,r.x);
    if(uLightMode==3) r.xy=-r.xy;
    float a=atan(r.y,r.x+1e-7);
    float h=r.z+.16*r.x;
    vec3 c=mix(vec3(.012,.021,.038),vec3(.19,.32,.49),smoothstep(-.58,.83,h));
    c*=.24+.76*smoothstep(-.1,.28,abs(h-.2));
    c+=vec3(.29,.56,.95)*gauss((h-.02)/(.067+w));
    vec2 q=vec2(a,h);
    vec3 base=c;
    c+=vec3(2.6,3.5,4.1)*card(q-vec2(.83,.32),vec2(.38,.56),w)
        *(.26+.74*smoothstep(.009,.018+w,abs(a-.68)));
    c+=vec3(2.,1.36,.79)*card(q-vec2(-2.19,.34),vec2(.64,.14),w);
    c+=vec3(.54,.79,1.2)*card(q-vec2(-.64,.46),vec2(.12,.84),w);
    c+=vec3(2.7,3.,3.4)*card(q-vec2(2.43,.45),vec2(.115,.63),w);
    c=mix(base,c,smoothstep(.07,.39,length(r.xy)));
    c+=vec3(1.7,1.9,2.)*card(r.xy-vec2(-.47,.35),vec2(.19,.48),w)*smoothstep(.4,.66,r.z);
    return c;
}
// Radiance in the plane of the camera, with a segmented annular illuminator.
vec3 source(vec2 p){
    float r=length(p),a=atan(p.y,p.x+1e-8);
    float gap=mix(1.,smoothstep(.028,.094,abs(sin(3.*a+.42))),smoothstep(.222,.274,r));
    float band=abs(r-.293);
    float luminous=(1.-smoothstep(.011,.022,band))*gap;
    vec3 c=vec3(.017,.037,.065)*(.7+.5*cos(a+.5)*smoothstep(.01,.1,r));
    c+=vec3(.055,.14,.24)*gauss((r-.21)/.054);
    c+=vec3(.24,.49,.65)*(gauss((r-.228)/.004)+.63*gauss((r-.335)/.005))*(.6+.4*sin(a*2.));
    c+=vec3(.08,.19,.23)*gauss((r-.108)/.008)*(.55+.45*cos(a-2.));
    c+=vec3(.3,.52,.8)*gauss((r-.082)/.023)*gauss((p.x+.05)/.034);
    c+=vec3(1.,.39,.084)*(luminous*4.8+.54*gauss(band/.037)*gap+.084*gauss(band/.105))
        *(uLightMode==1?.21:1.);
    c+=vec3(1.,.89,.57)*gauss(band/.009)*gap;
    // Recessed lamp carrier and concentric lips around the objective.
    float rim=gauss((r-.258)/.003)+gauss((r-.319)/.003);
    c+=vec3(.65,.43,.22)*rim*(.56+.43*cos(2.*a+.4));
    c+=vec3(.19,.39,.58)*(gauss((r-.126)/.0028)+gauss((r-.142)/.004))*
        (.52+.48*sin(2.*a-.45));
    c*=1.-.53*gauss((r-.171)/.016);
    c+=vec3(.11,.28,.44)*gauss((r-.193)/.005)*(.53+.47*cos(a+.34));
    c+=vec3(.76,.94,1.)*gauss(length(p-vec2(-.052,-.023))/.011);
    return c;
}
vec3 optic(vec2 uv,vec3 d){
    vec3 p=cube(vec3(uv,H)),v=cube(d);
    float seam=1.,glint=0.;
    vec3 filterColor=vec3(1);
    int hits=0;
    for(int j=0;j<3;j++){
        vec3 t=mix(vec3(100.),-p/min(v,vec3(-1e-7)),lessThan(v,vec3(-1e-7)));
        float l=least(t);
        if(l>=99. || dot(p+l*v,axis)>H)break;
        p+=l*v;
        int k=t.x<=min(t.y,t.z)?0:(t.y<=t.z?1:2);
        vec2 s=vec2(p[(k+1)%3],p[(k+2)%3]);
        float b=min(s.x,s.y);
        seam=min(seam,b);
        glint=max(glint,gauss((b-.0037)/.00085)*(.55+.45*cos(19.*max(s.x,s.y)+float(k))));
        filterColor*=vec3(.895,.935,.974)*(.965+.045*noise2(s*94.));
        v[k]=-v[k]; hits++;
    }
    vec3 outDir=local(v);
    vec2 exitP=local(p).xy+outDir.xy*((H-dot(p,axis))/max(.00001,outDir.z));
    vec3 c;
    if(hits==3){
        vec2 point=exitP+outDir.xy*(eye.z/outDir.z);
        c=source((point-eye.xy-shift)*1.31);
    }else {
        // Intersect the escaped ray with a cylindrical bank of light panels.
        float aa=max(dot(outDir.xy,outDir.xy),.00001);
        float bb=dot(exitP,outDir.xy);
        float travel=(sqrt(bb*bb+aa*(.68*.68-dot(exitP,exitP)))-bb)/aa;
        vec3 wall=vec3(exitP,0)+travel*outDir;
        float z=wall.z;
        float phase=uLightMode==2?1.57:(uLightMode==3?3.14:0.);
        float az=atan(wall.y,wall.x+1e-8)+phase;
        vec2 panel=vec2(sin(az),cos(az));
        float h=z+.12*panel.y;
        float b=panel.y+.27*panel.x;
        float bank=card(vec2(b+.15,h-.44),vec2(.44,.31),.014);
        float rails=smoothstep(.004,.017,abs(h-.285))*smoothstep(.005,.021,abs(b+.32));
        float grad=gauss((h-.34)/.26);
        c=room(vec3(exitP,0),outDir,.022)*(.09+.26*grad);
        c+=vec3(.11,.26,.46)*(.18+grad)*(.62+.52*panel.x);
        c+=vec3(1.3,1.61,1.84)*bank*(.18+.82*rails)*(.19+grad)*(.6+.37*panel.x);
        c+=vec3(.91,.72,.5)*gauss((h-.12)/.056)*smoothstep(.1,.8,b);
        c+=vec3(.46,.76,.94)*gauss((h-.515)/.024);
    }
    c*=filterColor;
    float lip=least(cube(vec3(exitP,H)));
    c*=.3+.7*smoothstep(.0,.007,lip);
    return mix(vec3(.006,.012,.018),c,smoothstep(.00065,.0028,seam))+
        vec3(.28,.39,.48)*glint;
}
// Intersection of a truncated triangular blank with reliefs at both ends.
void clipPlane(vec3 o,vec3 d,vec3 n,float b,inout float t,inout float farT,inout vec3 normal){
    float den=dot(d,n);
    float h=(b-dot(o,n))/(abs(den)<1e-8?1e-8:den);
    if(den<0.){if(h>t){t=h; normal=normalize(n);}}
    else farT=min(farT,h);
}
vec3 sides(vec2 q){return (X*q.x+Y*q.y)*1.22474487;}
float outline(vec2 q){
    vec3 g=sides(q);
    return max(-least(g)-.325,-least(-g)-.591);
}
vec3 bench(vec3 p){
    float shade=1.;
    for(int i=0;i<=21;i++){
        float z=.37*float(i)/21.;
        float b=outline(p.xy+key.xy*z/key.z);
        shade=min(shade,smoothstep(-.004-.39*z,.004+.39*z,b));
    }
    float occl=.23+.77*smoothstep(-.008,.16,outline(p.xy));
    float grain=.69+.36*noise2(p.xy*395.)+.21*noise2(p.xy*38.)+.18*noise2(p.xy*6.);
    float lamp=.36+.92*exp(-1.65*sq(p.x+.49)-1.4*sq(p.y-.34));
    return vec3(.036,.049,.063)*grain*lamp*occl*(.24+.76*shade);
}
vec3 view(vec3 d){
    float t=0.,endT=100.;
    vec3 n=Z;
    clipPlane(eye,d,Z,0.,t,endT,n);
    clipPlane(eye,d,-Z,.37,t,endT,n);
    for(int i=0;i<3;i++){
        vec3 m=normalize(vec3(X[i],Y[i],0));
        for(int j=0;j<2;j++){
            vec3 w=j==0?-m:m;
            float b=j==0?.325:.591;
            clipPlane(eye,d,w,b,t,endT,n);
            clipPlane(eye,d,w+Z,b-.009,t,endT,n);
            clipPlane(eye,d,w-Z,b+.361,t,endT,n);
        }
    }
    if(t>endT)return bench(eye-d*((eye.z+.37)/d.z));
    vec3 p=eye+d*t;
    vec3 g=sides(p.xy);
    float edge=-least(g)-H*.70710678;
    float rim=-outline(p.xy);
    float grain=noise2(p.xy*615.+p.z*203.)-.5;
    float shine=.019;
    vec3 tint=vec3(.039,.055,.075);
    if(n.z>.99){
        if(edge<0.)return optic(p.xy,d);
        int k=g.x<=min(g.y,g.z)?0:(g.y<=g.z?1:2);
        vec3 outer=-normalize(vec3(X[k],Y[k],0));
        if(edge<.009){n=normalize(Z-outer*(1.-edge*70.));shine=.82;}
        else if(edge<.016){shine=.63;tint=vec3(.65,.68,.71);}
        else if(edge<.021)tint*=.12;
        if(rim<.012)shine=.76;
        int a=g.x>=max(g.y,g.z)?0:(g.y>=g.z?1:2);
        vec2 radial=normalize(vec2(X[a],Y[a]));
        vec2 q=p.xy-.547*radial;
        float r=length(q);
        if(r<.029){
            float angle=atan(q.y,q.x+1e-8);
            float hex=r*cos(mod(angle+.22+float(a),1.04719755)-.52359877);
            vec3 lateral=vec3(q/max(.00001,r),0);
            if(r>.025){n=normalize(Z-.7*lateral);shine=.54;}
            else if(r>.0225 || hex<.009)return vec3(.005,.008,.012);
            else{
                n=normalize(Z+lateral*(.2+.67*smoothstep(.016,.0225,r)-.85*(1.-smoothstep(.009,.011,hex))));
                shine=.64;grain+=.19*sin(r*2900.);
            }
        }
    }else if(abs(n.z)>.1)shine=.7;
    else{
        float band=abs(p.z+.052);
        tint*=.76+.25*noise2(vec2(p.z*680.,(p.x+p.y)*9.));
        if(band<.004)tint*=.13;
        if(band>.004 && band<.006)shine=.47;
    }
    float ao=.28+.72*smoothstep(-.37,-.20,p.z);
    vec3 refl=room(p,reflect(d,n),mix(.23,.055,shine));
    float diffuse=.14+.38*max(0.,dot(key,n));
    vec3 color=tint*diffuse+refl*mix(tint*.68,vec3(.83,.89,.95),shine);
    return color*ao*(1.+grain*.27);
}
void main(){
    float a=6.283185307*fract(uTime/3.);
    eye=vec3(.51+.34*sin(a)+.21*uOpen,-.54+.12*cos(a),2.85);
    shift=vec2(.064*cos(a)+.23*uOpen,-.025*sin(a)+.035*uOpen);
    if(uLightMode==2)shift.x+=.048;
    if(uLightMode==3)shift.y-=.028;
    key=normalize(uLightMode==2?vec3(1.,.1,.42):(uLightMode==3?vec3(.25,1.,.7):vec3(-.8,-.41,1.)));
    vec3 f=normalize(vec3(0,.106,-.08)-eye);
    vec3 right=normalize(cross(f,vec3(0,1,0))),up=cross(right,f);
    float scale=max(1.44/uResolution.x,1.17/uResolution.y);
    vec3 c=vec3(0);
    for(int j=0;j<2;j++)for(int i=0;i<2;i++){
        vec2 uv=(gl_FragCoord.xy-.5*uResolution+(vec2(i,j)-.5)*.5)*scale;
        if(uCamMode==1)uv=uv*.4+vec2(.043,-.139);
        c+=view(normalize(f*3.+right*uv.x+up*uv.y));
    }
    c*=.25;
    // ACES fit by Krzysztof Narkowicz.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
