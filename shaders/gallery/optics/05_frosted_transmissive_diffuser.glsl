#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-optics-lib-05-frosted-transmissive-diffuser
// Frosted transmissive diffuser
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;
const float PI=3.14159265;
const float FAR=24.;
float sq(float x){return x*x;}
mat2 spin(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}

float extrude(float profile,float cap,float bevel){
    vec2 q=vec2(profile,cap)+bevel;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-bevel;
}
float disk(vec3 p,float r,float h,float b){return extrude(length(p.xz)-r,abs(p.y)-h,b);}
vec2 nearer(vec2 a,vec2 b){return a.x<b.x?a:b;}
uniform int uLightMode,uCamMode;
float gap,px;
vec3 L;
const float H=.061;
vec2 foot(int i){
    float a=.59+float(i)*2.0943951;
    return .875*vec2(cos(a),sin(a));
}
float volume(vec3 p){return disk(p-vec3(0,gap+H,0),1.02,H,.015);}
vec2 scene(vec3 p){
    vec2 h=vec2(volume(p),1);
    float lift=(gap-.169)*.5;
    for(int i=0;i<3;i++){
        vec3 q=p;q.xz-=foot(i);
        if(length(q.xz)-.106>h.x)continue;
        h=nearer(h,vec2(disk(q-vec3(0,.015,0),.103,.015,.005),3));
        h=nearer(h,vec2(disk(q-vec3(0,.08,0),.082,.061,.004),2));
        h=nearer(h,vec2(disk(q-vec3(0,.128,0),.085,.006,.002),4));
        h=nearer(h,vec2(disk(q-vec3(0,.09+lift,0),.061,.057,.003),4));
        h=nearer(h,vec2(disk(q-vec3(0,gap-.071,0),.044,.059,.002),2));
        h=nearer(h,vec2(disk(q-vec3(0,gap-.01,0),.074,.01,.004),3));
    }
    return h;
}
float grain(vec2 p){
    uvec2 a=uvec2(ivec2(floor(p)));
    uint k=a.x*2246822519u+a.y*3266489917u;
    k=(k^(k>>16u))*2246822519u;
    return float(k>>8u)/16777216.-.5;
}
float band(float x,float r,float w){
    return smoothstep(-w,w,x+r)-smoothstep(-w,w,x-r);
}
float tick(float a,float count,float w){
    float f=count/(2.*PI);
    return band(fract(a*f+.5)-.5,.105,max(.012,w*f))*(1.-smoothstep(.28,.6,w*f));
}
// Radial convolution of the ink edges, angular harmonics attenuated by the
// tangential footprint. b is the projected half-width on the chart.
vec3 chart(vec2 p,float b){
    vec2 q=p+vec2(.357,.19);
    float r=length(q),a=atan(q.y,q.x+1.e-7);
    float w=max(px,b),ang=w/max(.001,r);
    vec3 navy=vec3(.009,.029,.042),ivory=vec3(.97,.845,.62);
    vec3 c=navy;
    c+= (vec3(.006,.47,.55)-navy)*band(r-.615,.134,w);
    c+= (vec3(.89,.099,.027)-navy)*band(r-1.015,.106,w);
    c+= (vec3(1.,.53,.056)-navy)*band(r-1.209,.021,w);
    float fine=1.-smoothstep(.002,.060,w);
    float ticks=mix(tick(a,144.,ang),.21,smoothstep(.003,.022,w));
    float marks=ticks*band(r-.813,.028,w)+tick(a,24.,ang)*band(r-.86,.019,w)*fine;
    marks+=band(r-.766,.003,w)+band(r-1.275,.003,w);
    c=mix(c,ivory,.78*clamp(marks,0.,1.));
    float spokes=sin(6.*a);
    float star=mix(.5,smoothstep(-max(.02,6.*ang),max(.02,6.*ang),spokes),exp(-sq(2.35*ang)));
    c=mix(c,ivory,band(r,.338,w)*(.24+.76*star));
    c=mix(c,navy,band(r,.048,w));
    c+=ivory*band(r-.383,.009,w);
    return c;
}
float shade(vec2 p,float b){
    vec2 slope=L.xz/L.y;
    float pen=.055+.38*gap+b;
    float s=.98-.43*smoothstep(-pen,pen,1.02-length(p+slope*(gap+H)));
    for(int i=0;i<3;i++){
        vec2 v=p-foot(i);
        float h=clamp(-dot(v,slope)/dot(slope,slope),0.,gap);
        float blur=.009+h*.39+b;
        s*=1.-.76*band(length(v+slope*h),.084,blur);
        s*=1.-.66*band(length(v),.103,.035+b);
    }
    return s;
}
vec3 paper(vec2 p,float b){
    float fall=exp(-.35*dot(p+vec2(.6,.32),p+vec2(.6,.32)));
    vec2 edge=abs(spin(-.12)*p)-vec2(1.67,1.38);
    float d=max(edge.x,edge.y);
    vec3 c=mix(chart(p,b),vec3(.042,.052,.064),smoothstep(-px-b,px+b,d));
    c*=1.-.68*band(d-.008,.008,.008+b);
    c*=.24+.82*fall;
    c*=1.+(.16*grain(p*525.)+.059*grain(p*137.))*(1.-smoothstep(.002,.02,b));
    return c*shade(p,b);
}
vec3 sky(vec3 d,vec3 p,float rough){
    vec3 a=normalize(d+.38*p);
    float w=.018+rough;
    float x=a.x+.35*a.z;
    vec3 c=vec3(.035,.052,.074)+vec3(.14,.17,.19)*max(0.,a.y);
    c+=vec3(4.,4.4,5.)*band(x+.73,.089,w);
    c+=vec3(2.9,2.5,2.)*band(x-.42,.17,w);
    c+=vec3(1.9,2.3,2.7)*band(a.y-.07,.038,w);
    c+=vec3(2.,2.1,2.3)*band(a.z+.91,.048,w);
    return c;
}
vec3 surfaceNormal(vec3 p){
    const vec2 e=vec2(.0012,0);
    return normalize(vec3(scene(p+e.xyy).x-scene(p-e.xyy).x,scene(p+e.yxy).x-scene(p-e.yxy).x,scene(p+e.yyx).x-scene(p-e.yyx).x));
}
vec2 trace(vec3 o,vec3 d,float limit){
    float t=.002;
    for(int j=0;j<190;j++){
        vec2 m=scene(o+t*d);
        if(m.x<.00022)return vec2(t,m.y);
        t+=max(.00009,m.x*.85);
        if(t>limit)break;
    }
    return vec2(limit,-1);
}
vec3 metal(vec3 p,vec3 n,vec3 d,float id){
    vec3 r=reflect(d,n);
    vec3 env=sky(r,p,.065);
    vec3 tint=id==4.?vec3(.68,.57,.43):vec3(.24,.29,.33);
    float brush=grain(vec2(p.y*780.,0.));
    float occ=smoothstep(0.,.055,min(p.y,gap-p.y));
    if(id==3.)return vec3(.015,.018,.021)+env*.022;
    return (.015+tint*env*(1.+.34*brush))*(.24+.58*occ);
}
vec3 outside(vec3 p,vec3 d){
    if(d.y>=-.001)return sky(d,p,.035);
    float t=-p.y/d.y;
    vec2 h=trace(p,d,min(4.,t));
    if(h.y>1.){
        vec3 q=p+d*h.x;
        return metal(q,surfaceNormal(q),d,h.y);
    }
    return paper((p+d*t).xz,0.);
}
vec3 boundaryNormal(vec3 p){
    const vec2 e=vec2(.0011,0);
    return normalize(vec3(volume(p+e.xyy)-volume(p-e.xyy),volume(p+e.yxy)-volume(p-e.yxy),volume(p+e.yyx)-volume(p-e.yyx)));
}
float traverse(vec3 o,vec3 d){
    float t=.00025;
    for(int i=0;i<105;i++){
        float s=-volume(o+d*t);
        if(s<.00016)break;
        t+=clamp(s*.91,.00007,.45);
        if(t>4.)break;
    }
    return t;
}
vec3 lens(vec3 p,vec3 n,vec3 d){
    vec3 v=refract(d,n,1./1.52);
    vec3 o=p-.0004*n;
    vec3 tr=vec3(.035,.08,.09);
    float depth=0.; vec3 glow=vec3(0);float throughput=1.;
    float radius=length(p.xz);
    float frost=(1.-smoothstep(.966-px,.966+px,radius))*smoothstep(.96,.99,n.y);
    float g=grain(p.xz*635.)+.46*grain(spin(.7)*p.xz*318.);
    for(int i=0;i<6;i++){
        float t=traverse(o,v);depth+=t;
        vec3 e=o+t*v,m=boundaryNormal(e);
        vec3 r=refract(v,-m,1.52);
        if(dot(r,r)>.1){
            if(i==0 && frost>0. && m.y<-.999){
                vec2 center=e.xz-e.y*r.xz/r.y;
                float b=.406*gap/max(.45,-r.y);
                center+=b*.063*vec2(g,grain(p.xz*733.));
                vec3 ground=paper(center,b);
                for(int j=0;j<3;j++){
                    float distanceToSeat=length(e.xz-foot(j));
                    ground=mix(ground,vec3(.026),.85*band(distanceToSeat,.074,.054));
                }
                tr=ground;
                if(frost<1.)tr=mix(outside(e+.0007*m,r),ground,frost);
            }else tr=outside(e+.0007*m,r);
            break;
        }
        // A trapped edge ray crossing the ground surface loses part of its
        // energy into the diffuse lobe on every internal reflection.
        if(m.y>.98 && length(e.xz)<.966){
            vec3 fill=sky(reflect(v,m),e,.23);
            glow+=throughput*exp(-vec3(1.25,.21,.28)*depth)*(.044*fill+.19*paper(e.xz,.14)+vec3(.005,.018,.019));
            throughput*=.57;
        }
        v=reflect(v,m);o=e-.00045*m;
    }
    vec3 reflected=reflect(d,n);
    vec3 env=reflected.y<-.01?paper(p.xz-p.y*reflected.xz/reflected.y,0.):sky(reflected,p,.015);
    vec3 scatter=sky(reflected,p,.32)*(.78+.24*g)+vec3(.22,.28,.32);
    env=mix(env,scatter,frost);
    float f=.043+.957*pow(clamp(1.+dot(d,n),0.,1.),5.);
    float side=1.-smoothstep(.01,.95,abs(n.y));
    float y=(p.y-gap)/(.122);
    float ridge=exp(-sq((y-.18)/.046))+.63*exp(-sq((y-.79)/.11));
    env+=side*sky(vec3(reflected.x,-reflected.y,reflected.z),p,.046)*(.35+1.55*ridge);
    // Side-wall reflection of two vertical strips and a black flag
    float az=reflected.x+.24*p.x;
    float bank=band(az-.65,.115,.045)+band(az+.53,.18,.042)+band(az-.85,.024,.017);
    env+=side*vec3(3.7,4.1,4.3)*bank*(.37+.63*smoothstep(.28,.89,y));
    glow*=1.-side*.74*band(az-.02,.28,.18);
    glow*=1.-side*.54*band(y-.32,.08,.08);
    float key=dot(normalize(L.xz),p.xz);
    float sheen=exp(-sq((key-.62)/.29));
    env+=frost*vec3(2.9,3.1,3.35)*sheen*(1.+g*.37);
    return mix(glow+throughput*tr*exp(-vec3(1.25,.21,.28)*depth)*(1.+.115*g*frost),env,f);
}
vec3 render(vec2 offset){
    vec3 target=vec3(0,.29,0);
    vec3 eye=vec3(1.28,3.31,3.52);
    if(uCamMode==1)target=vec3(.49,.31,.65);
    vec3 f=normalize(target-eye),x=normalize(cross(f,vec3(0,1,0))),y=cross(x,f);
    vec2 uv=(gl_FragCoord.xy+offset-.5*uResolution)*px;
    vec3 d=normalize(length(eye-target)*f+x*uv.x+y*uv.y);
    float t=-eye.y/d.y;
    vec2 hit=trace(eye,d,t);
    vec3 p=eye+d*hit.x;
    if(hit.y<0.)return paper(p.xz,0.);
    vec3 n=surfaceNormal(p);
    if(hit.y==1.)return lens(p,boundaryNormal(p),d);
    return metal(p,n,d,hit.y);
}
void main(){
    gap=.259-.09*cos(2.*PI*fract(uTime/3.));
    px=(uCamMode==1?.85:2.23)/min(uResolution.y,.75*uResolution.x);
    L=normalize(vec3(-.59,1.,.45));
    if(uLightMode==2)L=normalize(vec3(-1.,.36,.2));
    if(uLightMode==3)L=normalize(vec3(.3,.7,-1.));
    vec3 c=.25*(render(vec2(.375,.125))+render(vec2(-.375,-.125))+render(vec2(-.125,.375))+render(vec2(.125,-.375)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    // Filmic fit by Krzysztof Narkowicz
    c=max(c,vec3(0));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    fragColor=vec4(c,1.);
}
