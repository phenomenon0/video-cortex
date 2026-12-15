#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// ============================================================================
// Constants & Safe Math Helpers
// ============================================================================
const float PI = 3.14159265359;
const float MAX_DIST = 18.0;
const int MAX_STEPS = 128;
const float SURF_EPS = 0.0005;

const int MAT_BENCH = 0;
const int MAT_CHOC_MOLDED = 1;
const int MAT_CHOC_FRACTURE = 2;

float safeSqrt(float x) {
    return sqrt(max(x, 0.0));
}

float safePow(float x, float y) {
    return pow(max(x, 1e-6), y);
}

vec3 safeNormalize(vec3 v) {
    float l = length(v);
    return l > 1e-6 ? v / l : vec3(0.0, 1.0, 0.0);
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / max(k, 1e-5);
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

// ============================================================================
// Procedural Value & FBM Noise (Deterministic, Hash-Based)
// ============================================================================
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

float vnoise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i + vec2(0.0, 0.0));
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float vnoise3(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));
    float nx00 = mix(n000, n100, u.x);
    float nx10 = mix(n010, n110, u.x);
    float nx01 = mix(n001, n101, u.x);
    float nx11 = mix(n011, n111, u.x);
    return mix(mix(nx00, nx10, u.y), mix(nx01, nx11, u.y), u.z);
}

float fbm2(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise2(p);
        p = m * p * 2.03 + vec2(13.7, 7.3);
        a *= 0.5;
    }
    return v;
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise3(p);
        p = p * 2.02 + vec3(11.3, 5.7, 17.1);
        a *= 0.5;
    }
    return v;
}

