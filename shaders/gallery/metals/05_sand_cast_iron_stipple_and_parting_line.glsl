#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-metals-lib-05-sand-cast-iron-stipple-and-parting-line
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Math & Procedural Noise Utilities
// -----------------------------------------------------------------------------

const float PI = 3.14159265359;

float saturate(float x) {
    return clamp(x, 0.0, 1.0);
}

float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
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

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}
// Sand-cast iron stipple and parting line
// Original study and credits: glsl-studies/metals/lib/05_sand_cast_iron_stipple_and_parting_line.glsl
// Hoskins hash, Quilez distance primitives and smooth union, Narkowicz filmic fit.
// See THIRD_PARTY_NOTICES.md.
float sq(float x){return x*x;}
float slab(float a,float b,float r){
    vec2 q=vec2(a,b)+r;
    return min(max(q.x,q.y),0.)+length(max(q,0.))-r;
}
// Common external tangent between the hub foot and two circular lugs.
float outline(vec2 p){
    p=abs(p);
    const float s=(.611-.316)/.91;
    float c=sqrt(1.-s*s);
    float t=dot(p,vec2(c,-s));
    return t<0.?length(p)-.611:t>.91*c?length(p-vec2(.91,0))-.316:dot(p,vec2(s,c))-.611;
}
float groundBand(vec3 p){
    if(uOpen<=0.)return 0.;
    float a=abs(atan(p.x,p.z+1e-7))/PI;
    return (1.-smoothstep(uOpen*1.1-.04,uOpen*1.1+.04,a))*smoothstep(0.,.08,uOpen);
}
float ear(vec3 p){return length(vec2(abs(p.x)-.91,p.z));}
float part(vec3 p){
    float y=p.y,r=length(p.xz),e=ear(p);
    float h=y-.147;
    float edge=outline(p.xz+vec2(.002,-.0015)*clamp(h*170.,-1.,1.));
    float base=slab(edge+.085*abs(h),abs(y-.119)-.13,.038);
    // Narrow fin left between mould halves, locally broken off on shakeout.
    if(abs(h)<.085 && abs(edge)<.1){
        vec2 normal=normalize(vec2(outline(p.xz+vec2(.001,0)),outline(p.xz+vec2(0,.001)))-outline(p.xz));
        vec2 line=p.xz-normal*outline(p.xz);
        float a=vnoise3(vec3(line*22.,1.4));
        float b=vnoise3(vec3(line*75.,.4));
        float g=groundBand(p);
        float lip=.003+.020*smoothstep(.23,.79,a*.57+b*.43);
        float fin=slab(edge-lip*(1.-g)+.014*g,abs(h+.006*(a-.5)+.003*(b-.5))-.004-.006*b+.21*max(edge,0.),.003);
        base=smin(base,fin,.013);
        base+=.004*g*(1.-smoothstep(.017,.038,abs(h)));
    }
    // Keep the march conservative near the thin projecting fin.
    if(abs(h)>=.085 || abs(edge)>=.1)base=min(base,max(abs(h)-.02,edge-.032)+max(0.,-edge-.05));
    float hub=slab(r-.496+.133*(y-.25),abs(y-.487)-.303,.054);
    float body=smin(base,hub,.115);
    vec2 q=abs(p.xz);
    float along=dot(q,vec2(.901,.434)),side=dot(q,vec2(-.434,.901));
    float rib=sdRoundBox(vec3(along-.49,y-.425,side),vec3(.162,.216,.034-.025*(y-.3)),.026);
    rib=-smin(-rib,-(y-.734+1.68*(along-.413))*.51,.044);
    body=smin(body,rib,.055);
    body=smin(body,slab(e-.234+.065*(y-.25),abs(y-.224)-.064,.018),.042);
    body=max(body,-y);
    // Turned register, lead-in, counterbore and through bore.
    float boss=max(max(r-.394,y-.843),.7071*(r-.394+y-.843+.016));
    body=min(body,boss);
    float bore=.205-r+clamp(y-.671,0.,.009);
    float recess=min(y-.68,max(.259-r,.7071*(.259-r+y-.843+.015)));
    body=max(body,max(bore,recess));
    // Independent spot faces and bounded lead-ins.
    body=max(body,min(y-.274,.199-e));
    body=max(body,.099-e+clamp(y-.261,0.,.013));
    return body;
}
vec3 calcNormalHero(vec3 p) {
    const float e = 0.00065;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * part(p + k.xyy * e) +
        k.yyx * part(p + k.yyx * e) +
        k.yxy * part(p + k.yxy * e) +
        k.xxx * part(p + k.xxx * e)
    );
}

