#version 300 es
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-mechanical-lib-03-ratchet-and-pawl
// Ratchet and pawl | spring-loaded indexing lever
// WebGL2: fullscreen triangle; set uResolution to the framebuffer dimensions.
precision highp float;
precision highp int;
uniform int uLightMode, uCamMode;
vec3 lamp;
uniform vec2 uResolution;
// Three second mechanical cycle. Reference pose at 1.2 s.
uniform float uTime;
float wheelTurn, lift; vec2 springTip;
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
    return max(head,-socket+clamp(p.z-h+.005,0.,.006));
}
vec2 foldSector(vec2 p,float count){
    float a=mod(azimuth(p)+PI/count,TAU/count)-PI/count;
    return length(p)*vec2(cos(a),sin(a));
}
const float ROLL=0.020;
const vec3 CAMERA=vec3(.62,-1.85,3.23),TARGET=vec3(.04,0.,.20);
const vec3 BOUNDS_MIN=vec3(-1.64,-1.24,0.),BOUNDS_MAX=vec3(1.68,1.38,.75);
const vec2 FRAME=vec2(3.88,2.94);
const vec3 FLOOR_TINT=vec3(.201,.175,.132);
const vec2 hub=vec2(-.43,-.16),pivot=vec2(1.04,.59);
float lever(vec2 p){
    float shank=segment(p,pivot,vec2(.48,.79))-.121;
    vec2 a=vec2(.247,.523),b=vec2(.48,.79),v=b-a;
    float t=clamp(dot(p-a,v)/dot(v,v),0.,1.);
    float beak=length(p-a-v*t)-mix(.033,.12,t);
    return min(length(p-pivot)-.20,min(shank,beak));
}
vec2 scene(vec3 p){
    vec2 q=turn(wheelTurn)*(p.xy-hub);
    float r=length(q),a=azimuth(q);
    // The shallow face lifts the click. Its short, nearly radial face locks it.
    const float teeth=16.;
    float t=fract((a-.774)*teeth/TAU);
    vec2 folded=r*vec2(cos(t*TAU/teeth),sin(t*TAU/teeth));
    vec2 root=vec2(.91,0),peak=1.084*vec2(cos(.84*TAU/teeth),sin(.84*TAU/teeth));
    vec2 nextRoot=turn(TAU/teeth)*root;
    float edge=min(segment(folded,root,peak),segment(folded,peak,nextRoot));
    // Include the preceding tooth across the polar seam for continuous shadows.
    edge=min(edge,segment(folded,turn(-TAU/teeth)*peak,root));
    vec2 v=t<.84?peak-root:nextRoot-peak;
    vec2 offset=folded-(t<.84?root:peak);
    float inside=v.x*offset.y-v.y*offset.x;
    float rim=inside>0.?-edge:edge;
    vec2 sector=foldSector(turn(.14)*q,5.);
    // Balance the land on both sides of each bore, including its chamfer.
    const float boltCircleRadius=.543;
    float port=.173-length(sector-vec2(boltCircleRadius,0));
    rim=max(rim,port);
    float wheel=extrude(rim+.012,abs(p.z-.326)-.132)-.012;
    float faceRelief=extrude(r-.766,.438-p.z)-.004;
    wheel=max(wheel,-faceRelief);
    // Deburr the drilled ports just below the recessed face.
    wheel=max(wheel,port+clamp(p.z-.424,0.,.011));
    vec2 assembly=vec2(wheel,BRASS);
    // A common cast bridge establishes the load path between the two axles.
    float plate=segment(p.xy,hub,pivot)-.339;
    plate=min(plate,segment(p.xy,pivot,vec2(1.33,1.08))-.145);
    assembly=unite(assembly,vec2(extrude(plate+.04,abs(p.z-.081)-.041)-.040,ENAMEL));
    assembly=unite(assembly,vec2(roundDisk(vec3(q,p.z-.33),.32,.184,.018),OXIDE));
    assembly=unite(assembly,vec2(socketScrew(vec3(q,p.z-.532),.174,.045),STEEL));
    float pawl=extrude(lever(pivot+turn(lift)*(p.xy-pivot))+.023,abs(p.z-.341)-.123)-.023;
    assembly=unite(assembly,vec2(pawl,STEEL));
    assembly=unite(assembly,vec2(roundDisk(vec3(p.xy-pivot,p.z-.306),.149,.193,.012),BRASS));
    assembly=unite(assembly,vec2(socketScrew(vec3(p.xy-pivot,p.z-.516),.113,.035),OXIDE));
    vec2 anchor=vec2(1.33,1.08);
    float spring=segment(p.xy,springTip,vec2(.838,1.122));
    spring=min(spring,segment(p.xy,vec2(.838,1.122),anchor));
    assembly=unite(assembly,vec2(extrude(spring-.016,abs(p.z-.345)-.054),POLISHED));
    assembly=unite(assembly,vec2(roundDisk(vec3(p.xy-anchor,p.z-.25),.117,.204,.013),OXIDE));
    return unite(assembly,vec2(socketScrew(vec3(p.xy-anchor,p.z-.469),.080,.03),STEEL));
}
float toolPhase(vec3 p,float m){return m==BRASS?length(p.xy-hub)*213.:dot(p.xy,vec2(75.,173.))+p.z*155.;}
// The studio is evaluated in reflection space. Large rectangular cards give
// polished curved surfaces continuous bands and distinguish adjacent facets.
float card(vec3 r,vec3 direction,vec2 halfSize,float blur){
    vec3 w=normalize(direction),u=normalize(cross(vec3(0,0,1),w)),v=cross(w,u);
    float forward=dot(r,w);
    vec2 q=vec2(dot(r,u),dot(r,v))/max(forward,.01);
    return (1.-smoothstep(-blur,blur,box2(q,halfSize)))*smoothstep(.05,.25,forward);
}
// Integer lattice for part-space grain.
float seed(vec2 cell){
    uvec2 k=uvec2(ivec2(cell));
    uint x=k.x*1597334677u+k.y*3812015801u;
    x=(x^(x>>16))*2246822519u;
    x=(x^(x>>13))*3266489917u;
    return float(x^(x>>16))/4294967296.;
}
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(seed(i),seed(i+vec2(1,0)),f.x),
               mix(seed(i+vec2(0,1)),seed(i+1.),f.x),f.y)-.5;
}
float hairline(vec2 p){
    float y=p.y*32.;
    float w=.024+pixel*16.;
    return (1.-smoothstep(.0,w,abs(fract(y)-.5)))*.04/w*
           smoothstep(.17,.45,grain(vec2(p.x*4.,floor(y))));
}
vec3 studio(vec3 r,float rough){
    float b=.035+rough*rough*2.2;
    vec3 c=mix(vec3(.047,.038,.032),vec3(.117,.137,.163),smoothstep(-.38,.54,r.z));
    c+=vec3(.47,.53,.61)*exp(-squared((r.z+.34)/(.13+b)));
    c+=vec3(3.8,3.45,3.1)*card(r,lamp,vec2(.78,.24),b);
    c+=vec3(1.65,1.96,2.35)*card(r,vec3(.47,.72,.9),vec2(.14,.81),b);
    c+=vec3(1.94,1.8,1.6)*card(r,vec3(-.88,.36,.49),vec2(.18,1.1),b);
    c+=vec3(.85,.87,.96)*card(r,vec3(-.55,.59,.91),vec2(.13,.87),b+.15);
    c+=vec3(2.,1.92,1.83)*card(r,vec3(.18,-.88,.22),vec2(1.,.065),b);
    return c;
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
        shadow=min(shadow,3.35*d/t);
        if(d<.0008 || t>4.)break;
        t+=clamp(d,.012,.32);
    }
    return smoothstep(.0,1.,shadow);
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
    vec3 origin=(uCamMode==1?vec3(.34,.55,.4):TARGET)+eye*6.5+right*uv.x+up*uv.y;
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
        vec2 st=turn(.59)*p.xy;
        float nap=.21*grain(st*6.)+.17*grain(st*48.)+.29*grain(st*205.);
        float pool=exp(-.28*dot(p.xy+vec2(.7,.2),p.xy+vec2(.7,.2)));
        float gap=min(length(p.xy-hub)-.96,segment(p.xy,pivot,vec2(1.33,1.08))-.18);
        float ambient=mix(.34,1.,smoothstep(-.17,.44,gap));
        vec3 bench=vec3(.062,.061,.063)*(.44+.62*pool)*(1.+.69*nap+.14*hairline(st));
        return exposure(bench*ambient*ao*(.23+.77*shadow));
    }
    float m=hit.y;
    vec2 anchor=vec2(1.33,1.08);
    vec2 local=p.xy-(distance(p.xy,hub)<1.09 && (m==BRASS || p.z>.494)?hub:
                          distance(p.xy,pivot)<.34?pivot:anchor);
    bool arm=m==STEEL && p.z<.49 && distance(p.xy,anchor)>.11 && distance(p.xy,hub)>.2;
    bool wheel=m==BRASS && length(p.xy-hub)<1.09;
    float r=length(local);
    vec2 radial=local/max(r,.0001);
    float face=smoothstep(.69,.99,abs(n.z));
    float edge=4.*abs(n.z)*(1.-abs(n.z));
    vec2 work=wheel?hub+turn(wheelTurn)*(p.xy-hub):arm?pivot+turn(lift)*(p.xy-pivot):p.xy;
    vec2 st=work+p.z*vec2(.55,-.74);
    float speck=grain(st*249.);
    float cloud=grain(st*6.)+.51*grain(st*25.)+.29*grain(st*77.);
    float nick=hairline(turn(.83)*st)+hairline(turn(-.4)*st)+hairline(turn(1.6)*st);
    vec2 across=arm?normalize(vec2(.2,.56)):radial;
    float feed=arm?dot(across,work):r;
    // The recessed web and the working track were faced in separate passes.
    float web=wheel?1.-smoothstep(.758,.772,r):0.;
    float track=wheel?smoothstep(.88,.96,r):0.;
    float cut=feed*(arm?235.:mix(144.,96.,web));
    float tool=grain(vec2(cut,2.+st.y*1.5))+.58*grain(vec2(cut*2.37,st.x*4.));
    float flank=grain(vec2(p.z*144.,dot(p.xy,vec2(7.,9.))));
    float lay=mix(.39*flank,.86*tool,face);
    float oil=wheel?exp(-abs(r-.32)*22.)+.53*exp(-abs(r-.762)*100.):0.;
    vec3 tint=vec3(.61,.68,.76);
    float rough=.19;
    if(m==BRASS){
        tint=mix(vec3(.82,.394,.092),vec3(.63,.257,.053),web);
        tint=mix(tint,vec3(.96,.69,.34),.48*track+.33*edge);
        rough=.205+.084*web-.065*track;
    }else if(m==OXIDE){
        tint=vec3(.046,.071,.105);
        rough=.29;
        float lip=smoothstep(.0,.8,edge)+.45*exp(-abs(r-.285)*380.);
        tint+=vec3(.135,.155,.18)*lip;
    }else if(m==ENAMEL){
        tint=vec3(.025,.156,.143);
        rough=.34;
        lay=.21*speck;
    }else if(m==POLISHED){
        rough=.085;
        tint=vec3(.58,.67,.8);
    }
    float tarnish=smoothstep(.12,.59,cloud+.17*speck+.31*oil);
    rough=clamp(rough+.083*lay+.035*speck+.11*tarnish-.09*edge,.06,.48);
    vec3 burr=mix(vec3(0,0,1),vec3(across,0),face)*lay*.081;
    burr+=vec3(speck,grain(st*211.+9.),0.)*(m==ENAMEL?.075:.024);
    vec3 ns=normalize(n+burr-n*dot(n,burr));
    vec3 refl=reflect(ray,ns);
    vec3 env=studio(normalize(refl+vec3(.51*p.xy,.0)),rough);
    // Broaden the two softbox reflections across the machining direction.
    vec3 tangent=vec3(-across.y,across.x,0.);
    vec3 h=normalize(eye+normalize(lamp-.28*p));
    vec3 fill=normalize(vec3(.57,.22,1.23)-.29*p);
    vec3 hf=normalize(eye+fill);
    float width=.035+.35*rough;
    float fanA=exp(-squared(dot(tangent,h)/width)-squared(dot(across,h.xy)/.69));
    float fanB=exp(-squared(dot(tangent,hf)/(.64*width))-squared(dot(across,hf.xy)/.58));
    vec3 sheen=vec3(2.1,1.78,1.45)*fanA*key+vec3(.93,1.08,1.25)*fanB*max(dot(ns,fill),0.);
    if(m!=ENAMEL && m!=POLISHED)
        env=mix(env,env*.32+sheen,face*(arm?.46:.88));
    if(m==POLISHED)env+=vec3(.36,.43,.51)*key;
    if(n.z<.99 || p.z<.43)
        env=nearbyReflection(p+n*.005,refl,env);
    float fresnel=pow(1.-clamp(dot(ns,eye),0.,1.),5.);
    vec3 spec=env*mix(m==ENAMEL?vec3(.046):tint,vec3(.98),fresnel);
    vec3 diffuse=tint*(m==ENAMEL?.82:.042)*(.25+.86*key*shadow);
    float finish=(1.+.29*lay+.12*speck+.36*nick+.54*edge-.32*tarnish)*(1.-.53*oil);
    vec3 c=(diffuse+spec*(.32+.68*shadow))*finish*ao*ao;
    return exposure(c);
}
void main(){
    float cycle=fract(uTime/3.0);
    // Sampled follower angle from the 16-tooth profile and tapered pawl envelope.
    const float cam[129]=float[129](0.0000152,0.0000007,0.0000019,0.0000038,0.0000066,0.0000101,0.0000143,0.0000193,0.0000251,0.0000315,0.0000387,0.0002700,0.0043222,0.0084309,0.0125956,0.0168158,0.0210903,0.0254193,0.0298016,0.0342372,0.0387249,0.0432646,0.0478549,0.0524959,0.0571865,0.0619263,0.0667141,0.0715497,0.0764323,0.0813610,0.0863353,0.0913544,0.0964172,0.1015239,0.1066727,0.1118639,0.1170958,0.1223684,0.1276807,0.1330320,0.1384217,0.1438493,0.1493135,0.1548140,0.1603501,0.1659211,0.1715266,0.1771654,0.1828374,0.1885415,0.1942776,0.2000444,0.2058421,0.2116693,0.2175260,0.2234114,0.2293248,0.2352659,0.2412342,0.2462069,0.2490651,0.2507510,0.2516440,0.2519311,0.2517195,0.2510764,0.2500448,0.2486537,0.2469205,0.2448554,0.2424611,0.2397340,0.2366628,0.2332294,0.2294032,0.2251399,0.2210701,0.2166335,0.2122385,0.2078938,0.2032478,0.1989999,0.1944478,0.1899413,0.1854784,0.1807085,0.1759800,0.1712924,0.1666443,0.1616851,0.1571133,0.1522285,0.1473795,0.1425658,0.1374359,0.1326901,0.1276269,0.1225955,0.1172456,0.1129763,0.1087369,0.1045269,0.1003455,0.0961923,0.0920666,0.0879678,0.0838952,0.0798487,0.0758275,0.0718310,0.0678587,0.0639106,0.0599857,0.0560833,0.0522037,0.0483463,0.0445100,0.0406951,0.0369010,0.0331273,0.0293735,0.0256392,0.0219238,0.0182277,0.0145498,0.0108899,0.0072479,0.0036232,0.0000152);
    wheelTurn=TAU*(cycle-.4);
    float k=128.*fract(16.*(cycle-.4)); int i=min(127,int(k));
    lift=mix(cam[i],cam[i+1],fract(k));
    springTip=pivot+turn(-lift)*(vec2(.480,.927)-pivot);
    lamp=normalize(uLightMode==2?vec3(-1.,.17,.24):uLightMode==3?vec3(.15,1.,.52):vec3(-.86,-.39,1.17));
    vec2 pitch=FRAME/max(uResolution,vec2(1));
    pixel=max(pitch.x,pitch.y)/(uCamMode==1?2.5:1.);
    vec3 c=vec3(0);
    vec2 offset=vec2(.375,.125);
    for(int i=0;i<4;i++){
        c+=.25*render(gl_FragCoord.xy+offset);
        offset=vec2(-offset.y,offset.x);
    }
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
