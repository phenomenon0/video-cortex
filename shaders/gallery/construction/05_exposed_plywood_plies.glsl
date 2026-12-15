#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-05-exposed-plywood-plies
// Bent birch plywood | thirteen continuous cross-banded veneers.
// WebGL2: draw a full-screen triangle and set uResolution to the framebuffer size.
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
uniform vec2 uResolution;
out vec4 fragColor;

const float PI=3.14159265359;
const float GROUND=0.;
float pixelSize;


struct Finish {vec3 pigment; float endWood; float relief;};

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
float slab(float d,float v,float h){
    vec2 q=vec2(d,abs(v)-h);
    return min(max(q.x,q.y),0.)+length(max(q,0.));
}
// Section of a bent plywood shell. Its neutral line is two legs, two quadrants
// and a crown. Distance to that line indexes the veneers through both bends.
float laminate(vec2 p){
    vec2 q=vec2(abs(p.x),p.y);
    q-=vec2(.74,.76);
    return length(max(q,0.))+min(max(q.x,q.y),0.)-.69;
}
float fibreLength(vec2 p){
    vec2 q=vec2(abs(p.x),p.y);
    float u=q.x<.74 && q.y>.76?q.x:
            q.y<.76?.74+.69*PI*.5+.76-q.y:
            .74+.69*atan(q.x-.74,q.y-.76);
    return sign(p.x)*u;
}