float calcSoftShadow(vec3 p, vec3 N, vec3 L, float maxDist, float k) {
    vec3 ro = p + N * 0.014;
    float res = 1.0;
    float t = 0.025;
    for (int i = 0; i < 64; i++) {
        float h = part(ro + L * t);
        if (h < 0.0006) return 0.0;
        res = min(res, k * h / t);
        t += max(h, 0.015);
        if (t > maxDist) break;
    }
    return saturate(res);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e),0.,1.);
}

vec3 key,rim;
float pixel;
// Intersect a section of the packed sand with the casting. Neighbour
// sites give isolated concave grain prints without hard cell borders.
float prints(vec3 p){
    p+=.32*vec3(sin(p.y+.8*p.z),sin(p.z-p.x),cos(p.x+p.y));
    vec3 cell=floor(p),f=fract(p);
    float best=1.;
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 k=vec3(x,y,z);
        vec3 q=f-k-.1-.8*hash33(cell+k);
        best=min(best,dot(q,q)*(.82+1.87*hash13(cell+k+32.)));
    }
    return 1.-smoothstep(.005,.185,best);
}
float textureHeight(vec3 p){
    float fine=1.-smoothstep(.002,.006,pixel);
    return .00135*vnoise3(p*49.)+.00138*vnoise3(p*134.)+.00101*fine*vnoise3(p*319.)-.00073*prints(p*104.);
}
vec3 shade(vec3 p,vec3 v,bool floorHit){
    vec3 n=floorHit?vec3(0,1,0):calcNormalHero(p);
    float vis=calcSoftShadow(p,n,key,3.5,4.);
    float back=calcSoftShadow(p,n,rim,3.,5.);
    float ao=1.;
    for(int i=1;i<=5;i++){
        float s=.019*float(i*i);
        vec3 q=p+n*s;
        ao-=.18*saturate(1.-min(q.y,part(q))/s);
    }
    float cloud=.58*vnoise3(p*5.)+.28*vnoise3(p*17.)+.14*vnoise3(p*67.);
    float grain=vnoise3(p*220.);
    if(floorHit){
        float pool=exp(-.32*dot(p.xz+vec2(.76,.38),p.xz+vec2(.76,.38)));
        float contact=smoothstep(-.03,.21,outline(p.xz));
        return vec3(.074,.082,.09)*(.3+.87*pool)*(.22+.59*vis+.19*back)*(.55+.54*cloud+.31*grain)*ao*(.32+.68*contact);
    }
    float r=length(p.xz),e=ear(p);
    bool lug=e<.201;
    float h=abs(p.y-.147);
    float ground=groundBand(p)*(1.-smoothstep(.019,.036,h+.013*(vnoise3(p*49.)-.5)))*step(-.03,outline(p.xz));
    bool cut=p.y>.791 || r<.277 || (lug && (p.y>.272 || e<.114));
    vec3 radial=normalize(vec3(p.x-(lug?sign(p.x)*.91:0.),0,p.z));
    vec3 tangent=vec3(-radial.z,0,radial.x);
    float radius=lug?e:r;
    float axial=smoothstep(.73,.95,n.y);
    float feed=mix(p.y,radius,axial);
    float grooves=(vnoise3(vec3(feed*235.,.3,.4))-.5)*.86+(vnoise3(vec3(feed*86.,1.6,.1))-.5)*.34;
    vec3 shift=mix(vec3(0,1,0),radial,axial)*grooves*.085;
    float b=max(.00065,pixel*.65);
    vec2 d=vec2(b,0);
    vec3 grad=(vec3(textureHeight(p+d.xyy),textureHeight(p+d.yxy),textureHeight(p+d.yyx))-textureHeight(p))/b;
    float fin=(1.-smoothstep(.007,.021,h))*step(-.02,outline(p.xz));
    float metal=cut?1.:ground;
    vec3 slope=mix(-grad,shift,metal);
    vec3 m=normalize(n+slope-n*dot(n,slope));
    vec3 refl=reflect(-v,m);
    float light=max(0.,dot(m,key))*vis,edge=max(0.,dot(m,rim))*back;
    float warm=smoothstep(.55,.77,cloud+.09*(grain-.5));
    vec3 skin=mix(vec3(.068,.078,.09),vec3(.131,.07,.037),warm);
    skin*=(.58+.55*cloud+.37*grain)*(1.-.36*prints(p*104.));
    vec3 iron=skin*(.29+.95*light*vec3(1.17,1.,.8)+edge*vec3(.69,.9,1.2));
    iron+=(.16+.18*fin)*light*exp(5.*(dot(refl,key)-1.))*vec3(1.15,1.,.83);
    iron+=.33*edge*exp(7.*(dot(refl,rim)-1.))*vec3(.72,.88,1.1);
    iron+=vec3(.016,.021,.028)*(.64+.36*m.y);
    vec3 R=normalize(refl+.29*p);
    vec3 steel=vec3(.061,.073,.09)+vec3(.32,.35,.37)*exp(-sq((R.x-.72)/.14))
              +vec3(.66,.64,.6)*exp(-sq((R.x+.67)/.135))
              +vec3(.48,.56,.65)*exp(-sq((R.z+.89)/.067));
    float fan=exp(-sq(dot(normalize(key+v),tangent)/.16));
    steel+=vec3(.96,.83,.69)*light*(fan*axial+1.6*exp(17.*(dot(refl,key)-1.)));
    steel*=(lug?.74:1.)*(.81+.62*grooves+.22*grain);
    steel*=1.-.57*axial*exp(-sq((R.x+.27)/.086));
    steel*=.19+.81*max(vis,back);
    if(r<.26 || e<.1)steel*=.16+.84*exp(-12.*max(0.,(lug?.274:.843)-p.y));
    return mix(iron,steel,metal)*ao*ao;
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(.47,.225,1.):vec3(.48,.59,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=macro?vec3(.19,.22,.51):vec3(.052,.304,0);
    vec3 ro=target+eye*4.6;
    vec3 rd=normalize(-eye*4.6+uv.x*right+uv.y*up);
    float floorT=-ro.y/min(-.0001,rd.y);
    float t=3.1,prev=t;
    bool hit=false;
    for(int i=0;i<144;i++){
        if(t>min(floorT,6.))break;
        float s=part(ro+rd*t);
        if(s<.00018){
            if(s<0.)for(int j=0;j<5;j++){
                float mid=.5*(prev+t);
                if(part(ro+rd*mid)<0.)t=mid;else prev=mid;
            }
            hit=true;break;
        }
        prev=t;
        t+=s*(s<.06?.54:.85);
    }
    vec3 p=ro+rd*(hit?t:floorT);
    return shade(p,-rd,!hit || p.y<.0003);
}
void main(){
    float phase=6.2831853*fract(uTime/3.);
    float angle=-.45+1.19*cos(phase);
    key=normalize(vec3(sin(angle),.93+.45*sin(phase),cos(angle)));
    rim=normalize(vec3(.44,.57,-1));
    if(uLightMode==2)key=normalize(vec3(1.,.23,.36+.5*cos(phase)));
    if(uLightMode==3)key=normalize(vec3(-.63+.64*cos(phase),.57,-1.));
    pixel=max(2.74/uResolution.x,1.83/uResolution.y)*(uCamMode==1?.392:1.);
    vec2 u=gl_FragCoord.xy-uResolution*.5;
    vec2 offset=vec2(.24,-.19);
    vec3 c=.5*(render((u+offset)*pixel)+render((u-offset)*pixel));
    c=pow(.95*acesToneMap(c+.003),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
