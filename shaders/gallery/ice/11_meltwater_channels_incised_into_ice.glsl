#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-11-meltwater-channels-incised-into-ice
// Supraglacial confluence. Filmic curve by Krzysztof Narkowicz.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen,uLoop;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float PI=3.14159265;
const float TAU=6.28318531;
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    mat2 turn=mat2(.8,.6,-.6,.8);
    return .55*noise2(p)+.27*noise2(turn*p*2.13+5.)
         +.13*noise2(p*4.57-9.)+.05*noise2(turn*p*9.12);
}
float gauss(float x){return exp(-x*x);}
float blendMin(float a,float b,float k){
    float d=max(k-abs(a-b),0.);
    return min(a,b)-.25*d*d/k;
}
vec4 streams(vec2 p){
    float y=p.y;
    float axis=.415*sin(2.76*y+.39)-.25*y+.052*sin(5.1*y-.6);
    float width=.369+.054*cos(4.*y+1.)-.113*smoothstep(.16,.72,y);
    float fork=.30+1.08*(y-.17)+.116*sin(6.*y+.9);
    return vec4(p.x-axis,width,p.x-fork,.176+.027*sin(9.*y));
}
float cut(vec2 p){
    vec4 s=streams(p);
    float d=blendMin(abs(s.x)-s.y,max(abs(s.z)-s.w,.17-p.y),.09);
    return d+.089*(noise2(p*5.)-.5)+.032*(noise2(p*18.)-.5);
}
float field(vec3 p){
    float d=cut(p.xy);
    vec2 q=p.xy;
    float cap=.224+.132*(noise2(q*2.7)-.5)+.043*(noise2(q*9.)-.5)+.011*(noise2(q*33.)-.5);
    cap-=.047*exp(-max(d,0.)*6.);
    vec2 wall=mat2(.8,.6,-.6,.8)*q;
    float lip=.046*noise2(wall*10.+p.z*vec2(4.,-2.))+.013*noise2(q*34.-p.z*7.);
    lip+=.014*noise2(vec2(q.x*7.+q.y*9.,p.z*47.+noise2(q*5.)));
    lip+=.025*gauss((p.z-.013)*29.);
    return -blendMin(cap-p.z,d-.14*p.z-lip+.027,.091);
}
float shadow(vec3 p,vec3 l){
    float v=1.,t=.013;
    for(int i=0;i<20;i++){
        vec3 q=p+l*t;
        if(q.z>.31) break;
        float d=field(q);
        v=min(v,9.*d/t);
        if(v<0.)break;
        t+=clamp(d*.61,.009,.085);
    }
    return smoothstep(-.05,1.,v);
}
// Crossfade two translating fields at restarts, with zero endpoint derivatives.
float phase;
float current(vec2 p,float t){
    vec4 a=streams(p);
    float fork=smoothstep(-.14,.14,abs(a.x)-a.y-abs(a.z)+a.w)*smoothstep(.18,.51,p.y);
    vec2 v=vec2(a.x*.34/a.y,a.z*.18/a.w);
    float y=p.y+.54*t;
    vec2 q=vec2(v.x,y+.29*v.x*v.x);
    vec2 r=vec2(v.y,y-.19*v.y);
    q+=.039*vec2(noise2(q*13.),noise2(q*11.+7.));
    r+=.037*vec2(noise2(r*13.),noise2(r*11.+7.));
    return mix(fbm(q*vec2(18.,27.)),fbm(r*vec2(20.,31.)),fork);
}
float flow(vec2 p){
    float t=fract(phase+.5);
    float b=.5+.5*cos(TAU*phase);
    // Hold RMS wave height across the dissolve so whitecaps persist.
    return .5+(mix(current(p,phase),current(p,t),b)-.5)*inversesqrt(b*b+(1.-b)*(1.-b));
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(vec3(.23,-.85,1.07));
    vec3 right=normalize(cross(vec3(0,0,1),eye)),up=cross(eye,right);
    vec3 target=macro?vec3(.27,.37,.089):vec3(.0,.08,.11);
    vec3 ro=target+eye*(macro?1.77:4.15);
    vec3 rd=normalize(eye*(-3.35)+right*uv.x+up*uv.y);
    vec3 sun=normalize(uLightMode==2?vec3(1.,-.3,.24):uLightMode==3?vec3(.1,1.,.6):vec3(-.57,.72,.86));
    float end=-ro.z/rd.z,t=(.32-ro.z)/rd.z;
    for(int i=0;i<70;i++){
        float h=field(ro+rd*t);
        if(h<.00019||t>=end)break;
        t+=max(.00008,h*.47);
    }
    vec3 p=ro+rd*min(end,t);
    vec2 e=vec2(.0018,0.);
    vec3 c;
    if(t>=end){
        float f=flow(p.xy);
        // Symmetric footprint limits glint aliasing on the distant reaches.
        vec2 w=vec2(clamp(t*2.1/uResolution.y,.0024,.009),0.);
        vec2 g=vec2(flow(p.xy+w.xy)-flow(p.xy-w.xy),
                    flow(p.xy+w.yx)-flow(p.xy-w.yx))*(.0009/w.x);
        vec3 n=normalize(vec3(-g*8.9,1.));
        float sh=shadow(p,sun);
        float depth=max(0.,-cut(p.xy+.047*rd.xy+.082*n.xy));
        float shoal=exp(-depth*12.);
        c=mix(vec3(.001,.066,.136),vec3(.057,.46,.49),shoal);
        c*=(.245+.77*sh)*(.43+.94*f)*(.53+.47*smoothstep(0.,.096,-cut(p.xy)));
        vec3 r=reflect(rd,n);
        float sky=smoothstep(-.08,.1,-cut(p.xy+.17*r.xy/max(.15,r.z)));
        float fresnel=.025+.67*pow(1.-clamp(dot(-rd,n),0.,1.),4.);
        c+=mix(vec3(.08,.22,.32),vec3(.49,.79,1.),sky)*fresnel;
        c+=vec3(1.53,1.46,1.36)*sh*pow(max(0.,dot(r,sun)),93.);
        c+=vec3(.62,.84,1.)*smoothstep(.675,.866,f+.14*(noise2(p.xy*187.)-.5));
    }else{
        vec3 n=normalize(vec3(field(p+e.xyy)-field(p-e.xyy),field(p+e.yxy)-field(p-e.yxy),field(p+e.yyx)-field(p-e.yyx)));
        vec2 q=mat2(.8,-.6,.6,.8)*p.xy+p.z*vec2(.72,.81);
        float grain=fbm(q*213.),frost=fbm(p.xy*5.+.67*fbm(p.xy*19.));
        float level=p.z+.025*sin(p.y*3.+p.x)+.019*fbm(p.xy*13.);
        float layer=fbm(vec2(level*90.,q.y*8.));
        float crust=smoothstep(.073,.264,p.z+.13*(frost-.5)+.086*(grain-.5)+.043*(layer-.5));
        vec3 ice=mix(vec3(.021,.24,.33)*(.31+1.31*layer),vec3(.93,1.08,1.2),crust);
        float sh=shadow(p+n*.006,sun);
        float ledge=gauss((level-.092)*75.)*smoothstep(.25,.7,frost);
        ice+=vec3(.08,.24,.28)*ledge;
        vec3 ns=normalize(n+vec3(grain-.5,fbm(q*139.+4.)-.5,noise2(q*182.)-.5)*.53);
        float k=max(dot(ns,sun),0.);
        c=ice*(vec3(.11,.22,.31)*(.57+.43*n.z)+vec3(1.17,1.09,.98)*sh*k)*(.36+.63*frost+.59*grain);
        c+=vec3(.003,.037,.054)*exp(-p.z*6.)+vec3(.16,.22,.26)*smoothstep(.68,.87,grain);
        c+=.72*sh*pow(max(0.,dot(reflect(rd,ns),sun)),65.);
        // Discontinuous tension fractures with a light-catching edge.
        float fiss=p.y+.44*p.x+.035*fbm(p.xy*9.)+.09*fbm(p.xy*2.)+.005*grain;
        float crack=min(abs(fiss+.71),abs(fiss-.94-.18*p.x));
        float weight=smoothstep(.29,.64,fbm(p.xy*4.))*smoothstep(.09,.21,p.z);
        c*=1.-weight*(.41*gauss(crack*53.)+.49*gauss(crack*340.));
        c+=.22*weight*gauss((crack-.005)*511.);
    }
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    phase=fract(uTime/3.);
    vec2 p=gl_FragCoord.xy-.5*uResolution,off=vec2(.23,-.18);
    vec3 c=.5*(render((p-off)*2./uResolution.y)+render((p+off)*2./uResolution.y));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
