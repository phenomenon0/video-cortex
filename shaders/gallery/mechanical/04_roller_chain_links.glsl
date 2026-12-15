#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-04-roller-chain-links
// Roller-chain links | alternating inner and outer side plates
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
vec2 pins[6]; float linkAngle[5];
uniform float uTime, uOpen;
uniform int uCamMode;
uniform int uLightMode;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., ALLOY=4., RUBBER=5., ENAMEL=6., GROUND=7., POLISHED=8.;
float pixel;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float squared(float v){return v*v;}
float extrude(float shape,float ends){
    vec2 d=vec2(shape,ends);return min(max(d.x,d.y),0.)+length(max(d,0.));
}
float box2(vec2 p,vec2 b){vec2 v=abs(p)-b;return length(max(v,0.))+min(max(v.x,v.y),0.);}
float segment(vec2 p,vec2 a,vec2 b){
    vec2 axis=b-a;return length(p-a-axis*clamp(dot(p-a,axis)/dot(axis,axis),0.,1.));
}
float roundDisk(vec3 p,float radius,float halfWidth,float bevel){
    return extrude(length(p.xy)-(radius-bevel),abs(p.z)-(halfWidth-bevel))-bevel;
}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
const float ROLL=0.530;
const vec3 CAMERA=vec3(1.14,-3.05,1.99),TARGET=vec3(0,0,.43);
const vec3 BOUNDS_MIN=vec3(-2.24,-.77,0.),BOUNDS_MAX=vec3(2.24,.83,1.12);
const vec2 FRAME=vec2(4.53,2.68);
const vec3 FLOOR_TINT=vec3(.093,.078,.061);
const float pitch=.76;
// The centre spacing is constant even where adjacent plates articulate.
const vec2 rest[6]=vec2[6](vec2(-1.785,.14),vec2(-1.114,-.217),vec2(-.368,-.362),
    vec2(.369,-.177),vec2(1.008,.234),vec2(1.754,.379));
