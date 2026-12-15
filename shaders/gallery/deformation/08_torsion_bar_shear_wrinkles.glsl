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
// Constants & Rig Parameters
// ============================================================================
const float PI        = 3.14159265359;
const float TAU       = 6.28318530718;

// Torsion bar shear wrinkles | deformation/lib/08
// See credit.md and THIRD_PARTY_NOTICES.md. Inigo Quilez distance
// formulations and tetrahedral normals, Krzysztof Narkowicz filmic curve.
// Schlick interface reflectance. Original study hash and value noise.
const float H=.87, R=.37, L=1.21;
float twist,loadAmt,pixel;
mat2 rot2(float a) {
    float c = cos(a), s = sin(a);
    return mat2(c, -s, s, c);
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise2(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float smin(float a, float b, float k) {
    float h = clamp(0.5 + 0.5 * (b - a) / k, 0.0, 1.0);
    return mix(b, a, h) - k * h * (1.0 - h);
}

float sdBox(vec3 p, vec3 b) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0);
}

float sdRoundBox(vec3 p, vec3 b, float r) {
    vec3 q = abs(p) - b;
    return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}


float angle(vec2 v){return atan(v.y,v.x+1e-8);}
float disk(float x,float r,float a,float b,float rad,float bevel){
    vec2 d=vec2(max(a-x,x-b),r-rad)+bevel;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-bevel;
}
vec2 joinPart(vec2 a,float d,float id){return d<a.x?vec2(d,id):a;}
vec2 repeatPolar(float a,float r,float n){
    float b=mod(a+PI/n,TAU/n)-PI/n;
    return r*vec2(cos(b),sin(b));
}
float socket(vec2 v,float h,float size){
    vec2 q=abs(v);
    float hex=max(q.x,dot(q,vec2(.5,.8660254)));
    return max(disk(h,length(q),-.015,.042,size,.006),min(h-.019,.48*size-hex));
}
// The material's angular coordinate increases toward the camera at the crown.
// Negative rotation makes the tensile diagonal slope up to the right.
float advance(float x){
    float u=clamp(.5+.5*x/L,0.,1.);
    return twist*mix(u,u*u*(3.-2.*u),.46);
}
float shell(vec3 p,float r){
    float x=p.x, a=angle(p.yz)+advance(x);
    float window=1.-smoothstep(.06,1.13,abs(x));
    float phase=5.*(a+x/R)+.36*sin(2.*a-3.*x)+.22*sin(6.*x+a);
    float amp=loadAmt*window*(.87+.13*cos(3.*a+2.*x));
    float w=cos(phase);
    float radius=R+amp*(w-.19*(2.*w*w-1.)-.18);
    return max((abs(r-radius+.004)-.004)*.445,abs(x)-1.305);
}
vec2 scene(vec3 p){
    float x=abs(p.x), z=abs(p.z);
    vec3 q=p-vec3(0,H,0);
    float r=length(q.yz);
    float tubeBound=max(r-.45,x-1.305);
    vec2 d=vec2(tubeBound>.14?tubeBound:shell(q,r),1.);
    // One continuous bed. Both bearing feet seat on the uncut end pads.
    float bed=sdRoundBox(vec3(p.x,p.y-.085,p.z),vec3(2.23,.067,.68),.018);
    float slot=max(x-1.56,max(abs(abs(p.z-.212)-.198)-.041,.11-p.y));
    bed=max(bed,-slot);
    bed=max(bed,min(.011-abs(p.y-.065),z-.683));
    d=joinPart(d,bed,2.);
    float bound=1.21-x;
    if(bound>d.x)return d;
    float a=angle(q.yz)+(p.x>0.?twist:0.);
    // Slit collet with a true cylindrical seat. Slots stop short of the shoulder.
    float collet=max(disk(x,r,L,1.436,.445,.012),R-r);
    collet=max(collet,(r-.403-.44*(x-L))*.91);
    vec2 sec=repeatPolar(a,r,8.);
    collet=max(collet,min(.009-abs(sec.y),1.355-x));
    d=joinPart(d,collet,3.);
    float drum=disk(x,r,1.405,1.715,.55,.015);
    sec=repeatPolar(a,r,12.);
    float scallop=disk(x,length(sec-vec2(.559,0)),1.436,1.607,.046,.012);
    drum=max(drum,-scallop);
    drum=max(drum,min(.009-abs(x-1.624),r-.532));
    d=joinPart(d,drum,4.);
    d=joinPart(d,disk(x,r,1.645,1.745,.556,.008),5.);
    d=joinPart(d,disk(x,r,1.735,2.247,.252,.009),3.);
    // Stationary pillow block, bronze plain bearing and shaft end cap.
    float foot=sdRoundBox(vec3(x-1.98,p.y-.225,p.z),vec3(.186,.041,.606),.014);
    float upright=sdRoundBox(vec3(x-1.98,p.y-.55,p.z),vec3(.156,.30,.383),.03);
    float casting=min(upright,disk(x,r,1.794,2.166,.413,.03));
    casting=smin(casting,foot,.035);
    casting=max(casting,.324-r);
    d=joinPart(d,casting,6.);
    d=joinPart(d,max(disk(x,r,1.772,2.183,.324,.007),(p.x>0.?.253:.252)-r),7.);
    d=joinPart(d,max(disk(x,r,2.22,2.26,.19,.008),.092-r),4.);
    vec2 endBolt=repeatPolar(a,r,6.)-vec2(.15,0.);
    d=joinPart(d,socket(endBolt,x-2.26,.029),3.);
    vec2 bolt=vec2(x-1.98,z-.526);
    d=joinPart(d,disk(p.y,length(bolt),.28,.296,.078,.004),4.);
    d=joinPart(d,socket(bolt,p.y-.296,.056),3.);
    return d;
}
float mapScene(vec3 p){return scene(p).x;}
vec3 calcNormal(vec3 p) {
    const float e = 0.00075;
    const vec2 k = vec2(1.0, -1.0);
    return normalize(
        k.xyy * mapScene(p + k.xyy * e) +
        k.yyx * mapScene(p + k.yyx * e) +
        k.yxy * mapScene(p + k.yxy * e) +
        k.xxx * mapScene(p + k.xxx * e)
    );
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
float shade(vec3 p,vec3 l){
    float t=.025,sh=1.;
    for(int i=0;i<42;i++){
        float h=mapScene(p+l*t);
        sh=min(sh,4.2*h/t);
        if(h<.0004||t>3.8)break;
        t+=max(.015,h);
    }
    return smoothstep(.0,1.,sh);
}
float strip(vec3 r,float elev,float span,float width,float blur){
    vec2 c=vec2(sin(elev),cos(elev));
    return (1.-smoothstep(width,width+blur,abs(dot(r.yz,vec2(c.y,-c.x)))))
        *(1.-smoothstep(span,span+blur,abs(r.x)))*smoothstep(0.,.25,dot(r.yz,c));
}
vec3 studio(vec3 r,float b){
    vec3 c=mix(vec3(.107,.105,.108),vec3(.17,.2,.25),smoothstep(-.25,.9,r.y));
    c*=.3+.7*smoothstep(.05,.31,abs(r.y-.14));
    float front=uLightMode==3?.18:uLightMode==2?.38:1.;
    c+=front*vec3(2.3,2.19,2.04)*strip(r,1.05,.71,.082,b)*(1.-.51*abs(r.x));
    c+=front*vec3(.28,.35,.48)*strip(r,-.19,.86,.035,b*.6);
    c+=vec3(.91,1.11,1.45)*strip(r,2.72,.83,.115,b)*(uLightMode==3?3.:1.);
    c+=vec3(1.2,1.1,1.)*smoothstep(.82-b,1.,abs(r.x))*(uLightMode==2?2.:.72);
    return c;
}
float ink(float d,float w,float aa){return 1.-smoothstep(w-aa,w+aa,abs(d));}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.34,.44,1.):vec3(.65,.67,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 ro=vec3(0,macro?H:.64,0)+eye*6.+right*uv.x+up*uv.y;
    vec3 rd=-eye;
    float floorT=ro.y/eye.y,t=max(0.,(ro.y-1.44)/eye.y);
    vec2 hit=vec2(10.,0.);
    for(int i=0;i<284;i++){
        if(t>=floorT)break;
        hit=scene(ro+t*rd);
        if(hit.x<.00032)break;
        t+=hit.x*.91;
    }
    bool obj=t<floorT&&hit.x<.00032;
    vec3 p=ro+rd*(obj?t:floorT);
    vec3 n=obj?calcNormal(p):vec3(0,1,0);
    vec3 l=normalize(uLightMode==2?vec3(-1,.24,.22):uLightMode==3?vec3(.17,.54,-1):vec3(-.47,1,.43));
    float sh=shade(p+.009*n,l);
    float ao=1.;
    for(int i=1;i<=4;i++){
        float h=.027*float(i*i);
        ao-=.24*clamp(1.-min(mapScene(p+n*h),p.y+n.y*h)/h,0.,1.);
    }
    if(!obj){
        float m=noise2(p.xz*4.)*.25+noise2(p.xz*29.)*.3+noise2(p.xz*166.)*.45;
        vec2 v=p.xz+vec2(1.4,1.);
        return vec3(.052,.066,.088)*(.72+.52*m)*(.21+.79*sh)*ao*(.16+1.18*exp(-.087*dot(v,v)));
    }
    float id=hit.y,x=abs(p.x);
    vec2 q=p.yz-vec2(H,0);
    float r=length(q), a=angle(q)+(id==1.?advance(p.x):p.x>0.&&id!=7.?twist:0.);
    vec2 uvM=vec2(p.x,a*R);
    if(id==2.||id==6.||p.y<.35&&x>1.77)uvM=p.xz+vec2(.34,.87)*p.y;
    float grain=noise2(uvM*215.)-.5;
    float patina=.65*noise2(uvM*7.)+.35*noise2(uvM*31.);
    if(id==6.||id==2.||p.y<.35&&x>1.77)a=angle(q);
    float face=id==1.?0.:smoothstep(.6,.98,abs(n.x));
    float cut=mix(p.x,r,face);
    float tool=noise2(vec2(cut*166.,a*3.))-.5;
    tool+=.7*(noise2(vec2(cut*431.,a*4.))-.5)*(1.-smoothstep(.5,2.,pixel*431.));
    vec3 tint=vec3(.52,.58,.65);
    float blur=.17,paint=0.;
    if(id==1.){
        tint=mix(vec3(.81,.36,.11),vec3(.96,.658,.32),patina);
        blur=.32;
        // Rolling and handling marks are carried along with the test coupon.
        float scuff=noise2(uvM*vec2(8.,148.));
        float fleck=smoothstep(.66,.91,scuff+.12*grain);
        tint*=1.-.18*fleck;
        blur+=.11*fleck;
        tool*=.69;
        // Scribed gauge lengths and interrupted axial ink trace.
        float line=ink(sin(a-1.61)*R,.003,.75*pixel);
        float dash=smoothstep(-.32,-.16,cos(42.*p.x));
        float rings=ink(x-.97,.004,pixel);
        tint*=1.-.85*max(line*dash,rings);
    }
    if(id==4.)tint=vec3(.14,.186,.245);
    if(id==7.)tint=vec3(.65,.34,.12);
    if(id==2.||id==6.){
        tint=id==6.?vec3(.038,.108,.169):vec3(.079,.105,.139);
        paint=id==6.?.89:.57;
        blur=.38;
        tool=grain*.6;
        if(id==2.&&p.y>.16&&x<1.56)tint=mix(tint,vec3(.3,.34,.39),smoothstep(.22,.23,abs(p.z-.212)+.087)*(1.-smoothstep(.34,.35,abs(p.z-.212)+.087)));
    }
    if(id==5.){
        float div=a*72./TAU;
        float len=mod(floor(div+.5)+72.,6.)<1.?.069:.036;
        float tick=(1.-smoothstep(.23,.64,abs(n.x)))*ink((fract(div+.5)-.5)*.0485,.004,pixel)*smoothstep(1.74-len,1.746-len,x);
        tint*=1.-.96*tick;
    }
    vec3 ns=normalize(n+vec3(1.-face,face*q/max(r,.01))*(.034*tool)+vec3(grain,patina-.5,grain)*.021);
    vec3 refl=reflect(rd,ns);
    vec3 env=studio(normalize(refl+.19*(p-vec3(0,H,0))),blur+.12*tool);
    float clear=1.;
    for(int i=1;i<=4;i++){
        float h=.05*float(i*i);
        clear=min(clear,smoothstep(.0,.42,mapScene(p+n*.006+refl*h)/h));
    }
    float fr=pow(clamp(1.-dot(ns,eye),0.,1.),5.);
    vec3 spec=mix(mix(tint,vec3(.044),paint),vec3(.96),fr)*env*(.21+.79*clear);
    float key=max(0.,dot(l,ns));
    vec3 c=spec*(.56+.44*sh)+tint*(.075+paint)*(.23+.87*key*sh);
    return c*ao*ao*(.89+.25*patina+.28*tool+.13*grain);
}
void main(){
    float drive=.5-.5*cos(TAU*fract(uTime/3.));
    twist=drive*mix(.81,1.14,clamp(uOpen,0.,1.));
    loadAmt=.055*smoothstep(.105,.87,twist)+.009*smoothstep(.87,1.14,twist);
    pixel=max(5.04/uResolution.x,3.06/uResolution.y)*(uCamMode==1?.407:1.);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 offset=vec2(.24,-.21);
    vec3 c=.5*(render((uv+offset)*pixel)+render((uv-offset)*pixel));
    c=pow(.0016+.938*acesToneMap(c*.91),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
