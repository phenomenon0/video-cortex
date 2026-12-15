#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-01-human-iris-fibres-responding-to-pupil-dilation
// Optional uDilation (0..1) dilates the pupil and compresses the stroma inside a fixed limbus.
precision highp float;
uniform vec2 uResolution;
uniform float uDilation;
out vec4 fragColor;

float pixel(){ return 2.0 / min(uResolution.x, uResolution.y); }
vec2 screen(){ return (gl_FragCoord.xy - 0.5*uResolution)*pixel(); }
float sat(float x){ return clamp(x,0.0,1.0); }
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
mat2 turn(float a){ float c=cos(a),s=sin(a); return mat2(c,s,-s,c); }
const float limbus=.91;
float periodicNoise(float angle,float cells,float radius){
    float u=angle*cells/6.2831853;
    vec2 id=vec2(mod(floor(u),cells),floor(radius));
    vec2 nextID=vec2(mod(id.x+1.,cells),id.y);
    vec2 f=vec2(fract(u),fract(radius));f=f*f*(3.-2.*f);
    return mix(mix(hash(id),hash(nextID),f.x),
               mix(hash(id+vec2(0,1)),hash(nextID+vec2(0,1)),f.x),f.y);
}
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
const float tau=6.283185307;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float pn(float a,float n,float y){return periodicNoise(a,n,y)-.5;}
float pore(vec2 p,float count,float seed){
    float x=p.x*count/tau, d=3.;
    for(int i=-1;i<=1;i++){
        float k=floor(x)+float(i);
        vec2 id=vec2(mod(k,count),seed);
        float u=(x-k-.15-.7*hash(id))/(.13+.46*hash(id+11.));
        float v=(p.y-.21*pn(k*tau/count,17.,seed)-.16*(hash(id+2.)-.5))/(.038+.16*hash(id+5.));
        d=min(d,length(vec2(u,v))+.66*smoothstep(.5,.9,hash(id+4.)));
    }
    return d;
}