float cheek(vec3 p,vec2 a,vec2 b,float level,float radius){
    vec2 dir=(b-a)/pitch,mid=p.xy-(a+b)*.5;
    vec2 uv=vec2(dot(mid,dir),dot(mid,vec2(-dir.y,dir.x)));
    float profile=segment(uv,vec2(-.5*pitch,0),vec2(.5*pitch,0))-radius;
    // Concave circular side cuts form the waisted outline of a stamped plate.
    profile=max(profile,.485-length(vec2(uv.x,abs(uv.y)-(.485+radius*.67))));
    return extrude(profile+.014,abs(p.z-level)-.037)-.014;
}
vec2 scene(vec3 p){
    vec2 assembly=vec2(10.,STEEL);
    for(int i=0;i<5;i++){
        vec2 a=pins[i],b=pins[i+1];
        if(abs(p.x-.5*(a.x+b.x))-.69>assembly.x)continue;
        bool outer=i%2==0;
        float lo=outer?.059:.169,hi=outer?.860:.750;
        float r=outer?.267:.278;
        if(abs(abs(p.z-.4595)-(hi-.4595))-.051>assembly.x)continue;
        float metal=cheek(p,a,b,p.z<.4595?lo:hi,r);
        assembly=unite(assembly,vec2(metal,outer && i!=4?OXIDE:STEEL));
    }
    for(int i=0;i<6;i++){
        vec2 q=p.xy-pins[i];
        if(abs(q.x)-.235>assembly.x)continue;
        float roller=roundDisk(vec3(q,p.z-.46),.230,.233,.020);
        if(i>0 && i<5)assembly=unite(assembly,vec2(roller,POLISHED));
        float bush=roundDisk(vec3(q,p.z-.459),.162,.339,.008);
        if(i>0 && i<5)assembly=unite(assembly,vec2(bush,BRASS));
        float pin=roundDisk(vec3(q,p.z-.462),.127,.464,.016);
        int link=2*(i/2); vec2 e=rest[link+1]-rest[link];
        vec2 qr=turn(atan(e.y,e.x)-linkAngle[link])*q;
        vec2 mark=vec2(abs(qr.x)-.069,qr.y);
        if(i<4)pin=max(pin,-extrude(box2(mark,vec2(.014,.047)),.912-p.z));
        if(i>=4){
            pin=roundDisk(vec3(q,p.z-.488),.120,.487,.011);
            pin=max(pin,-max(abs(p.z-.933)-.016,.095-length(q)));
        }
        assembly=unite(assembly,vec2(pin,ALLOY));
    }
    if(abs(p.z-.933)-.012>assembly.x)return assembly;
    // Spring clip on the removable pin-link plate engages both pin grooves.
    vec2 dir=normalize(pins[5]-pins[4]),rel=p.xy-pins[4];
    vec2 uv=vec2(dot(rel,dir),dot(rel,vec2(-dir.y,dir.x)));
    float clip=segment(uv,vec2(0),vec2(pitch,0))-.161;
    float eyes=min(length(uv),length(uv-vec2(pitch,0)))-.099;
    float slit=segment(uv,vec2(.02,0),vec2(pitch+.19,0))-.045;
    clip=max(clip,-min(eyes,slit));
    return unite(assembly,vec2(extrude(clip+.003,abs(p.z-.933)-.009)-.003,OXIDE));
}
float toolPhase(vec3 p,float m){return m==POLISHED?p.z*220.:p.x*154.+p.y*90.;}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}
vec3 keyDir(){
    if(uLightMode==2)return normalize(vec3(-1.,-.32,.28));
    if(uLightMode==3)return normalize(vec3(.25,1.,.52));
    return normalize(vec3(-.74,-.46,1.15));
}
float fleck(vec2 cell){
    uvec2 a=uvec2(ivec2(cell));
    uint v=a.x*1597334677u+a.y*3812015801u;
    v=(v^(v>>16))*2246822519u;
    return float(v^(v>>13))*(1./4294967296.);
}
float grain(vec2 q){
    vec2 i=floor(q),f=fract(q);
    f=f*f*(3.-2.*f);
    return mix(mix(fleck(i),fleck(i+vec2(1,0)),f.x),
               mix(fleck(i+vec2(0,1)),fleck(i+1.),f.x),f.y)-.5;
}
float score(vec2 q){
    vec2 a=q*vec2(6.,47.);
    float w=.057+pixel*27.;
    return smoothstep(.19,.45,grain(vec2(a.x,floor(a.y))))*
           (1.-smoothstep(0.,w,abs(fract(a.y)-.5)))*.10/w;
}
vec3 studio(vec3 r,float rough){
    float b=.035+1.26*rough*rough;
    vec3 c=mix(vec3(.064,.049,.034),vec3(.095,.129,.18),smoothstep(-.65,.73,r.z));
    c*=.46+.54*smoothstep(.02,.29,abs(r.z+.24));
    // Narrow upright softboxes reflected down the barrels.
    c+=vec3(3.45,3.68,4.)*card(r,vec3(-.84,-.49,-.42),vec2(.145,.83),b);
    c+=vec3(.85,1.08,1.44)*card(r,vec3(-.35,-.95,-.28),vec2(.055,.79),b);
    c+=vec3(2.35,1.65,.94)*card(r,vec3(.91,-.40,-.45),vec2(.24,.88),b);
    c+=vec3(1.2,1.5,1.82)*card(r,vec3(.95,.32,-.46),vec2(.055,.78),b);
    c+=vec3(3.7,3.4,3.)*card(r,keyDir(),vec2(.75,.31),b);
    c+=vec3(1.6,1.9,2.4)*card(r,vec3(-.75,.83,.76),vec2(.21,.81),b+.08);
    c+=vec3(2.1,1.79,1.32)*card(r,vec3(.26,1.,.42),vec2(.17,.6),b+.065);
    return c;
}
vec3 normalAt(vec3 p){
    const vec2 e=vec2(.0011,0.);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,
        scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
float visibility(vec3 p){
    vec3 light=keyDir();
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,3.0*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return smoothstep(-.05,1.,shadow);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015,clearance=1.;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        clearance=min(clearance,h.x/t);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.68,.35,.11);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,keyDir()),0.);
            vec3 bounce=albedo*(.16+.35*key+.45*studio(reflect(ray,n),.38));
            return mix(environment,bounce,.78*(1.-smoothstep(.35,1.35,t)));
        }
        t+=max(.004,h.x*.87);
        if(t>1.35)break;
    }
    return mix(environment,environment*.28+vec3(.047,.053,.061),1.-smoothstep(0.,.24,clearance));
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=(uCamMode==1?vec3(0,-.24,.55):TARGET)+eye*6.5+right*uv.x+up*uv.y;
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
    float key=max(0.,dot(n,keyDir()));
    if(!object){
        vec2 d=p.xy-vec2(-1.33,-.55);
        if(uLightMode==3)d=p.xy-vec2(.1,1.6);
        if(uLightMode==2)d=p.xy-vec2(-2.,.25);
        float pool=.21+.85*exp(-.18*dot(d,d));
        float cloud=.37*grain(p.xy*3.)+.22*grain(p.xy*19.)+.29*grain(p.xy*142.);
        float marks=score(turn(.56)*p.xy)+score(turn(-.36)*p.xy);
        float contact=10.;
        for(int i=0;i<5;i++)contact=min(contact,segment(p.xy,pins[i],pins[i+1])-(i%2==0?.26:.17));
        float ambient=.20+.80*smoothstep(-.12,.36,contact);
        return exposure(FLOOR_TINT*pool*(1.+cloud+.38*marks)*ambient*(.28+.72*shadow)*ao);
    }
    // Align the mill direction with each blank and track each journal separately.
    vec2 q=p.xy-pins[0],axis=vec2(1,0);
    float best=10.; vec2 offset=vec2(0);
    bool inner=abs(p.z-.4595)<.346;
    for(int i=0;i<5;i++){
        vec2 v=p.xy-pins[i+1];
        if(dot(v,v)<dot(q,q))q=v;
        vec2 a=pins[i+1]-pins[i];
        float d=segment(p.xy,pins[i],pins[i+1]);
        if((i%2==1)==inner && d<best){axis=normalize(a);best=d;vec2 ref=normalize(rest[i+1]-rest[i]);offset=vec2(dot(rest[i],ref),dot(rest[i],vec2(-ref.y,ref.x)))-vec2(dot(pins[i],axis),dot(pins[i],vec2(-axis.y,axis.x)));}
    }
    float r=length(q);
    vec2 radial=q/max(r,.00001);
    vec2 across=vec2(-axis.y,axis.x);
    vec2 blankUV=vec2(dot(p.xy,axis),dot(p.xy,across))+offset;
    float face=smoothstep(.42,.97,abs(n.z));
    float edge=4.*n.z*n.z*max(0.,1.-n.z*n.z);
    vec2 st=p.xy+vec2(.67,.39)*p.z;
    float fine=grain(st*228.);
    float stain=grain(st*11.)+.5*grain(st*45.)+.24*fine;
    float lines=score(blankUV)+score(turn(.63)*blankUV);
    float m=hit.y;
    bool barrel=m==POLISHED || m==BRASS || (m==ALLOY && face<.1);
    vec3 tint=vec3(.53,.59,.64);
    float rough=.31;
    vec3 slope=vec3(across,0.);
    float cut=blankUV.y;
    float oil=0.,rub=0.;
    if(barrel){
        cut=p.z;
        slope=vec3(0,0,1);
        float band=abs(p.z-.46);
        oil=smoothstep(.16,.237,band+.018*stain);
        rub=1.-smoothstep(.125,.186,band+.024*stain);
        rough=.31-.085*rub;
        if(m==BRASS)tint=vec3(.67,.32,.08);
    }else if(m==ALLOY){
        cut=r;
        slope=vec3(radial,0.);
        tint=vec3(.71,.69,.61);
        rough=.185;
    }else{
        if(m==OXIDE)tint=vec3(.047,.071,.097);
        float seat=inner?.23:.127;
        oil=exp(-abs(r-seat)*69.)*(.88+.32*stain);
        rub=smoothstep(.28,.65,stain+.54*edge+.22*lines);
        if(m==OXIDE)tint=mix(tint,vec3(.36,.4,.44),.34*rub);
        if(face<.1)cut=p.z;
    }
    float lay=grain(vec2(cut*126.,dot(st,axis)*4.))+
              grain(vec2(cut*340.,st.x*9.))*(1.-smoothstep(.4,1.65,pixel*340.));
    rough=clamp(rough+.094*lay+.08*stain+.08*lines-.05*edge,.065,.42);
    vec3 bump=slope*(.064*lay+.019*fine)+vec3(fine,grain(st*186.),stain)*.034;
    vec3 ns=normalize(n+bump-dot(bump,n)*n);
    vec3 rayR=reflect(ray,ns);
    vec3 lookup=normalize(rayR+vec3(.39*p.xy,.24*(p.z-.48)));
    if(uLightMode==2)lookup.xy=turn(.64)*lookup.xy;
    if(uLightMode==3)lookup.xy=turn(-.72)*lookup.xy;
    vec3 env=studio(normalize(lookup),rough);
    if(barrel){
        float sweep=exp(-squared((lookup.x+.49)/.47));
        env=env*(.41+.48*sweep)+vec3(.17,.19,.22)*sweep+.03;
        env*=1.-.58*smoothstep(.125,.235,abs(p.z-.46));
    }
    if(m==ALLOY && face>.1){
        float flash=exp(-squared(dot(radial,normalize(vec2(.85,.43)+.23*p.xy))/.27));
        env=env*.21+vec3(1.86,1.74,1.54)*flash+.071;
    }
    if(!barrel && m!=ALLOY){
        float wash=exp(-squared((dot(blankUV,vec2(.48,1.))+.28)/.28));
        env+=vec3(.36,.44,.55)*wash*face;
    }
    if(face<.99 || p.z<.86)env=nearbyReflection(p+n*.005,rayR,env);
    tint=mix(tint,vec3(.19,.087,.024),.63*oil);
    float fres=pow(1.-clamp(dot(eye,ns),0.,1.),5.);
    vec3 spec=mix(tint,vec3(.94),fres)*env;
    float textureGain=1.+.37*lay+.19*fine+.27*stain+.5*lines+.57*edge;
    vec3 c=(spec*(.47+.53*shadow)+tint*(.022+.064*key*shadow))*ao*ao;
    return exposure(c*max(.17,textureGain)*(1.-.64*oil));
}
void main(){
    float cycle=fract(uTime/3.0);
    // Rebuild from the center outward so each hinge preserves pitch.
    float bend=.55+.45*cos(TAU*(cycle-.4));
    vec2 center=.5*(rest[2]+rest[3])+vec2(0.,.26*(1.-bend));
    for(int i=0;i<5;i++){
        vec2 e=rest[i+1]-rest[i];
        linkAngle[i]=mix(.052,atan(e.y,e.x),bend);
    }
    vec2 halfLink=.5*pitch*turn(linkAngle[2])*vec2(1.,0.);
    pins[2]=center-halfLink; pins[3]=center+halfLink;
    for(int k=0;k<2;k++){
        pins[1-k]=pins[2-k]-pitch*turn(linkAngle[1-k])*vec2(1.,0.);
        pins[4+k]=pins[3+k]+pitch*turn(linkAngle[3+k])*vec2(1.,0.);
    }
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y)*(uCamMode==1?.40:1.);
    vec3 a=render(gl_FragCoord.xy+vec2(-.24,.19));
    vec3 b=render(gl_FragCoord.xy+vec2(.24,-.19));
    vec3 col=(a+b)*.5;
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
