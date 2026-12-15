#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-03-scarf-joint
// Stop-splayed tabled scarf | opposing folding wedges.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
// ACES fit by Krzysztof Narkowicz.
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265359;
float pixelSize;

struct Hit {float d; int id;};
Hit nearer(Hit a, Hit b){if(a.d<b.d)return a;return b;}
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.11369,.13787));
    q+=dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float grainNoise(vec2 p){return .58*noise(p)+.29*noise(p*2.13+7.)+.13*noise(p*4.43-3.);}
float lift, draw;
float edge(float a,float b,float r){
    vec2 q=vec2(a,b)+r;
    return min(max(q.x,q.y),0.)+length(max(q,0.))-r;
}
// The third term bridges the inside of the stock at each vertical riser.
float joinCuts(float left,float right,float x){
    return min(min(edge(left,x,.009),edge(right,-x,.009)),max(left,right));
}
float timber(vec3 p){
    float a=(p.y-.27+(p.x+.265)*(.51/.985))*.8879;
    float b=(p.y-.73+(p.x-.265)*(.51/.985))*.8879;
    float cut=joinCuts(a,p.y-.39,p.x+.265);
    cut=joinCuts(cut,b,p.x-.265);
    cut=min(cut,p.x+1.25);
    float d=edge(abs(p.y-.5)-.5,max(-2.34-p.x,p.x-1.25),.012);
    return edge(max(d,cut),abs(p.z)-.455,.014);
}
float key(vec3 p){
    float w=edge(max(-.265-p.x,(p.x-.30*p.z)*.957826),abs(p.z)-.60,.007);
    return edge(w,abs(p.y-.50)-.11,.007);
}
Hit model(vec3 p){
    Hit h=nearer(Hit(timber(p),1),Hit(timber(vec3(-p.x,1.+lift-p.y,p.z)),2));
    if(abs(p.x)-.27<h.d){
        h=nearer(h,Hit(key(p-vec3(0,0,draw)),3));
        h=nearer(h,Hit(key(vec3(-p.x,p.y,-p.z-draw)),4));
    }
    return h;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    float e=.00038;
    vec3 n=k.xyy*model(p+k.xyy*e).d+k.yyx*model(p+k.yyx*e).d+
           k.yxy*model(p+k.yxy*e).d+k.xxx*model(p+k.xxx*e).d;
    return n*inversesqrt(max(1.e-16,dot(n,n)));
}
float shade(vec3 p,vec3 l){
    float t=.012,s=1.;
    for(int i=0;i<52;i++){
        vec3 q=p+t*l;
        if(q.y>2.2+lift || t>6.)break;
        float d=model(q).d;
        s=min(s,4.3*d/t);
        if(s<.01)break;
        t+=clamp(.68*d,.009,.18);
    }
    return smoothstep(0.,1.,s);
}
float sq(float x){return x*x;}
// Saw through a wandering trunk. Keep axial fibres and annual growth
// in one coordinate field across the cheeks, bevels and exposed ends.
vec3 stock(vec3 p,vec3 n,int id,out vec3 bump,out float sheen){
    if(id==2)p.y-=lift;
    if(id>2)p=vec3(p.z+(id==3?-draw:draw),p.y,p.x);
    float s=13.17*float(id);
    float x=p.x;
    vec2 r=p.yz-(id==1?vec2(.18,-.27):vec2(.42,-.46));
    r+=vec2(.055*sin(x*1.32+s),.027*cos(x*2.3+s))+.09*x*vec2(.32,.49);
    vec2 branch=vec2((x+1.73)*.54,p.y-.37+.16*p.z);
    float knot=length(branch);
    if(id==1)r.y-=.11*exp(-17.*knot);
    float rad=length(r)+.047*(grainNoise(r*3.6+s)-.5)+.011*(noise(r*14.+x*.55)-.5);
    float ring=rad*23.+1.7*noise(vec2(rad*6.,s))+.085*noise(vec2(x*4.,rad*34.));
    float late=smoothstep(.42,.91,fract(ring))*(1.-smoothstep(.91,1.,fract(ring)));
    float tone=noise(vec2(floor(ring),s));
    float fibre=r.x+.63*r.y+.012*noise(vec2(1.5*x+s,rad*14.));
    float streak=grainNoise(vec2(2.*x+s,rad*103.));
    float pore=noise(vec2(21.*x+s,fibre*165.));
    float tip=abs(id>2?n.z:n.x);
    float pits=noise(p.yz*157.);
    float vessel=smoothstep(.67,.93,mix(pore,pits,tip));
    float fleck=smoothstep(.72,.94,noise(vec2(x*7.,r.x*115.-r.y*64.)));
    float fine=noise(vec2(x*74.+p.z*122.,p.y*161.+p.z*53.))-.5;
    vec3 c=id==1?vec3(.60,.32,.132):vec3(.445,.192,.073);
    if(id>2)c=id==3?vec3(.225,.072,.031):vec3(.231,.094,.034);
    float band=.65+.32*tone+.46*(streak-.5)-(.12+.23*tone)*late;
    c*=max(.14,band)*(1.-.29*tip)*(1.-.28*vessel+.22*fine+.19*fleck);
    if(id==1)c*=1.-.77*exp(-sq(knot/.043));
    sheen=.4+.6*streak-.23*vessel;
    vec3 slope=vec3(.033*fine,.07*(pore-.5)+.035*late,.043*(pits-.5));
    if(id>2)slope=slope.zyx;
    bump=normalize(n+slope);
    return c;
}
vec3 sampleScene(vec2 uv){
    vec3 eye=normalize(vec3(3.15,4.25,7.2));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 ro=vec3(0,.51+.48*lift,uCamMode==1?.26:0.)+eye*6.+uv.x*right+uv.y*up;
    float floorT=ro.y/eye.y;
    vec3 enter=(ro-vec3(2.341,1.001+lift,.601+draw))/eye;
    float t=max(enter.x,max(enter.y,enter.z));
    Hit h=Hit(1.,0);
    for(int j=0;j<132;j++){
        if(t>=floorT)break;
        h=model(ro-t*eye);
        if(h.d<.00022)break;
        t+=h.d*.96;
    }
    bool hit=t<floorT && h.d<.00022;
    vec3 p=ro-eye*(hit?t:floorT),n=hit?normalAt(p):vec3(0,1,0);
    vec3 lamp=vec3(-3.1,4.7,2.45);
    if(uLightMode==2)lamp=vec3(4.,1.45,1.2);
    if(uLightMode==3)lamp=vec3(1.,3.,-4.);
    vec3 l=normalize(lamp-.64*p);
    float vis=shade(p+.003*n,l);
    float ao=1.;
    for(int j=1;j<=5;j++){
        float d=.029*sq(float(j));
        ao-=max(0.,1.-model(p+d*n).d/d)*(.30-.033*float(j));
    }
    ao=max(ao,.14);
    if(!hit){
        float cloud=grainNoise(p.xz*2.)+.28*noise(p.xz*53.)+.21*noise(p.xz*175.);
        float pool=exp(-.108*dot(p.xz+vec2(1,0),p.xz+vec2(1,0)));
        return vec3(.054,.066,.079)*(.23+.92*pool)*(.58+.56*cloud)*(.24+.76*vis)*ao*ao;
    }
    vec3 m;
    float sheen;
    vec3 c=stock(p,n,h.id,m,sheen);
    float facing=max(0.,dot(m,l));
    float falloff=clamp(28./dot(lamp-.64*p,lamp-.64*p),.38,1.4);
    vec3 ambient=vec3(.25,.26,.29)*(.76+.44*n.y)+vec3(.092,.05,.028)*(1.-n.y);
    vec3 diffuse=c*vec3(.072,.051,.039)*(1.-vis)+c*(ambient*ao+vec3(1.22,1.12,.97)*vis*facing*falloff);
    vec3 ref=reflect(-eye,m);
    float rim=exp(-sq((ref.y-.54)*5.)-sq((ref.x+.52)*2.3))*smoothstep(.0,.42,-ref.z);
    float gloss=pow(max(dot(m,normalize(l+eye)),0.),28.);
    vec3 shine=vec3(1.,.91,.76)*gloss*.17*vis+vec3(.75,.86,1.)*.102*rim;
    return (diffuse+shine*sheen)*ao;
}
void main(){
    float cycle=.5-.5*cos(2.*PI*fract(uTime/3.));
    float progress=mix(cycle,1.,clamp(uOpen,0.,1.));
    draw=.237*smoothstep(.07,.58,progress);
    lift=.61*smoothstep(.58,.985,progress);
    pixelSize=max(5.20/uResolution.x,3.28/uResolution.y)*(uCamMode==1?.426:1.);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixelSize;
    vec2 j=vec2(.24,-.22)*pixelSize;
    vec3 c=.5*(sampleScene(uv+j)+sampleScene(uv-j));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
