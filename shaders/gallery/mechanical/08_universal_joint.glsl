#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-08-universal-joint
// Universal joint | orthogonal trunnions and articulated yokes
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform int uCamMode,uLightMode;
uniform float uTime,uOpen;
mat3 leftFrame,rightFrame,spiderFrame;
vec3 lamp;
const float H=.715;
const vec3 driven=vec3(.857708681,.514135992,0.);
uniform vec2 uResolution;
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
float segment(vec2 p,vec2 a,vec2 b){
    vec2 axis=b-a;return length(p-a-axis*clamp(dot(p-a,axis)/dot(axis,axis),0.,1.));
}
float hexagon(vec2 p,float apothem){
    return max(abs(p.x),dot(abs(p),vec2(.5,.8660254)))-apothem;
}
float roundDisk(vec3 p,float radius,float halfWidth,float bevel){
    return extrude(length(p.xy)-(radius-bevel),abs(p.z)-(halfWidth-bevel))-bevel;
}
vec2 unite(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 foldSector(vec2 p,float count){
    float a=mod(azimuth(p)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
const float ROLL=.20;
const vec3 CAMERA=vec3(-.91,-3.25,2.85),TARGET=vec3(-.205,.235,.77);
const vec3 BOUNDS_MIN=vec3(-2.1,-.78,0.),BOUNDS_MAX=vec3(2.1,1.45,1.45);
const vec2 FRAME=vec2(4.27,3.12);
float blend(float a,float b,float k){
    float h=clamp(.5+.5*(b-a)/k,0.,1.);return mix(b,a,h)-k*h*(1.-h);
}
const float CLIP=9., REST=10., RIM=11.;
vec2 yoke(vec3 q,bool outputSide){
    float x=q.x,y=abs(q.y),r=length(q.yz),d=length(q.xz);
    float h=smoothstep(.38,.82,x);
    float outline=segment(q.xz,vec2(0),vec2(.76,0))-.242-.030*h;
    float ear=extrude(outline+.042,abs(y-(.47-.15*h))-.068-.055*h)-.042;
    float socket=roundDisk(vec3(q.yz,x-.925),.404,.22,.068);
    float body=blend(ear,socket,.128);
    // Spot face, bore with lead-in, and an internal snap-ring groove.
    float boss=roundDisk(vec3(q.xz,y-.56),.218,.038,.01);
    body=blend(body,boss,.024);
    float bore=max(.166-d+clamp(y-.587,0.,.011),min(.178-d,.010-abs(y-.56)));
    vec2 part=vec2(max(body,bore),boss<ear?RIM:OXIDE);
    float rad=outputSide?.266:.317;
    float shaft=roundDisk(vec3(q.yz,x-1.52),rad,.51,.018);
    if(outputSide){
        if(x>1.31 && r>.16){
            vec2 tooth=foldSector(q.yz,14.);
            float flute=segment(tooth,vec2(.245,0),vec2(.31,0))-.026;
            shaft=max(shaft,-extrude(flute+.006,1.49-x)+.006);
        }
    }else shaft=max(shaft,.226-r+clamp(x-2.01,0.,.017));
    float shoulder=roundDisk(vec3(q.yz,x-1.147),rad+.035,.036,.008);
    part=unite(part,vec2(min(shaft,shoulder),STEEL));
    // Hollow bearing shell and shallow circular press mark.
    float cup=roundDisk(vec3(q.xz,y-.451),.166,.101,.007);
    cup=max(cup,min(.135-d,.517-y));
    cup=max(cup,.004-length(vec2(d-.102,y-.552)));
    part=unite(part,vec2(cup,POLISHED));
    vec2 lug=vec2(q.x+.129,abs(q.z)-.046);
    float ring=max(abs(d-.157)-.019,min(-q.x-.09,.040-abs(q.z)));
    ring=min(ring,length(lug)-.029);
    ring=max(ring,.012-length(lug));
    ring=extrude(ring+.002,abs(y-.560)-.006)-.002;
    return unite(part,vec2(ring,CLIP));
}
vec2 cradle(vec3 p,float r){
    float side=abs(p.y);
    float block=extrude(box2(vec2(side,p.z+.41),vec2(.379,.293)),abs(p.x-1.326)-.088)-.012;
    float v=(p.z-side)*.70710678+r;
    float base=extrude(box2(vec2(side,p.z+.665),vec2(.434,.035)),abs(p.x-1.326)-.119)-.015;
    return vec2(min(base,max(v,block)),v>block-.018?BRASS:REST);
}
vec2 scene(vec3 p){
    p.z-=H;
    vec2 part=unite(yoke(leftFrame*p,false),yoke(rightFrame*p,true));
    vec2 a=turn(-.54)*p.xy;
    part=unite(part,cradle(vec3(-p.x,p.yz),.317));
    part=unite(part,cradle(vec3(a,p.z),.266));
    if(length(p)>.54+max(part.x,0.))return part;
    p=spiderFrame*p;
    float yPin=roundDisk(vec3(p.xz,p.y),.134,.514,.013);
    float zPin=roundDisk(p,.134,.514,.013);
    float core=blend(blend(yPin,zPin,.085),length(p)-.243,.073);
    part=unite(part,vec2(core,ALLOY));
    float seal=min(roundDisk(vec3(p.xz,abs(p.y)-.326),.174,.024,.009),
                   roundDisk(vec3(p.xy,abs(p.z)-.326),.174,.024,.009));
    part=unite(part,vec2(seal,RUBBER));
    vec3 g=normalize(vec3(.29,-.12,.11)),side=normalize(cross(g,vec3(0,0,1)));
    vec3 q=vec3(dot(p,side),dot(p,cross(g,side)),dot(p,g));
    float nut=extrude(hexagon(q.xy,.048),abs(q.z-.246)-.022)-.004;
    float stem=roundDisk(vec3(q.xy,q.z-.29),.029,.025,.004);
    float nipple=roundDisk(vec3(q.xy,q.z-.325),.042,.024,.015);
    nipple=max(nipple,.014-length(q.xy));
    part=unite(part,vec2(min(nut,min(stem,nipple)),BRASS));
    return unite(part,vec2(length(q-vec3(0,0,.339))-.014,STEEL));
}
float seed(vec2 p){
    vec2 v=fract(p*vec2(.15731,.13927));
    v+=dot(v,v.yx+38.17);
    return fract((v.x+v.y)*v.y);
}
float noiseAt(vec2 p){
    vec2 a=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(seed(a),seed(a+vec2(1,0)),f.x),mix(seed(a+vec2(0,1)),seed(a+1.),f.x),f.y);
}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}
vec3 studio(vec3 r,float rough){
    float b=.018+rough*rough*1.48;
    vec3 c=mix(vec3(.053,.042,.036),vec3(.24,.30,.39),smoothstep(-.16,1.,r.z));
    c*=1.-.60*card(r,vec3(.7,-.85,.29),vec2(1.22,.44),b);
    c+=vec3(3.3,2.98,2.65)*card(r,lamp,vec2(.91,.34),b);
    c+=vec3(1.38,1.76,2.1)*card(r,vec3(.65,.76,.68),vec2(.34,1.04),b);
    c+=vec3(1.25,1.19,1.)*card(r,vec3(.45,-1.,.15),vec2(.66,.055),b);
    c+=vec3(1.48,1.78,2.03)*card(r,vec3(-.95,.50,.17),vec2(.098,.85),b);
    c+=vec3(.85,.73,.60)*card(r,vec3(-.4,-.95,-.53),vec2(.19,.55),b);
    c+=vec3(.48,.56,.61)*card(r,vec3(.28,-.91,-.75),vec2(.42,.19),b);
    return c;
}

vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float h=.00055;
    return normalize(k.xyy*scene(p+h*k.xyy).x+k.yyx*scene(p+h*k.yyx).x+
                     k.yxy*scene(p+h*k.yxy).x+k.xxx*scene(p+h*k.xxx).x);
}
float visibility(vec3 p){
    vec3 light=lamp;
    float shadow=1.,t=.024;
    for(int j=0;j<38;j++){
        float d=scene(p+t*light).x;
        shadow=min(shadow,3.2*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return clamp(shadow,0.,1.);
}
vec3 nearbyReflection(vec3 p,vec3 ray,vec3 environment){
    float t=.015;
    for(int k=0;k<32;k++){
        vec3 q=p+ray*t;
        vec2 h=scene(q);
        if(h.x<.0013){
            vec3 n=normalAt(q);
            vec3 albedo=vec3(.50,.57,.64);
            if(h.y==BRASS || h.y==GROUND)albedo=vec3(.68,.35,.11);
            if(h.y==OXIDE || h.y==RUBBER)albedo=vec3(.079,.097,.105);
            if(h.y==ENAMEL)albedo=vec3(.046,.15,.14);
            float key=max(dot(n,lamp),0.);
            vec3 bounce=albedo*(.16+.35*key+.45*studio(reflect(ray,n),.38));
            return mix(environment,bounce,.78*(1.-smoothstep(.35,1.35,t)));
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
    vec3 origin=(uCamMode==1?vec3(.04,-.13,.88):TARGET)+eye*6.5+right*uv.x+up*uv.y;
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
        if(hit.x<.00045)break;
        t+=max(hit.x*.76,.0002);
    }
    bool object=t<=stop && hit.x<.00045;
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
        vec2 b=turn(.18)*p.xy;
        float patina=.54*noiseAt(b*3.)+.30*noiseAt(b*28.)+.16*noiseAt(b*180.);
        float streak=noiseAt(b*vec2(4,240));
        float pool=exp(-.15*dot(b+vec2(1,.3),b+vec2(1,.3)));
        float contact=exp(-3.9*max(0.,scene(p).x));
        return exposure(vec3(.095,.083,.076)*(.34+.69*pool)*(.66+.52*patina+.17*streak)
                        *(.25+.75*shadow)*ao*(1.-.72*contact));
    }
    float m=hit.y;
    vec3 local=p-vec3(0,0,H);
    vec3 l=leftFrame*local,r=rightFrame*local;
    bool left=yoke(l,false).x<yoke(r,true).x;
    vec3 q=left?l:r;
    vec3 axis=left?vec3(-1,0,0):driven;
    vec3 bearing=left?transpose(leftFrame)[1]:transpose(rightFrame)[1];
    bool cap=m==POLISHED||m==RIM||m==CLIP;
    if(m==BRASS||m==ALLOY||m==RUBBER)q=spiderFrame*local;
    if(m==REST)q=local;
    vec2 uvw=q.xy+q.z*vec2(.47,.82);
    float coarse=noiseAt(uvw*13.)-.5;
    float pits=noiseAt(uvw*192.)-.5;
    float fleck=noiseAt(uvw*86.)-.5;
    float rough=.21;
    vec3 tint=vec3(.47,.52,.57);
    if(m==OXIDE){tint=vec3(.092,.137,.176);rough=.34;}
    if(m==REST){tint=vec3(.085,.089,.091);rough=.41;}
    if(m==CLIP){tint=vec3(.065,.074,.082);rough=.29;}
    if(m==RUBBER){tint=vec3(.021,.018,.016);rough=.63;}
    if(m==BRASS){tint=vec3(.91,.43,.089);rough=.19;}
    if(m==ALLOY){tint=vec3(.43,.396,.34);rough=.26;}
    if(m==RIM){tint=vec3(.43,.48,.50);rough=.23;}
    bool forged=m==REST||(m==OXIDE&&q.x<1.15);
    vec3 spindle=cap?bearing:axis;
    vec3 radial=local-spindle*dot(local,spindle);
    radial/=max(length(radial),.0001);
    float face=smoothstep(.72,.98,abs(dot(n,spindle)));
    float coordinate=mix(dot(local,spindle),length(q.xz),face);
    float cut=.64*(noiseAt(vec2(coordinate*131.,.24))-.5)
        +.38*sin(585.*coordinate)*(1.-smoothstep(1.1,3.3,pixel*585.));
    if(forged||m==BRASS||m==RUBBER||m==ALLOY)cut=0.;
    float textureGain=forged?.072:.024;
    vec3 slope=textureGain*vec3(pits,fleck,noiseAt(uvw*148.+23.)-.5)
              +.052*cut*mix(spindle,radial,face);
    vec3 ns=normalize(n+slope-n*dot(n,slope));
    rough=clamp(rough+.10*coarse+.075*fleck+.07*cut,.08,.65);
    vec3 reflection=reflect(ray,ns);
    vec3 lookup=normalize(reflection+.32*local);
    vec3 reflected=studio(lookup,rough);
    if(cap){
        vec3 tangent=cross(spindle,radial);
        float fan=exp(-squared(dot(normalize(eye+lamp),tangent)/.135));
        reflected+=face*fan*vec3(1.6,1.4,1.11);
    }
    float blocked=1.;
    for(int j=1;j<=4;j++){
        float s=.045*float(j*j);
        blocked=min(blocked,smoothstep(-.03,.35,scene(p+n*.004+reflection*s).x/s));
    }
    if(blocked<.94||m==STEEL||cap)
        reflected=nearbyReflection(p+n*.006,reflection,reflected);
    float fresnel=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 spec=reflected*mix(tint,vec3(.89),fresnel)*(.25+.75*blocked);
    vec3 diffuse=tint*(forged?.24:.067)*(.33+key*shadow);
    vec3 c=(diffuse+spec*(.36+.64*shadow))*ao*ao;
    c*=1.+.28*cut+(forged?.44:.12)*pits+.17*coarse+.13*fleck;
    if(m==BRASS)c+=tint*(.043+.16*max(0.,dot(ns,eye)))*ao;
    if(m==ALLOY)c+=tint*(.04+.095*max(0.,dot(ns,eye)))*ao;
    return exposure(c);
}
void main(){
    // The output trunnion is perpendicular to the input pin and the driven shaft.
    float angle=TAU*fract((uTime-1.2)/3.);
    vec3 a=vec3(0,cos(angle),sin(angle));
    vec3 b=normalize(cross(driven,a));
    leftFrame=transpose(mat3(vec3(-1,0,0),a,cross(vec3(1,0,0),a)));
    rightFrame=transpose(mat3(driven,b,cross(driven,b)));
    spiderFrame=transpose(mat3(cross(a,b),a,b));
    lamp=normalize(uLightMode==2?vec3(-1,-.3,.24):uLightMode==3?vec3(.2,1,.68):vec3(-.64,-.51,1.2));
    vec2 resolution=max(uResolution,vec2(1.));
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y)*(uCamMode==1?.38:1.);
    vec3 c=.5*(render(gl_FragCoord.xy+vec2(-.24,.19))+render(gl_FragCoord.xy+vec2(.24,-.19)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
