#version 300 es
// Euler buckling thin strip | pinned first mode, displacement control
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-deformation-lib-04-euler-buckling-thin-strip
// Inigo Quilez distance formulations and tetrahedral normals, Krzysztof
// Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md. Original hash retained.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
out vec4 fragColor;
const float PI=3.141592654, TAU=6.283185307, L=2.1, H=.388;
float jaw,angle,turn,apex;
vec4 X,Y;
float meanX;
// K and E/K from arithmetic-geometric means
vec2 elliptic(float k){
    float a=1.,b=sqrt(1.-k*k),e=.5*k*k,w=1.;
    for(int i=0;i<5;i++){
        float c=.5*(a-b);
        e+=w*c*c; w*=2.;
        float t=sqrt(a*b); a=.5*(a+b);b=t;
    }
    return vec2(.5*PI/a,1.-e);
}
void setup(){
    float stroke=.5-.5*cos(TAU*fract(uTime/3.));
    angle=mix(.36+.99*stroke,.98+.56*stroke,clamp(uOpen,0.,1.));
    float k=sin(.5*angle);
    vec2 ke=elliptic(k);
    float q=exp(-PI*elliptic(cos(.5*angle)).x/ke.x);
    vec4 h=vec4(1.,q,q*q,q*q*q);
    float scale=2.*L*PI/(ke.x*ke.x);
    X=scale*q*h/(1.-q*q*h*h);
    Y=scale*sqrt(q)*h/(1.+q*h*h);
    meanX=L/PI*(2.*ke.y-1.);
    jaw=.5*PI*meanX; apex=H+dot(Y,vec4(1));
    turn=TAU*(jaw-1.)/.20;
}
// Fourier series of integrated 1-2k²sn² and of cn, s=L*f/pi
vec2 curve(float f){
    float c=cos(f),s=sin(f),a=2.*c*c-1.,b=2.*s*c;
    vec4 cx=vec4(b,2.*a*b,b*(4.*a*a-1.),4.*a*b*(2.*a*a-1.));
    vec4 cy=vec4(c,c*(2.*a-1.),0.,0.);
    cy.z=2.*a*cy.y-c;cy.w=2.*a*cy.z-cy.y;
    return vec2(meanX*f+dot(X,cx),H+dot(Y,cy));
}
float ribbon(vec3 p,out float f){
    vec2 a=vec2(abs(p.x),p.y);
    f=clamp(atan(max(apex-p.y,0.),abs(p.x)+.000001)*.85+abs(p.x)*.97,0.,PI*.5);
    for(int i=0;i<4;i++){
        vec2 r=curve(f)-a;
        vec2 t=(curve(f+.002)-curve(f-.002))*250.;
        f=clamp(f-dot(t,r)*2.238,0.,PI*.5);
    }
    vec2 d=vec2(length(curve(f)-a)-.0028,abs(p.z)-.1638);
    return length(max(d,0.))+min(max(d.x,d.y),0.)-.0012;
}
float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

