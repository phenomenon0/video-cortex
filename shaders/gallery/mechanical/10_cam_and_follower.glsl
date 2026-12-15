#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-10-cam-and-follower
// Cam and follower | roller tappet on a pear-shaped cam
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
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
// Revolved profile of a socket-head fastener, including the recessed hex keyway.
float socketScrew(vec3 p,float r,float h){
    float head=roundDisk(p,r,h,.12*r);
    float socket=extrude(hexagon(p.xy,.45*r),.10*h-p.z);
    return max(head,-socket);
}
const float ROLL=-.104;
const vec3 CAMERA=vec3(.83,-.83,1.86),TARGET=vec3(0,.725,.32);
const vec3 BOUNDS_MIN=vec3(-1.18,-1.18,0.),BOUNDS_MAX=vec3(1.18,2.91,.90);
const vec2 FRAME=vec2(4.00,3.00);
const float R=.82,D=.82,N=.34,K=(R-N)/D,S=sqrt(1.-K*K);
const float A=acos(K);
// Four roller circumferences per cam perimeter, for periodic no-slip motion.
const float W=(R*(PI-A)+D*S+N*A)/(4.*PI);
vec2 roller;
mat2 local,spin;
vec3 lamp;
float outline(vec2 q){
    float u=S*q.y-K*abs(q.x);
    if(u<0.)return length(q)-R;
    if(u>S*D)return length(q-vec2(0,D))-N;
    return K*q.y+S*abs(q.x)-R;
}
void setup(){
    lamp=normalize(uLightMode==2?vec3(-1.,-.35,.24):uLightMode==3?vec3(.15,1.,.53):vec3(-.85,-.55,1.));
    float a=TAU*fract((uTime-1.2)/3.)-.535;
    local=turn(-a);
    // Intersect follower axis with the normal offset of the two arcs and tangent.
    vec2 e=local*vec2(0,1);
    float b=abs(atan(e.x,e.y));
    float limit=atan((N+W)*S,D+(N+W)*K);
    float y=R+W,arc=N*A+D*S+R*(b-A),normalAngle=b;
    if(b<limit){
        y=D*e.y+sqrt(max(0.,squared(N+W)-squared(D*e.x)));
        normalAngle=atan(abs(e.x)*y,y*e.y-D);
        arc=N*normalAngle;
    }else if(b<A){
        y=(R+W)/(K*e.y+S*abs(e.x));
        normalAngle=A;
        arc=N*A+D*S-y*(S*e.y-K*abs(e.x));
    }
    roller=vec2(0,y);
    spin=turn(-a+sign(e.x)*(normalAngle+arc/W));
}
vec2 scene(vec3 p){
    vec2 q=local*p.xy, at=p.xy-roller;
    float r=length(q),profile=outline(q);
    float cam=extrude(profile+.017,abs(p.z-.42)-.133)-.017;
    // Filleted web pocket with a raised land around the arbor.
    float pocket=max(profile+.108,.292-r);
    cam=max(cam,-(extrude(pocket+.015,.539-p.z)-.015));
    vec2 h=vec2(abs(q.x),q.y);
    float holes=min(length(h-vec2(.433013,-.25)),length(q-vec2(0,.5)))-.122;
    cam=max(cam,(-holes+clamp(max(p.z-.509,.285-p.z),0.,.017))*.7071);
    cam=max(cam,.161-r);
    vec2 part=vec2(cam,profile>-.031&&abs(p.z-.42)<.137?POLISHED:STEEL);
    float plate=min(segment(p.xy,vec2(0),vec2(0,2.20))-.292,box2(p.xy-vec2(0,2.21),vec2(.612,.185)));
    part=unite(part,vec2(extrude(plate+.038,abs(p.z-.09)-.052)-.038,ENAMEL));
    part=unite(part,vec2(roundDisk(vec3(p.xy,p.z-.225),.256,.045,.009),BRASS));
    part=unite(part,vec2(roundDisk(vec3(q,p.z-.375),.16,.195,.008),OXIDE));
    part=unite(part,vec2(roundDisk(vec3(q,p.z-.594),.246,.024,.007),OXIDE));
    part=unite(part,vec2(roundDisk(vec3(q,p.z-.626),.184,.008,.004),BRASS));
    part=unite(part,vec2(socketScrew(vec3(q,p.z-.68),.146,.046),ALLOY));
    if(1.-p.y>part.x+.22)return part;
    float rr=length(at);
    float wheel=roundDisk(vec3(at,p.z-.42),W,.119,.012);
    wheel=max(wheel,.097-rr);
    wheel=max(wheel,-max(abs(rr-.153)-.019,.528-p.z));
    part=unite(part,vec2(wheel,rr>W-.015?POLISHED:ALLOY));
    float sleeve=roundDisk(vec3(at,p.z-.42),.097,.126,.005);
    part=unite(part,vec2(max(sleeve,.058-rr),BRASS));
    part=unite(part,vec2(roundDisk(vec3(at,p.z-.42),.056,.195,.004),OXIDE));
    float cheek=segment(at,vec2(0),vec2(0,.26))-.094;
    part=unite(part,vec2(extrude(cheek+.012,abs(abs(p.z-.42)-.163)-.021)-.012,OXIDE));
    part=unite(part,vec2(socketScrew(vec3(at,p.z-.648),.074,.032),ALLOY));
    vec2 axis=vec2(p.x,p.z-.42);
    float radial=length(axis);
    vec3 rod=vec3(axis,at.y);
    part=unite(part,vec2(roundDisk(rod-vec3(0,0,.31),.174,.045,.009),OXIDE));
    part=unite(part,vec2(roundDisk(rod-vec3(0,0,.9025),.071,.5475,.008),POLISHED));
    float bottom=roller.y+.355,top=2.02;
    float pitch=(top-bottom)/6.;
    float bound=max(abs(radial-.126)-.018,max(bottom-p.y,p.y-top));
    if(bound<part.x){
        float dz=mod(p.y-bottom-azimuth(axis)*pitch/TAU+.5*pitch,pitch)-.5*pitch;
        float coil=length(vec2(radial-.126,dz))-.017;
        coil=min(coil,length(vec2(radial-.126,min(p.y-bottom,top-p.y)))-.017);
        part=unite(part,vec2(max(bound,coil*.94),GROUND));
    }
    vec3 g=vec3(axis,p.y-2.21);
    float guide=min(roundDisk(g,.236,.16,.021),extrude(box2(axis+vec2(0,.161),vec2(.265,.079)),abs(g.z)-.143)-.016);
    part=unite(part,vec2(max(guide,.135-radial),ENAMEL));
    float bush=min(roundDisk(g,.135,.19,.008),roundDisk(vec3(axis,abs(g.z)-.175),.183,.015,.006));
    part=unite(part,vec2(max(bush,.075-radial),BRASS));
    vec2 feet=vec2(abs(p.x)-.467,g.z);
    part=unite(part,vec2(roundDisk(vec3(feet,p.z-.192),.101,.012,.004),ALLOY));
    return unite(part,vec2(socketScrew(vec3(feet,p.z-.241),.077,.037),STEEL));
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
    float b=.065+rough*.65;
    vec3 c=mix(vec3(.018,.026,.036),vec3(.141,.175,.228),smoothstep(-.42,.92,r.z));
    c+=vec3(3.4,3.12,2.72)*card(r,lamp,vec2(.83,.30),b);
    c+=vec3(.94,1.28,1.65)*card(r,vec3(.48,.76,.45),vec2(.19,1.2),b);
    c+=vec3(1.6,1.4,1.2)*card(r,vec3(.26,-1.,.16),vec2(.68,.085),b);
    c+=vec3(1.9,2.,2.15)*card(r,vec3(-1.,.21,.62),vec2(.055,1.),b);
    c+=vec3(.64,.78,.91)*card(r,vec3(.36,-.72,-.89),vec2(.16,1.2),b);
    c*=1.-.84*card(r,vec3(-.32,.63,.74),vec2(.17,1.1),b);
    return c;
}
float hash(vec2 x){
    uvec2 v=floatBitsToUint(x+8192.);
    uint h=(v.x*1597334677u)^(v.y*3812015801u);
    h=(h^(h>>16))*2246822519u;
    return float(h^(h>>13))/4294967296.;
}
float noise2(vec2 x){
    vec2 i=floor(x),f=fract(x); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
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
    vec3 eye=normalize(uCamMode==1?vec3(.74,-.21,1.52):CAMERA),right=normalize(cross(vec3(0,0,1),eye));
    vec3 up=cross(eye,right);
    vec2 uv=turn(-ROLL)*(samplePos-uResolution*.5)*pixel;
    vec3 origin=(uCamMode==1?vec3(0,roller.y-.08,.43):TARGET)+eye*6.5+right*uv.x+up*uv.y;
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
        float bed=.59*noise2(p.xy*4.)+.26*noise2(p.xy*33.)+.15*noise2(p.xy*163.);
        float fall=exp(-.124*dot(p.xy+vec2(.85,-.51),p.xy+vec2(.85,-.51)));
        float cloud=1.-.64*exp(-3.*max(0.,outline(local*p.xy)));
        float grit=hash(floor(p.xy*480.))-.5;
        return exposure(vec3(.041,.056,.065)*(.35+.76*fall)*(.65+.62*bed+.21*grit)*(.24+.76*shadow)*ao*cloud);
    }
    float m=hit.y;
    vec3 tint=vec3(.56,.63,.72);
    float rough=.21;
    if(m==BRASS){tint=vec3(.92,.44,.108);rough=.18;}
    if(m==GROUND){tint=vec3(.68,.48,.26);rough=.14;}
    if(m==OXIDE){tint=vec3(.125,.162,.207);rough=.25;}
    if(m==ALLOY)tint=vec3(.74,.76,.77);
    if(m==POLISHED){tint=vec3(.72,.76,.81);rough=.075;}
    bool wheel=length(p.xy-roller)<W+.002 && abs(p.z-.42)<.12;
    bool rotor=p.z>.263 && outline(local*p.xy)<.002 && !wheel;
    vec2 uvPart=rotor?local*p.xy:wheel?spin*(p.xy-roller):p.xy;
    if(!wheel&&!rotor&&p.y<2.02&&p.z>.19)uvPart.y-=roller.y;
    vec2 st=uvPart+vec2(.73,-.33)*p.z;
    float speck=noise2(st*255.)-.5;
    float oil=noise2(st*7.)*.65+noise2(st*36.)*.35;
    float worn=smoothstep(.52,.81,oil+.1*speck);
    float axial=smoothstep(.67,.99,abs(n.z));
    float dist=length(uvPart);
    vec2 rad=(wheel?p.xy-roller:p.xy)/max(.0001,length(wheel?p.xy-roller:p.xy));
    vec2 tang=vec2(-rad.y,rad.x);
    float cut=mix(p.z,dist,axial);
    float feed=noise2(vec2(cut*147.,1.7))-.5;
    feed+=.55*(noise2(vec2(cut*328.,2.))-.5)*(1.-smoothstep(.65,1.9,328.*pixel));
    float mill=noise2((turn(.48)*uvPart)*vec2(7.,310.))-.5;
    float brush=(rotor||wheel)?1.:0.;
    float lay=m==ENAMEL?0.:mix(mill*.48,feed,brush);
    float tooth=(m==ENAMEL?.125:.022)*speck;
    vec3 slope=vec3(tooth,(noise2(st*198.)-.5)*(m==ENAMEL?.12:.024),0.);
    slope+=mix(vec3(0,0,1),vec3(rad,0),axial)*lay*(m==POLISHED?.019:.096);
    vec3 ns=normalize(n+slope-dot(slope,n)*n);
    vec3 refl=reflect(ray,ns);
    rough+=.074*worn+.059*lay;
    vec3 env=studio(normalize(refl+.34*vec3(p.xy-vec2(0,.51),p.z-.42)),rough);
    vec3 h=normalize(eye+normalize(lamp-.21*p));
    vec3 fill=normalize(eye+normalize(vec3(-.15,1.,1.26)-.23*p));
    float fan=exp(-squared(dot(tang,h.xy)/(.055+.29*rough)));
    float streak=exp(-squared(dot(tang,fill.xy)/.083));
    env=mix(env,.52*env+vec3(1.56,1.39,1.22)*fan*key+vec3(.47,.64,.87)*streak,brush*axial);
    if(m!=ENAMEL && (n.z<.99||ao<.97))env=mix(env,nearbyReflection(p+n*.006,refl,env),.72);
    float edge=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 c=env*mix(tint,vec3(.92),edge)*(.44+.56*shadow)+tint*.046*(.37+key*shadow);
    if(m==ENAMEL)c=vec3(.021,.154,.139)*(.36+key*shadow)+env*(.046+.5*edge);
    c*=1.+.29*lay+.086*speck-.19*worn;
    return exposure(c*ao*ao);
}
void main(){
    vec2 resolution=max(uResolution,vec2(1.));
    setup();
    pixel=max(FRAME.x/resolution.x,FRAME.y/resolution.y);
    if(uCamMode==1) pixel*=.40;
    vec3 a=render(gl_FragCoord.xy+vec2(-.24,.19));
    vec3 b=render(gl_FragCoord.xy+vec2(.24,-.19));
    vec3 col=(a+b)*.5;
    if(uLightMode==1) col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