float sq(float x){return x*x;}
// Mill a roundover after pressing. Ease the soles, leaving a planar bearing area.
float model(vec3 p){
    float x=abs(laminate(p.xy))-.143;
    float shell=slab(x+.048,p.z,.882)-.048;
    vec2 edge=vec2(shell,-p.y)+.009;
    return length(max(edge,0.))+min(max(edge.x,edge.y),0.)-.009;
}
// Unroll each sheet at its own radius, including its allowance around both bends.
Finish wood(vec3 p,vec3 n){
    float h=laminate(p.xy);
    float arc=clamp(atan(abs(p.x)-.74,max(p.y-.76,.00001)),0.,PI*.5);
    float u=fibreLength(p.xy)+sign(p.x)*arc*h;
    float band=(h+.143)/.022;
    float pressure=(grainNoise(vec2(u*3.,p.z*4.))-.5)*.34;
    band+=pressure+.055*sin(1.78*band+.8*u)+.022*(noise(vec2(u*39.,p.z*27.))-.5);
    band=clamp(band,.001,12.999);
    float id=floor(band),crossPly=mod(id,2.);
    float endWood=mix(max(0.,-n.y)*step(p.y,.1),abs(n.z),crossPly);
    vec2 q=mix(vec2(u,p.z),vec2(p.z,u),crossPly)+vec2(2.71,4.41)*(id-12.);
    // Deflection around branch wood, followed by the shallow intersection
    // of a growth shell and a tangentially cut veneer.
    vec2 k=(q-vec2(.49,.25))*vec2(4.6,9.);
    float r=length(k);
    float x=q.x,y=q.y+.145*k.y*exp(-.88*r*r);
    y+=.058*(noise(q*vec2(1.4,3.))-.5)+.012*(noise(q*vec2(4.,9.))-.5);
    float ring=10.*(sqrt(sq(y+.18)+.14)+.092*sq(x-2.71*(id-12.)+.46))
               +.52*noise(vec2(x*.92,y*6.))+.14*noise(vec2(x*4.,y*22.));
    float season=smoothstep(.54,.94,noise(vec2(ring*2.1,1.65)));
    float late=exp(-sq((fract(ring)-.69)/.12));
    float heart=1.-smoothstep(.18,.56,r+.07*noise(q*45.));
    float layer=fract(band);
    float broken=.009*layer*(1.-smoothstep(.11,.14,abs(h)));
    vec2 fibre=vec2(x,y+broken);
    float streak=grainNoise(fibre*vec2(3.7,84.));
    float hair=noise(fibre*vec2(13.,295.));
    float vessel=noise(vec2(x*38.,y*494.));
    float rays=smoothstep(.65,.91,vessel)*smoothstep(.4,.7,streak);
    float pore=noise(vec2(y*153.,layer*3.5+id*5.));
    float pores=mix(hair,pore,endWood);
    float fleck=smoothstep(.70,.94,pores);
    float glueDist=min(abs(band-round(band)),1.);
    float width=min(.33,.062+pixelSize*23.);
    float glue=(1.-smoothstep(0.,width,glueDist))*.082/width*step(.5,band)*step(band,12.5);
    float cut=smoothstep(.18,.6,abs(n.z));
    float torn=noise(vec2(u*127.,h*364.))-.5;
    float figure=.36*(streak-.5)+.19*(pores-.5)-.26*fleck
                +.28*cut*torn-.22*season-.17*late-.47*heart-.23*rays+.15*(noise(q*vec2(1.,9.))-.5);
    vec3 c=mix(vec3(.68,.421,.206),vec3(.40,.203,.091),endWood);
    c*=1.+figure*vec3(.8,1.25,1.52)+.34*(hash(vec2(id,9.))-.5);
    c*=1.-.54*glue;
    return Finish(max(c,.008),endWood,figure-.38*glue);
}
bool interval(vec3 ro,vec3 rd,float margin,out float enter,out float leave){
    vec3 safeDir=mix(vec3(.000001),rd,greaterThan(abs(rd),vec3(.000001)));
    vec3 a=(vec3(-1.7,-.12,-1.05)-margin-ro)/safeDir,b=(vec3(1.7,1.7,1.05)+margin-ro)/safeDir;
    vec3 lo=min(a,b),hi=max(a,b);
    enter=max(0.,max(lo.x,max(lo.y,lo.z)));
    leave=min(hi.x,min(hi.y,hi.z));
    return leave>=enter;
}
vec3 surfaceNormal(vec3 p){
    float e=.002;
    vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*model(p+e*k.xyy)+k.yyx*model(p+e*k.yyx)+
                     k.yxy*model(p+e*k.yxy)+k.xxx*model(p+e*k.xxx));
}
float shadow(vec3 p,vec3 l){
    float start,end;
    if(!interval(p,l,.95,start,end))return 1.;
    float t=max(.018,start),visible=1.;
    for(int i=0;i<76;i++){
        if(t>end)break;
        float d=model(p+l*t);
        if(d<.001)return 0.;
        visible=min(visible,4.0*d/max(.025,t));
        t+=clamp(d*.9,.009,.48);
    }
    return smoothstep(.0,1.,visible);
}
float occlusion(vec3 p,vec3 n){
    float blocked=0.,w=1.;
    for(int i=1;i<=4;i++){
        float d=.038*float(i*i);
        blocked+=w*max(0.,(d-model(p+n*d))/d);
        w*=.54;
    }
    return clamp(1.-.43*blocked,.28,1.);
}
vec3 render(vec2 uv){
    float phase=2.*PI*fract(uTime/3.);
    float yaw=.30+.29*sin(phase),pitch=.365-.108*cos(phase);
    vec3 eye=vec3(sin(yaw)*cos(pitch),sin(pitch),cos(yaw)*cos(pitch));
    vec3 right=vec3(cos(yaw),0.,-sin(yaw)),up=cross(eye,right);
    vec3 focus=uCamMode==1?vec3(1.11,1.23,.89):vec3(0.,.646,0.);
    vec3 film=(right*uv.x+up*uv.y)*pixelSize;
    vec3 ro=focus+eye*8.,rd=normalize(-eye+film*.125);
    float floorT=-ro.y/rd.y;
    float start,end;
    bool found=false;
    float t=0.;
    if(interval(ro,rd,0.,start,end)){
        t=start;
        for(int i=0;i<180;i++){
            if(t>min(floorT,end))break;
            float d=model(ro+t*rd);
            if(d<.000015){found=true;break;}
            t+=d*.98;
        }
    }
    vec3 p=ro+rd*(found?t:floorT);
    vec3 n=found?surfaceNormal(p):vec3(0,1,0);
    vec3 l=normalize(vec3(-.72,1.,.84));
    if(uLightMode==2)l=normalize(vec3(-1.,.23,.25));
    if(uLightMode==3)l=normalize(vec3(.48,.8,-1.));
    float vis=shadow(p+n*.004,l);
    if(!found){
        float d=max(model(p),0.);
        float dust=grainNoise(p.xz*13.)+.45*noise(p.xz*206.);
        vec2 pool=p.xz+vec2(1.8,.5);
        return vec3(.055,.059,.065)*(.74+.36*dust)*(.22+.78*vis)*
              (.23+.77*exp(-.078*dot(pool,pool)))*(1.-.73*exp(-8.*d));
    }
    Finish f=wood(p,n);
    float ao=occlusion(p,n);
    float delta=max(pixelSize*.53,.001);
    vec3 a=normalize(cross(n,abs(n.y)<.8?vec3(0,1,0):vec3(1,0,0))),b=cross(n,a);
    vec2 grad=vec2(wood(p+a*delta,n).relief,wood(p+b*delta,n).relief)-f.relief;
    vec3 ns=normalize(n-.00021*(grad.x*a+grad.y*b)/delta);
    float interior=smoothstep(.06,.14,-laminate(p.xy));
    float base=1.-.64*exp(-p.y*11.);
    vec3 indirect=mix(vec3(.145,.16,.19),vec3(.104,.084,.071),interior);
    indirect+=vec3(.12,.14,.18)*max(ns.y,0.);
    float nl=max(dot(ns,l),0.);
    vec3 c=f.pigment*(indirect*ao*base+vis*nl*vec3(.81,.75,.69));
    vec3 refl=reflect(rd,ns);
    float rim=exp(-sq((refl.x-.91)/.20)-sq((refl.y-.24)/.44))*smoothstep(-.44,.26,-refl.z);
    float gloss=exp(-sq((refl.y-.58)/.28))*smoothstep(.04,.68,-refl.z);
    float fres=.036+.35*pow(clamp(1.+dot(rd,ns),0.,1.),5.);
    c+=vec3(.88,.94,1.)*fres*(.1+1.34*gloss+2.5*rim+.6*max(refl.y,0.))*
        (1.-.74*f.endWood)*ao*base*(1.-.85*interior);
    return c;
}
void main(){
    pixelSize=max(4.46/uResolution.x,3.32/uResolution.y)*(uCamMode==1?.354:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.24,.16);
    vec2 k=vec2(-j.y,j.x);
    vec3 c=.25*(render(uv+j)+render(uv-j)+render(uv+k)+render(uv-k));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
