#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Silica aerogel | frozen smoke
// https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-06-silica-aerogel-rayleigh-haze
// David Hoskins hash, Inigo Quilez distance formulation and tetrahedral normal,
// Krzysztof Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

float noise3D(vec3 p) {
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

    float nxy0 = mix(nx00, nx10, u.y);
    float nxy1 = mix(nx01, nx11, u.y);

    return mix(nxy0, nxy1, u.z);
}

const float R=.78,H=.74;
float sq(float x){return x*x;}
float mist(vec3 p){
    return noise3D(p)*.56+.27*noise3D(p*2.31+6.)+.17*noise3D(p*5.33-4.);
}
// Intersections with side and end planes. All incident directions have nonzero y.
vec2 span(vec3 o,vec3 d){
    float a=dot(d.xz,d.xz),b=dot(o.xz,d.xz);
    float h=b*b-a*(dot(o.xz,o.xz)-R*R);
    if(h<=0.)return vec2(1.,-1.);
    vec2 t=(-b+vec2(-1,1)*sqrt(h))/a;
    vec2 y=(vec2(0,H)-o.y)/d.y;
    return vec2(max(t.x,min(y.x,y.y)),min(t.y,max(y.x,y.y)));
}
// Shallow shell-shaped spalls, with oblique secondary breaks.
float flake(vec3 p,vec3 c,vec3 s,float tilt){
    vec3 v=p-c;
    v.y+=tilt*v.x+.36*v.z;
    return (1.-length(v/s))*min(s.x,s.y);
}
float cleave(vec3 p){
    float f=flake(p,vec3(.48,.792,.59),vec3(.22,.155,.186),-.47);
    f=max(f,flake(p,vec3(.315,.748,.74),vec3(.099,.077,.152),.24));
    f=max(f,flake(p,vec3(.598,.725,.539),vec3(.073,.091,.101),-.75));
    f=max(f,flake(p,vec3(-.58,.759,.56),vec3(.134,.083,.131),.63));
    f=max(f,flake(p,vec3(-.765,.74,-.19),vec3(.081,.11,.135),-.42));
    f=max(f,flake(p,vec3(.18,.774,-.752),vec3(.156,.078,.073),.68));
    f=max(f,flake(p,vec3(-.235,-.02,.769),vec3(.105,.077,.092),.32));
    if(f>-.04)f+=.016*(mist(p*17.)-.5)+.002*(noise3D(p*106.)-.5);
    return f;
}
float body(vec3 p){
    float r=length(p.xz);
    float lip=.014*(1.-smoothstep(.57,.78,r));
    vec2 v=vec2(r-R,max(-p.y,p.y-H+lip))+.011;
    float edge=length(max(v,0.))+min(0.,max(v.x,v.y))-.011;
    return max(edge,cleave(p));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.001;
    return normalize(k.xyy*body(p+e*k.xyy)+k.yyx*body(p+e*k.yyx)+
                     k.yxy*body(p+e*k.yxy)+k.xxx*body(p+e*k.xxx)+1.e-8);
}
float scan,gain,rho;
vec3 key,ext;
float beam(vec3 p){
    vec3 v=p-key*(p.y/key.y);
    return exp(-sq((v.x-scan)*10.5)-sq((v.z-.08)*3.65));
}
vec3 bench(vec3 p){
    float r=length(p.xz);
    float contact=smoothstep(.774,.898,r);
    float grit=mist(vec3(p.xz*48.,.7))-.5;
    float tooth=noise3D(vec3(p.xz*244.,4.))-.5;
    vec2 hit=span(p,key);
    vec3 shade=exp(-ext*rho*max(0.,hit.y-max(0.,hit.x)));
    vec3 c=vec3(.016,.019,.026)*(.32+.68*contact);
    c+=vec3(.54,.46,.34)*beam(p)*shade*(.44+.56*contact);
    // Broad satin reflection of the rear strip source
    float pool=exp(-sq((p.x+.21+.15*p.z)*3.85)-sq((p.z+1.88)*2.1));
    c+=vec3(1.52,.65,.21)*pool*gain;
    c+=vec3(.011,.033,.069)*exp(-abs(r-R)*6.)*contact*(.6+.45*p.z);
    return c*max(.45,1.+.55*grit+.31*tooth);
}
// Finite curved crack fronts emanating from the damaged lip.
// Intersect their mean planes explicitly so narrow features survive step changes.
float leaf(vec3 p,vec3 d,vec3 root,vec3 n,vec3 axis,vec2 size,float endT){
    float den=dot(d,n);
    if(abs(den)<.001)return 0.;
    float t=dot(root-p,n)/den;
    if(t<=0. || t>=endT)return 0.;
    vec3 q=p+d*t;
    vec2 uv=vec2(dot(q-root,axis),dot(q-root,cross(n,axis)))/size;
    uv.y+=.24*uv.x+.25*uv.x*uv.x;
    float radius=max(length(uv),abs(uv.y+.34*uv.x)*1.19);
    if(radius>1.2)return 0.;
    float grain=mist(q*70.);
    float front=radius+.21*(mist(q*17.)-.5)+.07*(grain-.5);
    float rib=abs(front-.92);
    float taper=smoothstep(-.25,.76,uv.y+.47*uv.x+.42*(grain-.5));
    return taper*(1.-smoothstep(.91,1.,front))*(.09+.36*grain*grain+
       .76*exp(-rib*115.)+.22*exp(-abs(front-.74+.09*uv.y)*120.))*
       (.35+.65*abs(dot(key,n))+.8*beam(q))*smoothstep(0.,.012,-body(q));
}
vec3 render(vec3 o,vec3 d){
    vec2 t=span(o,d);
    vec3 floorPos=o-d*(o.y/d.y);
    vec3 bg=bench(floorPos);
    if(t.y<=t.x)return bg;
    // Refine the visible boundary within the analytic interval.
    float s=t.x;
    for(int i=0;i<112;i++){
        float h=body(o+d*s);
        if(h<.00016)break;
        s+=.54*h;
        if(s>=t.y)return bg;
    }
    vec3 p=o+d*s;
    // Near-tangent residuals are covered by the volume mask.
    if(body(p)>.0015) p=o+d*t.x;
    vec3 n=normalAt(p);
    float cosV=clamp(-dot(n,d),0.,1.);
    vec3 inside=refract(d,n,1./1.03);
    inside=normalize(vec3(inside.x,min(inside.y,-.025),inside.z));
    float farT=span(p,inside).y;
    vec3 exitP=p+inside*farT;
    bg=bench(exitP-inside*(exitP.y/inside.y));
    vec3 T=vec3(1),L=vec3(0);
    float stepLen=farT/48.;
    float phase=.75*(1.+sq(dot(key,inside)));
    for(int i=0;i<48;i++){
        vec3 q=p+inside*((float(i)+.5)*stepLen);
        float dist=body(q);
        float fill=1.-smoothstep(-.009,.009,dist);
        float cloud=mist(q*vec3(6.,12.,6.)+noise3D(q*3.)*1.6);
        float veil=1.-smoothstep(.015,.135,abs(cloud-.59));
        float density=rho*(.28+.46*veil+1.45*cloud*cloud+1.7*exp(-abs(dist)*96.));
        vec3 dt=exp(-ext*density*fill*stepLen);
        float lk=max(0.,span(q,key).y);
        vec3 incident=exp(-ext*rho*lk)*phase*(.053+beam(q)*3.35);
        incident+=vec3(.025,.038,.084)*(.38+q.y);
        incident+=vec3(.074,.133,.23)*exp(-rho*ext*max(0.,.74-q.y))*(.78-.6*q.x);
        L+=T*(1.-dt)*incident;
        T*=dt;
        if(T.r<.02)break;
    }
    vec3 N=normalize(vec3(-.42,.68,.54));
    vec3 A=normalize(cross(N,vec3(0,1,0)));
    float cracks=leaf(p,inside,vec3(.31,.559,.555),N,A,vec2(.288,.094),farT);
    N=normalize(vec3(.33,.51,.69));
    A=normalize(cross(N,vec3(0,1,0)));
    cracks+=leaf(p,inside,vec3(.477,.517,.48),N,A,vec2(.085,.186),farT);
    N=normalize(vec3(-.59,.14,.62));
    A=normalize(cross(N,vec3(0,1,0)));
    cracks+=leaf(p,inside,vec3(-.55,.64,.466),N,A,vec2(.18,.045),farT);
    cracks+=leaf(p,inside,vec3(-.54,.637,.453),N,A,vec2(.123,.051),farT);
    L+=vec3(.24,.49,.88)*cracks;
    // Densified skin on the far wall, seen through the full optical path.
    float rear=smoothstep(.76,.78,length(exitP.xz))*exp(-abs(exitP.y-H)*58.);
    L+=T*vec3(.17,.36,.62)*rear;
    vec3 refl=reflect(d,n);
    float F=.00022+.99978*pow(1.-cosV,5.);
    float fracture=smoothstep(-.004,0.,cleave(p));
    float rough=.25+.5*mist(p*123.);
    float strip=exp(-sq((refl.x+.38)*4.)-sq((refl.y-.41)*9.));
    vec3 sheen=vec3(.57,.79,1.)*(.056+strip*1.32+beam(p)*.48);
    vec3 frost=vec3(.38,.68,1.)*(.19+beam(p)*.65)*(.08+rough*rough*1.7)*
        (fracture*(.085+1.1*max(dot(n,key),0.)+1.3*pow(1.-cosV,3.))+.135*exp(-abs(p.y-H)*90.));
    float lip=exp(-abs(length(p.xz)-R)*145.)*exp(-abs(p.y-H)*125.);
    frost+=vec3(.45,.7,1.)*(lip*.43+.18*pow(1.-cosV,4.))*(.6+rough);
    return mix(L+T*bg,sheen,F*.77)+frost;
}
void main(){
    float a=6.28318530718*fract(uTime/3.);
    scan=.0+.62*sin(a);
    key=normalize(vec3(uLightMode==2?1.3:.36,1.,-.26));
    gain=uLightMode==3?2.6:(uLightMode==2?.35:1.);
    rho=mix(1.,2.85,clamp(uOpen,0.,1.));
    ext=.28*vec3(1.,2.229,4.353);
    bool closeup=uCamMode==1;
    vec3 o=closeup?vec3(.89,1.48,1.92):vec3(.23,1.37,3.55);
    vec3 target=closeup?vec3(.4,.645,.5):vec3(0,.305,0.);
    vec3 w=normalize(target-o),u=normalize(cross(w,vec3(0,1,0))),v=cross(u,w);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;

    vec3 offset=(.27*u-.21*v)/uResolution.y;
    vec3 ray=w*(closeup?2.74:2.25)+uv.x*u+uv.y*v;
    vec3 c=.5*(render(o,normalize(ray+offset))+render(o,normalize(ray-offset)));
    c*=exp(-.54*dot(uv,uv));
    c=c*(2.51*c+.03)/(c*(2.43*c+.59)+.14);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c+.0007,vec3(1./2.2)),1.);
}
