#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-03-clear-glaze-around-a-wire
// Freezing rain on galvanized strand. The jacket lenses the wire and woodland.
precision highp float;
precision highp int;
uniform float uTime;
uniform int uCamMode,uLightMode;
// Filmic curve by Krzysztof Narkowicz. Polynomial smooth union after Inigo Quilez.
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
float sq(float x){return x*x;}
float joinIce(float a,float b,float k){
    float h=max(k-abs(a-b),0.);
    return min(a,b)-.25*h*h/k;
}
float wire(float x){return .205*x+.024*x*x+.115;}
float finger(vec3 p,float x,float z,float l,float r){
    float h=wire(x)-p.y;
    float t=clamp((h-.075)/(l-.075),0.,1.);
    vec3 v=vec3(p.x-x+.012*t*t,h-mix(.075,l,t),p.z-z*t);
    return length(v)-r*(mix(1.,.246,t*(1.53-.53*t))+.071*smoothstep(.88,1.,t)+.032*sin(30.*h+32.*x));
}
float glaze(vec3 p){
    float x=p.x;
    float y=p.y-wire(x);
    float r=.164+.032*(noise2(vec2(x*4.,.4))-.5)+.013*(noise2(vec2(x*10.,5.))-.5);
    float d=length(vec2((y+.025)*.96,p.z))-r;
    if(y<.18){
        d=joinIce(d,finger(p,-.39,.035,.634,.115),.136);
        d=joinIce(d,finger(p,-.142,-.044,.275,.071),.072);
        d=joinIce(d,finger(p,.54,-.03,.472,.097),.126);
        d=joinIce(d,finger(p,1.08,.027,.21,.085),.108);
        d=joinIce(d,finger(p,-1.128,-.05,.318,.092),.115);
    }
    return d+.008*(noise2(p.xy*13.+p.z*5.)-.5)+.002*(noise2(p.xy*32.-p.z*16.)-.5);
}
vec3 normalIce(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.00055;
    return normalize(k.xyy*glaze(p+k.xyy*e)+k.yyx*glaze(p+k.yyx*e)+
                     k.yxy*glaze(p+k.yxy*e)+k.xxx*glaze(p+k.xxx*e));
}
// Six helices touch a central straight wire.
float cable(vec3 p){
    vec2 q=vec2((p.y-wire(p.x))*.98,p.z);
    float a=atan(q.y,q.x+1.e-8)-p.x*9.;
    a=mod(a+.52359878,1.04719755)-.52359878;
    float r=length(q);
    return min(r-.019,length(vec2(r*cos(a)-.038,r*sin(a)))-.019);
}
vec3 sun;
vec3 forest(vec2 p){
    float gap=.67*noise2(p*2.+4.)+.33*noise2(p*4.1+2.);
    float light=smoothstep(.28,.89,gap+.15*p.y+.16*(noise2(p*8.)-.6));
    light=light*light;
    vec3 c=mix(vec3(.019,.047,.073),vec3(.29,.43,.54),light);
    for(int i=0;i<9;i++){
        float k=float(i),h=hash(vec2(k,1.9));
        float x=(k-4.)*.42+.34*h+(.34*hash(vec2(k,3.))-.16)*p.y;
        float d=abs(p.x-x)-(.013+.11*h);
        c=mix(c,vec3(.012,.025,.038),.84*(1.-smoothstep(-.093,.11,d)));
    }
    for(int i=0;i<12;i++){
        float h=hash(vec2(float(i),5.1));
        float x=p.x-(h-.5)*3.6;
        float d=abs(x+(.5+1.2*h)*sign(.5-h)*p.y+.18*sin(p.y*3.+h*17.));
        c*=1.-.53*(1.-smoothstep(.0,.124,d));
    }
    vec2 s=p-vec2(-.68,.65);
    float glow=exp(-dot(s,s)*1.53);
    c+=vec3(1.,.53,.21)*glow*(.034+light*.48);
    for(int i=0;i<62;i++){
        float k=float(i);
        vec2 v=vec2(hash(vec2(k,28.)),hash(vec2(k,61.)));
        float radius=.012+.069*hash(vec2(k,39.));
        float d=length(p-(v-.5)*vec2(3.4,2.25));
        c+=(1.-smoothstep(radius-.017,radius+.017,d))*(vec3(.009,.015,.021)+glow*vec3(.56,.31,.13));
    }
    return c;
}
vec3 outdoors(vec3 v){
    float trees=noise2(v.xz*9.+v.y*1.2)+.4*noise2(v.xz*23.);
    float canopy=noise2(v.xy*vec2(14.,3.)+v.z*4.)+.5*noise2(v.zy*vec2(23.,7.)+v.x*12.);
    float sky=smoothstep(.29,.54,v.y+trees*.39-.29+(canopy-.74)*.79);
    vec3 c=mix(vec3(.009,.021,.029)*(.36+trees),vec3(.71,1.02,1.42)*(.15+.7*trees)*(.085+.915*smoothstep(.4,1.14,canopy)),sky);
    c+=vec3(.16,.31,.43)*(.28+canopy)*smoothstep(.18,.52,-v.y+.12*trees);
    float a=max(dot(v,sun),0.);
    return c+vec3(1.,.73,.45)*(1.6*pow(a,18.)+32.*pow(a,350.));
}
vec3 zinc(vec3 p,vec3 rd){
    vec2 e=vec2(.00018,0.);
    vec3 n=normalize(vec3(cable(p+e.xyy)-cable(p-e.xyy),cable(p+e.yxy)-cable(p-e.yxy),cable(p+e.yyx)-cable(p-e.yyx)));
    vec2 uv=p.xy+p.z*vec2(.43,1.7);
    float grain=noise2(uv*235.);
    n=normalize(n+.103*vec3(grain-.5,noise2(uv*141.)-.5,noise2(uv*92.)-.5));
    float oc=smoothstep(.031,.055,length(vec2(p.y-wire(p.x),p.z)));
    return (.24+.76*oc)*(.25+.43*grain)*(.016+vec3(.36,.37,.38)*outdoors(reflect(rd,n))+.031*max(n.y,0.));
}
// Air trapped on two successive freezing fronts beneath the strand.
float bubbles(vec2 uv,float scale,float seed){
    vec2 g=uv*scale+seed,id=floor(g);
    float h=hash(id+3.);
    vec2 off=fract(g)-.5-.54*(vec2(hash(id),hash(id+11.))-.5);
    float r=.043+.157*h*h;
    float d=length(off);
    float aa=min(.14,scale*(uCamMode==1?.62:1.17)/uResolution.y);
    float rim=1.-smoothstep(.0,aa+.032,abs(d-r));
    float core=1.-smoothstep(r-aa,r+aa,d);
    return smoothstep(.55,.81,hash(id+21.))*(rim*(.27-.19*off.y/r)-.24*core);
}
vec3 trace(vec3 ro,vec3 rd,vec2 uv){
    vec3 bg=forest(uv+rd.xy*.88);
    vec3 p=ro;
    for(int i=0;i<62;i++){
        float d=glaze(p);
        if(d<.00023)break;
        p+=rd*d*.76;
        if(p.z<-.23)return bg;
    }
    if(glaze(p)>.00024)return bg;
    vec3 n=normalIce(p);
    float f=.018+.982*pow(clamp(1.+dot(n,rd),0.,1.),5.);
    vec3 r=reflect(rd,n);
    vec3 refl=outdoors(r);
    // Bright gaps between trees, reflected in the upper shoulder.
    refl+=vec3(11.,14.,17.)*exp(-sq((r.y-.67)/.073))*smoothstep(.1,.55,r.z)
          *smoothstep(.28,.71,noise2(p.xy*vec2(5.,2.)+r.xy*2.));
    vec3 v=refract(rd,n,1./1.31);
    vec3 q=p+.0016*v;
    vec3 col=.24*outdoors(reflect(v,n));
    for(int j=0;j<4;j++){
        for(int i=0;i<54;i++){
            float d=min(-glaze(q),cable(q));
            if(d<.00019)break;
            q+=v*d*.79;
        }
        if(cable(q)<.00025){col=zinc(q,v);break;}
        vec3 m=normalIce(q);
        vec3 outRay=refract(v,-m,1.31);
        if(dot(outRay,outRay)>.5){
            col=outdoors(outRay);
            col=mix(col,forest(q.xy+outRay.xy*.96),smoothstep(.76,1.,-outRay.z));
            break;
        }
        v=reflect(v,m);
        q+=v*.002;
    }
    col=col*exp(-vec3(.86,.27,.115)*length(q-p))+.008;
    float air=0.;
    for(int k=0;k<2;k++){
        float z=.028*float(k);
        vec3 b=p+v*((z-p.z)/min(v.z,-.01));
        float h=wire(b.x)-b.y;
        float mask=smoothstep(.0,.009,p.z-z)*smoothstep(.0,.009,z-q.z)*smoothstep(.044,.097,h)*smoothstep(.0,.021,-glaze(b))*smoothstep(.31,.71,noise2(b.xy*12.));
        air+=mask*bubbles(b.xy,27.+float(k)*31.,17.*float(k));
    }
    col=col*(1.+3.*min(air,0.))+max(air,0.)*vec3(1.35,1.65,1.8);
    return mix(col,refl,f);
}
void main(){
    float t=6.28318531*fract(uTime/3.);
    vec3 eye=normalize(vec3(.24*sin(t),.125*cos(t),1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    sun=normalize(uLightMode==3?vec3(-.3,.4,-1.):uLightMode==2?vec3(1.,.22,.12):vec3(-.205,.87,.5));
    vec3 target=uCamMode==1?vec3(-.346,-.201,0.):vec3(0.);
    vec3 c=vec3(0.);
    for(int i=0;i<4;i++){
        vec2 uv=(gl_FragCoord.xy-.5*uResolution+vec2(fract(float(i)*.25+.125),fract(float(i)*.75+.375))-.5)*(uCamMode==1?1.025:2.)/uResolution.y;
        vec3 o=target+uv.x*right+uv.y*up;
        c+=.25*trace(o+eye*.69,-eye,o.xy);
    }
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}
