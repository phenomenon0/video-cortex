#version 300 es
// Expanded polystyrene | steam moulding and inter-bead fracture
// Hoskins hashes, Quilez distance functions, smooth blends and normal, Narkowicz filmic curve.
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-07-polystyrene-expanded-bead-foam
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Constants & Hash / Noise Utilities
// -----------------------------------------------------------------------------
const float PI = 3.14159265359;
const float BEAD_SCALE = 23.;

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

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise3D(vec3 p) {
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

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 3; i++) {
        v += a * valueNoise3D(p);
        p = p * 2.03 + vec3(17.1, 31.7, 11.3);
        a *= 0.5;
    }
    return v;
}

// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Booleans
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    return sdBox(p, b - r) - r;
}

mat2 rot2(float a) {
    float c = cos(a);
    float s = sin(a);
    return mat2(c, -s, s, c);
}

// -----------------------------------------------------------------------------
// Molded Packaging Block & Intergranular Fracture Geometry
// -----------------------------------------------------------------------------
float fracturePlaneX(vec2 yz) {
    // Organic jagged macro-curve running through the right-center of the block
    return 0.19
         + 0.064 * sin(yz.y * 2.6 + 0.4)
         + 0.035 * cos(yz.x * 4.5 - yz.y * 1.9)
         + 0.022 * sin(yz.y * 6.4 - 0.8);
}

// Molded EPS packaging block outer shell (bottom flush at y = 0.0)
float sdMoldedBlock(vec3 q) {
    // Slight molding draft angle (tapers inward near top)
    vec3 qt = q;
    float draft = 1.0 + 0.042 * clamp(q.y / 0.72, 0.0, 1.0);
    qt.xz *= draft;

    // Main block: 2.36 x 0.72 x 1.44, resting at y = 0.0
    float base = sdRoundBox(qt - vec3(0.0, 0.36, 0.0), vec3(1.18, 0.36, 0.72), 0.042);

    // Molded protective cradle recess on the top-left
    vec3 qr = q - vec3(-0.52, 0.67, 0.0);
    qr.xz *= 1.0 - 0.14 * clamp((qr.y + 0.15) / 0.25, 0.0, 1.0);
    float recess = sdRoundBox(qr, vec3(0.418, 0.14, 0.42), 0.066);
    base = smax(base, -recess, 0.022);

    // Secondary shallow channel on the right top face
    vec3 qc = q - vec3(0.748, 0.69, 0.0);
    float chan = sdRoundBox(qc, vec3(0.24, 0.08, 0.34), 0.025);
    base = smax(base, -chan, 0.018);

    // Molded exterior vertical grip-slots on front & back sides
    vec3 qs = q;
    qs.z = abs(qs.z) - 0.72;
    float slotL = sdRoundBox(qs - vec3(-0.58, 0.36, 0.0), vec3(0.11, 0.24, 0.083), 0.022);
    float slotR = sdRoundBox(qs - vec3(0.75, 0.36, 0.0), vec3(0.10, 0.24, 0.083), 0.022);
    base = smax(base, -min(slotL, slotR), 0.014);

    return base;
}

float D_GGX(float NdotH, float rough) {
    float a = rough * rough;
    float a2 = a * a;
    float d = (NdotH * NdotH) * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d + 1e-6);
}

float G_Smith(float NdotV, float NdotL, float rough) {
    float r = rough + 1.0;
    float k = (r * r) / 8.0;
    float gv = NdotV / (NdotV * (1.0 - k) + k);
    float gl = NdotL / (NdotL * (1.0 - k) + k);
    return gv * gl;
}

vec3 F_Schlick(float cosTheta, vec3 F0) {
    return F0 + (1.0 - F0) * pow(clamp(1.0 - cosTheta, 0.0, 1.0), 5.0);
}

