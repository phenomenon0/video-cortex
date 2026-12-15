#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-10-branching-manganese-stains
// Branching manganese stains
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uCamMode,uLightMode;
// ACES fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float segment(vec2 p, vec2 a, vec2 b) {
    vec2 ab=b-a;
    return length(p-a-ab*clamp(dot(p-a,ab)/dot(ab,ab),0.,1.));
}

// The growth front splits into a wandering leader and shorter lateral deposits.
// A stack traverses only subtrees whose geometric reach can include this pixel.
struct Front{vec2 pos;vec2 axis;float len;float width;float seed;int depth;};
float deposit(vec2 p,vec2 base,float angle,float scale,float seed){
    Front stack[20];int count=1;
    stack[0]=Front(base,vec2(cos(angle),sin(angle)),.23*scale,.012*scale,seed,0);
    float best=3.;
    for(int it=0;it<1500;it++){
        if(count<=0)break;
        Front f=stack[--count];
        if(distance(p,f.pos)>f.len*4.90+.012)continue;
        vec2 perp=vec2(-f.axis.y,f.axis.x);
        float n=hash2(vec2(f.seed,12)),r=hash2(vec2(f.seed,27)),z=hash2(vec2(f.seed,8));
        vec2 elbow=f.pos+f.len*(f.axis*(.36+.18*z)+perp*(n-.5)*.32);
        vec2 tip=f.pos+f.len*(f.axis+perp*(r-.5)*.55);
        float d=min(segment(p,f.pos,elbow)-f.width,segment(p,elbow,tip)-f.width*.79);
        best=min(best,d);
        if(f.depth>=10 || f.len<.0045)continue;
        float side=r>.5?1.:-1.;
        stack[count++]=Front(elbow,rot(side*(.41+.56*n))*f.axis,f.len*(.55+.15*r),f.width*.665,f.seed*2.+3.,f.depth+1);
        stack[count++]=Front(tip,rot((z-.49)*1.10)*f.axis,f.len*(.67+.10*r),f.width*.77,f.seed*2.+4.,f.depth+1);
        if(f.depth<4 && n>.31)
            stack[count++]=Front(mix(elbow,tip,.62),rot(-side*(.63+.39*z))*f.axis,f.len*(.42+.18*r),f.width*.57,f.seed*3.+6.,f.depth+1);
    }
    return best;
}
float px;
float jointY(float x){
    return -.095-.126*x-.083*sin(x*3.7)+.062*(cloud(vec2(8.*x,21.))-.5);
}
// Intersect the split with oblique breaks, then erode the arrises.
float block(vec2 p){
    float d=max(abs(p.x+.10*p.y)-1.26,abs(p.y-.055*p.x)-.87);
    d=max(d,max(dot(p,vec2(.55,.835)) -1.125,dot(p,vec2(-.65,-.76))-1.137));
    d=max(d,max(dot(p,vec2(-.89,.46))-1.24,dot(p,vec2(.91,-.415))-1.289));
    return max(d,max(dot(p,vec2(.24,-.971))-.958,dot(p,vec2(-.24,.971))-.95));
}
float edge(vec2 p,float z){
    float bed=noise2(vec2(p.x*3.+p.y*5.,z*54.+cloud(p*4.)));
    vec2 q=p+z*vec2(.17,-.12);
    float eroded=block(q)+.157*(cloud(q*4.)-.51)+.031*(cloud(q*23.+z*vec2(15.,-17.))-.5)
        +.004*(noise2(q*136.+z*98.)-.5);
    return eroded+.022*(bed-.5)+.010*(noise2(p*41.+z*43.)-.5)+.043*(cloud(p*9.+z*8.)-.5)
        +.071*smoothstep(.117,.21,z);
}
float sat(float x){return clamp(x,0.,1.);}
float stain(vec2 p,float f){
    float d=abs(f)-.0018-.004*cloud(p*37.)+.007*smoothstep(.46,.7,cloud(p*5.));
    for(int i=0;i<12;i++){
        float k=float(i),x=-1.23+.216*k+.06*sin(5.2*k);
        float spread=(i==6?1.105:.32+.58*hash2(vec2(11.,k)));
        if(i==7)spread*=1.32;
        if(i==10 || i==11)spread*=.84;
        float direct=(i%4==0 || i==7?-1.:1.)*(.49+1.77*hash2(vec2(k,52.)));
        d=min(d,deposit(p,vec2(x,jointY(x)),direct,spread,11.+33.*k));
    }
    for(int j=0;j<22;j++){
        float key=float(j)+28.,x=-1.20+float(j)*.112+.07*hash2(vec2(key,7.));
        if(abs(p.x-x)>.42)continue;
        d=min(d,deposit(p,vec2(x,jointY(x)),.70+4.75*hash2(vec2(key,6.)),.12+.23*hash2(vec2(9.,key)),key+115.));
    }
    return d;
}
vec3 film(vec3 c){return sqrt(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.));}
float pores(vec2 p){
    return smoothstep(.735,.96,.64*noise2(rot(.72)*p*86.)+.36*noise2(p*178.)+.20*(cloud(p*10.)-.45));
}
vec2 seep(vec2 p){
    return p+.015*(vec2(cloud(p*24.),cloud(p*31.+81.))-.5)+.004*(vec2(noise2(p*116.),noise2(p*123.+47.))-.5);
}
float surface(vec2 p){
    float chips=cloud(p*16.);
    float bevel=sat(1.+edge(p,0.)/(.018+.11*chips*chips));
    vec2 w=seep(p);
    float f=w.y-jointY(w.x);
    return .017*chips+.013*cloud(rot(.48)*p*vec2(6.,21.))+.0028*cloud(rot(.8)*p*87.)
           +.00074*noise2(p*309.)-.004*pores(p)-.028*bevel-.0027*exp(-abs(f)*183.);
}
void main(){
    float zoom=uCamMode==1?1.05:2.55;
    px=max(zoom/uResolution.y,zoom*1.333/uResolution.x);
    vec2 screen=(gl_FragCoord.xy-.5*uResolution)*px;
    vec2 p=rot(-.195)*(screen-vec2(0,.061));
    p.y/=.848;
    if(uCamMode==1)p+=vec2(-.14,.24);
    float t=6.2831853*fract(uTime/3.);
    float az=2.48+1.36*sin(t-2.51);
    float elev=.88+.39*cos(t-2.51);
    if(uLightMode==2)elev=.205;
    if(uLightMode==3){az=1.54+.81*sin(t);elev=.44;}
    vec3 light=normalize(vec3(cos(az),sin(az),elev));
    vec3 eye=normalize(vec3(-.12,-.62,1.));
    vec2 lean=eye.xy/eye.z;
    vec2 floorP=p-.21*lean;
    float occl=edge(floorP,.174),shadowEdge=10.;
    // Project the full thickness so the penumbra stays anchored at low light angles.
    for(int j=0;j<=5;j++){
        float v=float(j)*.04;
        vec2 q=floorP+light.xy*v/light.z;
        shadowEdge=min(shadowEdge,block(q)+.115*(cloud(q*4.)-.51));
    }
    float shade=mix(.19,1.,smoothstep(-.067,.089,shadowEdge))*mix(.18,1.,smoothstep(-.025,.072,occl));
    vec3 col=vec3(.031,.041,.049)*(.72+.44*cloud(floorP*9.)+.1*noise2(floorP*290.))*shade*(1.-.133*dot(screen,screen));
    float top=edge(p,0.);
    float depth=0.,hit=top;
    if(top>0. && block(p)<.28){
        for(int i=1;i<=70;i++){
            depth=.003*float(i);
            hit=edge(p-depth*lean,depth);
            if(hit<=0.)break;
        }
        if(hit<=0.){
            for(int j=0;j<4;j++){
                depth+=(hit>0.?1.:-1.)*.0015*exp2(-float(j));
                hit=edge(p-depth*lean,depth);
            }
            vec2 r=p-depth*lean;
            vec3 n=normalize(vec3(edge(r+vec2(.005,0),depth)-edge(r-vec2(.005,0),depth),
                edge(r+vec2(0,.005),depth)-edge(r-vec2(0,.005),depth),
                edge(r,depth-.005)-edge(r,depth+.005)));
            float band=cloud(vec2(7.*r.x+3.*r.y,depth*85.+1.2*cloud(r*7.)));
            col=mix(vec3(.23,.135,.077),vec3(.67,.49,.28),band)*(.68+.45*noise2(r*203.+depth*47.))*
                (.156+.67*max(dot(n,light),0.))*(1.-.73*smoothstep(.11,.21,depth));
        }
    }
    if(top<=0.){
        vec2 w=seep(p);
        float f=w.y-jointY(w.x);
        float d=stain(w,f);
        float chips=cloud(p*16.),sand=cloud(p*3.+1.6*cloud(p*7.));
        float grain=noise2(p*308.),pit=pores(p);
        float bevel=sat(1.+top/(.018+.11*chips*chips));
        vec2 h=vec2(max(.00064,px*.51),0.);
        vec3 n=normalize(vec3(surface(p-h)-surface(p+h),surface(p-h.yx)-surface(p+h.yx),2.*h.x));
        float plume=abs(f+.075*(sand-.5));
        float iron=sat(.91*exp(-plume*5.7)*(.27+chips)+.52*smoothstep(.29,.84,sand)+.38*bevel);
        vec3 rock=mix(vec3(.91,.795,.594),vec3(.515,.252,.081),iron*.72);
        rock*=.74+.21*grain-.39*pit+.33*(chips-.5)+.18*(sand-.5);
        float oxide=d+.0038*(grain-.5)+.005*(cloud(w*67.)-.5);
        float mask=1.-smoothstep(-px*.77,px*.77,oxide);
        rock=mix(rock,vec3(.26,.105,.034),.55*exp(-abs(d)*100.));
        rock=mix(rock,mix(vec3(.013,.011,.010),vec3(.065,.036,.018),smoothstep(-.006,.002,d)*chips)*(.6+1.1*grain),mask);
        float spec=pow(max(0.,dot(n,normalize(light+eye))),38.);
        col=rock*(vec3(.17,.194,.225)+vec3(.975,.916,.824)*max(dot(n,light),0.))*(1.-.37*exp(-abs(f)*173.))+.068*spec*(1.-.75*mask);
    }
    col=film(max(col,vec3(.0016)));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
