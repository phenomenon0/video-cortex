#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-07-caged-ball-bearing
// Caged ball bearing | open deep-groove radial bearing
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform int uCamMode, uLightMode;
uniform float uTime, uOpen;
vec3 lamp;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
float raceAngle,cageAngle;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., ALLOY=4., RUBBER=5., ENAMEL=6., GROUND=7., POLISHED=8.;
float pixel;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float azimuth(vec2 p){return atan(p.y,p.x+1.e-8);}
float squared(float v){return v*v;}
float extrude(float shape,float ends){
    vec2 d=vec2(shape,ends);return min(max(d.x,d.y),0.)+length(max(d,0.));
}
float box2(vec2 p,vec2 b){vec2 v=abs(p)-b;return length(max(v,0.))+min(max(v.x,v.y),0.);}
float roundDisk(vec3 p,float radius,float halfWidth,float bevel){
    return extrude(length(p.xy)-(radius-bevel),abs(p.z)-(halfWidth-bevel))-bevel;
}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 foldSector(vec2 p,float count){
    float a=mod(azimuth(p)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
const float ROLL=0.025;
const vec3 CAMERA=vec3(1.20,-2.20,2.55),TARGET=vec3(0,0,.37);
const vec3 BOUNDS_MIN=vec3(-1.53,-1.53,0.),BOUNDS_MAX=vec3(1.53,1.53,.86);
const vec2 FRAME=vec2(3.62,3.14);
const vec3 FLOOR_TINT=vec3(.060,.077,.094);
const float orbit=.992,ballRadius=.260;
vec2 scene(vec3 p){
    float r=length(p.xy),z=p.z-.379;
    vec2 crossSection=vec2(r-orbit,z);
    // Offset the groove centres so the two tracks meet opposite ball poles.
    float outerGroove=length(crossSection+vec2(.018,0))-(ballRadius+.018);
    float innerGroove=length(crossSection-vec2(.018,0))-(ballRadius+.018);
    float outer=extrude(abs(r-1.337)-.142,abs(z)-.355)-.024;
    float inner=extrude(abs(r-.688)-.102,abs(z)-.353)-.026;
    outer=max(outer,-outerGroove);inner=max(inner,-innerGroove);
    // Remove one sector of the near outer race to reveal the ground raceway.
    vec2 cut=turn(.36)*p.xy;
    float wedge=min(cut.x,-cut.y-.20*cut.x);
    float outerCut=max(max(outer,wedge),.7071*(outer+wedge+.014));
    vec2 rings=unite(vec2(outerCut,wedge>outer-.002?ALLOY:STEEL),vec2(inner,STEEL));
    vec2 nearestBall=foldSector(turn(.10-cageAngle)*p.xy,10.)-vec2(orbit,0.);
    float sphere=length(vec3(nearestBall,z))-ballRadius;
    vec2 mid=foldSector(turn(.10+PI/10.-cageAngle)*p.xy,10.)-vec2(orbit,0.);
    // Paired cage halves retain the balls; a rivet joins each pair of bridges.
    float ballDistance=length(vec3(nearestBall,z));
    float outerStamp=min(ballDistance-.284,abs(z)-.092);
    float innerDie=min(ballDistance-.266,abs(z)-.067);
    float cage=max(abs(r-orbit)-.139,max(outerStamp,-innerDie));
    // The oval punched window leaves two continuous rails around each pocket.
    float window=(length(nearestBall/vec2(.108,.210))-1.)*.108;
    // Small break on the punched lip and the edges of the stamped strip.
    cage=max(cage,.7071*(abs(r-orbit)-.139+max(outerStamp,-innerDie)+.004));
    cage=max(max(cage,-window),.7071*(cage-window+.005));
    float rivet=roundDisk(vec3(mid,abs(z)-.097),.049,.023,.012);
    // Continuous pin through both flanges, including the open inter-flange gap.
    rivet=min(rivet,roundDisk(vec3(mid,z),.026,.093,.002));
    float cup=length(vec3(mid,(abs(z)-.112)*2.2))-.041;
    vec2 rolling=unite(vec2(sphere,POLISHED),vec2(min(cage,min(rivet,cup)),BRASS));
    return unite(rings,rolling);
}
float toolPhase(vec3 p,float m){return m==ALLOY?(p.z+.38*p.y)*194.:length(p.xy)*250.;}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}

float seed(vec2 cell){
    uvec2 v=uvec2(ivec2(cell));
    uint h=v.x*2654435761u+v.y*2246822519u;
    h=(h^(h>>16))*3266489917u;
    return float(h^(h>>15))/4294967296.;
}
float grain(vec2 q){
    vec2 i=floor(q),f=fract(q);
    f=f*f*(3.-2.*f);
    return mix(mix(seed(i),seed(i+vec2(1,0)),f.x),
               mix(seed(i+vec2(0,1)),seed(i+1.),f.x),f.y)-.5;
}
vec3 studio(vec3 r,float rough){
    float blur=.026+rough*rough*2.;
    float sky=smoothstep(-.16,.92,r.z);
    vec3 l=mix(vec3(.014,.022,.032),vec3(.24,.28,.35),sky);
    l+=vec3(.18,.23,.31)*exp(-squared((r.z+.22)/(.09+blur)));
    l*=1.-.91*card(r,vec3(-.35,.73,.72),vec2(.56,.88),blur);
    l+=(uLightMode==3?.31:1.)*vec3(4.8,4.38,3.9)*card(r,lamp,vec2(.68,.29),blur);
    l+=vec3(2.1,2.7,3.3)*card(r,vec3(.94,.5,.46),vec2(.14,1.4),blur);
    l+=vec3(1.7,1.98,2.4)*card(r,vec3(-.96,.36,.5),vec2(.09,1.7),blur);
    l+=vec3(2.7,2.54,2.2)*card(r,vec3(-.04,-1.,.09),vec2(.62,.056),blur);
    l+=vec3(.28,.36,.46)*card(r,vec3(.81,-.57,-.45),vec2(.26,.69),blur+.13);
    return l;
}
vec3 normalAt(vec3 p){
    const vec2 e=vec2(.0011,0.);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,
        scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
float visibility(vec3 p){
    vec3 light=lamp;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,3.4*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return smoothstep(-.03,1.,shadow);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.94,.44,.095);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,lamp),0.);
            vec3 bounce=albedo*(.044+.19*key+.66*studio(reflect(ray,n),.17));
            return mix(environment,bounce,.96*(1.-smoothstep(.55,1.35,t)));
        }
        t+=max(.004,h.x*.87);
        if(t>1.35)break;
    }
    return environment;
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    if(uCamMode==1) uv+=vec2(.27,-.70);
    vec3 origin=TARGET+eye*6.5+right*uv.x+up*uv.y;
    vec3 ray=-eye;
    float floorT=-origin.z/ray.z;
    // Slab intersection bounds both the primary march and the empty background.
    vec3 a=(BOUNDS_MIN-origin)/ray,b=(BOUNDS_MAX-origin)/ray;
    vec3 enter=min(a,b),leave=max(a,b);
    float t=max(0.,max(enter.x,max(enter.y,enter.z)));
    float stop=min(floorT,min(leave.x,min(leave.y,leave.z)));
    vec2 hit=vec2(1.,0.);
    for(int k=0;k<140;k++){
        if(t>stop)break;
        hit=scene(origin+ray*t);
        if(hit.x<.00065)break;
        t+=max(hit.x*.85,.0003);
    }
    bool object=t<=stop && hit.x<.00065;
    vec3 p=origin+ray*(object?t:floorT);
    vec3 n=object?normalAt(p):vec3(0,0,1);
    float shadow=visibility(p+n*.004);
    float ao=1.;
    for(int j=1;j<=3;j++){
        float s=.055*float(j*j);
        ao-=max(0.,s-scene(p+n*s).x)/s*(.22/float(j));
    }
    ao=clamp(ao,.32,1.);
    float key=max(0.,dot(n,lamp));
    if(!object){

        vec2 uvBench=turn(.34)*p.xy;
        float nap=.32*grain(uvBench*3.)+.19*grain(uvBench*21.)
                +.16*grain(uvBench*vec2(14,174))+.26*grain(uvBench*310.);
        float contact=max(0.,scene(p).x-.005);
        float wash=exp(-.17*dot(p.xy-1.45*lamp.xy,p.xy-1.45*lamp.xy));
        vec3 slate=vec3(.036,.053,.074)*(.36+.92*wash)*(1.+nap);
        return exposure(.0025+slate*(.22+.78*shadow)*ao*(1.-.85*exp(-contact*8.)));
    }
    float r=length(p.xy);
    vec3 radial=vec3(p.xy/r,0.),circ=vec3(-radial.y,radial.x,0.);
    vec2 materialPoint=turn(hit.y==BRASS?-cageAngle:r<.83?-raceAngle:0.)*p.xy;
    vec2 sheet=materialPoint+p.z*vec2(.39,-.71);
    float fine=grain(sheet*303.);
    float bloom=grain(sheet*7.)+.48*grain(sheet*39.);
    float face=smoothstep(.92,.998,abs(n.z));
    float bevel=4.*n.z*n.z*(1.-n.z*n.z);
    float rough=.16;
    float finish=1.;
    vec3 tint=vec3(.57,.64,.72);
    vec3 slope=vec3(0.);
    if(hit.y==STEEL){
        // Separate radial face grinding from cylindrical finishing on the bore and OD.
        float feed=mix(p.z,r,face);
        float lines=grain(vec2(feed*148.,.62*materialPoint.y))+.36*grain(vec2(feed*187.,sheet.x*12.))+.67*grain(vec2(feed*364.,materialPoint.x*2.))*
                     (1.-smoothstep(.6,1.65,pixel*364.));
        float track=exp(-squared((p.z-.379)/.062))*step(.69,r)*step(r,1.27);
        rough=.195+.062*bloom+.054*lines-.082*bevel-.079*track;
        slope=mix(vec3(0,0,1),radial,face)*(.072*lines+.019*fine)*(1.-.8*bevel);
        finish+=.41*lines+.15*fine+.16*bloom+.42*bevel;
    }else if(hit.y==ALLOY){
        float saw=grain(vec2(toolPhase(p,ALLOY)*1.36,r*7.));
        rough=.34+.08*saw;
        finish+=.5*saw+.25*fine;
        tint=vec3(.66,.68,.7);
        slope=vec3(0,.38,1)*saw*.093;
    }else if(hit.y==BRASS){
        vec2 pocket=foldSector(turn(.10-cageAngle)*p.xy,10.)-vec2(orbit,0.);
        float rim=length(pocket/vec2(.108,.210))-1.;
        float burnish=exp(-squared(rim/.075));
        float draw=grain(vec2(length(pocket)*205.,p.z*10.));
        tint=mix(vec3(.82,.36,.075),vec3(.99,.66,.23),clamp(.33+bloom*.47+burnish,0.,1.));
        rough=.19+.08*bloom+.05*fine-.084*burnish;
        finish+=.24*draw+.21*fine+.19*bloom+.54*burnish;
        slope=.034*vec3(draw,fine,bloom);
    }else{
        tint=vec3(.76,.80,.85);
        rough=.079;
    }
    vec3 ns=normalize(n+slope-n*dot(n,slope));
    vec3 refl=reflect(ray,ns);
    vec3 env=studio(normalize(refl+vec3(p.xy*.35,.22*(p.z-.38))),rough);
    float keyLight=key*shadow;
    if(hit.y==STEEL && face>0.){
        // Integrate two elongated sources across the circumferential lay.
        vec3 aDir=normalize(lamp-.18*p);
        vec3 bDir=normalize(vec3(.94,.5,.46)-.24*p);
        vec3 h1=normalize(eye+aDir),h2=normalize(eye+bDir);
        float width=.037+.32*rough;
        float warm=exp(-squared(dot(circ,h1)/width)-squared(dot(radial,h1)/.66));
        float cool=exp(-squared(dot(circ,h2)/(.72*width))-squared(dot(radial,h2)/.69));
        vec3 sheen=vec3(2.2,2.03,1.81)*warm*max(aDir.z,0.)
                  +vec3(1.18,1.54,1.99)*cool;
        env=mix(env,.42*env+sheen+.042,face);
    }
    if(face<.995 || hit.y!=STEEL){
        vec3 bounce=nearbyReflection(p+n*.0025,refl,env);
        env=mix(env,bounce,hit.y==POLISHED?1.:(hit.y==ALLOY?.08:.57));
    }
    float fres=pow(1.-clamp(dot(eye,ns),0.,1.),5.);
    vec3 color=mix(tint,vec3(.98),fres)*env*(.52+.48*shadow);
    float scatter=hit.y==ALLOY?.32:(hit.y==POLISHED?.009:.039);
    color+=tint*scatter*(.35+keyLight);
    return exposure(.002+color*finish*ao*ao);
}
void main(){
    float cycle=fract(uTime/3.0);
    raceAngle=1.86*sin(TAU*(cycle-.4));
    // Outer ring fixed. Mean tangential track velocity gives ball center speed.
    cageAngle=.5*(orbit-ballRadius)/orbit*raceAngle;
    lamp=normalize(uLightMode==2?vec3(-1.,-.41,.24):
                  uLightMode==3?vec3(-.14,1.,.59):vec3(-.82,-.42,1.12));
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y)*(uCamMode==1?.4:1.);
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 offset=turn(float(i)*PI*.5)*vec2(.125,.375);
        c+=.25*render(gl_FragCoord.xy+offset);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