// ============================================================================
// Tempered chocolate snap fracture. Original study and helper credits:
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-food-lib-04-tempered-chocolate-snap-fracture
// Hoskins hash, Quilez distance blends and normals, Narkowicz filmic curve.
float sq(float x){return x*x;}
float box(vec2 p,vec2 b,float r){
    vec2 q=abs(p)-b+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
vec2 cell(vec2 x){
    return x-vec2(.76*clamp(round(x.x/.76),-1.,1.),x.y<0.?-.38:.38);
}
// A recessed pod stamp. Five ribs converge at its two tips.
float stamp(vec2 p){
    vec2 q=rot2(.62)*p;
    float y=q.y/.171;
    float w=.091*(1.-y*y);
    float x=abs(q.x);
    float grooves=min(x,abs(x-.52*w));
    return smoothstep(-.005,.011,w-x)*(.003+.005*smoothstep(.001,.022,grooves));
}
float bar(vec3 p){
    float skirt=box(p.xz,vec2(1.137,.757)-.09*p.y,.038);

    vec2 q=cell(p.xz);
    float flank=box(q,vec2(.361-.41*clamp(p.y-.134,0.,.225)),.055);
    float crown=p.y-.346+.055*dot(q,q);
    float rim=box(q,vec2(.204),.043);
    crown+=.009*(1.-smoothstep(-.022,.014,rim));
    crown+=stamp(q);
    float pip=smax(.918*flank,.84*crown,.036);
    return smax(-p.y,smin(smax(skirt,p.y-.134,.017),pip,.025),.009);
}
// A shell lobe at each change of section and a stepped shear lip.
float splitX(vec2 yz){
    yz=clamp(yz,vec2(0,-.76),vec2(.35,.76));
    float h=yz.x,z=yz.y;
    float r=length(vec2(h-.38,z-.59));
    float w=vnoise2(yz*13.)-.5;
    return .13*z-.04+.083*sq((h-.23)*4.5)
         +.044*tanh((r-.28+.023*w)*16.)
         -.031*tanh((z+.41-.45*h)*24.)
         +.019*w+.009*(vnoise2(yz*39.)-.5)
         +.004*(vnoise2(yz*86.)-.5);
}
mat2 leftTurn,rightTurn;
vec2 centerL,centerR;
vec3 local(vec3 p,bool left){
    p.xz=left?leftTurn*(p.xz-centerL):rightTurn*(p.xz-centerR);
    return p;
}
float piece(vec3 q,float s){
    float d=bar(q);
    if(s*q.x<-.27)return d;
    return max(d,.58*s*(q.x-splitX(q.yz)));
}
float chip(vec3 p,vec2 c,float r,float a){
    vec2 q=rot2(a)*(p.xz-c);
    float edge=max(abs(q.y+.2*q.x)+.42*q.x-.48*r,abs(q.x)-r);
    edge=max(edge,.78*q.x-.7*q.y-.61*r);
    edge=max(edge,-.56*q.x+.89*q.y-.96*r);
    return max(.76*edge,max(-p.y,.79*(p.y-.49*r+.36*q.x+.25*q.y)));
}
float debris(vec3 p){
    float d=chip(p,vec2(-.023,.68),.054,.72);
    d=min(d,chip(p,vec2(.085,.618),.034,-.35));
    d=min(d,chip(p,vec2(-.123,.79),.026,2.4));
    d=min(d,chip(p,vec2(.09,.29),.048,-1.74));
    d=min(d,chip(p,vec2(.033,.23),.017,1.25));
    return min(d,chip(p,vec2(-.168,.844),.011,.2));
}
float scene(vec3 p){
    return min(debris(p),min(piece(local(p,true),1.),piece(local(p,false),-1.)));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00048;
    return safeNormalize(k.xyy*scene(p+k.xyy*e)+k.yyx*scene(p+k.yyx*e)
        +k.yxy*scene(p+k.yxy*e)+k.xxx*scene(p+k.xxx*e));
}
float visibility(vec3 p,vec3 l){
    float t=.008,s=1.;
    for(int i=0;i<100;i++){
        vec3 q=p+l*t;
        if(q.y>.38)break;
        float h=scene(q);
        s=min(s,3.8*h/t);
        if(s<.01)break;
        t+=max(.003,h*.29);
    }
    return smoothstep(.01,.9,s);
}
float evalFatBloom(vec3 lp, vec3 n, bool isFracture) {
    float open = clamp(uOpen, 0.0, 1.0);
    if (open < 0.001) return 0.0;

    // Anisotropic mold-cooling convection streaks across the bar
    vec2 flowCoord = vec2(lp.x * 2.6 + lp.z * 0.85, lp.z * 7.8 - lp.x * 1.4);
    float warp = fbm2(lp.xz * 3.2 + vec2(1.7, 4.1));
    float streaks = fbm2(flowCoord + vec2(warp * 2.1, -warp * 1.3));

    // Feathery crystalline rosette clusters
    float clusters = fbm3(lp * 7.5 + vec3(warp * 1.2));
    // Fine powdery crystal speckle
    float crystals = vnoise3(lp * 42.0);

    // Bloom preferentially nucleates along beveled ridges & molded grooves
    float bevelBias = smoothstep(0.40, 0.94, abs(n.x) + abs(n.z)) * 0.14;
    float ridgeBias = smoothstep(0.30, 0.355, lp.y) * 0.08;

    float field = streaks * 0.54 + clusters * 0.34 + crystals * 0.12 + bevelBias + ridgeBias;
    // Progressive patchy/streaky reveal as uOpen goes 0 -> 1 (~30-45% coverage at uOpen=1)
    float thresh = mix(0.95, 0.56, safePow(open, 0.85));
    float bloom = smoothstep(thresh, thresh + 0.22, field);

    // Subtle dendritic fine streaks etched inside bloom patches
    float fineStreak = smoothstep(0.36, 0.80, vnoise2(flowCoord * 3.8 + vec2(0.0, warp * 4.2)));
    bloom *= mix(0.45, 1.0, fineStreak);

    // On fracture face, bloom is lighter dusty rim frost rather than heavy mold streaks
    if (isFracture) {
        bloom *= 0.35;
    }

    return clamp(bloom * smoothstep(0.0, 0.12, open), 0.0, 0.85);
}
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float relief(vec2 q){
    vec2 v=q-vec2(.4,.74);
    float r=length(v);
    vec2 fan=vec2(atan(v.y,-v.x+.001)*32.,r*12.);
    return .0024*fbm2(70.*q)+.0011*vnoise2(fan)+.0016*vnoise2(177.*q)
        +.003*abs(vnoise2(vec2(r*33.,q.y*8.))-.5);
}
vec3 render(vec2 uv){
    float a=6.2831853*fract(uTime/3.)-2.513274;
    bool macro=uCamMode==1;
    float yaw=(macro?.63:.38)+.26*sin(a);
    float el=(macro?.44:.675)-.095*cos(a);
    vec3 v=vec3(sin(yaw)*cos(el),sin(el),cos(yaw)*cos(el));
    vec3 right=vec3(cos(yaw),0,-sin(yaw)),up=cross(v,right);
    vec3 aim=macro?vec3(centerL.x-.09,.175,.42):vec3(-.009,.091,.035);
    float width=macro?1.34:3.77+.29*uOpen;
    vec3 ro=aim+v*(macro?3.:6.);
    vec3 rd=normalize(aim+width*(uv.x*right+uv.y*up)-ro);
    float end=-ro.y/rd.y,t=(.36-ro.y)/rd.y;
    bool hit=false;
    for(int i=0;i<152;i++){
        if(t>=end)break;
        float d=scene(ro+t*rd);
        if(d<.00018){hit=true;break;}
        t+=d*.91;
    }
    vec3 p=ro+rd*(hit?t:end);
    vec3 n=hit?normalAt(p):vec3(0,1,0);
    vec3 key=normalize(vec3(.81,1.25,1.24)-.25*p);
    if(uLightMode==2)key=normalize(vec3(1,.24,.25));
    if(uLightMode==3)key=normalize(vec3(-.25,.52,-1));
    float sh=visibility(p+n*.002,key);
    float ao=1.;
    for(int j=1;j<=4;j++){
        float h=.011*float(j*j);
        ao*=.68+.32*clamp(scene(p+h*n)/h,0.,1.);
    }
    if(!hit){
        vec2 q=p.xz;
        float m=.44*fbm2(q*4.)+.36*fbm2(q*42.)+.2*vnoise2(q*190.);
        vec2 patchUV=q-vec2(0,.63);
        float dust=smoothstep(.77,.94,vnoise2(rot2(.42)*q*127.))*
           (1.-smoothstep(.09,.45,length(patchUV)+.14*(vnoise2(q*16.)-.5)));
        vec3 stone=mix(vec3(.086,.080,.074),vec3(.024,.008,.004),dust);
        vec2 pool=q-vec2(-.7,-.4);
        float light=.24+1.14*exp(-.32*dot(pool,pool));
        float contact=smoothstep(.0,.045,scene(p));
        return (.46+.54*contact)*stone*(.52+1.02*m)*(.22+.78*sh)*ao*light;
    }
    vec3 l=local(p,true),r=local(p,false);
    bool left=piece(l,1.)<piece(r,-1.);
    vec3 q=left?l:r;
    bool crumb=debris(p)<.0002;
    bool cut=crumb || abs(q.x-splitX(q.yz))<.00075;
    if(crumb)q=p;
    float bloom=evalFatBloom(q,n,cut);
    vec2 st=crumb?q.xz+q.y:(cut?q.yz:q.xz+q.y*vec2(-.57,.81));
    float grain=vnoise2(st*190.);
    float cloud=fbm2(st*8.);
    float rough=.25+.07*cloud+.32*bloom;
    vec3 cocoa=vec3(.052,.017,.009)*(.84+.29*cloud+.06*grain);
    if(cut){
        vec2 site=floor(st*24.);
        vec2 pore=fract(st*24.)-.25-.5*vec2(hash12(site+3.),hash12(site-2.));
        float hole=(1.-smoothstep(.04,.19,length(pore)))*smoothstep(.74,.94,hash12(site));
        if(crumb)st=p.xz+vec2(.22,-.6)+p.y*.74;
        float h=relief(st);
        vec2 g=(vec2(relief(st+vec2(.002,0)),relief(st+vec2(0,.002)))-h)/.002;
        vec3 grad=vec3(0,g);
        grad.xz=transpose(left?leftTurn:rightTurn)*grad.xz;
        n=normalize(n-(left?1.:-1.)*.58*grad+vec3(0,pore)*hole*3.);
        if(crumb) n=normalize(n+.19*vec3(grain-.5,cloud-.5,vnoise2(st*114.)-.5));
        cocoa=vec3(.094,.037,.019)*(.63+.53*grain+.25*cloud)*(1.-.81*hole);
        rough=.49;
        if(crumb)cocoa*=.67;
    }else{
        vec3 g=vec3(cloud-.5,grain-.5,fbm2(17.*st)-.5);
        n=normalize(n+.045*g+.016*(vec3(grain,vnoise2(st*130.),vnoise2(st*173.))-.5));
    }
    cocoa=mix(cocoa,vec3(.27,.221,.19),bloom);
    vec3 R=normalize(reflect(rd,n)+.21*p);
    float nv=clamp(dot(n,-rd),0.,1.);
    float fres=.036+.64*safePow(1.-nv,5.);
    float blur=rough*rough*.98;
    float strip=exp(-sq((R.y-.32+.14*R.x)/(.105+blur)))*smoothstep(.1,.7,-R.z);
    float side=exp(-sq((R.x-.79)/(.085+blur)))*smoothstep(.05,.42,R.y);
    float edge=exp(-sq((R.x+.88)/(.045+blur)))*smoothstep(-.16,.36,R.y);
    float glint=exp(-sq((R.y-.85+.42*R.x)/(.035+blur)))*smoothstep(.0,.45,-R.z);
    float spec=(glint*2.3+strip*(uLightMode==3?6.:3.1)+side*3.6+edge*5.2)*exp(-6.*rough*rough);
    float direct=max(dot(n,key),0.)*sh;
    float rim=max(dot(n,normalize(vec3(-.6,.72,-1))),0.);
    float fillet=1.-smoothstep(.001,.008,abs(q.x-splitX(q.yz)));
    if(!crumb)cocoa*=1.+fillet*.29;
    vec3 c=cocoa*(.28+.19*n.y+1.21*direct+.49*rim);
    c+=vec3(1.,.92,.82)*fres*(.065+spec)*smoothstep(-.47,.13,R.y);
    return c*mix(ao*ao,ao,cut?.82:.14);
}
void main(){
    leftTurn=rot2(.33);rightTurn=rot2(-.18);
    centerL=vec2(-.26-.09*uOpen,.04);centerR=vec2(.28+.1*uOpen,-.06);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/min(uResolution.x,1.33333*uResolution.y);
    vec2 offset=vec2(.24,-.19)/uResolution.x;
    vec3 c=.25*(render(uv+offset)+render(uv-offset)+render(uv+vec2(-offset.y,offset.x))+render(uv-vec2(-offset.y,offset.x)));
    c=pow(acesFilm(c),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}