// -----------------------------------------------------------------------------
// ACES Filmic Tone Mapping
// -----------------------------------------------------------------------------
vec3 acesFilm(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

// -----------------------------------------------------------------------------

vec3 shift;
mat2 inverseYaw;
vec3 localB(vec3 p){
    vec3 q=p-shift;
    q.xz=inverseYaw*(q.xz-vec2(.7,0))+vec2(.7,0);
    return q;
}
// Both break surfaces use the same signed interface. Neighbouring
// bead envelopes push the split into the weaker interstitial material.
vec3 lattice(vec3 p){
    p.xz=rot2(.61)*p.xz;
    p.xy=rot2(.43)*p.xy;
    return p;
}
vec3 unrotate(vec3 p){
    p.xy=rot2(-.43)*p.xy;
    p.xz=rot2(-.61)*p.xz;
    return p;
}
float split(vec3 p,float plane){
    vec3 g=lattice(p)*BEAD_SCALE;
    float a=min(.4,plane*BEAD_SCALE),b=min(.4,-plane*BEAD_SCALE);
    for(int i=0;i<27;i++){
        vec3 id=floor(g)+vec3(i%3,(i/3)%3,i/9)-1.;
        vec3 c=id+.14+.72*hash33(id);
        float d=length(g-c)-.71;
        if(d>.50)continue;
        vec3 site=unrotate(c)/BEAD_SCALE;
        if(site.x<fracturePlaneX(site.yz)) a=smin(a,d,.1);
        else b=smin(b,d,.1);
    }
    return (a-b)*.5/BEAD_SCALE;
}
float piece(vec3 p,float side){
    float plane=p.x-fracturePlaneX(p.yz);
    float d=sdMoldedBlock(p);
    float bound=side*plane*.88-.043;
    if(max(d,bound)>.035)return max(d,bound);
    if(side*plane<-.085)return d;
    return smax(d,side*split(p,plane),.003);
}
float pellet(vec3 p,vec2 x,float r){
    vec3 q=p-vec3(x.x,r*.88,x.y);
    return (length(q*vec3(.94,1./.88,1.04))-r)*.88;
}
float crumbs(vec3 p){
    float d=pellet(p,vec2(.237,.811),.026);
    d=min(d,pellet(p,vec2(.295,.838),.021));
    d=min(d,pellet(p,vec2(.195,.915),.014));
    d=min(d,pellet(p,vec2(.066,1.051),.023));
    d=min(d,pellet(p,vec2(.566,.898),.028));
    d=min(d,pellet(p,vec2(-.423,.854),.019));
    d=min(d,pellet(p,vec2(.436,.421),.026));
    d=min(d,pellet(p,vec2(.417,.484),.017));
    return d;
}
float scene(vec3 p){
    return min(min(piece(p,1.),piece(localB(p),-1.)),crumbs(p));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(.001,-.001);
    vec3 n=k.xyy*scene(p+k.xyy)+k.yyx*scene(p+k.yyx)
          +k.yxy*scene(p+k.yxy)+k.xxx*scene(p+k.xxx);
    return n*inversesqrt(max(1.e-20,dot(n,n)));
}
// The source footprint covers many beads at long range. Use the
// continuous mean split there and resolve the sockets close to contact.
float broadPiece(vec3 q,float side){
    return max(sdMoldedBlock(q),.92*side*(q.x-fracturePlaneX(q.yz)));
}
float broad(vec3 p){
    return min(min(broadPiece(p,1.),broadPiece(localB(p),-1.)),crumbs(p));
}
float visibility(vec3 p,vec3 l,float k){
    float t=.005,s=1.;
    for(int i=0;i<40;i++){
        vec3 q=p+l*t;
        float d=broad(q);
        if(t<.19)d=mix(scene(q),d,smoothstep(.065,.19,t));
        s=min(s,k*d/t);
        if(s<.001||p.y+t*l.y>.72+t/k)break;
        t=t*1.145+.003;
    }
    return smoothstep(0.,1.,s);
}
float access(vec3 p,vec3 n){
    float a=0.,h=.011;
    for(int i=0;i<6;i++){
        vec3 q=p+h*n;
        a+=clamp(1.-min(q.y,h>.15?broad(q):scene(q))/h,0.,1.);
        h*=2.25;
    }
    return exp(-.31*a);
}
// Closest two radial gradients set the direction of the compressed seam.
float skin(vec3 q,inout vec3 n,bool right,float broken,float px,out float seed){
    vec3 g=lattice(q)*BEAD_SCALE;
    float a=10.,b=10.,c=10.;
    vec3 v=vec3(0),w=v,owner=v;
    for(int i=0;i<27;i++){
        vec3 id=floor(g)+vec3(i%3,(i/3)%3,i/9)-1.;
        vec3 u=g-id-.14-.72*hash33(id);
        float d=dot(u,u);
        if(d<a){c=b;b=a;a=d;w=v;v=u;owner=id;}
        else if(d<b){c=b;b=d;w=u;}
        else c=min(c,d);
    }
    seed=hash13(owner+5.7);
    a=sqrt(a);b=sqrt(b);c=sqrt(c);
    float gap=b-a;
    float weld=valueNoise3D(q*52.);
    float width=.055+.083*weld+px*11.;
    float seam=exp(-gap*gap/(width*width));
    float hole=exp(-66.*(c-a)*(c-a));
    seam*=.28+1.03*weld;
    vec3 slope=.36*seam*(w/max(.01,b)-v/max(.01,a))+.21*v;
    vec3 grain=vec3(valueNoise3D(q*148.),valueNoise3D(q*148.+23.),valueNoise3D(q*148.-11.))-.5;
    slope=unrotate(slope)*(1.-.74*broken);
    vec3 pores=vec3(valueNoise3D(q*344.),valueNoise3D(q*344.+8.),valueNoise3D(q*344.-6.))-.5;
    slope+=pores*.34/(1.+px*250.);
    slope+=grain*(.31+.19*broken);
    if(right)slope.xz=transpose(inverseYaw)*slope.xz;
    n=normalize(n+slope-n*dot(n,slope));
    return 1.-(.128*seam+.44*hole)*(1.-.5*broken);
}

vec3 shade(vec3 ro,vec3 rd,float focal){
    float floorT=-ro.y/rd.y;
    float t=(.735-ro.y)/rd.y;
    bool hit=false;
    for(int i=0;i<155;i++){
        if(t>=floorT)break;
        float d=scene(ro+t*rd);
        if(d<.00024){hit=true;break;}
        t+=.78*d;
    }
    vec3 p=ro+rd*(hit?t:floorT);
    vec3 N=hit?normalAt(p):vec3(0,1,0);
    vec3 l=normalize(vec3(.86,.84,-.52));
    if(uLightMode==2)l=normalize(vec3(-1,.24,.24));
    if(uLightMode==3)l=normalize(vec3(.3,.46,-1));
    float sh=visibility(p+.002*N,l,3.3);
    float ao=access(p,N);
    if(!hit){
        float grain=valueNoise3D(p*138.);
        float pool=exp(-.37*dot(p.xz+.6,p.xz+.6));
        return vec3(.049,.066,.078)*(.4+.8*pool)*(.42+.68*sh)*ao*(.88+.24*grain);
    }
    bool right=piece(localB(p),-1.)<piece(p,1.);
    vec3 q=right?localB(p):p;
    bool loose=crumbs(p)<.0003;
    if(loose){q=p;right=false;}
    float broken=loose?1.:smoothstep(.001,.009,-sdMoldedBlock(q));
    vec3 n=N;
    float seed;
    float albedo=skin(q,n,right,broken,t/(focal*uResolution.y),seed);
    if(loose)albedo=1.;
    vec3 V=-rd,H=normalize(V+l);
    float nl=max(0.,dot(n,l)),nv=max(.001,dot(n,V));
    // Circular steam vent witness marks in the cavity floors.
    vec2 vent=q.xz-vec2(right?.748:-.52,0.);
    vent.y=(abs(vent.y)-(right?.19:.24))*sign(vent.y+1.e-8);
    if(!right)vent.x=(abs(vent.x)-.22)*sign(vent.x+1.e-8);
    float radius=length(vent);
    if(abs(q.y-(right?.61:.53))<.002 && radius<.061 && !loose){
        float ring=(radius-.049)*215.;
        vec2 axis=vent/max(.001,radius);
        if(right)axis=transpose(inverseYaw)*axis;
        n=normalize(n-.78*vec3(axis.x,0,axis.y)*ring*exp(-ring*ring));
        albedo*=1.-.32*exp(-ring*ring);
        vec2 slit=abs(vent);
        slit.y=abs(slit.y-.015);
        float line=length(vec2(max(0.,slit.x-.026),slit.y));
        albedo*=.72+.28*smoothstep(.002,.006,line);
    }
    float rough=.34+.14*seed+.09*broken;
    vec3 spec=D_GGX(max(dot(n,H),0.),rough)*G_Smith(nv,nl,rough)
             *F_Schlick(dot(V,H),vec3(.043))/(4.*nv);
    float wrap=max(0.,(dot(n,l)+.34)/1.34);
    float thin=clamp(.5+scene(p+l*.054)/.108,0.,1.);
    vec3 ambient=vec3(.253,.292,.345)*(.9+.27*n.y-.16*n.x);
    vec3 key=vec3(.94,.86,.76);
    vec3 col=ambient*ao+key*(mix(nl,wrap,.45)*sh+.125*thin*ao+spec*sh);
    return col*albedo*(.9+.16*seed);
}
void main(){
    float o=clamp(uOpen,0.,1.);
    shift=vec3(.43+.33*o,0.,.015+.05*o);
    inverseYaw=rot2(-.145-.12*o);
    float phase=6.2831853*fract(uTime/3.);
    bool macro=uCamMode==1;
    float az=.24-.27*cos(phase);
    float el=.55+.098*sin(phase);
    vec3 ta=macro?vec3(.34+.09*o,.56,.295):vec3(.22+.16*o,.3,.04);
    vec3 dir=vec3(sin(az)*cos(el),sin(el),cos(az)*cos(el));
    vec3 ro=ta+dir*(macro?2.55:5.8);
    vec3 x=normalize(cross(vec3(0,1,0),dir)),y=cross(dir,x);
    float focal=macro?2.82:2.15-.21*o;
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec3 col=vec3(0);
    for(int i=0;i<4;i++){
        vec2 sub=vec2(i%2,i/2)-.5;
        vec2 st=uv+rot2(.46)*sub*(.52/uResolution.y);
        col+=.25*shade(ro,normalize(x*st.x+y*st.y-dir*focal),focal);
    }
    col=acesFilm(col);
    if(uLightMode==1)col=vec3(dot(col,vec3(.213,.715,.072)));
    fragColor=vec4(pow(col,vec3(1./2.2)),1);
}
