#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-leaves-lib-07-fern-frond
// Hash functions adapted from David Hoskins, Hash without Sine (MIT).
// Filmic curve by Krzysztof Narkowicz (CC0 or MIT).
// See THIRD_PARTY_NOTICES.md in the repository for source links and notices.
precision highp float;

uniform vec2  uResolution;
uniform float uTime;
uniform float uWindStrength; // 0 = showcase breeze, 1 = full gust
uniform vec3 uWindDirection; // object-space direction; zero selects the showcase wind
uniform vec3 uWindWaveVector; // world-space cycles per unit; zero = simultaneous arrival
uniform vec3 uWindAnchorWorld; // world position of the planted frond
uniform highp uint uWindID; // persistent instance ID
uniform vec3  uCamPos;
uniform vec3  uCamTarget;
uniform float uCamFov;
uniform int   uLightPreset;
uniform vec3  uLightDir;
uniform float uExposure;
uniform int   uDebugMode;

out vec4 fragColor;

const float PI = 3.14159265359;

float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash21(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
        mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

float rachisX(float z) {
    float u = clamp((z + 0.95) / 1.91, 0.0, 1.0);
    return 0.055 * sin(u * PI * 1.15 - 0.35);
}

float rachisY(float z) {
    float u = clamp((z + 0.95) / 1.91, 0.0, 1.0);
    return 0.16 * sin(u * PI * 0.86) - 0.12 * u * u * u;
}

// Inlined subset of common/wind.glsl for standalone shader hosts.
// Deterministic [0,1) variate. Keep the same persistent ID through reordering/LOD.
float windTrait(highp uint id, highp uint stream) {
    highp uint x = id * 747796405u + stream * 2891336453u + 1u;
    x ^= x >> 16u;
    x *= 2246822519u;
    x ^= x >> 13u;
    x *= 3266489917u;
    x ^= x >> 16u;
    return float(x >> 8u) / 16777216.;
}

vec3 aces(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}
precision highp int;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
const float TAU=6.28318530718;
float phase, power, pixel;
vec3 flow, light;
float sat(float x){return clamp(x,0.,1.);}
float sq(float x){return x*x;}
vec3 spine(float z){
    float u=sat((z+.94)/1.89);
    float a=phase-1.6*u;
    vec2 displacement=power*u*u*(.155*sin(a)+.029*sin(2.*a+.4))*flow.xy;
    return vec3(rachisX(z)+.065*sin(4.6*u)+displacement.x,rachisY(z)+displacement.y,z);
}
float radius(float z){return .002+.0105*sat((.95-z)/1.89);}
struct Blade{ vec3 root; float side,L,angle,rise,droop,bow,roll,age,id; };
Blade branch(float k,float side){
    float id=k+42.+18.*side;
    float j=hash11(id*3.71);
    float u=(k+.37*step(0.,side)+.13*(j-.5))/18.;
    float z=-.65+1.603*(1.26*u-.26*u*u);
    float L=.438*(.94+.12*j)*(.61+.39*smoothstep(-.09,.29,u))*(1.-.992*pow(u,1.63));
    float angle=.058+.72*u+.14*(hash11(id)-.5);
    float a=phase-1.6*u-.55;
    float lift=power*(.22*sin(a)+.046*sin(3.*a+j))*flow.y;
    return Blade(spine(z),side,L,angle,.19+.23*j+lift+side*(.18*sin(5.*u)+.15*power*sin(a)),
        .29+.25*hash11(id*8.)-.175*u,.04+.13*hash11(id*12.),
        .52*(hash11(id*6.)-.5)+.17*power*sin(2.*a+j),u,id);
}
// s is distance along projected costa, w measures the transverse offset.
vec3 local(vec3 p,Blade b){
    vec3 q=p-b.root;
    float c=cos(b.angle),s=sin(b.angle);
    return vec3(c*b.side*q.x+s*q.z,q.y,c*q.z-s*b.side*q.x);
}
float surface(vec3 q,Blade b,out float w,out vec2 slope){
    float t=clamp(q.x/b.L,-.1,1.1);
    w=q.z-b.bow*t*q.x;
    float tilt=b.roll+.21*sin(b.id+4.*t);
    float fold=sqrt(w*w+.000009);
    slope.y=tilt-.3*w/fold;
    slope.x=b.rise-2.*t*b.droop-2.*b.bow*t*slope.y+.84*cos(b.id+4.*t)*w/b.L;
    return q.y-q.x*(b.rise-b.droop*t)-tilt*w+.30*(fold-.003);
}
float line(float d,float r){return exp(-sq(d/max(.00001,r+.4*pixel)));}
vec3 tissue(vec3 p,vec3 n,vec3 rd,vec3 pigment,float vein,float edge,float age,float ao,float stem){
    float l=dot(n,light);
    float sun=.16+1.22*smoothstep(.26,.73,.71*vnoise(p.xz*3.8+3.)+.29*vnoise(p.xz*9.2));
    vec3 h=normalize(light-rd+vec3(.00001));
    float shine=pow(max(0.,dot(n,h)),68.)*.089*max(l,0.);
    vec3 through=vec3(1.16,1.,.38)*(.23+.98*max(-l,0.))*(1.-.65*vein)*(1.-.9*stem);
    vec3 c=pigment*(vec3(.15,.24,.32)+sun*(through+vec3(1.,.86,.63)*max(l,0.)));
    c+=sun*(shine*vec3(.89,.95,1.)+edge*vec3(.068,.086,.016));
    if(uDebugMode==1)return n*.5+.5;
    if(uDebugMode==2)return stem>.5?vec3(.85,.55,.2):n.y>0.?vec3(.14,.75,.3):vec3(.22,.48,.85);
    if(uDebugMode==3)return vec3(vein,.13+.64*stem,age);
    return c*ao;
}
vec3 canopy(vec2 uv){
    vec2 q=uv+vec2(.12,.22);
    float m=.54*vnoise(q*3.7)+.3*vnoise(q*8.7)+.16*vnoise(q*19.);
    vec3 col=mix(vec3(.0018,.004,.004),vec3(.034,.063,.028),m*m);
    // Out-of-focus neighbouring fronds in the lower stratum
    for(int i=0;i<3;i++){
        float k=float(i);
        vec2 a=i==0?vec2(.52,.09):i==1?vec2(-.59,-.28):vec2(.25,.56);
        float angle=i==0?-.55:i==1?1.07:2.14;
        vec2 d=mat2(cos(angle),sin(angle),-sin(angle),cos(angle))*(uv-a);
        d.x+=.44*d.y*d.y;
        float span=.28*(1.-smoothstep(-.18,.53,d.y));
        float h=d.y-abs(d.x)*(.39+.31*d.y)-.019*tanh(15.*d.x);
        float blur=.033+.008*k;
        float mask=1.-smoothstep(-blur,blur,abs(d.x)-span);
        mask*=.33+.51*smoothstep(-.97,.97,cos(h*57.+3.*m));
        col+=vec3(.012,.035,.009)*mask*m;
    }
    for(int i=0;i<13;i++){
        float k=float(i);
        vec2 a=vec2(hash11(k+17.)*1.4-.7,.08+.48*hash11(k+53.));
        float r=.016+.065*hash11(k+8.);
        col+=vec3(.032,.035,.018)*(1.-smoothstep(r*.33,r+.028,length(uv-a)))*(.36+.64*m);
    }
    return col*max(.16,1.-.78*dot(uv,uv));
}
vec3 sampleFern(vec2 coord){
    phase=TAU*fract(uTime/3.-dot(uWindAnchorWorld,uWindWaveVector)+windTrait(uWindID,0u)-windTrait(0u,0u));
    power=.87+.55*sat(uWindStrength);
    flow=length(uWindDirection)>.001?normalize(uWindDirection):vec3(.81,.58,0.);
    light=normalize(vec3(-.64,.58,.52));
    if(uLightPreset==1)light=normalize(vec3(-.15,-.65,-.74));
    if(uLightPreset==2||uLightMode==2)light=normalize(vec3(.92,.17,.3));
    if(uLightPreset==3||uLightMode==3)light=normalize(vec3(.45,-.78,.42));
    if(uLightPreset==4&&length(uLightDir)>.01)light=normalize(uLightDir);
    vec2 res=uResolution.x>1.?uResolution:vec2(960,720);
    vec2 uv=(coord-.5*res)/res.y;
    vec3 tar=vec3(.03,.06,-.055),ro=tar+vec3(1.29,3.15,-1.18);
    float fov=25.;
    if(uCamMode==1){tar=vec3(.215,.16,-.18);ro=tar+vec3(.37,1.14,-.42);}
    if(length(uCamPos)>.001){ro=uCamPos;tar=uCamTarget;fov=36.;}
    if(uCamFov>1.)fov=uCamFov;
    vec3 front=normalize(tar-ro);
    vec3 right=normalize(cross(front,abs(front.y)>.98?vec3(0,0,1):vec3(0,1,0)));
    vec3 up=cross(right,front);
    float fl=.5/tan(.5*radians(fov));
    vec3 rd=normalize(fl*front+uv.x*right+uv.y*up);
    pixel=.69*length(ro-tar)/(res.y*fl);
    vec3 bg=canopy(uv),col=bg;
    float nearest=1e4;
    // Minimize projected distance to the continuous rachis near the closest knot.
    float best=1.e5,zc=0.;
    for(int i=0;i<=28;i++){
        float z=-.94+1.89*float(i)/28.;
        vec3 d=spine(z)-ro;
        d-=dot(d,rd)*rd;
        if(dot(d,d)<best){best=dot(d,d);zc=z;}
    }
    for(int i=0;i<4;i++){
        vec3 d=spine(zc)-ro;
        vec3 a=(spine(zc+.001)-spine(zc-.001))*500.;
        a-=dot(a,rd)*rd;
        zc=clamp(zc-dot(a,d)/max(dot(a,a),.001),-.94,.95);
    }
    vec3 C=spine(zc);
    float r=radius(zc);
    float tc=dot(C-ro,rd);
    vec3 off=ro+rd*tc-C;
    float gap=length(off)-r;
    if(gap<pixel&&tc>0.){
        vec3 axis=normalize(spine(zc+.001)-spine(zc-.001));
        vec3 v=rd-axis*dot(rd,axis);
        float dt=sqrt(max(0.,r*r-dot(off,off))/max(.001,dot(v,v)));
        vec3 N=normalize(off-v*dt+.0000001);
        float a=atan(N.x,N.y+.000001);
        vec2 st=vec2(a*1.45,zc*22.);
        float flake=vnoise(st*2.);
        vec3 bark=mix(vec3(.139,.057,.012),vec3(.182,.271,.042),smoothstep(-.87,-.22,C.z));
        bark*=.69+.42*vnoise(st*vec2(4.,.57))+.37*flake;
        bark=mix(bark,vec3(.073,.031,.006),smoothstep(.6,.82,flake)*(1.-smoothstep(-.58,.31,zc)));
        col=mix(bg,tissue(C,N,rd,bark,.76,0.,sat((zc+.94)/1.89),1.,1.),1.-smoothstep(-pixel,pixel,gap));
        nearest=tc-dt;
    }
    for(int i=0;i<36;i++){
        Blade b=branch(floor(float(i)*.5),i%2==0?-1.:1.);
        vec3 o=local(ro,b),v=local(ro+rd,b)-o;
        float t=dot(vec3(.5*b.L,.05*b.L,.02*b.L)-o,v);
        if(length(o+t*v-vec3(.5*b.L,.05*b.L,.02*b.L))>.64*b.L+.057)continue;
        float w;vec2 slope;
        for(int j=0;j<5;j++){
            float f=surface(o+t*v,b,w,slope);
            float g=v.y-dot(slope,v.xz);
            t-=clamp(f*g/(g*g+.00001),-.4,.4);
        }
        vec3 q=o+t*v;
        if(t<0.||t>nearest||q.x<0.||q.x>b.L)continue;
        if(abs(surface(q,b,w,slope))>.0004)continue;
        float x=q.x/b.L;
        vec2 st=vec2(q.x,w);
        float m=vnoise(st*81.+b.id);
        float cells=vnoise(st*327.+b.id);
        float y=abs(w);
        // Evaluate the basal taper at the vein insertion, before sweeping
        // the lobe. This keeps even the earliest teeth attached.
        float insertion=(q.x-y*(.22+4.1*y+.24*x))/b.L;
        float width=min(.056*(1.-.55*b.age),b.L*.267)*(1.-pow(x,1.57))*smoothstep(.019,.085,insertion);
        float pitch=b.L/max(2.,floor(b.L*33.+hash11(b.id)*2.));
        float lobe=insertion*b.L/pitch+.18*sign(w)+.15*sin(17.*insertion+b.id);
        float j=hash21(vec2(floor(lobe+.5)+b.id*9.,sign(w)));
        float f=fract(lobe+.5)-.5;
        float rib=.00195*(1.-x)+.00022;
        float depth=.76-.64*smoothstep(.55,.98,x);
        float scallop=1.-depth*pow(abs(f*2.),3.35);
        float fi=abs(f)*pitch;
        float fork=(y-fi*1.43)/.0085+.24*sign(f)+.11*m;
        float tooth=abs(fract(fork)-.5)*2.;
        float serrate=.00185*pow(tooth,2.)*smoothstep(.004,.016,width)*smoothstep(.002,.011,fi);
        float margin=max(rib,width*scallop*(.86+.22*j+.048*(m-.5))-serrate);
        float dist=y-margin;
        if(dist>pixel)continue;
        float mid=line(w,rib);
        float minor=line(fi,.00064);
        float branchlet=line(.0085*(tooth-.96),.00057)*smoothstep(.0,.004,fi);
        float vein=max(mid,.64*minor+.31*branchlet);
        float edge=line(dist,.00062);
        slope.y-=.24*sign(w)*smoothstep(.0,rib,y)*mid;
        float relief=.23*sin(TAU*f)+.063*sin(fork*TAU)*sign(f);
        slope.x-=relief*smoothstep(.001,.013,y)+.16*(cells-.5);
        slope.y+=sign(w)*(.52*relief+.28*(m-.5)+.12*(cells-.5))*smoothstep(.001,.009,y);
        float c=cos(b.angle),s=sin(b.angle);
        vec3 N=normalize(vec3(b.side*(-c*slope.x+s*slope.y),1.,-s*slope.x-c*slope.y));
        N=faceforward(N,rd,N);
        float pigment=sat(.57*b.age+.22*x+.21*hash11(b.id)+.38*(m-.5)+.16*(cells-.5));
        vec3 green=mix(vec3(.007,.067,.021),vec3(.172,.369,.028),pigment);
        green*=.73+.29*m+.25*cells;
        green=mix(green,vec3(.217,.319,.061),vein*.64);
        // The raised rachis screens the opposing base under raking light.
        vec3 p=ro+t*rd;
        vec3 delta=spine(clamp(p.z,-.94,.95))-p;
        vec2 l=light.xy;
        float along=max(0.,dot(delta.xy,l)/max(.001,dot(l,l)));
        float shadow=1.-.54*(1.-smoothstep(.5*radius(p.z),radius(p.z)+.26*along+.001,length(delta.xy-l*along)))*exp(-along*10.);
        vec3 leaf=tissue(ro+t*rd,N,rd,green,vein,edge,b.age,shadow*(.64+.36*smoothstep(.003,.047,q.x)),0.);
        col=mix(col,leaf,1.-smoothstep(-pixel,pixel,dist));
        nearest=t;
    }
    if(uDebugMode==0)col=pow(aces(max(vec3(0),col)*(uExposure>.001?uExposure:1.)),vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return col;
}
void main(){
    vec3 color=vec3(0.);
    for(int i=0;i<3;i++){
        vec2 offset=i==0?vec2(-.33,-.21):i==1?vec2(.31,-.16):vec2(.02,.37);
        color+=sampleFern(gl_FragCoord.xy+offset);
    }
    fragColor=vec4(color/3.,1.);
}