float sdCylinderY(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xz), p.y)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCylinderX(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.yz), p.x)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdCylinderZ(vec3 p, float r, float h) {
    vec2 d = abs(vec2(length(p.xy), p.z)) - vec2(r, h);
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

float sdHexPrismY(vec3 p, vec2 h) {
    const vec3 k = vec3(-0.8660254, 0.5, 0.57735027);
    p = abs(p);
    p.xz -= 2.0 * min(dot(k.xy, p.xz), 0.0) * k.xy;
    vec2 d = vec2(
        length(p.xz - vec2(clamp(p.x, -k.z * h.x, k.z * h.x), h.x)) * sign(p.z - h.x),
        p.y - h.y
    );
    return min(max(d.x, d.y), 0.0) + length(max(d, 0.0));
}

// ---------------------------------------------------------------------------
void add(inout vec2 h,float d,float id){if(d<h.x)h=vec2(d,id);}
float bolt(vec3 p){
    return max(sdCylinderY(p,.025,.013)-.003,-sdHexPrismY(p-vec3(0,.013,0),vec2(.013,.012)));
}
vec2 scene(vec3 p){
    vec3 a=vec3(abs(p.x),p.y,abs(p.z));
    vec2 h=vec2(sdRoundBox(p-vec3(0,.042,0),vec3(1.42,.042,.356),.012),2);
    float bound=max(max(a.x-jaw-.005,a.z-.165),max(H-a.y,a.y-apex)-.005);
    if(bound<h.x){
        float f;
        add(h,ribbon(p,f),1.);
    }
    if(p.y-.48>h.x)return h;
    // Split bearing blocks and captive slides
    vec3 e=a-vec3(1.324,.174,0);
    add(h,sdRoundBox(e,vec3(.086,.09,.317),.012),6.);
    add(h,bolt(e-vec3(0,.106,.237)),4.);
    vec3 v=a-vec3(jaw,0,0);
    if(abs(v.x)<.17+h.x){
        add(h,sdRoundBox(v-vec3(0,.18,0),vec3(.127,.078,.31),.011),7.);
        vec3 b=v-vec3(0,H,.244);
        float lug=min(sdCylinderZ(b,.091,.054),sdRoundBox(b+vec3(0,.08,0),vec3(.091,.08,.054),.008));
        add(h,lug,7.);
        add(h,sdCylinderZ(b-vec3(0,0,.056),.060,.007)-.002,5.);
        add(h,sdCylinderZ(b-vec3(0,0,.065),.036,.008)-.002,3.);
        vec2 axis=vec2(cos(angle),-sin(angle));
        vec2 local=vec2(dot(b.xy,axis),dot(b.xy,vec2(-axis.y,axis.x)));
        add(h,sdRoundBox(vec3(local,v.z-.319),vec3(.025,.004,.002),.001),4.);
        // Pivot spans the fork. A radial slot receives the spring.
        float drum=sdCylinderZ(vec3(b.xy,v.z),.061,.188)-.002;
        float slot=sdBox(vec3(local,v.z)-vec3(-.038,0,0),vec3(.042,.0042,.168));
        add(h,max(drum,-slot),9.);
        // Bushing flange and carriage pointer
        add(h,sdCylinderX(vec3(v.x,v.y-.175,v.z),.052,.133)-.002,5.);
        float pointer=sdRoundBox(v-vec3(0,.135,.311),vec3(.038,.033,.005),.003);
        add(h,max(pointer,(abs(v.x)-.005-(v.y-.102)*.8)*.78),10.);
        add(h,sdCylinderX(vec3(v.x,v.y-.175,v.z-.238),.044,.133)-.002,5.);
    }
    add(h,sdCylinderX(a-vec3(0,.175,.238),.028,1.34),3.);
    vec3 d=p-vec3(0,.175,0);
    float radius=length(d.yz);
    float theta=atan(d.z,d.y+1.e-7);
    // Four starts per half. At constant azimuth a revolution advances .20.
    float flute=cos(TAU*(a.x-jaw)/.05+4.*theta);
    add(h,sdCylinderX(d,.039,.045)-.002,4.);
    add(h,max((radius-.034-.0034*flute)*.84,a.x-1.32),8.);
    add(h,sdCylinderX(d-vec3(1.437,0,0),.065,.034)-.003,4.);
    add(h,sdCylinderX(d-vec3(1.507,0,0),.119+.006*cos(4.*(theta-turn)),.043)-.005,5.);
    add(h,sdCylinderX(d-vec3(1.557,0,0),.067,.006)-.002,4.);
    add(h,sdCylinderX(d-vec3(1.563,0,0),.037,.008)-.002,5.);
    return h;
}
float map(vec3 p){return scene(p).x;}
vec3 calcNormal(vec3 p) {
    const float e = 0.0008;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * map(p + k.xyy * e) +
        k.yyx * map(p + k.yyx * e) +
        k.yxy * map(p + k.yxy * e) +
        k.xxx * map(p + k.xxx * e)
    );
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// ---------------------------------------------------------------------------
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float sq(float a){return a*a;}
float shadow(vec3 p,vec3 l){
    float t=.012,s=1.;
    for(int i=0;i<38;i++){
        float x=map(p+l*t);
        s=min(s,6.*x/t);
        if(s<.008||t>2.3||p.y+l.y*t>apex+.02)break;
        t+=max(x,.009);
    }
    return smoothstep(0.,1.,s);
}
vec3 studio(vec3 r,vec3 p,float blur){
    vec3 d=normalize(r+.29*(p-vec3(0,.42,0)));
    float a=blur+.065;
    vec3 env=vec3(.042,.052,.076)+vec3(.13,.16,.22)*smoothstep(-.4,.7,d.y);
    env+=vec3(1.,.86,.67)*2.7*exp(-sq((d.x+.57)/a)-sq((d.y-.49)/.51))*(1.-smoothstep(-.35,.05,d.z));
    env+=vec3(.78,.91,1.)*3.4*exp(-sq((d.y-.72)/(a*.82))-sq((d.z+.66)/.36));
    env+=vec3(1.,.92,.8)*1.6*exp(-sq((d.y-.27)/a)-sq((d.x-.82)/.35));
    env+=vec3(.6,.8,1.)*1.5*exp(-sq((d.y+.21)/a)-sq((d.z-.8)/.45));
    return env;
}
vec3 render(vec2 uv){
    vec3 ta=vec3(.13,.43,0),eye=normalize(vec3(.55,.47,1));
    float frame=2.41;
    if(uCamMode==1){
        ta=vec3(jaw-.19,.48,0);eye=normalize(vec3(.55,.54,1));frame=.85;
    }
    vec3 rt=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,rt);
    vec3 ro=ta+eye*5.8,rd=normalize(-5.8*eye+frame*(uv.x*rt+uv.y*up));
    float floorT=-ro.y/rd.y;
    vec3 inv=1./rd,mid=(vec3(.08,.56,0)-ro)*inv,span=abs(inv)*vec3(1.53,.68,.37);
    vec3 lo=mid-span,hi=mid+span;
    float t=max(lo.x,max(lo.y,lo.z)),stop=min(floorT,min(hi.x,min(hi.y,hi.z)));
    vec2 hit=vec2(1);
    for(int i=0;i<154;i++){
        if(t>stop)break;
        hit=scene(ro+t*rd);
        if(hit.x<.00021)break;
        t+=hit.x*.9;
    }
    bool obj=t<=stop&&hit.x<.00021;
    vec3 p=ro+rd*(obj?t:floorT),n=obj?calcNormal(p):vec3(0,1,0);
    vec3 light=normalize(vec3(-.63,1,.45));
    if(uLightMode==2)light=normalize(vec3(-1,.26,.13));
    if(uLightMode==3)light=normalize(vec3(.2,.6,-1));
    float sh=shadow(p+n*.004,light);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float s=.017*float(i*i);
        ao-=.23*clamp(1.-map(p+n*s)/s,0.,1.);
    }
    if(!obj){
        vec2 q=p.xz;
        float g=.54*vnoise(q*5.)+.25*vnoise(q*45.)+.21*vnoise(q*220.);
        float fall=exp(-.32*sq(q.x+.95)-.22*sq(q.y+.7));
        float contact=length(max(abs(q)-vec2(1.42,.356),0.));
        return vec3(.065,.076,.089)*(.68+.64*g)*(.31+.94*fall)*(.32+.68*sh)*ao*(.42+.58*smoothstep(0.,.19,contact));
    }
    float id=hit.y;
    vec3 tint=vec3(.54,.59,.66);
    float blur=.095;
    vec2 st=vec2(p.x,p.y+p.z);
    if(id==2.){tint=vec3(.075,.095,.123);blur=.23;}
    if(id==4.){tint=vec3(.078,.084,.099);blur=.14;}
    if(id==5.)tint=vec3(.92,.45,.105);
    if(id==6.){tint=vec3(.14,.165,.19);blur=.22;}
    if(id==7.){tint=vec3(.31,.35,.4);blur=.22;st.x=abs(p.x)-jaw;}
    if(id==8.)tint=vec3(.29,.27,.24);
    if(id==1.){
        float f;ribbon(p,f); st=vec2(sign(p.x)*f,p.z);
        tint=mix(vec3(.052,.119,.29),vec3(.094,.205,.42),vnoise(st*vec2(3,17)));
        tint=mix(tint,vec3(.68,.74,.82),smoothstep(.16,.165,abs(p.z)));
        blur=.088;
    }
    if(id==9.){
        tint=vec3(.11,.12,.14);
        st=vec2(atan(p.y-H,abs(p.x)-jaw+.000001)+angle,p.z);
    }
    if(id==10.)tint=vec3(.91,.24,.037);
    if(id==5.&&p.x>1.45){
        float angleOnRim=atan(p.z,p.y-.175+.000001)-turn;
        st=vec2(.11*cos(angleOnRim),p.x);
        float mark=smoothstep(.982,.994,cos(angleOnRim))*smoothstep(1.474,1.48,p.x);
        mark=max(mark,.79*(1.-smoothstep(.002,.004,abs(p.x-1.48))));
        tint=mix(tint,vec3(.042,.027,.01),mark);
    }
    if(id==5.&&p.x<1.4)st.x=abs(p.x)-jaw;
    if(id==3.&&p.y>.29)st=vec2(length(vec2(abs(p.x)-jaw,p.y-H)),p.z);
    if(id==8.)st=vec2(p.x,.03*cos(atan(p.z,p.y-.175+.000001)-turn));
    float grain=vnoise(st*vec2(13,335))-.5;
    grain*=.67;
    float patina=vnoise(st*vec2(9,61))-.5;
    float fine=vnoise(st*271.)-.5;
    if(id==2.&&p.z>.35){
        float x=abs(p.x);
        float ticks=1.-smoothstep(.0008,.0029,abs(mod(x+.0125,.025)-.0125));
        float high=abs(mod(x+.05,.1)-.05)<.01?.048:.065;
        tint=mix(tint,vec3(.78,.73,.57),ticks*smoothstep(high-.002,high+.002,p.y)*step(x,1.205));
    }
    vec3 ns=normalize(n+vec3(fine*.018,grain*.031,grain*.053));
    vec3 r=reflect(rd,ns);
    vec3 env=studio(r,p,blur+.048*patina);
    float facing=clamp(dot(-rd,ns),0.,1.);
    float key=max(0.,dot(ns,light));
    vec3 fres=mix(tint,vec3(.91),pow(1.-facing,5.));
    float spot=exp((dot(r,light)-1.)*32.);
    float blocked=1.;
    for(int i=1;i<=4;i++){
        float a=.029*float(i*i);
        blocked=min(blocked,smoothstep(-.025,.39,map(p+n*.004+r*a)/a));
    }
    env*=.24+.76*blocked;
    vec3 c=fres*(env*(.60+.40*sh)+spot*sh*2.)+tint*(.075+.27*key*sh);
    float tool=vnoise(st*vec2(34,650))-.5;
    return c*ao*ao*(1.+.18*grain+.12*fine+.13*patina+.14*tool);
}
void main(){
    setup();
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 d=vec2(.23,-.24)/uResolution.y;
    vec3 col=.5*(acesToneMap(render(uv+d))+acesToneMap(render(uv-d)));
    col=pow(max(col,vec3(.0003)),vec3(.45455));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
