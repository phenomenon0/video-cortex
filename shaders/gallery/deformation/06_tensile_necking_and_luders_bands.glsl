#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Tensile necking and Lüders bands | deformation/lib/06
// See credit.md and THIRD_PARTY_NOTICES.md: Hoskins hash, Quilez SDF
// primitives and tetrahedral normal, Narkowicz filmic fit.
const float TAU=6.283185307;
float pull,neck,stretch,travel,px;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float hash(vec2 p){
    vec3 h=fract(p.xyx*.1031);
    h+=dot(h,h.zyx+31.32);
    return fract((h.x+h.y)*h.z);
}
float grain(vec2 p){
    vec2 i=floor(p),f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y)-.5;
}
// Inverse deformation x -> material X. Area ratio = dX/dx.
float material(float x){return (x-.136*neck*tanh(x/.210))/stretch;}
float radius(float x){
    float v=tanh(x/.210);
    return .229*sqrt((1.-(.136/.210)*neck*(1.-v*v))/stretch);
}
float box(vec2 p,vec2 b,float k){
    vec2 d=abs(p)-b+k;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-k;
}
vec2 closer(vec2 a,vec2 b){return a.x<b.x?a:b;}
vec2 scene(vec3 p){
    float x=abs(p.x)-travel,r=length(p.yz);
    float fillet=smoothstep(.78,1.055,x);
    float R=mix(radius(p.x),.352,fillet);
    float d=r-R;
    d+=.009*smoothstep(1.105,1.119,x)*(1.-smoothstep(1.134,1.148,x));
    if(x>1.12 && x<1.55){
        float phase=(p.x-sign(p.x)*travel)/.064-atan(p.z,p.y+1.e-7)/TAU;
        float cut=clamp((.44-abs(fract(phase)-.5))*1.66,0.,.555);
        d+=(.011+.064*cut)*smoothstep(1.16,1.21,x);
    }
    vec2 h=vec2(d*mix(.77,.46,smoothstep(1.05,1.1,x)),1.);
    // Threaded draw socket, retaining ring and actuator barrel
    vec2 q=vec2(x,r);
    h=closer(h,vec2(box(q-vec2(1.635,.2615),vec2(.206,.2615),.019),2.));
    h=closer(h,vec2(box(q-vec2(1.698,.532),vec2(.079,.026),.008),3.));
    h=closer(h,vec2(box(q-vec2(2.9,.468),vec2(1.093,.206),.031),2.));
    return h;
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00045;
    return normalize(k.xyy*scene(p+k.xyy*e).x+k.yyx*scene(p+k.yyx*e).x+
                     k.yxy*scene(p+k.yxy*e).x+k.xxx*scene(p+k.xxx*e).x);
}
float occlusion(vec3 p,vec3 n){
    float a=0.;
    for(int i=1;i<=5;i++){
        float t=.014*float(i*i);
        a+=max(0.,.72-scene(p+n*t).x/t);
    }
    return exp(-.61*a);
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.025;
    for(int i=0;i<32;i++){
        float d=scene(p+l*t).x;
        s=min(s,5.*d/t);
        if(s<.01||t>2.4)break;
        t+=max(.015,d);
    }
    return smoothstep(0.,1.,s);
}
// Oblique slip fronts in undeformed coordinates, with residual slip steps.
vec2 bands(vec2 uv,vec2 radial){
    float warp=.025*grain(uv*19.)+.008*grain(uv*61.);
    float a=uv.x+.20*radial.x-.08*radial.y+warp;
    float b=uv.x-.18*radial.x+.055*radial.y-warp;
    float f=mix(1.04,-.32,smoothstep(.0,.39,pull));
    float front=max(a,-b)-f;
    float trace=bell((a-.38)/.024)+.6*bell((a-.452)/.012)
               +bell((b+.49)/.032)+.53*bell((b+.334)/.018);
    float activeBand=bell(front/.044);
    // Narrow satellite steps on either side of a broader slipped zone.
    trace+=.76*bell((a-.345)/.006)+.68*bell((b+.444)/.008);
    float mask=(1.-smoothstep(.62,.80,abs(uv.x)));
    return vec2(trace*smoothstep(-.03,.03,front)+activeBand,
                smoothstep(-.025,.025,front))*mask;
}
vec3 studio(vec3 r,float w){
    float y=r.y;
    float key=uLightMode==3?.16:uLightMode==2?.33:1.;
    vec3 c=vec3(.022,.028,.038)+vec3(.12,.12,.13)*smoothstep(.1,.96,y);
    c+=vec3(3.,2.66,2.24)*key*bell((y-.83)/(.092+w*.53))*smoothstep(-.3,.1,r.z);
    c+=vec3(.61,.79,1.)*bell((y-.26)/(.049+w*.4))*smoothstep(.0,.4,r.z);
    c+=vec3(.56,.67,.86)*bell((y+.77)/(.15+w*.5));
    c+=vec3(1.,1.42,1.87)*(uLightMode==3?4.:1.5)*smoothstep(.56,.97,-r.z);
    c+=vec3(1.,.78,.54)*(uLightMode==2?4.:.86)*bell((r.x+.87)/(.12+w));
    return c;
}
vec3 render(vec2 uv){
    bool macro=uCamMode==1;
    vec3 eye=normalize(macro?vec3(-.14,.27,1.):vec3(.43,.54,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    float roll=macro?.12:.33;
    uv=mat2(cos(roll),sin(roll),-sin(roll),cos(roll))*uv;
    vec3 ro=eye*4.+right*uv.x+up*uv.y;
    float t=(ro.z-.69)/eye.z;
    vec3 p; vec2 hit;
    for(int i=0;i<145;i++){
        p=ro-t*eye;
        hit=scene(p);
        if(hit.x<.00022||p.z<-.70)break;
        t+=hit.x;
    }
    vec3 L=normalize(uLightMode==2?vec3(-1,.24,.24):uLightMode==3?vec3(.2,.7,-1):vec3(-.48,1,.43));
    if(hit.x>=.00022){
        p=ro-eye*((ro.y+1.05)/eye.y);
        // Project a continuous penumbra from the bar and larger heads.
        vec3 q=p+1.05*L/L.y;
        float arm=smoothstep(1.21,1.98,abs(q.x)-travel);
        float shade=1.-(.77+.21*arm)*bell(q.z/(.41+.39*arm));
        float m=.08*grain(p.xz*5.)+.05*grain(p.xz*93.);
        return vec3(.046,.064,.085)*(.34+shade*.8+m)*(.6+.55*bell(p.z*.63));
    }
    vec3 n=normalAt(p);
    float ao=occlusion(p,n),lit=shadow(p+n*.014,L);
    float x=abs(p.x)-travel;
    vec2 radial=normalize(p.yz);
    float arc=atan(p.y,p.z+1.e-7)*.229;
    float X=mix(material(p.x),sign(p.x)*x,smoothstep(.78,1.03,x));
    vec2 st=vec2(X,arc);
    float lathe=grain(st*vec2(172.,5.))+.45*grain(st*vec2(338.,13.));
    float grit=grain(st*146.);
    vec3 tint=vec3(.63,.65,.68);
    float rough=.042,contrast=1.+.36*lathe+.14*grit;
    vec2 slope=vec2(.034*lathe,.008*grit);
    if(hit.y==1.){
        vec2 slip=bands(st,radial);
        float strain=neck*bell(X/.215)+.12*slip.y;
        vec2 grainUV=st*mat2(.88,.475,-.475,.88);
        float fine=grain(grainUV*423.)+.54*grain(grainUV*633.);
        float peel=grain(grainUV*94.)+.66*grit+.5*grain(grainUV*276.)+.48*fine;
        slope+=vec2(peel,grain(st.yx*89.))*(strain*.23+slip.x*.29);
        slope+=vec2(.23,.17*sign(X))*slip.x;
        rough+=.114*strain+.078*slip.x;
        contrast*=max(.19,1.+peel*.68*strain-.65*slip.x+.25*fine);
        // Two fine circumferential gauge marks follow the steel.
        float mark=bell((abs(X)-.702)/max(.005,px*.49));
        contrast*=1.-.76*mark;
        slope.x+=.046*mark*sign(abs(X)-.702);
        contrast*=.79+.16*grain(st*vec2(8.,42.));
        if(x>1.16)contrast*=mix(.35,1.,smoothstep(.301,.343,length(p.yz)));
    }else{
        tint=hit.y==3.?vec3(.83,.41,.106):vec3(.085,.117,.153);
        rough=.115;
        contrast*=.95+.27*grain(st*24.);
    }
    vec3 bump=vec3(slope.x,vec2(-radial.y,radial.x)*slope.y);
    vec3 ns=normalize(n+bump-n*dot(n,bump));
    vec3 r=reflect(-eye,ns);
    vec3 env=studio(normalize(r+.21*p),rough);
    float fres=pow(clamp(1.-dot(ns,eye),0.,1.),5.);
    vec3 col=env*mix(tint,vec3(.94),fres)*(.39+.61*lit)+tint*(.03+.105*lit*max(dot(ns,L),0.));
    return .56*col*ao*max(.18,contrast);
}
void main(){
    float wave=.5-.5*cos(TAU*fract(uTime/3.));
    pull=mix(wave,1.,clamp(uOpen,0.,1.));
    neck=smoothstep(.58,1.,pull);
    stretch=1.+.025*smoothstep(0.,.39,pull)+.122*smoothstep(.39,.84,pull);
    travel=.78*(stretch-1.)+.136*neck;
    px=max(uCamMode==1?1.59/uResolution.x:4.36/uResolution.x,(uCamMode==1?.98:2.55)/uResolution.y);
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.23,.24);
    vec3 c=.5*(render((uv+j)*px)+render((uv-j)*px));
    c*=1.-.62*dot(uv/uResolution,uv/uResolution);
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
