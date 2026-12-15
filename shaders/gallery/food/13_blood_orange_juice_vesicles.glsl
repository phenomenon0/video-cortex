#version 300 es
// Blood orange juice vesicles | Moro/Tarocco cross section
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-13-blood-orange-juice-vesicles
// Hoskins hashes, Quilez smooth minimum and Narkowicz filmic curve.
// See THIRD_PARTY_NOTICES.md. Cellular packing after Voronoi / Worley.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
const float TAU=6.283185307;
float sq(float x){return x*x;}
float sat(float x){return clamp(x,0.,1.);}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = p - i;
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    return mix(mix(nx00, nx10, f.y), mix(nx01, nx11, f.y), f.z);
}

float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash12(i),hash12(i+vec2(1,0)),f.x),
               mix(hash12(i+vec2(0,1)),hash12(i+1.),f.x),f.y);
}
float grain(vec2 p){return .56*noise2(p)+.29*noise2(rot(.89)*p*2.24)+.15*noise2(p*5.31);}
float soft(float a,float b,float k){return min(a,b)-.25*sq(max(k-abs(a-b),0.))/k;}
vec3 L,V;
vec2 halfC=vec2(-.54,.06),sliceC,axis;
float pixel;
float spot(vec3 n,vec3 l,float width){
    vec3 d=n-normalize(l+V);
    return exp(-dot(d,d)/sq(width));
}
// Pressure from adjoining juice sacs flattens the profile at their shared wall.
// Track the nearest three sites so a triple junction rounds off smoothly.
vec4 sacs(vec2 uv){
    vec2 cell=floor(uv),f=fract(uv),offset=vec2(0),runner=vec2(0);
    float a=9.,b=9.,c=9.,id=0.;
    for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec2 g=vec2(x,y),o=hash22(cell+g);
        vec2 d=f-g-.1-.8*o;
        float v=dot(d,d);
        if(v<a){c=b;b=a;a=v;runner=offset;offset=d;id=hash12(cell+g+31.);}
        else if(v<b){c=b;b=v;runner=d;}
        else c=min(c,v);
    }
    float margin=max(0.,soft(b,c,.19)-a);
    float rise=1.-exp(-4.*margin);
    vec2 slope=offset*(1.32+.62*id)+.48*(offset-runner)*(1.-rise);
    return vec4(slope,id,rise);
}
vec3 cut(vec2 p,bool slice){
    vec2 q=rot(slice?1.15:.0)*p;
    vec2 seed=slice?vec2(7.3,1.8):vec2(0);
    float r=length(q);
    float fine=grain(q*92.), fiber=noise2(q*211.);
    float rind=r+.048*(grain(q*7.)-.5)+.016*(fine-.5);
    vec2 t=q+vec2(.037,-.023)*(1.-r)+.049*(vec2(grain(q*4.+seed),grain(q*4.+12.))-.5);
    float angle=atan(t.y,t.x+1e-7)+.13+.075*sin(3.*r+atan(t.y,t.x+1e-7)*3.);
    float sector=angle*10./TAU;
    float j=floor(sector),s=(fract(sector)-.5)*TAU*.1;
    float seg=hash12(vec2(mod(j,10.),3.+seed.x));
    float wall=(.314159-abs(s))*length(t)+.005*(fine-.5);
    float core=length(t)-.075-.034*seg+.021*cos(s*10.)+.021*(fine-.5);
    float outer=.904-rind-.025*seg+.009*(noise2(q*47.)-.5);
    float edge=soft(soft(core,outer,.022),wall-.002-.005*seg,.048);
    float pulp=smoothstep(-.003,.008,edge);
    mat2 frame=rot(-(j+.5)*TAU*.1+.13);
    vec2 local=frame*t;
    vec2 flow=vec2(local.x-.36*abs(local.y),local.y/(.67+.55*local.x));
    flow+=.026*(vec2(grain(q*12.),grain(q*12.+23.))-.5);
    vec4 sac=sacs(flow*vec2(10.,27.)+mod(j,10.)*8.1+seed);
    vec2 slope=transpose(frame)*vec2(sac.x*.51,sac.y);
    slope=rot(slice?-1.15:0.)*slope;
    float strands=grain(flow*vec2(38.,193.)+seed);
    vec2 micro=vec2(fine-.5,fiber-.5)+vec2(strands-.5,noise2(flow*vec2(28.,136.))-.5);
    float dew=grain(p*19.+seed);
    vec3 n=normalize(vec3(slope*(.28+.33*dew)+micro*.235,1.));
    float pigment=sat(.32+.48*r+.41*(seg-.5)+1.12*(grain(q*3.5+6.+seed)-.5)+.32*(sac.z-.5)+.31*(strands-.5));
    vec3 flesh=mix(vec3(.95,.177,.014),vec3(.56,.009,.007),smoothstep(.08,.54,pigment));
    flesh=mix(flesh,vec3(.092,.001,.008),smoothstep(.45,.95,pigment));
    float nl=sat(dot(n,L));
    float trans=.85-.37*dot(p,L.xy)+.32*float(slice);
    flesh*= (.27+.66*nl+.46*trans)*(.39+.65*sac.w+.38*(fine-.5)+.51*(strands-.5));
    flesh+=vec3(.29,.079,.039)*sq(1.-sac.w)*(.09+strands);
    flesh+=vec3(1.,.93,.86)*((1.26*spot(n,L,.099)+.082*spot(n,L,.245)+.43*spot(n,normalize(vec3(.8,.32,.51)),.076))*(.21+dew));
    vec3 ivory=vec3(.92,.70,.45)*(.46+.59*fine+.32*fiber);
    ivory=mix(ivory,vec3(.79,.32,.18)*(.58+fine),smoothstep(-.023,.006,edge)*.8);
    ivory*=.28+.84*L.z;
    float cavity=length(t)+.027*(fine-.5)+.003*cos(s*10.)+.032*(grain(t*52.)-.5)+.009*(fiber-.5);
    ivory*=.086+.914*smoothstep(.017,.046,cavity);
    ivory*=.65+.72*strands;
    ivory+=vec3(.21,.14,.09)*exp(-sq((wall-.007)*320.))*smoothstep(.11,.23,r);
    ivory*=1.-.41*smoothstep(.62,.83,grain(q*151.));
    vec3 peel=vec3(.91,.21,.009)*(.36+fine);
    float oil=grain(q*69.);
    ivory=mix(ivory,vec3(.84,.26,.025),smoothstep(.91,.99,rind)*smoothstep(.46,.65,oil));
    vec3 body=mix(mix(ivory,peel,smoothstep(.954,.983,rind)),flesh,pulp);
    // Finite light falloff and penumbra from the taller half across the thin slice.
    float light=.84+.34*dot(p,L.xy);
    if(slice){
        vec3 toward=vec3(halfC-sliceC-.96*p,.68);
        float projected=length(cross(toward,L));
        light*=.47+.53*smoothstep(.56,1.38,projected);
        if(uLightMode==3)light+=.54;
    }
    return body*light;
}
vec3 skin(vec3 p,vec3 N){
    vec3 u=p*36.;
    float dist=2.;vec3 dent=vec3(0);
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 g=vec3(x,y,z);
        vec3 diff=fract(u)-g-.1-.8*hash33(floor(u)+g); if(length(diff)<dist){dent=diff;dist=length(diff);}
    }
    float pit=exp(-sq(dist*3.9));
    vec3 grad=vec3(vnoise(u),vnoise(u+34.),vnoise(u+87.))-.5;
    vec3 n=normalize(N+grad*.69-4.*dent*pit);
    vec3 color=mix(vec3(.92,.2,.003),vec3(.52,.024,.003),smoothstep(.37,.8,vnoise(p*3.)));
    return color*(.18+.91*sat(dot(n,L))+.23*n.z+.19*sat(-n.x))*(1.-.54*pit)+.25*spot(n,normalize(vec3(-.87,-.44,.43)),.19)+.21*spot(n,L,.24)+.035*spot(n,L,.5);
}
float crescent(vec2 p){return max(length(p)-.96,-dot(p,axis));}
// Capillary beads on the slate. Outer crescent concentrates transmitted light.
vec3 bead(vec3 stone,vec2 x,vec2 c,float radius){
    vec2 u=(x-c)/radius;
    float d=length(u);
    if(d>1.6)return stone;
    float k=dot(u,L.xy);
    stone*=1.-.53*exp(-3.*sq(length(u+.49*L.xy)));
    vec3 n=normalize(vec3(u*.68,sqrt(max(.001,1.-.46*d*d))));
    vec3 juice=vec3(.22,.009,.006)*(.29+.76*exp(-sq((k+.52)*6.)));
    juice+=spot(n,L,.117)*1.6+.11*spot(n,L,.31);
    return mix(juice,stone,smoothstep(.94,1.01,d));
}
vec3 scene(vec2 uv){
    vec3 base=vec3(uv.x,(uv.y+.26)/V.z,0);
    vec3 ray=V/V.z;
    vec2 p=base.xy+.92*ray.xy-halfC;
    if(length(p)<1.)return cut(p,false);
    vec3 b=(base-vec3(halfC,.92))*vec3(1,1,1./.92), d=ray*vec3(1,1,1./.92);
    float k=dot(b,d),det=k*k-dot(d,d)*(dot(b,b)-1.);
    if(det>0.){
        float h=(-k+sqrt(det))/dot(d,d);
        if(h>0. && h<.92){
            vec3 a=b+d*h;
            return skin(a,normalize(a*vec3(1,1,1./.92)))*smoothstep(-.04,.46,h);
        }
    }
    vec2 w=base.xy-sliceC,top=w+.24*ray.xy;
    if(crescent(top)<0.)return cut(top/.96,true);
    vec2 v=ray.xy;
    k=dot(w,v);det=k*k-dot(v,v)*(dot(w,w)-sq(.96));
    if(det>0.){
        float h=(-k+sqrt(det))/dot(v,v);
        vec2 a=w+h*v;
        if(h>0.&&h<.24&&dot(a,axis)>0.)return skin(vec3(a,h),vec3(a/.96,0))*(.15+.85*smoothstep(0.,.17,h));
    }
    vec2 x=base.xy;
    float ao=smoothstep(-.13,.12,crescent(w))*smoothstep(.22,1.18,length(x-halfC));
    vec3 delta=vec3(halfC-x,.92);
    float shadow=smoothstep(.71,1.34,length(cross(delta,L)));
    shadow*=smoothstep(-.1,.15,min(crescent(w),crescent(w+.21*L.xy/L.z)));
    float stone=.53+.63*grain(x*4.)+.24*grain(x*82.);
    vec3 slate=vec3(.024,.033,.038)*stone*(.18+.82*ao)*(.39+.61*shadow)*(.88-.26*x.x+.14*x.y);
    slate=bead(slate,x,vec2(-.29,-.96),.068);
    slate=bead(slate,x,vec2(-.12,-.90),.026);
    slate=bead(slate,x,vec2(-.075,-.92),.010);
    return bead(slate,x,vec2(-.39,-1.056),.015);
}
void main(){
    float a=TAU*fract(uTime/3.);
    sliceC=vec2(.55,-.10)+clamp(uOpen,0.,1.)*vec2(.12,-.025);
    axis=rot(-.24-.11*clamp(uOpen,0.,1.))*vec2(1,0);
    V=normalize(vec3(.052*sin(a),-.65+.060*cos(a),1.));
    L=normalize(vec3(-.68+.54*cos(a),.65+.38*sin(a),.91));
    if(uLightMode==2)L=normalize(vec3(-1.,.27,.26));
    if(uLightMode==3)L=normalize(vec3(.23,1.,.51));
    pixel=(uCamMode==1?.87:2.65)/uResolution.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 uv=(gl_FragCoord.xy-.5*uResolution+rot(float(i)*1.5707963)*vec2(.34,.12))*pixel;
        if(uCamMode==1)uv+=vec2(-.85,.41);
        vec3 x=scene(uv);
        col+=clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);
    }
    col=pow(.001+.244*col,vec3(.45455));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
