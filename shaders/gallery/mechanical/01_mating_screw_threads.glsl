#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-01-mating-screw-threads
// Mating screw threads | longitudinal section through a bronze coupling
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform float uTime, uOpen;
uniform int uCamMode, uLightMode;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
float feedX,spin;
out vec4 fragColor;
const float PI=3.14159265, TAU=6.28318531;
const float STEEL=1., BRASS=2., OXIDE=3., GROUND=7.;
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
const float ROLL=0.550;
const vec3 CAMERA=vec3(1.13,-2.6,1.52),TARGET=vec3(.0,0.,.78);
const vec3 BOUNDS_MIN=vec3(-2.13,-.87,0.),BOUNDS_MAX=vec3(2.13,.87,1.80);
const vec2 FRAME=vec2(4.38,2.78);
vec3 keyDir;
float leadThread(vec3 p){
    const float pitch=.256,minor=.326,major=.448;
    float r=length(p.yz);
    float x=abs(mod(p.x-pitch*azimuth(p.yz)/TAU+pitch*.5,pitch)-pitch*.5);
    // The Acme flanks have a 29-degree included angle and truncated crests.
    float flank=(x-.049+(r-major)*.258)*.963;
    // Break the sharp corners at both ends of each loaded flank.
    float crest=max(max(r-major,flank),.7071*(r-major+flank+.009));
    return min(min(r-minor,crest),.7071*(r-minor+crest-.006));
}
vec2 scene(vec3 p){
    p.z-=.835;
    p.yz=turn(-spin)*p.yz;
    float r=length(p.yz),thread=leadThread(p);
    float rod=max(thread,max(-1.56-p.x,p.x-2.05));
    rod=max(rod,r-.448+max(0.,p.x-1.99));
    vec2 part=vec2(rod,STEEL);
    vec3 journal=vec3(p.yz,p.x+1.78);
    float stub=roundDisk(journal,.286,.275,.017);
    float key=extrude(box2(p.xy-vec2(-1.85,0.),vec2(.165,.054)),.229-p.z);
    part=unite(part,vec2(max(stub,-key),OXIDE));
    p.yz=turn(spin)*p.yz; p.x-=feedX;
    vec3 nut=vec3(p.yz,p.x-.21);
    float barrel=roundDisk(nut,.645,.57,.028);
    float flange=roundDisk(vec3(p.yz,p.x-.69),.835,.123,.029);
    vec2 hole=foldSector(turn(.34)*p.yz,6.)-vec2(.694,0.);
    float mouth=clamp(abs(p.x-.69)-.102,0.,.021);
    flange=max(flange,.079+mouth-length(hole));
    float outer=min(barrel,flange);
    float cut=min(-p.y,p.z+.018+.85*clamp(uOpen,0.,1.)); // Remove the upper near quadrant.
    float wall=max(outer,-thread+.014);
    float nutBody=max(max(wall,cut),.7071*(wall+cut+.006));
    float material=cut>wall-.001?GROUND:BRASS;
    return unite(part,vec2(nutBody,material));
}
float toolPhase(vec3 p,float m){p.z-=.835;return m==GROUND?(p.x*.73+p.y*.41+p.z)*178.:p.x*221.+length(p.yz)*190.;}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}
// Grain is evaluated on the part so it remains in place as the camera moves.
float grit(vec2 uv) {
    vec3 h=fract(uv.xyx * vec3(.1361,.1823,.1217));
    h+=dot(h,h.yzx+17.63);
    return fract(h.x*h.y+h.z);
}
float mills(vec2 uv){
    vec2 a=floor(uv),x=fract(uv);
    x=x*x*(3.-2.*x);
    return mix(mix(grit(a),grit(a+vec2(1,0)),x.x),
               mix(grit(a+vec2(0,1)),grit(a+1.),x.x),x.y);
}
float scratch(vec2 p,float frequency) {
    vec2 v=p*vec2(3.,frequency);
    float row=floor(v.y);
    float w=.085+.47*min(1.,pixel*frequency);
    float line=(1.-smoothstep(.0,w,abs(fract(v.y)-.5)))*.085/w;
    return line*smoothstep(.68,.98,mills(vec2(v.x,row)));
}
vec3 studio(vec3 r,float rough){
    if(uLightMode==2)r.xz=turn(.68)*r.xz;
    if(uLightMode==3)r.xy=-r.xy;
    float b=.107+rough*rough*1.95;
    vec3 c=mix(vec3(.020,.039,.046),vec3(.158,.172,.195),smoothstep(-.28,1.,r.z));
    c+=vec3(.21,.26,.28)*exp(-squared((r.z+.095)/(.08+b)));
    c*=1.-.86*card(r,vec3(-.28,.94,.84),vec2(.22,1.1),b);
    c+=vec3(2.37,2.23,2.12)*card(r,vec3(-.68,-.54,1.05),vec2(.82,.29),b);
    c+=vec3(1.96,2.24,2.51)*card(r,vec3(.65,.76,.68),vec2(.20,1.04),b);
    c+=vec3(.54,.61,.72)*card(r,vec3(-.84,.64,.31),vec2(.08,.94),b);
    c+=vec3(2.5,2.26,1.84)*card(r,vec3(.45,-1.,.15),vec2(.66,.055),b);
    c+=vec3(1.09,1.22,1.31)*card(r,vec3(-.06,.9,.99),vec2(.068,.62),b);
    return c;
}
vec3 normalAt(vec3 p){
    const float e=.00135;
    const vec2 k=vec2(1.,-1.);
    return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x
                    +k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
float visibility(vec3 p){
    vec3 light=keyDir;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,3.1*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return smoothstep(-.06,1.,shadow);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    // Let the reflected footprint grow with distance. At the edge of
    // the cutaway, even a near miss picks up some of the bronze.
    float t=.012,closest=.19,travel=0.,mat=0.;
    for(int k=0;k<32;k++){
        vec2 h=scene(p+ray*t);
        float cone=h.x/t;
        if(cone<closest){closest=cone;travel=t;mat=h.y;}
        if(h.x<.0007)break;
        t+=max(.003,h.x*.87);
        if(t>1.35)break;
    }
    if(mat==0.)return environment;
    vec3 n=normalAt(p+ray*travel);
    vec3 albedo=vec3(.50,.57,.64);
    if(mat==BRASS || mat==GROUND)albedo=vec3(.76,.35,.075);
    if(mat==OXIDE)albedo=vec3(.079,.097,.105);
    float key=max(dot(n,keyDir),0.);
    // Average the wide secondary lobe across the opposing flank.
    vec3 bounce=albedo*(.17+.29*key+.24*studio(reflect(ray,n),.54));
    float cover=(1.-smoothstep(.0,.19,closest))*(1.-smoothstep(.24,1.35,travel));
    return mix(environment,bounce,.78*cover);
}
vec3 exposure(vec3 c){
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
vec3 render(vec2 samplePos){
    vec3 eye=normalize(CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=TARGET+eye*6.5+right*uv.x+up*uv.y;
    vec3 ray=-eye;
    float floorT=-origin.z/ray.z;
    // Slab intersection bounds both the primary march and the empty background.
    vec3 a=(BOUNDS_MIN-origin)/ray,b=(BOUNDS_MAX-origin)/ray;
    vec3 enter=min(a,b),leave=max(a,b);
    float t=max(0.,max(enter.x,max(enter.y,enter.z)));
    float stop=min(floorT,min(leave.x,min(leave.y,leave.z)));
    vec2 hit=vec2(1.,0.);
    for(int k=0;k<180;k++){
        if(t>stop)break;
        hit=scene(origin+ray*t);
        if(hit.x<.00032)break;
        t+=max(hit.x*.85,.00014);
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
    float key=max(0.,dot(n,keyDir));
    if(!object){
        // Fine, matte slate with a broad pool of light under the assembly.
        vec2 bed=turn(-.23)*p.xy;
        float grain=mills(bed*vec2(36.,147.))-.5;
        float cloud=mills(bed*2.)+.45*mills(bed*12.)-.725;
        vec2 offset=p.xy+vec2(1.2,.55);
        float lamp=.23+.74*exp(-.083*dot(offset,offset));
        float gap=length(vec2(max(0.,abs(p.x-feedX-.69)-.11),.53*p.y));
        float shade=mix(.24,1.,smoothstep(0.,.46,gap))*(1.-.39*exp(-squared(p.y/.53)-squared(p.x/1.65)));
        vec3 tile=vec3(.044,.064,.081)*(1.+.115*cloud+.17*grain+.33*scratch(bed,24.));
        return exposure(tile*lamp*(.30+.70*shadow)*ao*shade);
    }
    // The lathe turns about X. Feed on the flanks follows the helix,
    // whereas the end face carries concentric facing marks.
    vec2 local=p.yz-vec2(0.,.835);
    float radius=length(local);
    vec3 radial=vec3(0.,local/max(radius,.0001));
    vec3 tangent=vec3(0.,-radial.z,radial.y);
    bool sawn=hit.y==GROUND,steel=hit.y==STEEL;
    vec3 stock=p; if(steel||hit.y==OXIDE)stock.yz=turn(-spin)*local+vec2(0.,.835);else stock.x-=feedX;
    vec2 surfUV=vec2(stock.x+.55*stock.y,stock.z-.63*stock.y);
    float pits=mills(surfUV*191.)-.5;
    float stain=mills(surfUV*8.)*.67+.33*mills(surfUV*43.);
    float axial=smoothstep(.58,.97,abs(n.x));
    float clean=smoothstep(.22,.84,1.-abs(2.*n.x*n.x-1.));
    // Wrap the feed coordinate once per pitch, including across the atan seam.
    float feed=p.x-.256*azimuth(turn(-spin)*local)/TAU;
    float phase=fract(feed/.256+.5)-.5;
    bool threaded=steel && p.x<2.047;
    float root=threaded?1.-smoothstep(.329,.369,radius):0.;
    float polish=threaded?smoothstep(.343,.367,radius)*(1.-smoothstep(.425,.448,radius))*axial:0.;
    float cut=mix(stock.x,radius,axial);
    vec3 across=mix(vec3(1,0,0),radial,axial);
    if(threaded){
        cut=mix(abs(phase)*.256,radius,axial);
        across=mix(vec3(1,0,0)-tangent*.10,radial,axial);
    }
    if(sawn){
        across=normalize(vec3(.92,-.41,.43));
        cut=dot(stock,across);
        axial=0.;
    }
    float freq=sawn?174.:(steel?219.:133.);
    float line=cut*freq;
    float lay=(mills(vec2(line,3.+stain*.4))-.5)*(1.-smoothstep(.6,1.7,pixel*freq));
    float fine=sin(TAU*line*.63+.31*sin(toolPhase(p,hit.y)))*(1.-smoothstep(.28,.91,pixel*freq));
    float lathe=.81*lay+.095*fine+.32*(mills(vec2(cut*65.,p.x*1.8))-.5);
    float wear=smoothstep(.54,.84,stain+.13*pits);
    float scuffs=scratch(turn(.87)*surfUV,37.)+.6*scratch(turn(-.19)*surfUV,61.);
    float rough=steel?.218:(sawn?.36:.258);
    vec3 tint=steel?vec3(.52,.58,.65):vec3(.82,.34,.085);
    if(sawn)tint=vec3(.91,.49,.184);
    if(hit.y==OXIDE){tint=vec3(.075,.105,.133);rough=.32;}
    // Residual oil collects at the root, leaving the contact bands burnished.
    float oil=root*(.48+.48*stain);
    tint*=mix(vec3(1),vec3(.71,.49,.26),oil);
    tint=mix(tint,vec3(.24,.18,.114),.22*wear);
    rough=clamp(rough+.07*wear+.044*lathe+.029*pits-.056*clean-.054*polish+.08*scuffs,.09,.44);
    vec3 slope=across*((sawn?.058:.031)*lathe+.009*pits)+tangent*(.012*pits);
    vec3 ns=normalize(n+slope-dot(slope,n)*n);
    float facing=clamp(dot(ns,eye),.0,1.);
    vec3 reflection=reflect(ray,ns);
    vec3 lookup=normalize(reflection+vec3(.36*p.xy,.16*(p.z-.8)));
    vec3 reflected=studio(lookup,rough);
    vec3 la=normalize(vec3(1.45,.34,1.24)-.20*p);
    vec3 lb=normalize(vec3(1.54,.35,-.99)-.27*p);
    vec3 ha=normalize(eye+la),hb=normalize(eye+lb);
    float spread=.067+.49*rough;
    float fanA=exp(-squared(dot(ha,tangent)/spread)-squared(dot(ha,radial)/.74));
    float fanB=exp(-squared(dot(hb,tangent)/(.72*spread))-squared(dot(hb,radial)/.68));
    vec3 brushing=vec3(.99,.93,.79)*fanA*max(0.,dot(ns,la))*2.65
                 +vec3(.65,.80,.98)*fanB*max(0.,dot(ns,lb))*1.62;
    reflected=mix(reflected,reflected*.57+brushing,axial*.86);
    if(sawn)reflected+=vec3(.86,.64,.37)*(.49+key)*exp(-squared((p.x+.06)/.42));
    vec3 bounce=nearbyReflection(p+n*.005,reflection,reflected);
    reflected=mix(reflected,bounce,sawn?.35:.94);
    reflected+=axial*(.072+.23*fanA);
    // Broad bounce in the front flange, between the chamfered bolt holes.
    if(hit.y==BRASS)reflected+=axial*(.13+1.54*exp(-squared((local.y+.45*local.x+.18)/.245)));
    if(sawn)reflected*=.68;
    vec3 spec=reflected*mix(tint,vec3(.97),pow(1.-facing,5.));
    float groove=(1.+.25*lathe+.125*pits+.31*scuffs-.17*wear+.26*clean+.21*polish-.12*root);
    vec3 diffuse=tint*.044*(.4+key*shadow);
    vec3 c=(diffuse+spec*(.42+.58*shadow))*ao*ao*groove;
    return exposure(c*1.04+.0009);
}
void main(){
    float cycle=fract(uTime/3.0);
    spin=TAU*sin(TAU*(cycle-.4)); feedX=-.256*spin/TAU;
    vec2 resolution=max(uResolution,vec2(1.));
    keyDir=normalize(uLightMode==2?vec3(-1.,-.38,.27):
                     uLightMode==3?vec3(.31,1.,.74):vec3(-.64,-.51,1.2));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y)*(uCamMode==1?.4:1.);
    vec2 d=vec2(.375,.125);
    vec3 rgb=.25*(render(gl_FragCoord.xy+d)+render(gl_FragCoord.xy-d)
                 +render(gl_FragCoord.xy+vec2(-d.y,d.x))+render(gl_FragCoord.xy+vec2(d.y,-d.x)));
    if(uLightMode==1)rgb=vec3(dot(rgb,vec3(.2126,.7152,.0722)));
    fragColor=vec4(rgb,1.);
}
