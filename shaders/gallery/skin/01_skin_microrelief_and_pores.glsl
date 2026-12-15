#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-skin-lib-01-skin-microrelief-and-pores
// Study 01: Skin Microrelief, Langer-Line Furrows, Sunken Follicle Pores & Vellus Hairs
// Curved anatomical skin swatch on a studio bench with triangulated Langer-line furrow
// network, sunken hair-follicle pores with 3D vellus hairs, dual-lobe sebum specular sheen,
// and two-layer hemoglobin/melanin subsurface scattering.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

const float PI = 3.14159265;
const float FAR = 60.0;

float sq(float x) { return x * x; }
float sat(float x) { return clamp(x, 0.0, 1.0); }
vec3 sat(vec3 x) { return clamp(x, 0.0, 1.0); }
mat2 rot2(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

// Hash without sine (safe, fast, register-only)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float hash13(vec3 p) {
    uvec3 k = uvec3(ivec3(floor(p)));
    uint v = (k.x * 2246822519u) ^ (k.y * 3266489917u) ^ (k.z * 668265263u);
    v = (v ^ (v >> 13u)) * 2246822519u;
    return float(v >> 8u) / 16777216.0;
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm2(vec2 p) {
    float s = 0.0;
    float a = 0.5;
    mat2 m = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        s += a * vnoise(p);
        p = m * p * 2.03 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return s;
}

// David Hoskins hash and Krzysztof Narkowicz filmic fit as in the original.
// Coordinates in nominal mm. Camera and surface are stationary under a moving softbox.
float px,openState;
vec3 L;
float bell(float d){return exp(-d*d);}
float crown(vec2 q){
    return 3.08+1.02*exp(-.013*sq(q.x+.9)-.029*sq(q.y-.6))
        +.10*vnoise(.43*q)+.044*vnoise(1.22*q);
}
float outline(vec2 q){
    vec2 b=abs(q)-vec2(7.34,4.94);
    return length(max(b,0.))+min(max(b.x,b.y),0.)-.66;
}
vec3 follicle(vec2 p);
float body(vec3 p){
    float wall=outline(p.xz)+.026*p.y+.045*(vnoise(p.xz*1.5+p.y*.3)-.5);
    float top=p.y-crown(p.xz);
    if(abs(top)<.34 && wall<-.16)
        top-=follicle(p.xz).x*smoothstep(.16,.41,-wall)*(1.-smoothstep(.18,.34,abs(top)));
    vec2 a=vec2(wall,top)+.16;
    return max(-p.y,length(max(a,0.))+min(max(a.x,a.y),0.)-.16);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.006,-.006);
    return normalize(e.xyy*body(p+e.xyy)+e.yyx*body(p+e.yyx)
                    +e.yxy*body(p+e.yxy)+e.xxx*body(p+e.xxx));
}
float visibility(vec3 p){
    float t=.06,s=1.;
    for(int i=0;i<32;i++){
        float d=body(p+t*L);
        s=min(s,4.*d/t);
        t+=max(.03,d*.83);
        if(s<.01||t>19.)break;
    }
    return sat(s);
}
// F1 and F2 separation describes the septa between adipose lobules.
float seam(vec2 p){
    vec2 a=floor(p),f=p-a;
    float d=9.,e=9.;
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=vec2(i,j),q=k+.12+.76*hash22(a+k)-f;
        float b=dot(q,q);
        e=min(e,max(d,b));d=min(d,b);
    }
    return sqrt(e)-sqrt(d);
}
vec2 flow(vec2 p){
    return rot2(.37)*p+.37*vec2(vnoise(.55*p),vnoise(.63*p+21.))
          +.058*vec2(vnoise(3.*p+5.),vnoise(3.4*p));
}
float crease(vec2 q,float width){
    float x=vnoise(q)-.5;
    return bell(x/width);
}
// Intersecting tension fields. Fine folds terminate where skin is stretched.
vec2 folds(vec2 p){
    vec2 q=flow(p);
    float a=crease(q*vec2(.77,2.68),.068);
    float b=crease(rot2(1.13)*q*vec2(1.21,2.85)+7.,.054);
    float c=crease(rot2(-.75)*q*vec2(2.45,5.1),.075);
    float g=a*(.28+.72*vnoise(p*1.5))+b*.51+c*.29;
    return vec2(.028*vnoise(q*3.8)+.009*vnoise(p*11.)-.021*g-.006*crease(rot2(.49)*q*vec2(5.,10.),.11),g);
}
const float spacing=1.36;
vec2 root(vec2 id){return (id+.15+.70*hash22(id+37.))*spacing;}
vec3 follicle(vec2 p){
    vec2 id=floor(p/spacing);
    vec3 outp=vec3(0);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 k=id+vec2(i,j);
        float r=hash12(k+8.);
        vec2 q=rot2(.51)*(p-root(k));
        float d=length(q*vec2(.83,1.12));
        float w=(.048+.068*r)*(.95+.34*openState);
        float u=d/w;
        float pit=bell(1.25*u);
        float mound=bell(d/.28);
        float h=-w*.76*pit+.014*bell((u-1.32)/.59)+(.017+.085*openState)*mound;
        outp+=vec3(h,pit,mound)*smoothstep(.0,.17,r)*(1.-smoothstep(.45,.68,d));
    }
    return outp;
}
// Ray against a tapered curved fibre. Alpha coverage integrates subpixel shafts.
vec2 fibre(vec3 p,vec3 dir,vec3 a,vec3 b,vec2 radii,float blur){
    vec3 d=b-a,q=p-a;
    vec3 axis=d-dir*dot(d,dir);
    float t=sat(dot(axis,q)/max(dot(axis,axis),1.e-7));
    vec3 delta=d*t-q;
    float depth=dot(dir,delta);
    float dist=length(delta-dir*depth);
    float radius=mix(radii.x,radii.y,t);
    float w=max(.0005,blur);
    return vec2(sat(.5+(radius-dist)/w)*min(1.,radius*2./w)*smoothstep(-.006,.01,depth),t);
}
vec3 fuzz(vec3 col,vec3 p,vec3 v){
    vec2 id=floor(p.xz/spacing);
    float alpha=0.,glint=0.,shadow=0.;
    for(int i=-2;i<=2;i++)for(int j=-2;j<=2;j++){
        vec2 k=id+vec2(i,j),r=hash22(k+93.);
        vec2 x=root(k);
        if(hash12(k+8.)<.45||outline(x)>-1.1||distance(x,p.xz)>2.65)continue;
        float width=(.048+.068*hash12(k+8.))*(.95+.34*openState);
        vec3 a=vec3(x.x,crown(x)+.017+.085*openState-.76*width-.01,x.y);
        float angle=.32+1.24*(hash12(k+53.)-.5)+.54*(vnoise(.31*x)-.5);
        vec2 f=vec2(cos(angle),-sin(angle));
        vec3 d=normalize(vec3(f.x,.39+.31*r.y+.56*openState,f.y))*(.56+.79*r.x);
        vec3 start=a;
        for(int m=1;m<=12;m++){
            float t=float(m)/12.;
            vec3 end=a+d*t+vec3(f.y*.12,.39,-f.x*.12)*t*(1.-t);
            vec2 rad=(.008+.005*r.y)*(1.-.94*vec2(t-1./12.,t));
            vec2 h=fibre(p,v,start,end,rad,px);
            float u=t+(h.y-1.)/12.;
            vec3 tangent=normalize(d+vec3(f.y*.12,.39,-f.x*.12)*(1.-2.*u));
            float g=1.-abs(dot(tangent,normalize(L+v)));
            if(h.x>alpha){alpha=h.x;glint=(.12+.32*r.y+.92*g*g*g*g)*smoothstep(-.08,.29,u);}
            shadow=max(shadow,fibre(p,L,start,end,rad,px+.23*d.y*(t-.042)).x);
            start=end;
        }
    }
    return mix(col*(1.-.36*shadow),vec3(.054,.024,.012)+vec3(.69,.54,.37)*glint*(uLightMode==3?2.:.60),alpha*.84);
}
vec3 section(vec2 uv,float depth,out vec2 grad){
    vec2 q=uv+.39*vec2(fbm2(uv*3.),fbm2(uv*3.4+18.));
    float lob=seam(q*vec2(1.51,1.95));
    float net=bell(lob/.17);
    float fat=smoothstep(1.18,1.51,depth+.82*(fbm2(uv*1.9)-.5)+.19*lob);
    float thread=fbm2(q*vec2(3.,22.));
    vec3 derm=mix(vec3(.40,.098,.065),vec3(.78,.31,.205),thread);
    vec3 lipid=mix(vec3(.91,.53,.166),vec3(.65,.27,.09),net*.76);
    grad=vec2(seam((q+vec2(.02,0))*vec2(1.51,1.95))-lob,
              seam((q+vec2(0,.02))*vec2(1.51,1.95))-lob)*fat*4.5;
    float strands=fbm2(uv*vec2(2.3,12.)+q.y*3.);
    derm=mix(derm,vec3(.89,.46,.31),smoothstep(.48,.79,strands)*.6);
    float papilla=smoothstep(.09,.17,depth+.13*(thread-.5));
    derm=mix(vec3(.37,.129,.072),derm,papilla);
    return mix(derm,lipid,fat)*(.61+.64*fbm2(q*11.)+.21*thread);
}
vec3 render(vec2 off){
    bool macro=uCamMode==1;
    vec3 at=macro?vec3(-.49,4.,1.43):vec3(0,1.95,0);
    vec3 eye=at+(macro?vec3(1.5,6.4,6.):vec3(15.,25.,29.));
    vec3 f=normalize(at-eye),r=normalize(cross(f,vec3(0,1,0)));
    float scale=min(uResolution.y,.75*uResolution.x);
    vec2 uv=(2.*(gl_FragCoord.xy+off)-uResolution)/scale;
    float focal=macro?3.63:4.52;
    vec3 rd=normalize(f*focal+r*uv.x+cross(r,f)*uv.y);
    float floorT=-eye.y/rd.y,t=(4.4-eye.y)/rd.y;
    for(int i=0;i<144;i++){
        float d=body(eye+t*rd);
        if(d<.00065||t>=floorT)break;
        t+=d*(d<.36?.52:.82);
    }
    vec3 p=eye+t*rd;
    px=2.*t/(scale*focal);
    if(t>=floorT||body(p)>.001){
        p=eye+floorT*rd;
        float ao=1.-.86*exp(-max(0.,outline(p.xz))*.99);
        float pool=.37+.8*exp(-.008*dot(p.xz+3.,p.xz+3.));
        return vec3(.053,.072,.098)*pool*(.78+.39*fbm2(.6*p.xz)+.08*vnoise(p.xz*26.))*ao*(.34+.66*visibility(p));
    }
    vec3 n=normalAt(p),v=-rd;
    float top=max(smoothstep(.12,.76,n.y),smoothstep(.20,.34,-outline(p.xz)));
    float depth=crown(p.xz)-p.y;
    vec3 base=vec3(0);float oc=1.,oil=.0;
    vec3 ns=n;
    if(top>0.){
        vec2 q=p.xz,e=vec2(max(.006,px*.51),0.);
        vec3 pore=follicle(q);
        float g=folds(q).y;
        vec2 s=vec2(folds(q+e).x-folds(q-e).x,folds(q+e.yx).x-folds(q-e.yx).x);
        s*=1.-.76*pore.z;

        s/=2.*e.x;
        s+=.25*(vec2(vnoise(q*39.),vnoise(q*42.+31.))-.5)
          +.15*(vec2(vnoise(q*81.),vnoise(q*86.+19.))-.5);
        ns=normalize(n-top*vec3(s.x,0,s.y));
        float mel=fbm2(q*.79+7.),blood=fbm2(q*1.25);
        base=mix(vec3(.57,.295,.164),vec3(.51,.154,.091),blood);
        base*=1.21-.45*mel-.38*smoothstep(.63,.84,fbm2(q*2.)+.05*vnoise(q*27.));
        oc=exp(-.19*g-1.14*pore.y);
        oil=(.54+.65*openState+.39*mel)*oc;
    }
    if(top<1.){
        vec2 slope;
        vec2 st=vec2(p.x-p.z,-depth);
        vec3 side=section(st,depth,slope);
        if(top==0.)base=side;
        else base=mix(side,base,top);
        ns=normalize(ns-(1.-top)*vec3(slope.x*abs(n.z),slope.y,-slope.x*abs(n.x)));
    }
    float shadow=visibility(p+.021*n);
    float lam=mix(dot(n,L),dot(ns,L),.5);
    vec3 wrap=vec3(.45,.23,.17);
    vec3 diffuse=max(vec3(0),(lam+wrap)/(1.+wrap));
    vec3 ambient=vec3(.195,.187,.216)*(.64+.36*n.y)+vec3(.13,.15,.19)*max(0.,dot(ns,normalize(vec3(.8,.6,.1))));
    vec3 col=base*(ambient+diffuse*shadow*1.03)*oc;
    float h=sat(dot(ns,normalize(v+L)));
    col+=shadow*max(.0,dot(ns,L))*(.084*pow(h,16.)+oil*.41*pow(h,87.))*oc;
    col+=vec3(.055,.073,.095)*pow(sat(dot(ns,normalize(v+vec3(1.,.44,-.5)))),32.);
    col+=(1.-top)*base*vec3(.21,.164,.125)*(.63+.37*ns.y);
    col*=.48+.52*smoothstep(0.,.74,p.y);
    if(top>.85)col=fuzz(col,p,v);
    return col;
}
void main(){
    float phase=2.*PI*fract(uTime/3.);
    openState=sat(uOpen);
    L=normalize(vec3(.19+1.26*cos(phase),.93+.29*sin(phase),-.78+.48*sin(phase)));
    if(uLightMode==2)L=normalize(vec3(-1.,.26,-.17));
    if(uLightMode==3)L=normalize(vec3(.25,.5,-1.));
    vec3 x=.5*(render(vec2(-.24,.18))+render(vec2(.24,-.18)));
    x=sat(x*(2.51*x+.03)/(x*(2.43*x+.59)+.14));
    if(uLightMode==1)x=vec3(dot(x,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(x,vec3(1./2.2)),1.);
}