// A displaced network with two independent families of bridging fascicles.
vec4 layer(float a,float t,vec2 uv){
    float broad=pn(a,22.,t*3.);
    float grain=fbm(uv*85.)-.5;
    float b=a+.057*broad+.021*pn(a,49.,6.*t)+.008*pn(a,93.,t*14.)+.004*grain;
    float y=t+.051*pn(b,66.,t*9.)+.017*pn(b,133.,t*22.)+.016*grain;
    float collar=.284+.19*pn(a,16.,.5)+.108*pn(b,43.,2.)+.04*pn(b,97.,4.);
    float h=y-collar;
    float d=pore(vec2(b+.009*pn(a,181.,t*8.),y-.37),37.,19.)
         +.43*pn(b,201.,t*19.)+.52*grain+.32*pn(b,111.,t*7.);
    float hole=1.-smoothstep(.26,1.16,d);
    float lip=bell((d-.93)*4.);
    float lace=bell(h*40.)+.45*bell((h+.048+.08*broad)*61.);
    float strand=pn(b,182.,t*5.2)+.51*pn(b+.011*broad,334.,8.*y);
    float silk=pn(b+.005*strand,558.,t*11.);
    float root=pn(a-.02*pn(a,29.,t*4.),112.,t*4.);
    float mesh=smoothstep(-.17,.37,strand+.42*silk+.17*broad);
    float fold=0.;
    for(int i=0;i<4;i++){
        float j=float(i);
        float gap=t-.64-.078*j-.092*pn(a,8.,j+9.)-.025*pn(a,32.,j)-.009*root-.007*grain;
        fold+=bell(gap*87.)*smoothstep(-.09,.31,pn(a,9.,j*5.)+grain*.38);
    }
    float arc=pn(b+.032*pn(a,39.,y*6.),83.,5.*y)+.26*pn(b,214.,y*9.);
    float cable=bell((arc-.05)*8.)*smoothstep(-.4,.28,root+strand*.4);
    float bridge=bell((pn(b-.04*broad,135.,t*8.)+.28*grain)*10.)*smoothstep(-.26,.36,strand);
    // Slender superficial fibres arch over deeper discontinuities.
    float web=0.;
    for(int i=0;i<2;i++){
        float j=float(i);
        float path=a+.046*broad+.038*pn(a,37.,4.*t+j*13.)+.014*pn(a,88.,8.*t+j)+.004*grain;
        float u=path*(197.+52.*j)/tau;
        float id=mod(floor(u),197.+52.*j);
        float offset=.21+.58*hash(vec2(id,13.));
        float width=.074+.083*hash(vec2(id,77.));
        web+=bell((fract(u)-offset)/width)*smoothstep(-.16,.36,pn(path,75.,y*8.+j*27.));
    }
    float ridge=.27*web+lace*(.56+.55*strand)+.43*lip+.6*cable+.47*bridge;
    float depth=.004*mesh+.002*silk+.006*root+.008*ridge-.014*hole-.005*fold+.014*broad+.0022*grain;
    float pigment=smoothstep(-.21,.18,-h+.18*strand+.092*root+.16*grain);
    float tone=.43+.31*root+.28*broad+.16*strand+.134*mesh+.1*silk+.17*grain;
    return vec4(depth,pigment,tone*(1.-.56*hole-.38*fold),ridge);
}
float vessels(float a,float r){
    float x=a*17./tau;
    float veins=0.;
    for(int i=-1;i<=1;i++){
        float k=floor(x)+float(i);
        vec2 id=vec2(mod(k,17.),71.);
        float v=r-1.;
        float f=.16+.23*hash(id+4.);
        float z=x-k-hash(id)-.77*(hash(id+2.)-.5)*v;
        z+=.47*(fbm(vec2(id.x*2.,r*5.))-.5)+.067*pn(a,75.,r*30.);
        float branch=z+(v-f)*mix(-1.6,1.6,hash(id+3.))+.1*min(0.,v-f)*pn(a,17.,r*12.);
        veins+=bell(z/.018)*smoothstep(.01,.33,v)+.67*bell(branch/.012)*smoothstep(.04,f,v)*(1.-smoothstep(f,f+.013,v));
    }
    return veins;
}
vec3 eye(vec2 p,float dilation,float px){
    float r=length(p);
    float a=atan(p.y,p.x+1.e-7);
    float R=mix(.27,.665,dilation);
    float pupil=R+.006*pn(a,13.,1.)+.003*pn(a,81.,7.);
    float s=sat((r-pupil)/(1.-pupil));
    // Inverse radial strain map. Both margins remain material boundaries.
    float t=s-.36*dilation*s*(1.-s);
    vec2 uv=vec2(cos(a),sin(a))*(.35+.65*t);
    vec3 L=normalize(vec3(-.62,.66,.72));
    if(uLightMode==2)L=normalize(vec3(.98,.2,.14));
    if(uLightMode==3)L=normalize(vec3(.22,-.83,.4));

    vec2 radial=vec2(cos(a),sin(a));
    float delta=.003;
    float da=dot(vec2(-radial.y,radial.x),L.xy)*delta/max(r,.25);
    float dt=dot(radial,L.xy)*delta*(1.-.36*dilation*(1.-2.*s))/(1.-pupil);
    vec4 g=layer(a,t,uv);
    vec4 side=layer(a+da,t+dt,uv+da*vec2(-uv.y,uv.x)+radial*(.65*dt));
    float slope=(g.x-side.x)/delta;
    float light=.87+.30*tanh(slope*1.15);
    // Partial shadow from tissue standing above the crypt floor.
    light*=1.-.32*smoothstep(.002,.012,side.x-g.x);
    float fine=fbm(uv*210.)-.5;
    float value=sat(g.z+.14*fine);
    vec3 base=mix(vec3(.017,.055,.087),vec3(.58,.696,.628),value);
    base=mix(base,mix(vec3(.09,.042,.026),vec3(.85,.561,.226),value),g.y);
    base+=vec3(.233,.224,.167)*g.w;
    base*=light*(.99+.18*fine);
    float spots=smoothstep(.72,.875,fbm(uv*32.)+.16*fine)*smoothstep(.28,.5,t);
    base=mix(base,vec3(.17,.076,.032),.44*spots);
    base*=1.-.29*dot(L.xy,p);
    base*=1.-.79*smoothstep(.774,1.,t+.039*pn(a,142.,t*8.));
    float cuff=pn(a,196.,t*5.);
    base=mix(vec3(.092,.052,.039)*(1.12+.87*cuff),base,smoothstep(.01,.054,t+.024*cuff));
    vec3 col=mix(vec3(.019,.026,.031),base,smoothstep(-px,px,r-pupil));
    float vein=vessels(a,r);
    vec3 white=vec3(.93,.839,.779)*(.98-.24*dot(p-L.xy*.52,p-L.xy*.52)*.52+.084*fbm(p*15.));
    white*=1.-.34*exp(-14.*abs(r-1.));
    white*=1.-vec3(.06,.196,.20)*vein;
    col=mix(col,white,smoothstep(.967,1.057,r+.014*pn(a,89.,.1)));
    vec2 q=p-.56*L.xy;
    vec2 w=turn(-.36)*q; w.y+=.71*sq(w.x);
    float card=length(max(abs(w)-vec2(.077,.029),0.))-.009;
    float glint=(1.-smoothstep(-.006,.009,card))*(.95-.74*bell((w.x-.043)*154.));
    col+=vec3(.14,.179,.207)*exp(-9.*dot(q,q))+.13*exp(-120.*dot(q,q));
    float sky=bell((length(p+vec2(.10,.18))-.94)*10.)*smoothstep(.28,.86,p.y);
    col+=vec3(.068,.091,.114)*sky;
    col=mix(col,vec3(.99,.99,.976),glint);
    if(uLightMode==3)col+=vec3(.20,.08,.024)*bell((r-pupil)*11.);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    vec3 excess=max(col-.8,0.);
    return min(col,.8)+.20*(1.-exp(-5.*excess));
}
void main(){
    float phase=tau*fract(uTime/3.);
    float response=.5-.5*cos(phase-.49*(1.-cos(phase)));
    // uDilation sets a baseline, with full dilation locking the maximum.
    float dilation=mix(.63*response,1.,sat(uDilation));
    float px=pixel()/limbus;
    vec2 p=screen()/limbus;
    if(uCamMode==1){px*=.415;p=p*.415+vec2(.46,-.36);}
    vec2 o=vec2(.23,.17)*px;
    vec2 e=vec2(-o.y,o.x);
    fragColor=vec4(.25*(eye(p+o,dilation,px)+eye(p-o,dilation,px)+eye(p+e,dilation,px)+eye(p-e,dilation,px)),1.);
}
